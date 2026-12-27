#pragma once

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

// The part of FreeRDP this app uses, without FreeRDP's own headers.
//
// Everything runs on the thread that calls RDPSessionConnect and RDPSessionRun, including the
// callbacks. Only RDPSessionWake and RDPSessionCancel may be called from another thread.

typedef struct RDPSession RDPSession;

typedef enum __attribute__((enum_extensibility(closed))) RDPOutcome : int32_t {
    RDPOutcomeSuccess,
    /// The owner signed out on the computer.
    RDPOutcomeSignedOut,
    RDPOutcomeCancelled,
    RDPOutcomeLoginRejected,
    RDPOutcomeUnsupported,
    RDPOutcomeLost,
} RDPOutcome;

typedef struct {
    /// A connected stream socket, for one connection. The session uses a copy and leaves this one open.
    int socket;
    uint32_t width;
    uint32_t height;
    const char *_Nonnull username;
    const char *_Nullable domain;
    const char *_Nonnull password;
} RDPOptions;

/// BGRX pixels that stay valid until the next `resized` or the end of the session.
typedef struct {
    const uint8_t *_Nonnull pixels;
    size_t bytesPerRow;
    int32_t width;
    int32_t height;
} RDPPicture;

typedef struct {
    int32_t x;
    int32_t y;
    int32_t width;
    int32_t height;
} RDPRect;

/// BGRA pixels without padding between rows, valid during the callback. The alpha isn't premultiplied.
typedef struct {
    const uint8_t *_Nonnull pixels;
    int32_t width;
    int32_t height;
    int32_t hotspotX;
    int32_t hotspotY;
} RDPPointerShape;

typedef struct {
    void *_Nonnull context;
    bool (*_Nonnull resized)(void *_Nonnull context, RDPPicture picture);
    void (*_Nonnull painted)(void *_Nonnull context, const RDPRect *_Nonnull rects, size_t count);
    /// `shape` is NULL for the system's normal arrow.
    void (*_Nonnull pointerChanged)(void *_Nonnull context, const RDPPointerShape *_Nullable shape);
    void (*_Nonnull pointerHidden)(void *_Nonnull context);
    void (*_Nonnull pointerMoved)(void *_Nonnull context, int32_t x, int32_t y);
    void (*_Nonnull clipboardChanged)(void *_Nonnull context, const uint8_t *_Nonnull utf16LE, size_t length);
    /// Runs after RDPSessionWake. This is the place to send input.
    void (*_Nonnull woken)(void *_Nonnull context);
} RDPCallbacks;

RDPSession *_Nullable RDPSessionCreate(const RDPOptions *_Nonnull options, RDPCallbacks callbacks);
RDPOutcome RDPSessionConnect(RDPSession *_Nonnull session);
/// Returns when the session is over.
RDPOutcome RDPSessionRun(RDPSession *_Nonnull session);
void RDPSessionFree(RDPSession *_Nonnull session);

void RDPSessionWake(RDPSession *_Nonnull session);
void RDPSessionCancel(RDPSession *_Nonnull session);

/// Input sent while this is false gets lost, for example while the computer changes its screen size.
bool RDPSessionAcceptsInput(const RDPSession *_Nonnull session);
void RDPSessionSendPointer(RDPSession *_Nonnull session, uint16_t flags, uint16_t x, uint16_t y);
void RDPSessionSendScancode(RDPSession *_Nonnull session, bool isDown, uint32_t scancode);
void RDPSessionSendUnicode(RDPSession *_Nonnull session, bool isDown, uint16_t utf16);
/// Offers text to the computer's clipboard. The bytes are copied and need no terminator.
void RDPSessionSetClipboard(RDPSession *_Nonnull session, const uint8_t *_Nullable utf16LE, size_t length);
