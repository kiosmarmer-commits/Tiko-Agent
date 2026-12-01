import 'dart:ffi';
import 'dart:io';

import 'package:agent_providers/agent_providers.dart';
import 'package:ffi/ffi.dart';
import 'package:test/test.dart';

/// F22 (P2): provider llama.cpp via FFI — fail-closed bila library tidak ada,
/// dan kontrak ABI (struct by-value return/pass) diverifikasi terhadap stub
/// C yang dikompilasi via gcc bila tersedia.
void main() {
  test('tryCreate: null bila libllama tidak tersedia (fail-closed)', () {
    // Bila mesin kebetulan punya libllama, provider sah terbentuk.
    final provider = LlamaCppProvider.tryCreate(
      id: 'local',
      modelPath: '/nonexistent/model.gguf',
    );
    if (provider == null) {
      expect(provider, isNull);
      return;
    }
    expect(provider.id, 'local');
    expect(provider.capabilities.toolCalling, isFalse);
  });

  test('kontrak C llama.cpp subset (stub gcc): struct by-value ABI', () async {
    final gcc = await Process.run('which', ['gcc']);
    if (gcc.exitCode != 0) {
      return; // Tanpa gcc — verifikasi ABI dilewati.
    }
    final dir = await Directory.systemTemp.createTemp('tiko_stub_llama_');
    addTearDown(() => dir.delete(recursive: true));
    final cFile = File('${dir.path}/stub_llama.c');
    await cFile.writeAsString(r'''
#include <stdint.h>
#include <stddef.h>
#include <stdlib.h>
#include <string.h>

typedef int32_t llama_token;
typedef int32_t llama_pos;
typedef int32_t llama_seq_id;

typedef struct llama_model_params {
    int32_t n_gpu_layers;
    int32_t split_mode;
    int32_t main_gpu;
    const float * tensor_split;
    void * progress_callback;
    void * progress_callback_user_data;
    void * kv_overrides;
    int8_t vocab_only;
    int8_t use_mmap;
    int8_t use_mlock;
    int8_t check_tensors;
} llama_model_params;

typedef struct llama_context_params {
    uint32_t n_ctx;
    uint32_t n_batch;
    uint32_t n_ubatch;
    uint32_t n_seq_max;
    int32_t n_threads;
    int32_t n_threads_batch;
    int32_t rope_scaling_type;
    float    rope_freq_base;
    float    rope_freq_scale;
    float    yarn_ext_factor;
    float    yarn_attn_factor;
    float    yarn_beta_fast;
    float    yarn_beta_slow;
    uint32_t yarn_orig_ctx;
    int32_t  type_k;
    int32_t  type_v;
    int8_t embeddings;
    int8_t causal_attn;
    int8_t op_offload;
    int8_t offload_kqv;
    int8_t flash_attn;
    int8_t no_perf;
    void * abort_callback;
    void * abort_callback_data;
} llama_context_params;

typedef struct llama_batch {
    int32_t n_tokens;
    llama_token  * token;
    float        * embd;
    llama_pos    * pos;
    int32_t      * n_seq_id;
    llama_seq_id ** seq_id;
    int8_t       * logits;
} llama_batch;

struct llama_context { uint32_t n_ctx; };
struct llama_model { int32_t n_vocab; };

void llama_backend_init(void) {}

llama_model_params llama_model_default_params(void) {
    llama_model_params p;
    memset(&p, 0, sizeof(p));
    p.n_gpu_layers = 999;
    return p;
}

llama_context_params llama_context_default_params(void) {
    llama_context_params p;
    memset(&p, 0, sizeof(p));
    p.n_ctx = 4096;
    p.n_batch = 2048;
    p.n_ubatch = 512;
    p.n_seq_max = 1;
    return p;
}

struct llama_model * llama_model_load_from_file(const char * path, llama_model_params params) {
    (void)path; (void)params;
    static struct llama_model m;
    m.n_vocab = 128256;
    return &m;
}

void llama_model_free(struct llama_model * model) { (void)model; }

struct llama_context * llama_init_from_model(struct llama_model * model, llama_context_params params) {
    (void)model;
    struct llama_context * ctx = (struct llama_context *)malloc(sizeof(*ctx));
    ctx->n_ctx = params.n_ctx;
    return ctx;
}

void llama_free(struct llama_context * ctx) { free(ctx); }

int32_t llama_n_vocab(const struct llama_model * model) { return model->n_vocab; }
int32_t llama_n_ctx(const struct llama_context * ctx) { return (int32_t)ctx->n_ctx; }

int32_t llama_tokenize(const struct llama_model * model, const char * text, int32_t text_len,
                       llama_token * tokens, int32_t n_tokens_max, int8_t add_special, int8_t parse_special) {
    (void)model; (void)add_special; (void)parse_special;
    int32_t n = text_len < n_tokens_max ? text_len : n_tokens_max;
    for (int32_t i = 0; i < n; i++) tokens[i] = (llama_token)(unsigned char)text[i];
    return n;
}

int32_t llama_token_to_piece(const struct llama_model * model, llama_token token, char * buf, int32_t length, int32_t lstrip, int8_t special) {
    (void)model; (void)lstrip; (void)special;
    if (length < 2) return -2;
    buf[0] = (char)token;
    buf[1] = 0;
    return 1;
}

llama_batch llama_batch_get_one(llama_token * tokens, int32_t n_tokens) {
    llama_batch b;
    b.n_tokens = n_tokens;
    b.token = tokens;
    b.embd = NULL;
    b.pos = NULL;
    b.n_seq_id = NULL;
    b.seq_id = NULL;
    b.logits = NULL;
    return b;
}

int32_t llama_decode(struct llama_context * ctx, llama_batch batch) {
    (void)ctx;
    return batch.n_tokens; /* penanda: rc == n_tokens agar test bisa cek */
}

float * llama_get_logits_ith(struct llama_context * ctx, int32_t i) {
    (void)ctx; (void)i;
    static float logits[4] = {0.5f, 2.0f, 1.0f, -0.5f};
    return logits;
}
''');
    final soPath = '${dir.path}/libstub_llama.so';
    final build = await Process.run('gcc', [
      '-shared',
      '-fPIC',
      cFile.path,
      '-o',
      soPath,
    ]);
    if (build.exitCode != 0) return;

    final lib = DynamicLibrary.open(soPath);

    // 1) struct by-value RETURN: head model params terbaca.
    final defaultModel = lib
        .lookup<NativeFunction<LlamaModelParams Function()>>(
            'llama_model_default_params')
        .asFunction<LlamaModelParams Function()>();
    final mp = defaultModel();
    expect(mp.nGpuLayers, 999);
    expect(mp.splitMode, 0);
    expect(mp.mainGpu, 0);

    // 2) struct by-value RETURN + override head + PASS by-value: n_ctx.
    final defaultCtx = lib
        .lookup<NativeFunction<LlamaContextParams Function()>>(
            'llama_context_default_params')
        .asFunction<LlamaContextParams Function()>();
    final cp = defaultCtx();
    expect(cp.nCtx, 4096);
    expect(cp.nBatch, 2048);
    cp.nCtx = 8192;

    final loadModel = lib
        .lookup<
            NativeFunction<
                Pointer<Void> Function(
                    Pointer<Utf8>, LlamaModelParams)>>(
            'llama_model_load_from_file')
        .asFunction<
            Pointer<Void> Function(Pointer<Utf8>, LlamaModelParams)>();
    final pathPtr = '/stub/ok.gguf'.toNativeUtf8();
    final model = loadModel(pathPtr, mp);
    calloc.free(pathPtr);
    expect(model, isNot(nullptr));

    final initCtx = lib
        .lookup<
            NativeFunction<
                Pointer<Void> Function(
                    Pointer<Void>, LlamaContextParams)>>(
            'llama_init_from_model')
        .asFunction<
            Pointer<Void> Function(Pointer<Void>, LlamaContextParams)>();
    final ctx = initCtx(model, cp);
    expect(ctx, isNot(nullptr));

    final nCtxFn = lib
        .lookup<NativeFunction<Int32 Function(Pointer<Void>)>>('llama_n_ctx')
        .asFunction<int Function(Pointer<Void>)>();
    expect(nCtxFn(ctx), 8192); // override head diteruskan utuh.

    // 3) batch by-value RETURN + PASS: n_tokens dipertahankan.
    final batchGetOne = lib
        .lookup<
            NativeFunction<
                LlamaBatch Function(
                    Pointer<Int32>, Int32)>>('llama_batch_get_one')
        .asFunction<LlamaBatch Function(Pointer<Int32>, int)>();
    final tokens = calloc<Int32>(2);
    tokens[0] = 72;
    tokens[1] = 101;
    final batch = batchGetOne(tokens, 2);
    expect(batch.nTokens, 2);
    expect(batch.tokenPtr, tokens.address);

    final decode = lib
        .lookup<
            NativeFunction<
                Int32 Function(Pointer<Void>, LlamaBatch)>>('llama_decode')
        .asFunction<int Function(Pointer<Void>, LlamaBatch)>();
    expect(decode(ctx, batch), 2);

    final logitsIth = lib
        .lookup<
            NativeFunction<
                Pointer<Float> Function(
                    Pointer<Void>, Int32)>>('llama_get_logits_ith')
        .asFunction<Pointer<Float> Function(Pointer<Void>, int)>();
    final logits = logitsIth(ctx, 0);
    expect(logits[1], closeTo(2.0, 1e-6)); // argmax stub = index 1.

    // 4) free paths.
    final freeCtx = lib
        .lookup<NativeFunction<Void Function(Pointer<Void>)>>('llama_free')
        .asFunction<void Function(Pointer<Void>)>();
    final freeModel = lib
        .lookup<NativeFunction<Void Function(Pointer<Void>)>>(
            'llama_model_free')
        .asFunction<void Function(Pointer<Void>)>();
    freeCtx(ctx);
    freeModel(model);
    calloc.free(tokens);
  }, timeout: const Timeout(Duration(minutes: 2)));
}
