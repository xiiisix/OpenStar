#ifndef COPENSTAR_FFMPEG_BRIDGE_H
#define COPENSTAR_FFMPEG_BRIDGE_H

#include <stdbool.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct {
    int32_t return_code;
    int64_t duration_ms;
    char *output;
} OpenStarFFmpegRawResult;

/// Initializes FFmpegKit native runtime once (idempotent).
void os_ffmpeg_initialize(void);

/// Returns a newly allocated FFmpeg version string (caller frees with `os_ffmpeg_free_string`),
/// or NULL if unavailable.
char *os_ffmpeg_copy_version(void);

/// Synchronously executes an `ffmpeg` command using the given argument vector (without `"ffmpeg"` at argv[0]).
/// Caller must release `result.output` via `os_ffmpeg_free_string`.
OpenStarFFmpegRawResult os_ffmpeg_execute_argv(int32_t argc, const char *const *argv);

/// Synchronously executes an `ffprobe` command using the given argument vector (without `"ffprobe"` at argv[0]).
/// Caller must release `result.output` via `os_ffmpeg_free_string`.
OpenStarFFmpegRawResult os_ffprobe_execute_argv(int32_t argc, const char *const *argv);

/// Releases any string returned by `os_ffmpeg_copy_version` or `OpenStarFFmpegRawResult.output`.
void os_ffmpeg_free_string(char *ptr);

#ifdef __cplusplus
}
#endif

#endif
