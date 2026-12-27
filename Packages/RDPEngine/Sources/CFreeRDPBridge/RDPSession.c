#include "RDPSession.h"

#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>

#include <freerdp/addin.h>
#include <freerdp/channels/channels.h>
#include <freerdp/channels/drdynvc.h>
#include <freerdp/client/channels.h>
#include <freerdp/client/cliprdr.h>
#include <freerdp/client/cmdline.h>
#include <freerdp/client/rdpgfx.h>
#include <freerdp/freerdp.h>
#include <freerdp/gdi/gdi.h>
#include <freerdp/gdi/gfx.h>
#include <freerdp/transport_io.h>
#include <winpr/synch.h>
#include <winpr/user.h>
#include <winpr/wlog.h>

static const char *const kLoopback = "127.0.0.1";
static const uint32_t kMaximumSide = 8192;
static const uint32_t kMaximumPointerSide = 384;
static const uint32_t kMaximumClipboardLength = 4 * 1024 * 1024;

struct RDPSession {
    freerdp *instance;
    RDPCallbacks callbacks;
    HANDLE wakeEvent;
    atomic_bool cancelled;
    uint16_t port;
    bool dialed;
    bool redialed;
    bool answered;
    bool startedTLS;
    bool unsupported;
    rdpTransportIo transport;
    CliprdrClientContext *clipboard;
    bool clipboardReady;
    uint8_t *outgoingText;
    uint32_t outgoingLength;
};

// FreeRDP allocates this in place of its own context, so the base must come first.
typedef struct {
    rdpContext base;
    RDPSession *session;
} BridgeContext;

static RDPSession *sessionOf(const rdpContext *context) {
    return ((const BridgeContext *)context)->session;
}

// MARK: - Picture

static bool hasAcceptableSize(RDPSession *session, const rdpSettings *settings) {
    const uint32_t width = freerdp_settings_get_uint32(settings, FreeRDP_DesktopWidth);
    const uint32_t height = freerdp_settings_get_uint32(settings, FreeRDP_DesktopHeight);
    if (width > 0 && height > 0 && width <= kMaximumSide && height <= kMaximumSide)
        return true;
    session->unsupported = true;
    return false;
}

static bool reportSize(rdpContext *context) {
    RDPSession *session = sessionOf(context);
    const rdpGdi *gdi = context->gdi;
    const RDPPicture picture = {
        .pixels = gdi->primary_buffer,
        .bytesPerRow = gdi->stride,
        .width = gdi->width,
        .height = gdi->height,
    };
    return picture.pixels && session->callbacks.resized(session->callbacks.context, picture);
}

static BOOL desktopResize(rdpContext *context) {
    const rdpSettings *settings = context->settings;
    if (!hasAcceptableSize(sessionOf(context), settings))
        return FALSE;
    const uint32_t width = freerdp_settings_get_uint32(settings, FreeRDP_DesktopWidth);
    const uint32_t height = freerdp_settings_get_uint32(settings, FreeRDP_DesktopHeight);
    if ((uint32_t)context->gdi->width == width && (uint32_t)context->gdi->height == height)
        return TRUE;
    return gdi_resize(context->gdi, width, height) && reportSize(context);
}

static BOOL beginPaint(rdpContext *context) {
    (void)context;
    return TRUE;
}

static BOOL endPaint(rdpContext *context) {
    RDPSession *session = sessionOf(context);
    const rdpGdi *gdi = context->gdi;
    if (!gdi || !gdi->primary || gdi->suppressOutput)
        return TRUE;
    const GDI_WND *window = gdi->primary->hdc->hwnd;
    if (window->invalid->null || window->ninvalid <= 0)
        return TRUE;

    RDPRect rects[32];
    size_t count = 0;
    if ((size_t)window->ninvalid > sizeof(rects) / sizeof(rects[0])) {
        const GDI_RGN *whole = window->invalid;
        rects[count++] = (RDPRect){whole->x, whole->y, whole->w, whole->h};
    } else {
        for (int32_t index = 0; index < window->ninvalid; index++) {
            const GDI_RGN *part = &window->cinvalid[index];
            rects[count++] = (RDPRect){part->x, part->y, part->w, part->h};
        }
    }
    session->callbacks.painted(session->callbacks.context, rects, count);
    return TRUE;
}

