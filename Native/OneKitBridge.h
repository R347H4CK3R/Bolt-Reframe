#pragma once
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif
typedef void *OKModel;
OKModel ok_model_open(const char *path, int32_t gpu_layers);
void ok_model_close(OKModel model);
int32_t ok_tool_manifest(OKModel model, char *out, int32_t capacity);
int32_t ok_prompt_begin(OKModel model, const char *utf8, int32_t limit, const char *grammar);
/* Synchronous poll on the calling thread, not llama worker threads. -5: cancelled. */
typedef int32_t (*OKShouldCancel)(void);
/* Synchronous cold-load checkpoints; result is never partial.
   0 success, -1 load failed, -2 canceled, -3 callback on an unexpected thread. */
int32_t ok_model_open_cancellable(const char *path, int32_t gpu_layers,
                                  OKShouldCancel should_cancel, OKModel *out_model);
int32_t ok_prompt_begin_cancellable(OKModel model, const char *utf8, int32_t limit,
                                    const char *grammar, OKShouldCancel should_cancel);
/* >0: bytes buffered; 0: finished; <0: decode error */
int32_t ok_next_piece(OKModel model, char *out, int32_t capacity);
/* Optional QA boundaries, synchronous and numeric only. Production passes no callback. */
typedef void (*OKInferenceProbe)(int32_t stage);
enum { OK_PROBE_MODEL_LOADED = 1, OK_PROBE_CONTEXT_READY = 2, OK_PROBE_NATIVE_SAMPLE = 3 };
int32_t ok_model_open_probed(const char *path, int32_t gpu_layers,
                             OKShouldCancel should_cancel, OKModel *out_model, OKInferenceProbe probe);
int32_t ok_next_piece_probed(OKModel model, char *out, int32_t capacity, OKInferenceProbe probe);
#ifdef __cplusplus
}
#endif
