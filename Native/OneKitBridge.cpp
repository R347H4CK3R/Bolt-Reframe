#include "OneKitBridge.h"
#if __has_include(<llama/llama.h>)
#include <llama/llama.h>
#else
#include <llama.h>
#endif
#include <algorithm>
#include <atomic>
#include <memory>
#include <thread>
#include <cstring>
#include <cstdlib>
#include <mutex>
#include <new>
#include <vector>

namespace {
constexpr int32_t LoadFailed = -1;
constexpr int32_t LoadCanceled = -2;
constexpr int32_t LoadUnsafeCallback = -3;

struct LoadGate {
    explicit LoadGate(OKShouldCancel poll)
        : caller(std::this_thread::get_id()), should_cancel(poll) {}

    const std::thread::id caller;
    const OKShouldCancel should_cancel;
    std::atomic<int32_t> result{0};
    std::atomic<bool> active{true};

    bool proceed() {
        if (!active.load() || result.load() != 0) return false;
        if (std::this_thread::get_id() != caller) {
            result.store(LoadUnsafeCallback);
            return false;
        }
        if (should_cancel && should_cancel()) {
            result.store(LoadCanceled);
            return false;
        }
        return true;
    }

    int32_t failure() const {
        const auto code = result.load();
        return code == 0 ? LoadFailed : code;
    }
};

bool load_progress(float, void *user_data) {
    return static_cast<LoadGate *>(user_data)->proceed();
}
} // namespace

struct Session {
    // llama b12847 copies params. Keep user_data alive through model teardown
    // while active=false prevents any late callback from touching Swift.
    std::unique_ptr<LoadGate> load_gate;
    llama_model *model{};
    llama_context *context{};
    llama_sampler *sampler{};
    const llama_vocab *vocab{};
    int32_t remaining{};
    ~Session() {
        if (sampler) llama_sampler_free(sampler);
        if (context) llama_free(context);
        if (model) llama_model_free(model);
    }
};

static std::once_flag once;

OKModel ok_model_open(const char *path, int32_t gpu_layers) {
    OKModel out = nullptr;
    return ok_model_open_cancellable(path, gpu_layers, nullptr, &out) == 0 ? out : nullptr;
}

int32_t ok_model_open_cancellable(const char *path, int32_t gpu_layers,
                                  OKShouldCancel should_cancel, OKModel *out_model) {
    return ok_model_open_probed(path, gpu_layers, should_cancel, out_model, nullptr);
}

int32_t ok_model_open_probed(const char *path, int32_t gpu_layers,
                             OKShouldCancel should_cancel, OKModel *out_model, OKInferenceProbe probe) {
    if (!out_model) return LoadFailed;
    *out_model = nullptr;
    if (!path) return LoadFailed;
    std::unique_ptr<Session> s(new (std::nothrow) Session());
    if (!s) return LoadFailed;
    if (should_cancel) {
        s->load_gate.reset(new (std::nothrow) LoadGate(should_cancel));
        if (!s->load_gate) return LoadFailed;
    }
    auto *gate = s->load_gate.get();
    // Ensure false on every return (including errors) before model destruction.
    struct Deactivate {
        LoadGate *gate;
        ~Deactivate() { if (gate) gate->active.store(false); }
    } deactivate{gate};
    const auto canceled = [gate]{ return gate && !gate->proceed(); };
    if (canceled()) return gate->failure();
    std::call_once(once, []{
#if defined(__linux__)
        if (const char *folder = std::getenv("ONEKIT_LINUX_BACKENDS")) {
            ggml_backend_load_all_from_path(folder);
        }
#endif
        llama_backend_init();
    });
    if (canceled()) return gate->failure();
    auto mp = llama_model_default_params();
    mp.load_mode = LLAMA_LOAD_MODE_MMAP;
    mp.n_gpu_layers = gpu_layers;
    if (gate) {
        // b12847 invokes this synchronously before tensors and after final load.
        mp.progress_callback = load_progress;
        mp.progress_callback_user_data = gate;
    }
    s->model = llama_model_load_from_file(path, mp);
    if (probe && s->model) probe(OK_PROBE_MODEL_LOADED);
    if (canceled()) return gate->failure();
    if (!s->model) return LoadFailed;
    s->vocab = llama_model_get_vocab(s->model);
    auto cp = llama_context_default_params();
    cp.n_ctx = 2048;
    cp.n_batch = 96;
    cp.n_ubatch = 96;
    cp.n_seq_max = 1;
    cp.n_threads = 4;
    cp.n_threads_batch = 4;
    s->context = llama_init_from_model(s->model, cp);
    if (probe && s->context) probe(OK_PROBE_CONTEXT_READY);
    if (canceled()) return gate->failure();
    if (!s->context || !s->vocab) return LoadFailed;
    s->sampler = llama_sampler_init_greedy();
    if (canceled()) return gate->failure();
    if (!s->sampler) return LoadFailed;
    *out_model = s.release();
    return 0;
}
void ok_model_close(OKModel model) { delete static_cast<Session *>(model); }