// MARK: - Pointer

typedef struct {
    rdpPointer base;
    uint8_t *pixels;
} BridgePointer;

static BOOL pointerNew(rdpContext *context, rdpPointer *pointer) {
    if (pointer->width == 0 || pointer->height == 0 || pointer->width > kMaximumPointerSide ||
        pointer->height > kMaximumPointerSide)
        return FALSE;
    uint8_t *pixels = calloc(pointer->height, (size_t)pointer->width * 4);
    if (!pixels)
        return FALSE;
    if (!freerdp_image_copy_from_pointer_data(
            pixels, PIXEL_FORMAT_BGRA32, 0, 0, 0, pointer->width, pointer->height, pointer->xorMaskData,
            pointer->lengthXorMask, pointer->andMaskData, pointer->lengthAndMask, pointer->xorBpp,
            &context->gdi->palette)) {
        free(pixels);
        return FALSE;
    }
    ((BridgePointer *)pointer)->pixels = pixels;
    return TRUE;
}

static void pointerFree(rdpContext *context, rdpPointer *pointer) {
    (void)context;
    BridgePointer *own = (BridgePointer *)pointer;
    free(own->pixels);
    own->pixels = NULL;
}

// FreeRDP resets the pointer once more after it has freed the picture that the pointer is drawn on.
static bool hasPicture(const rdpContext *context) {
    return context->gdi && context->gdi->primary_buffer;
}

static BOOL pointerSet(rdpContext *context, rdpPointer *pointer) {
    RDPSession *session = sessionOf(context);
    const uint8_t *pixels = ((BridgePointer *)pointer)->pixels;
    if (!pixels)
        return FALSE;
    if (!hasPicture(context))
        return TRUE;
    const RDPPointerShape shape = {
        .pixels = pixels,
        .width = (int32_t)pointer->width,
        .height = (int32_t)pointer->height,
        .hotspotX = (int32_t)(pointer->xPos < pointer->width ? pointer->xPos : 0),
        .hotspotY = (int32_t)(pointer->yPos < pointer->height ? pointer->yPos : 0),
    };
    session->callbacks.pointerChanged(session->callbacks.context, &shape);
    return TRUE;
}

static BOOL pointerSetNull(rdpContext *context) {
    RDPSession *session = sessionOf(context);
    if (hasPicture(context))
        session->callbacks.pointerHidden(session->callbacks.context);
    return TRUE;
}

static BOOL pointerSetDefault(rdpContext *context) {
    RDPSession *session = sessionOf(context);
    if (hasPicture(context))
        session->callbacks.pointerChanged(session->callbacks.context, NULL);
    return TRUE;
}

static BOOL pointerSetPosition(rdpContext *context, UINT32 x, UINT32 y) {
    RDPSession *session = sessionOf(context);
    if (hasPicture(context))
        session->callbacks.pointerMoved(session->callbacks.context, (uint16_t)x, (uint16_t)y);
    return TRUE;
}

// MARK: - Clipboard

static UINT offerText(RDPSession *session) {
    CLIPRDR_FORMAT format = {.formatId = CF_UNICODETEXT};
    const CLIPRDR_FORMAT_LIST list = {
        .common.msgType = CB_FORMAT_LIST,
        .numFormats = session->outgoingText ? 1 : 0,
        .formats = &format,
    };
    return session->clipboard->ClientFormatList(session->clipboard, &list);
}

static UINT clipboardMonitorReady(CliprdrClientContext *clipboard, const CLIPRDR_MONITOR_READY *ready) {
    (void)ready;
    RDPSession *session = clipboard->custom;
    // Only text: without the file capabilities the computer can't offer or request files.
    CLIPRDR_GENERAL_CAPABILITY_SET general = {
        .capabilitySetType = CB_CAPSTYPE_GENERAL,
        .capabilitySetLength = CB_CAPSTYPE_GENERAL_LEN,
        .version = CB_CAPS_VERSION_2,
        .generalFlags = CB_USE_LONG_FORMAT_NAMES,
    };
    const CLIPRDR_CAPABILITIES capabilities = {
        .cCapabilitiesSets = 1,
        .capabilitySets = (CLIPRDR_CAPABILITY_SET *)&general,
    };
    const UINT status = clipboard->ClientCapabilities(clipboard, &capabilities);
    if (status != CHANNEL_RC_OK)
        return status;
    session->clipboardReady = true;
    return offerText(session);
}

