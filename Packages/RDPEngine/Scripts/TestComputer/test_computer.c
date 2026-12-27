// A made-up computer for TestComputerTests, built into FreeRDP's shadow server in place of its sample.
// It shows four colored areas and a moving box, never the screen of the Mac it runs on.
//
// F1 changes the size of the screen and back, F2 shows a magenta pointer, F3 copies a text, and
// F4 copies a list of the input that has arrived since the last F4.

#include "sample_shadow.h"

#include <stdarg.h>
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include <freerdp/codec/region.h>
#include <winpr/synch.h>
#include <winpr/thread.h>

enum { kWide = 1280, kNarrow = 1024, kBoxSize = 64, kPointerSize = 16, kFramesPerSecond = 20 };
static const char *const kText = "text/plain;charset=utf-8";

typedef struct {
    rdpShadowSubsystem base;
    HANDLE thread;
    HANDLE stop;
    atomic_int pressedFunctionKey;
    atomic_bool wantsClientText;
    atomic_bool wantsOwnText;
    unsigned frame;
    CRITICAL_SECTION lock;
    char input[8192];
    char copied[8192];
} TestComputer;

static void note(rdpShadowSubsystem *base, const char *format, ...) {
    TestComputer *computer = (TestComputer *)base;
    EnterCriticalSection(&computer->lock);
    const size_t used = strlen(computer->input);
    va_list arguments;
    va_start(arguments, format);
    (void)vsnprintf(computer->input + used, sizeof(computer->input) - used, format, arguments);
    va_end(arguments);
    LeaveCriticalSection(&computer->lock);
}

// MARK: - Input

static BOOL onSynchronize(rdpShadowSubsystem *base, rdpShadowClient *client, UINT32 flags) {
    return TRUE;
}

static BOOL onKey(rdpShadowSubsystem *base, rdpShadowClient *client, UINT16 flags, UINT8 code) {
    const bool isDown = !(flags & KBD_FLAGS_RELEASE);
    if (code >= 0x3B && code <= 0x3E) {
        if (isDown)
            atomic_store(&((TestComputer *)base)->pressedFunctionKey, code - 0x3A);
        return TRUE;
    }
    note(base, "key %s%02x %s\n", flags & KBD_FLAGS_EXTENDED ? "e0" : "", code, isDown ? "down" : "up");
    return TRUE;
}

static BOOL onUnicode(rdpShadowSubsystem *base, rdpShadowClient *client, UINT16 flags, UINT16 code) {
    note(base, "unicode %04x %s\n", code, flags & KBD_FLAGS_RELEASE ? "up" : "down");
    return TRUE;
}

static BOOL onPointer(rdpShadowSubsystem *base, rdpShadowClient *client, UINT16 flags, UINT16 x, UINT16 y) {
    note(base, "pointer %04x %u %u\n", flags, x, y);
    return TRUE;
}

// MARK: - Clipboard

static BOOL onOffer(rdpShadowSubsystem *base, const char *const *types, size_t count) {
    atomic_store(&((TestComputer *)base)->wantsClientText, count > 0);
    return TRUE;
}

static BOOL onRead(rdpShadowSubsystem *base, const char *type) {
    atomic_store(&((TestComputer *)base)->wantsOwnText, true);
    return TRUE;
}

static BOOL onProvide(rdpShadowSubsystem *base, UINT32 request, const BYTE *data, size_t size) {
    note(base, "clipboard %.*s\n", (int)size, data ? (const char *)data : "");
    return TRUE;
}

static void copy(TestComputer *computer, const char *title, const char *text) {
    (void)snprintf(computer->copied, sizeof(computer->copied), "%s\n%s", title, text);
    (void)shadow_clipboard_session_changed(computer->base.server, &kText, 1);
}

// MARK: - Screen

