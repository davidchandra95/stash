// The shared storage. Records cross as JSON in the shape the Tauri commands use.
#ifndef STASH_H
#define STASH_H
#include <stddef.h>
#include <stdint.h>

typedef struct StashLibrary StashLibrary;

/// A library kept in a folder. The first call opens it. Null when the path is not UTF-8.
StashLibrary *_Nullable stash_open(const char *_Nonnull folder);

/// Runs one call and waits for it. Any thread may call, also several at once.
/// Returns {"ok": …} or {"error": "…"} as UTF-8, to be given back to stash_free.
/// Errors may also include a "code" (keychain or signedOut for sync credentials).
uint8_t *_Nonnull stash_call(const StashLibrary *_Nonnull library, const char *_Nonnull name,
                             const uint8_t *_Nullable input, size_t input_length, size_t *_Nonnull output_length);

void stash_free(uint8_t *_Nonnull output, size_t length);

/// No call may be running.
void stash_close(StashLibrary *_Nonnull library);
#endif