static UINT clipboardServerFormats(CliprdrClientContext *clipboard, const CLIPRDR_FORMAT_LIST *list) {
    const CLIPRDR_FORMAT_LIST_RESPONSE response = {
        .common.msgType = CB_FORMAT_LIST_RESPONSE,
        .common.msgFlags = CB_RESPONSE_OK,
    };
    const UINT status = clipboard->ClientFormatListResponse(clipboard, &response);
    if (status != CHANNEL_RC_OK)
        return status;

    for (uint32_t index = 0; index < list->numFormats; index++) {
        if (list->formats[index].formatId != CF_UNICODETEXT)
            continue;
        const CLIPRDR_FORMAT_DATA_REQUEST request = {
            .common.msgType = CB_FORMAT_DATA_REQUEST,
            .requestedFormatId = CF_UNICODETEXT,
        };
        clipboard->lastRequestedFormatId = CF_UNICODETEXT;
        return clipboard->ClientFormatDataRequest(clipboard, &request);
    }
    return CHANNEL_RC_OK;
}

static UINT clipboardServerData(CliprdrClientContext *clipboard, const CLIPRDR_FORMAT_DATA_RESPONSE *response) {
    RDPSession *session = clipboard->custom;
    const uint32_t length = response->common.dataLen;
    if ((response->common.msgFlags & CB_RESPONSE_OK) && response->requestedFormatData && length > 0 &&
        length <= kMaximumClipboardLength)
        session->callbacks.clipboardChanged(session->callbacks.context, response->requestedFormatData, length);
    return CHANNEL_RC_OK;
}

static UINT clipboardServerRequest(CliprdrClientContext *clipboard, const CLIPRDR_FORMAT_DATA_REQUEST *request) {
    const RDPSession *session = clipboard->custom;
    const bool isText = request->requestedFormatId == CF_UNICODETEXT && session->outgoingText;
    const CLIPRDR_FORMAT_DATA_RESPONSE response = {
        .common.msgType = CB_FORMAT_DATA_RESPONSE,
        .common.msgFlags = isText ? CB_RESPONSE_OK : CB_RESPONSE_FAIL,
        .common.dataLen = isText ? session->outgoingLength : 0,
        .requestedFormatData = isText ? session->outgoingText : NULL,
    };
    return clipboard->ClientFormatDataResponse(clipboard, &response);
}

// MARK: - Channels

static void channelConnected(void *context, const ChannelConnectedEventArgs *event) {
    RDPSession *session = sessionOf(context);
    if (strcmp(event->name, RDPGFX_DVC_CHANNEL_NAME) == 0) {
        if (!gdi_graphics_pipeline_init(((rdpContext *)context)->gdi, event->pInterface))
            (void)freerdp_abort_connect_context(context);
    } else if (strcmp(event->name, CLIPRDR_SVC_CHANNEL_NAME) == 0) {
        CliprdrClientContext *clipboard = event->pInterface;
        clipboard->custom = session;
        clipboard->MonitorReady = clipboardMonitorReady;
        clipboard->ServerFormatList = clipboardServerFormats;
        clipboard->ServerFormatDataRequest = clipboardServerRequest;
        clipboard->ServerFormatDataResponse = clipboardServerData;
        session->clipboard = clipboard;
    }
}

static void channelDisconnected(void *context, const ChannelDisconnectedEventArgs *event) {
    RDPSession *session = sessionOf(context);
    if (strcmp(event->name, RDPGFX_DVC_CHANNEL_NAME) == 0) {
        gdi_graphics_pipeline_uninit(((rdpContext *)context)->gdi, event->pInterface);
    } else if (strcmp(event->name, CLIPRDR_SVC_CHANNEL_NAME) == 0) {
        session->clipboard = NULL;
        session->clipboardReady = false;
    }
}

static bool loadChannel(freerdp *instance, const char *name) {
    const DWORD flags = FREERDP_ADDIN_CHANNEL_STATIC | FREERDP_ADDIN_CHANNEL_ENTRYEX;
    const PVIRTUALCHANNELENTRY entry = freerdp_load_channel_addin_entry(name, NULL, NULL, flags);
    rdpContext *context = instance->context;
    return entry &&
        freerdp_channels_client_load_ex(
            context->channels, context->settings, (PVIRTUALCHANNELENTRYEX)entry, context->settings) == 0;
}