static void setSize(TestComputer *computer, int width) {
    const int height = width == kWide ? 720 : 768;
    const MONITOR_DEF monitor = {.right = width - 1, .bottom = height - 1, .flags = MONITOR_PRIMARY};
    computer->base.monitors[0] = monitor;
    computer->base.virtualScreen = monitor;
    computer->base.numMonitors = 1;
    computer->frame = 0;
}

static UINT32 colorAt(const rdpShadowSurface *surface, UINT32 x, UINT32 y, UINT32 box) {
    if (x >= box && x < box + kBoxSize && y >= 300 && y < 300 + kBoxSize)
        return 0xFFFFFF;
    if (y < surface->height / 2)
        return x < surface->width / 2 ? 0xFF0000 : 0x00FF00;
    return x < surface->width / 2 ? 0x0000FF : 0x808080;
}

static void draw(TestComputer *computer) {
    rdpShadowSurface *surface = computer->base.server->surface;
    RECTANGLE_16 area = {.left = 100, .top = 300, .right = 400, .bottom = 300 + kBoxSize};
    if (computer->frame == 0)
        area = (RECTANGLE_16){.right = (UINT16)surface->width, .bottom = (UINT16)surface->height};
    const UINT32 box = 100 + computer->frame * 8 % 200;

    EnterCriticalSection(&surface->lock);
    for (UINT32 y = area.top; y < area.bottom; y++) {
        UINT32 *row = (UINT32 *)(surface->data + (size_t)y * surface->scanline);
        for (UINT32 x = area.left; x < area.right; x++)
            row[x] = colorAt(surface, x, y, box);
    }
    (void)region16_union_rect(&surface->invalidRegion, &surface->invalidRegion, &area);
    LeaveCriticalSection(&surface->lock);

    shadow_subsystem_frame_update(&computer->base);
    EnterCriticalSection(&surface->lock);
    region16_clear(&surface->invalidRegion);
    LeaveCriticalSection(&surface->lock);
    computer->frame++;
}

static void freePointer(UINT32 identifier, SHADOW_MSG_OUT *message) {
    SHADOW_MSG_OUT_POINTER_ALPHA_UPDATE *pointer = (SHADOW_MSG_OUT_POINTER_ALPHA_UPDATE *)message;
    free(pointer->xorMaskData);
    free(pointer->andMaskData);
    free(pointer);
}

static void showPointer(TestComputer *computer) {
    UINT32 pixels[kPointerSize * kPointerSize];
    for (size_t index = 0; index < sizeof(pixels) / sizeof(pixels[0]); index++)
        pixels[index] = 0xFFFF00FF;
    SHADOW_MSG_OUT_POINTER_ALPHA_UPDATE *pointer = calloc(1, sizeof(*pointer));
    if (!pointer)
        return;
    pointer->common.Free = freePointer;
    pointer->width = pointer->height = kPointerSize;
    pointer->xHot = pointer->yHot = kPointerSize / 2;
    if (shadow_subsystem_pointer_convert_alpha_pointer_data_to_format(
            (const BYTE *)pixels, PIXEL_FORMAT_BGRA32, TRUE, kPointerSize, kPointerSize, pointer) < 0) {
        freePointer(0, &pointer->common);
        return;
    }
    (void)shadow_client_boardcast_msg(
        computer->base.server, NULL, SHADOW_MSG_OUT_POINTER_ALPHA_UPDATE_ID, &pointer->common, NULL);
}

// MARK: - Life

static void answerKey(TestComputer *computer, int functionKey) {
    switch (functionKey) {
        case 1:
            setSize(computer, computer->base.monitors[0].right + 1 == kWide ? kNarrow : kWide);
            (void)shadow_screen_resize(computer->base.server->screen);
            break;
        case 2:
            showPointer(computer);
            break;
        case 3:
            copy(computer, "From the computer: \u010D\u0161\u017E", "line two");
            break;
        case 4:
            EnterCriticalSection(&computer->lock);
            copy(computer, "Input:", computer->input);
            computer->input[0] = 0;
            LeaveCriticalSection(&computer->lock);
            break;
        default:
            break;
    }
}