int32_t ok_tool_manifest(OKModel model, char *out, int32_t capacity) {
    auto *s = static_cast<Session *>(model);
    if (!s || !out || capacity < 2) return -2;
    const int32_t n = llama_model_meta_val_str(s->model, "onekit.tools.v1", out, capacity);
    if (n >= capacity) return -2;
    return n;
}

int32_t ok_prompt_begin(OKModel model, const char *utf8, int32_t limit, const char *grammar) {
    return ok_prompt_begin_cancellable(model, utf8, limit, grammar, nullptr);
}

int32_t ok_prompt_begin_cancellable(OKModel model, const char *utf8, int32_t limit,
                                    const char *grammar, OKShouldCancel should_cancel) {
    auto *s = static_cast<Session *>(model);
    if (!s || !utf8 || limit < 1 || limit > 480) return -1;
    size_t nbytes = std::strlen(utf8);
    if (nbytes < 1 || nbytes > 24000) return -2;
    s->remaining = 0;
    if (should_cancel && should_cancel()) return -5;
    std::vector<llama_token> input(2048);
    llama_memory_clear(llama_get_memory(s->context), true);
    if (s->sampler) llama_sampler_free(s->sampler);
    s->sampler = nullptr;
    if (grammar && *grammar) {
        auto *constraint = llama_sampler_init_grammar(s->vocab, grammar, "root");
        if (!constraint) return -4;
        s->sampler = llama_sampler_chain_init(llama_sampler_chain_default_params());
        if (!s->sampler) { llama_sampler_free(constraint); return -4; }
        llama_sampler_chain_add(s->sampler, constraint);
        llama_sampler_chain_add(s->sampler, llama_sampler_init_greedy());
    } else {
        s->sampler = llama_sampler_init_greedy();
        if (!s->sampler) return -4;
    }
    const int32_t n = llama_tokenize(s->vocab, utf8, static_cast<int32_t>(nbytes),
                                     input.data(), static_cast<int32_t>(input.size()), false, true);
    if (n < 1 || n + limit >= static_cast<int32_t>(llama_n_ctx(s->context))) return -2;
    for (int32_t i = 0; i < n; i += 96) {
        if (should_cancel && should_cancel()) return -5;
        auto chunk = llama_batch_get_one(input.data() + i, std::min<int32_t>(96, n-i));
        if (llama_decode(s->context, chunk) != 0) return -3;
    }
    if (should_cancel && should_cancel()) return -5;
    s->remaining = limit;
    return n;
}

int32_t ok_next_piece(OKModel model, char *out, int32_t capacity) {
    return ok_next_piece_probed(model, out, capacity, nullptr);
}

int32_t ok_next_piece_probed(OKModel model, char *out, int32_t capacity, OKInferenceProbe probe) {
    auto *s = static_cast<Session *>(model);
    if (!s || !out || capacity < 256) return -1;
    if (s->remaining <= 0) return 0;
    for (int32_t i = 0; i < 16; ++i) {
        llama_token t = llama_sampler_sample(s->sampler, s->context, -1);
        if (probe && i == 0) probe(OK_PROBE_NATIVE_SAMPLE);
        if (llama_vocab_is_eog(s->vocab, t)) { s->remaining = 0; return 0; }
        auto n = llama_token_to_piece(s->vocab, t, out, capacity, 0, false);
        if (n < 0) return -2;
        --s->remaining;
        if (s->remaining && llama_decode(s->context, llama_batch_get_one(&t, 1)) != 0) return -3;
        if (n > 0 || !s->remaining) return n;
    }
    return -4;
}