// FreeRDP's own loader also opens the channel for drives and printers when nothing asked for it.
static BOOL loadChannels(freerdp *instance) {
    rdpSettings *settings = instance->context->settings;
    const char *const graphics[] = {RDPGFX_CHANNEL_NAME};
    return freerdp_client_add_dynamic_channel(settings, 1, graphics) &&
        freerdp_settings_set_bool(settings, FreeRDP_SupportDynamicChannels, TRUE) &&
        loadChannel(instance, CLIPRDR_SVC_CHANNEL_NAME) && loadChannel(instance, DRDYNVC_SVC_CHANNEL_NAME);
}

// MARK: - Connection

static BOOL preConnect(freerdp *instance) {
    return !atomic_load(&sessionOf(instance->context)->cancelled) &&
        PubSub_SubscribeChannelConnected(instance->context->pubSub, channelConnected) >= 0 &&
        PubSub_SubscribeChannelDisconnected(instance->context->pubSub, channelDisconnected) >= 0;
}

static BOOL postConnect(freerdp *instance) {
    rdpContext *context = instance->context;
    if (!hasAcceptableSize(sessionOf(context), context->settings) || !gdi_init(instance, PIXEL_FORMAT_BGRX32))
        return FALSE;

    const rdpPointer pointer = {
        .size = sizeof(BridgePointer),
        .New = pointerNew,
        .Free = pointerFree,
        .Set = pointerSet,
        .SetNull = pointerSetNull,
        .SetDefault = pointerSetDefault,
        .SetPosition = pointerSetPosition,
    };
    graphics_register_pointer(context->graphics, &pointer);
    context->update->BeginPaint = beginPaint;
    context->update->EndPaint = endPaint;
    context->update->DesktopResize = desktopResize;
    return reportSize(context);
}

static void postDisconnect(freerdp *instance) {
    PubSub_UnsubscribeChannelConnected(instance->context->pubSub, channelConnected);
    PubSub_UnsubscribeChannelDisconnected(instance->context->pubSub, channelDisconnected);
    gdi_free(instance);
}

// Any certificate is fine because CredSSP, the only login this client allows, ties the login to the
// certificate's key: a server that doesn't know the password can't complete it, and the password is
// sent only after the server proved that. See README.md.
static int verifyCertificate(
    freerdp *instance, const BYTE *data, size_t length, const char *hostname, UINT16 port, DWORD flags) {
    (void)instance, (void)data, (void)length, (void)hostname, (void)port;
    const int acceptOnce = 2;
    const DWORD elsewhere = VERIFY_CERT_FLAG_GATEWAY | VERIFY_CERT_FLAG_REDIRECT | VERIFY_CERT_FLAG_HTTP;
    return (flags & elsewhere) ? 0 : acceptOnce;
}

static BOOL refuseRedirect(freerdp *instance) {
    sessionOf(instance->context)->unsupported = true;
    return FALSE;
}

static int readPDU(rdpTransport *transport, wStream *stream) {
    RDPSession *session = sessionOf(transport_get_context(transport));
    const int status = session->transport.ReadPdu(transport, stream);
    if (status > 0)
        session->answered = true;
    return status;
}

static BOOL connectTLS(rdpTransport *transport) {
    RDPSession *session = sessionOf(transport_get_context(transport));
    session->startedTLS = true;
    return session->transport.TLSConnect(transport);
}

// Every connection FreeRDP makes goes through here. A server can ask the client to continue at another
// address, which would leave the SSH tunnel, and the tunnel itself accepts only one connection.
static int connectTCP(rdpContext *context, rdpSettings *settings, const char *host, int port, DWORD timeout) {
    RDPSession *session = sessionOf(context);
    if (session->dialed) {
        session->redialed = true;
        // Without TLS in between, the server turned down CredSSP and FreeRDP wants to offer less.
        if (session->answered && !session->startedTLS)
            session->unsupported = true;
        return -1;
    }
    if (atomic_load(&session->cancelled) || !host || strcmp(host, kLoopback) != 0 || port != session->port)
        return -1;
    session->dialed = true;
    return session->transport.TCPConnect(context, settings, host, port, timeout);
}