static DWORD WINAPI run(LPVOID argument) {
    TestComputer *computer = argument;
    rdpShadowServer *server = computer->base.server;
    UINT32 request = 0;
    while (WaitForSingleObject(computer->stop, 1000 / kFramesPerSecond) == WAIT_TIMEOUT) {
        wMessage message;
        while (MessageQueue_Peek(computer->base.MsgPipe->In, &message, TRUE)) {
            if (message.id == WMQ_QUIT)
                return 0;
            if (message.id == SHADOW_MSG_IN_REFRESH_REQUEST_ID)
                shadow_subsystem_frame_update(&computer->base);
            if (message.Free)
                message.Free(&message);
        }
        if (atomic_exchange(&computer->wantsClientText, false))
            (void)shadow_clipboard_session_request(server, ++request, kText);
        if (atomic_exchange(&computer->wantsOwnText, false))
            (void)shadow_clipboard_session_data(
                server, (const BYTE *)computer->copied, strlen(computer->copied));
        answerKey(computer, atomic_exchange(&computer->pressedFunctionKey, 0));
        if (ArrayList_Count(server->clients) > 0)
            draw(computer);
    }
    return 0;
}

static UINT32 enumerateMonitors(MONITOR_DEF *monitors, UINT32 count) {
    if (count > 0)
        monitors[0] = (MONITOR_DEF){.right = kWide - 1, .bottom = 719, .flags = MONITOR_PRIMARY};
    return 1;
}

static int initialize(rdpShadowSubsystem *base) {
    setSize((TestComputer *)base, kWide);
    base->captureFrameRate = kFramesPerSecond;
    return 1;
}

static int uninitialize(rdpShadowSubsystem *base) {
    return 1;
}

static int start(rdpShadowSubsystem *base) {
    TestComputer *computer = (TestComputer *)base;
    computer->stop = CreateEvent(NULL, TRUE, FALSE, NULL);
    computer->thread = CreateThread(NULL, 0, run, computer, 0, NULL);
    return computer->stop && computer->thread ? 1 : -1;
}

static int stop(rdpShadowSubsystem *base) {
    TestComputer *computer = (TestComputer *)base;
    if (!computer->thread)
        return 1;
    (void)SetEvent(computer->stop);
    (void)WaitForSingleObject(computer->thread, INFINITE);
    (void)CloseHandle(computer->thread);
    (void)CloseHandle(computer->stop);
    computer->thread = NULL;
    return 1;
}

static void destroy(rdpShadowSubsystem *base) {
    if (!base)
        return;
    DeleteCriticalSection(&((TestComputer *)base)->lock);
    free(base);
}

static rdpShadowSubsystem *create(void) {
    TestComputer *computer = calloc(1, sizeof(TestComputer));
    if (!computer)
        return NULL;
    InitializeCriticalSection(&computer->lock);
    computer->base.SynchronizeEvent = onSynchronize;
    computer->base.KeyboardEvent = onKey;
    computer->base.UnicodeKeyboardEvent = onUnicode;
    computer->base.MouseEvent = onPointer;
    computer->base.ExtendedMouseEvent = onPointer;
    computer->base.ClipboardOffer = onOffer;
    computer->base.ClipboardRead = onRead;
    computer->base.ClipboardProvide = onProvide;
    return &computer->base;
}

const char *ShadowSubsystemName(void) {
    return "Test computer";
}

int ShadowSubsystemEntry(RDP_SHADOW_ENTRY_POINTS *entryPoints) {
    entryPoints->New = create;
    entryPoints->Free = destroy;
    entryPoints->Init = initialize;
    entryPoints->Uninit = uninitialize;
    entryPoints->Start = start;
    entryPoints->Stop = stop;
    entryPoints->EnumMonitors = enumerateMonitors;
    return 1;
}
