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
/* >0: bytes buffered; 0: finished; <0: decode error */
int32_t ok_next_piece(OKModel model, char *out, int32_t capacity);
#ifdef __cplusplus
}
#endif