static bool applySettings(rdpSettings *settings, const RDPOptions *options) {
    static const struct {
        FreeRDP_Settings_Keys_Bool key;
        BOOL value;
    } switches[] = {
        // CredSSP only, in both of its variants. Never plain TLS or the old RDP encryption.
        {FreeRDP_NlaSecurity, TRUE},
        {FreeRDP_ExtSecurity, TRUE},
        {FreeRDP_TlsSecurity, FALSE},
        {FreeRDP_RdpSecurity, FALSE},
        {FreeRDP_RdstlsSecurity, FALSE},
        {FreeRDP_AadSecurity, FALSE},
        {FreeRDP_ExternalCertificateManagement, TRUE},
        {FreeRDP_AutoLogonEnabled, TRUE},
        {FreeRDP_AutoReconnectionEnabled, FALSE},
        {FreeRDP_GatewayEnabled, FALSE},
        // UDP connections beside the tunnel.
        {FreeRDP_SupportMultitransport, FALSE},
        {FreeRDP_SupportMultitransportUdp, FALSE},
        {FreeRDP_SynchronousDynamicChannels, TRUE},
        {FreeRDP_SoftwareGdi, TRUE},
        {FreeRDP_SupportGraphicsPipeline, TRUE},
        {FreeRDP_GfxProgressive, TRUE},
        {FreeRDP_GfxH264, TRUE},
        {FreeRDP_GfxAVC444, TRUE},
        {FreeRDP_GfxAVC444v2, TRUE},
        {FreeRDP_RemoteFxCodec, TRUE},
        {FreeRDP_NSCodec, TRUE},
        {FreeRDP_HasHorizontalWheel, TRUE},
        {FreeRDP_UnicodeInput, TRUE},
        {FreeRDP_RedirectClipboard, TRUE},
        {FreeRDP_DeviceRedirection, FALSE},
        {FreeRDP_RedirectDrives, FALSE},
        {FreeRDP_RedirectHomeDrive, FALSE},
        {FreeRDP_RedirectPrinters, FALSE},
        {FreeRDP_RedirectSerialPorts, FALSE},
        {FreeRDP_RedirectParallelPorts, FALSE},
        {FreeRDP_RedirectSmartCards, FALSE},
        {FreeRDP_AudioPlayback, FALSE},
        {FreeRDP_AudioCapture, FALSE},
        // Sound keeps playing on the computer.
        {FreeRDP_RemoteConsoleAudio, TRUE},
        {FreeRDP_DisableWallpaper, FALSE},
        {FreeRDP_DisableFullWindowDrag, TRUE},
        {FreeRDP_DisableMenuAnims, TRUE},
        {FreeRDP_AllowFontSmoothing, TRUE},
    };
    for (size_t index = 0; index < sizeof(switches) / sizeof(switches[0]); index++) {
        if (!freerdp_settings_set_bool(settings, switches[index].key, switches[index].value))
            return false;
    }

    const uint16_t tls12 = 0x0303;
    const uint32_t usKeyboard = 0x0409;
    return freerdp_settings_set_string(settings, FreeRDP_ServerHostname, kLoopback) &&
        freerdp_settings_set_uint32(settings, FreeRDP_ServerPort, options->port) &&
        freerdp_settings_set_string(settings, FreeRDP_Username, options->username) &&
        freerdp_settings_set_string(settings, FreeRDP_Domain, options->domain) &&
        freerdp_settings_set_string(settings, FreeRDP_Password, options->password) &&
        // The default is the phone's name.
        freerdp_settings_set_string(settings, FreeRDP_ClientHostname, "PluggedIn") &&
        freerdp_settings_set_uint32(settings, FreeRDP_ProxyType, PROXY_TYPE_IGNORE) &&
        freerdp_settings_set_uint16(settings, FreeRDP_TLSMinVersion, tls12) &&
        freerdp_settings_set_uint32(settings, FreeRDP_KeyboardLayout, usKeyboard) &&
        freerdp_settings_set_uint32(settings, FreeRDP_ColorDepth, 32) &&
        freerdp_settings_set_uint32(settings, FreeRDP_DesktopWidth, options->width) &&
        freerdp_settings_set_uint32(settings, FreeRDP_DesktopHeight, options->height) &&
        // With SynchronousDynamicChannels above, this keeps every callback on the session's own thread.
        freerdp_settings_set_uint32(settings, FreeRDP_ThreadingFlags, THREADING_FLAGS_DISABLE_THREADS);
}

