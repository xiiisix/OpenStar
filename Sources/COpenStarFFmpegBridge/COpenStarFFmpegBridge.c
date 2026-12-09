#include "COpenStarFFmpegBridge.h"

#include <pthread.h>
#include <stdlib.h>

/* Direct C ABI bindings exported by ffmpegkit.framework (FFmpegKit Extended, LGPL-3.0). */
extern void ffmpeg_kit_initialize(void);
extern char *ffmpeg_kit_config_get_ffmpeg_version(void);
extern void *ffmpeg_kit_create_session_from_argv(int argc, const char **argv);
extern void ffmpeg_kit_session_execute(void *session);
extern void *ffprobe_kit_create_session_from_argv(int argc, const char **argv);
extern void ffprobe_kit_session_execute(void *session);
extern int64_t ffmpeg_kit_session_get_return_code(void *session_handle);
extern char *ffmpeg_kit_session_get_output(void *session_handle);
extern int64_t ffmpeg_kit_session_get_duration(void *session_handle);
extern void ffmpeg_kit_handle_release(void *handle);
extern void ffmpeg_kit_free(void *ptr);

static pthread_once_t os_ffmpeg_init_once = PTHREAD_ONCE_INIT;

static void os_ffmpeg_init_impl(void) {
    ffmpeg_kit_initialize();
}

void os_ffmpeg_initialize(void) {
    pthread_once(&os_ffmpeg_init_once, os_ffmpeg_init_impl);
}

char *os_ffmpeg_copy_version(void) {
    os_ffmpeg_initialize();
    return ffmpeg_kit_config_get_ffmpeg_version();
}

static OpenStarFFmpegRawResult os_execute_common(bool is_probe, int32_t argc, const char *const *argv) {
    OpenStarFFmpegRawResult res;
    res.return_code = -1;
    res.duration_ms = 0;
    res.output = NULL;

    os_ffmpeg_initialize();
    if (argc <= 0 || argv == NULL) {
        return res;
    }

    const char **mutable_argv = (const char **)argv;
    void *session = is_probe
        ? ffprobe_kit_create_session_from_argv((int)argc, mutable_argv)
        : ffmpeg_kit_create_session_from_argv((int)argc, mutable_argv);

    if (session == NULL) {
        return res;
    }

    if (is_probe) {
        ffprobe_kit_session_execute(session);
    } else {
        ffmpeg_kit_session_execute(session);
    }

    res.return_code = (int32_t)ffmpeg_kit_session_get_return_code(session);
    res.duration_ms = ffmpeg_kit_session_get_duration(session);
    res.output = ffmpeg_kit_session_get_output(session);

    ffmpeg_kit_handle_release(session);
    return res;
}

OpenStarFFmpegRawResult os_ffmpeg_execute_argv(int32_t argc, const char *const *argv) {
    return os_execute_common(false, argc, argv);
}

OpenStarFFmpegRawResult os_ffprobe_execute_argv(int32_t argc, const char *const *argv) {
    return os_execute_common(true, argc, argv);
}

void os_ffmpeg_free_string(char *ptr) {
    if (ptr != NULL) {
        ffmpeg_kit_free(ptr);
    }
}