static bool guardConnections(RDPSession *session) {
    rdpContext *context = session->instance->context;
    const rdpTransportIo *defaults = freerdp_get_io_callbacks(context);
    if (!defaults)
        return false;
    session->transport = *defaults;
    rdpTransportIo guarded = *defaults;
    guarded.TCPConnect = connectTCP;
    guarded.TLSConnect = connectTLS;
    guarded.ReadPdu = readPDU;
    return freerdp_set_io_callbacks(context, &guarded);
}

static BOOL CALLBACK prepareLibrary(PINIT_ONCE once, PVOID parameter, PVOID *context) {
    (void)once, (void)parameter, (void)context;
    // The log would hold user names and text the computer sent.
    return WLog_SetLogLevel(WLog_GetRoot(), WLOG_OFF) &&
        freerdp_register_addin_provider(freerdp_channels_load_static_addin_entry, 0) == CHANNEL_RC_OK;
}

RDPSession *RDPSessionCreate(const RDPOptions *options, RDPCallbacks callbacks) {
    static INIT_ONCE once = INIT_ONCE_STATIC_INIT;
    if (!InitOnceExecuteOnce(&once, prepareLibrary, NULL, NULL))
        return NULL;

    RDPSession *session = calloc(1, sizeof(RDPSession));
    if (!session)
        return NULL;
    session->callbacks = callbacks;
    session->port = options->port;
    atomic_init(&session->cancelled, false);
    session->wakeEvent = CreateEvent(NULL, FALSE, FALSE, NULL);
    session->instance = freerdp_new();
    if (!session->wakeEvent || !session->instance)
        goto fail;

    freerdp *instance = session->instance;
    instance->ContextSize = sizeof(BridgeContext);
    instance->LoadChannels = loadChannels;
    instance->PreConnect = preConnect;
    instance->PostConnect = postConnect;
    instance->PostDisconnect = postDisconnect;
    instance->VerifyX509Certificate = verifyCertificate;
    instance->Redirect = refuseRedirect;
    if (!freerdp_context_new(instance))
        goto fail;
    ((BridgeContext *)instance->context)->session = session;
    if (!applySettings(instance->context->settings, options) || !guardConnections(session))
        goto fail;
    return session;

fail:
    RDPSessionFree(session);
    return NULL;
}

void RDPSessionFree(RDPSession *session) {
    if (session->instance) {
        freerdp_context_free(session->instance);
        freerdp_free(session->instance);
    }
    if (session->wakeEvent)
        (void)CloseHandle(session->wakeEvent);
    free(session->outgoingText);
    free(session);
}

static RDPOutcome outcomeOf(const RDPSession *session) {
    if (atomic_load(&session->cancelled))
        return RDPOutcomeCancelled;
    if (session->unsupported)
        return RDPOutcomeUnsupported;

    const rdpContext *context = session->instance->context;
    switch (freerdp_error_info(session->instance)) {
        case ERRINFO_LOGOFF_BY_USER:
        case ERRINFO_RPC_INITIATED_LOGOFF:
            return RDPOutcomeSignedOut;
        case ERRINFO_SERVER_DENIED_CONNECTION:
        case ERRINFO_SERVER_INSUFFICIENT_PRIVILEGES:
        case ERRINFO_SERVER_FRESH_CREDENTIALS_REQUIRED:
            return RDPOutcomeLoginRejected;
        default:
            break;
    }
    // The last error is then about the second connection, which was never made.
    if (session->redialed)
        return RDPOutcomeLost;
    switch (freerdp_get_last_error(context)) {
        case FREERDP_ERROR_AUTHENTICATION_FAILED:
        case FREERDP_ERROR_INSUFFICIENT_PRIVILEGES:
        case FREERDP_ERROR_CONNECT_PASSWORD_EXPIRED:
        case FREERDP_ERROR_CONNECT_PASSWORD_CERTAINLY_EXPIRED:
        case FREERDP_ERROR_CONNECT_PASSWORD_MUST_CHANGE:
        case FREERDP_ERROR_CONNECT_CLIENT_REVOKED:
        case FREERDP_ERROR_CONNECT_ACCOUNT_DISABLED:
        case FREERDP_ERROR_CONNECT_ACCOUNT_RESTRICTION:
        case FREERDP_ERROR_CONNECT_ACCOUNT_LOCKED_OUT:
        case FREERDP_ERROR_CONNECT_ACCOUNT_EXPIRED:
        case FREERDP_ERROR_CONNECT_LOGON_FAILURE:
        case FREERDP_ERROR_CONNECT_WRONG_PASSWORD:
        case FREERDP_ERROR_CONNECT_ACCESS_DENIED:
        case FREERDP_ERROR_CONNECT_LOGON_TYPE_NOT_GRANTED:
        case FREERDP_ERROR_CONNECT_NO_OR_MISSING_CREDENTIALS:
            return RDPOutcomeLoginRejected;
        case FREERDP_ERROR_SECURITY_NEGO_CONNECT_FAILED:
        case FREERDP_ERROR_CONNECT_HYBRID_REQUIRED_BY_SERVER:
        case FREERDP_ERROR_CONNECT_NTLM_BLOCKED:
            return RDPOutcomeUnsupported;
        default:
            return RDPOutcomeLost;
    }
}

RDPOutcome RDPSessionConnect(RDPSession *session) {
    return freerdp_connect(session->instance) ? RDPOutcomeSuccess : outcomeOf(session);
}

RDPOutcome RDPSessionRun(RDPSession *session) {
    rdpContext *context = session->instance->context;
    RDPOutcome outcome = RDPOutcomeLost;
    while (true) {
        HANDLE handles[MAXIMUM_WAIT_OBJECTS];
        handles[0] = session->wakeEvent;
        const DWORD count = freerdp_get_event_handles(context, &handles[1], MAXIMUM_WAIT_OBJECTS - 1);
        if (count == 0 || WaitForMultipleObjects(count + 1, handles, FALSE, INFINITE) == WAIT_FAILED)
            break;
        if (atomic_load(&session->cancelled) || !freerdp_check_event_handles(context) ||
            freerdp_shall_disconnect_context(context)) {
            outcome = outcomeOf(session);
            break;
        }
        session->callbacks.woken(session->callbacks.context);
    }
    (void)freerdp_disconnect(session->instance);
    return outcome;
}

void RDPSessionWake(RDPSession *session) {
    (void)SetEvent(session->wakeEvent);
}

void RDPSessionCancel(RDPSession *session) {
    atomic_store(&session->cancelled, true);
    (void)freerdp_abort_connect_context(session->instance->context);
    (void)SetEvent(session->wakeEvent);
}

// MARK: - Input

bool RDPSessionAcceptsInput(const RDPSession *session) {
    return freerdp_is_active_state(session->instance->context);
}

// A failed send means the connection is gone, which RDPSessionRun notices by itself.

void RDPSessionSendPointer(RDPSession *session, uint16_t flags, uint16_t x, uint16_t y) {
    (void)freerdp_input_send_mouse_event(session->instance->context->input, flags, x, y);
}

void RDPSessionSendScancode(RDPSession *session, bool isDown, uint32_t scancode) {
    (void)freerdp_input_send_keyboard_event_ex(session->instance->context->input, isDown, FALSE, scancode);
}

void RDPSessionSendUnicode(RDPSession *session, bool isDown, uint16_t utf16) {
    (void)freerdp_input_send_unicode_keyboard_event(
        session->instance->context->input, isDown ? 0 : KBD_FLAGS_RELEASE, utf16);
}

void RDPSessionSetClipboard(RDPSession *session, const uint8_t *utf16LE, size_t length) {
    if (length > kMaximumClipboardLength)
        return;
    // Windows expects a terminating zero.
    const size_t total = length + 2;
    uint8_t *copy = calloc(1, total);
    if (!copy)
        return;
    if (utf16LE && length > 0)
        memcpy(copy, utf16LE, length);
    free(session->outgoingText);
    session->outgoingText = copy;
    session->outgoingLength = (uint32_t)total;
    if (session->clipboard && session->clipboardReady)
        (void)offerText(session);
}
