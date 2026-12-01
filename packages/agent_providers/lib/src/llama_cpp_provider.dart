import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:agent_core/agent_core.dart';
import 'package:ffi/ffi.dart';

/// Provider LLM lokal via FFI ke `libllama.so` (F22, P2): inferensi on-device
/// tanpa subprocess — sejalan dengan tujuan "AI agent mandiri dan independen".
///
/// Desain fail-closed dan tahan-ABI:
/// - [tryCreate] mengembalikan null bila library tidak dapat dimuat; factory
///   runtime menolak konfigurasi dengan pesan jelas (tidak pernah crash).
/// - Param model/context diterima dari `llama_*_default_params()` lalu
///   diteruskan kembali **opaquely**: hanya head stabil yang ditulis, tail
///   byte identik dengan default library — evolusi struct yang menambah
///   field di ekor tetap kompatibel (struct >16 byte lewat memori di ABI
///   SysV/AArch64, byte ekor kelebihan diabaikan callee).
/// - Hanya subset C API pin yang di-bind; semua simbol wajib diverifikasi
///   saat load, tidak ada = provider tidak tersedia.
/// - Greedy decode (argmax logits) tanpa sampler — deterministik dan
///   meminimalkan simbol yang di-bind.
/// - Generasi berjalan di isolate terpisah dengan context per-panggilan agar
///   event loop daemon tidak terblokir; batas token bounded (clamp 1..1024).
///
/// Batas jujur v1: raw completion (tanpa chat template model), tanpa tool
/// calling, tanpa embedding; hasil dikirim sebagai satu delta setelah
/// generasi selesai (streaming kasar).
class LlamaCppProvider implements LlmProvider {
  LlamaCppProvider._({
    required this.id,
    required this.modelPath,
    this.contextTokens = 0,
  });

  @override
  final String id;

  /// Path file model `.gguf`.
  final String modelPath;

  /// Override ukuran context; 0 = pakai default params libllama.
  final int contextTokens;

  @override
  final Capabilities capabilities = const Capabilities(
    toolCalling: false,
    vision: false,
    streaming: true,
    jsonSchemaOutput: false,
    maxContext: 4096,
  );

  @override
  Future<List<double>> embed(String text) async => const [];

  static LlamaCppProvider? tryCreate({
    required String id,
    required String modelPath,
    int contextTokens = 0,
  }) {
    final lib = _LlamaLib.open();
    if (lib == null) return null;
    return LlamaCppProvider._(
      id: id,
      modelPath: modelPath,
      contextTokens: contextTokens,
    );
  }

  @override
  Stream<LlmEvent> chat(ChatRequest req) async* {
    final prompt = _promptFromMessages(req.messages);
    if (prompt.isEmpty) {
      yield const LlmError('llama_cpp: prompt kosong', code: 'invalid_request');
      return;
    }
    final maxTokens = (req.maxTokens ?? 256).clamp(1, 1024);
    try {
      final text = await Isolate.run(() => _generateSync(
            modelPath: modelPath,
            prompt: prompt,
            maxTokens: maxTokens,
            contextOverride: contextTokens,
          ));
      if (text.isEmpty) {
        yield const LlmError('llama_cpp: tidak ada output', code: 'empty');
        return;
      }
      yield LlmTextDelta(text);
      yield const LlmDone(finishReason: 'stop');
    } catch (e) {
      yield LlmError('llama_cpp: $e', code: 'native_error');
    }
  }

  /// Raw completion prompt bergaya chat sederhana (tanpa template model).
  static String _promptFromMessages(List<ChatMessage> messages) {
    final buf = StringBuffer();
    for (final m in messages) {
      switch (m.role) {
        case 'system':
          buf.writeln('SYSTEM: ${m.content}');
        case 'user':
          buf.writeln('USER: ${m.content}');
        case 'assistant':
          buf.writeln('ASSISTANT: ${m.content}');
        default:
          buf.writeln('${m.role.toUpperCase()}: ${m.content}');
      }
    }
    buf.write('ASSISTANT:');
    return buf.toString();
  }

  /// Loop decode greedy — sinkron, dipanggil di isolate via [Isolate.run].
  static String _generateSync({
    required String modelPath,
    required String prompt,
    required int maxTokens,
    required int contextOverride,
  }) {
    final lib = _LlamaLib.open();
    if (lib == null) {
      throw StateError('libllama tidak tersedia di isolate');
    }
    return _LlamaLib(lib).generate(
      modelPath: modelPath,
      prompt: prompt,
      maxTokens: maxTokens,
      contextOverride: contextOverride,
    );
  }
}

/// Subset C API llama.cpp (pin ABI late-2025). Pointer model/context opaque
/// (`Pointer<Void>`) — tidak ada struct internal yang di-bind.
class _LlamaLib {
  _LlamaLib(this._lib);

  final DynamicLibrary _lib;

  static DynamicLibrary? _cached;

  static DynamicLibrary? open() {
    if (_cached != null) return _cached;
    final envPath = Platform.environment['TIKO_LLAMA_PATH'];
    final candidates = [
      if (envPath != null && envPath.isNotEmpty) envPath,
      'libllama.so',
      'libllama.so.0',
    ];
    for (final candidate in candidates) {
      try {
        final lib = DynamicLibrary.open(candidate);
        if (_LlamaLib(lib)._bindSymbols()) {
          return _cached = lib;
        }
      } catch (_) {
        // Kandidat berikutnya; bila semua gagal provider tidak tersedia.
        // best-effort
      }
    }
    return null;
  }

  late final LlamaModelParams Function() _defaultModelParams = _lib
      .lookup<NativeFunction<LlamaModelParams Function()>>(
          'llama_model_default_params')
      .asFunction();

  late final LlamaContextParams Function() _defaultContextParams = _lib
      .lookup<NativeFunction<LlamaContextParams Function()>>(
          'llama_context_default_params')
      .asFunction();

  late final Pointer<Void> Function(Pointer<Utf8>, LlamaModelParams)
      _loadModel = _lib
          .lookup<
              NativeFunction<
                  Pointer<Void> Function(
                      Pointer<Utf8>, LlamaModelParams)>>(
              'llama_model_load_from_file')
          .asFunction();

  late final void Function(Pointer<Void>) _modelFree = _lib
      .lookup<NativeFunction<Void Function(Pointer<Void>)>>('llama_model_free')
      .asFunction();

  late final Pointer<Void> Function(Pointer<Void>, LlamaContextParams)
      _initContext = _lib
          .lookup<
              NativeFunction<
                  Pointer<Void> Function(
                      Pointer<Void>, LlamaContextParams)>>(
              'llama_init_from_model')
          .asFunction();

  late final void Function(Pointer<Void>) _ctxFree = _lib
      .lookup<NativeFunction<Void Function(Pointer<Void>)>>('llama_free')
      .asFunction();

  late final void Function() _backendInit = _lib
      .lookup<NativeFunction<Void Function()>>('llama_backend_init')
      .asFunction();

  late final int Function(Pointer<Void>) _nVocab = _lib
      .lookup<NativeFunction<Int32 Function(Pointer<Void>)>>('llama_n_vocab')
      .asFunction();

  late final int Function(Pointer<Void>) _nCtx = _lib
      .lookup<NativeFunction<Int32 Function(Pointer<Void>)>>('llama_n_ctx')
      .asFunction();

  late final int Function(Pointer<Void>, Pointer<Utf8>, int, Pointer<Int32>,
      int, bool, bool) _tokenize = _lib
      .lookup<
          NativeFunction<
              Int32 Function(
                  Pointer<Void>,
                  Pointer<Utf8>,
                  Int32,
                  Pointer<Int32>,
                  Int32,
                  Bool,
                  Bool)>>('llama_tokenize')
      .asFunction();

  late final int Function(Pointer<Void>, int, Pointer<Uint8>, int, int, bool)
      _tokenToPiece = _lib
          .lookup<
              NativeFunction<
                  Int32 Function(Pointer<Void>, Int32, Pointer<Uint8>, Int32,
                      Int32, Bool)>>('llama_token_to_piece')
          .asFunction();

  late final LlamaBatch Function(Pointer<Int32>, int) _batchGetOne = _lib
      .lookup<
          NativeFunction<
              LlamaBatch Function(
                  Pointer<Int32>, Int32)>>('llama_batch_get_one')
      .asFunction();

  late final int Function(Pointer<Void>, LlamaBatch) _decode = _lib
      .lookup<
          NativeFunction<
              Int32 Function(Pointer<Void>, LlamaBatch)>>('llama_decode')
      .asFunction();

  late final Pointer<Float> Function(Pointer<Void>, int) _logitsIth = _lib
      .lookup<
          NativeFunction<
              Pointer<Float> Function(
                  Pointer<Void>, Int32)>>('llama_get_logits_ith')
      .asFunction();

  int Function(Pointer<Void>)? _eosFn;

  bool _bindSymbols() {
    try {
      // Akses lazy member memicu lookup — verifikasi semua simbol wajib.
      _defaultModelParams;
      _defaultContextParams;
      _loadModel;
      _modelFree;
      _initContext;
      _ctxFree;
      _backendInit;
      _nVocab;
      _nCtx;
      _tokenize;
      _tokenToPiece;
      _batchGetOne;
      _decode;
      _logitsIth;
      return true;
    } catch (_) {
      // ABI tidak cocok — provider tidak tersedia (fail-closed).
      return false; // best-effort
    }
  }

  static bool _backendReady = false;

  String generate({
    required String modelPath,
    required String prompt,
    required int maxTokens,
    required int contextOverride,
  }) {
    if (!_backendReady) {
      _backendInit();
      _backendReady = true;
    }
    final modelPathPtr = modelPath.toNativeUtf8();
    Pointer<Void>? modelPtr;
    try {
      modelPtr = _loadModel(modelPathPtr, _defaultModelParams());
      if (modelPtr == nullptr) {
        throw StateError('gagal memuat model: $modelPath');
      }
      final ctxParams = _defaultContextParams();
      if (contextOverride > 0) {
        ctxParams.nCtx = contextOverride;
      }
      final ctx = _initContext(modelPtr, ctxParams);
      if (ctx == nullptr) {
        throw StateError('gagal membuat context');
      }
      try {
        return _generateWith(ctx, modelPtr, prompt, maxTokens);
      } finally {
        _ctxFree(ctx);
      }
    } finally {
      if (modelPtr != null && modelPtr != nullptr) _modelFree(modelPtr);
      calloc.free(modelPathPtr);
    }
  }

  String _generateWith(
      Pointer<Void> ctx, Pointer<Void> model, String prompt, int maxTokens) {
    final nCtx = _nCtx(ctx);
    if (nCtx <= 0) throw StateError('context tidak valid');
    final capacity = nCtx - 1;
    final promptPtr = prompt.toNativeUtf8();
    final tokens = calloc<Int32>(capacity);
    try {
      final nPrompt = _tokenize(
          model, promptPtr, prompt.length, tokens, capacity, true, true);
      if (nPrompt < 0) {
        throw StateError('prompt terlalu panjang untuk context ($nCtx)');
      }
      final nVocab = _nVocab(model);
      if (nVocab <= 0) throw StateError('vocab tidak valid');
      if (nPrompt > nCtx - maxTokens - 1) {
        throw StateError(
            'prompt ($nPrompt token) + maxTokens ($maxTokens) > context ($nCtx)');
      }

      final out = StringBuffer();
      final rc = _decode(ctx, _batchGetOne(tokens, nPrompt));
      if (rc != 0) {
        throw StateError('decode prompt gagal (rc=$rc)');
      }
      var cur = nPrompt - 1;
      for (var step = 0; step < maxTokens; step++) {
        final logits = _logitsIth(ctx, cur);
        if (logits == nullptr) throw StateError('logits tidak tersedia');
        var best = 0;
        var bestScore = logits[0];
        for (var t = 1; t < nVocab; t++) {
          final s = logits[t];
          if (s > bestScore) {
            bestScore = s;
            best = t;
          }
        }
        final eos = _eosToken(model);
        if (eos >= 0 && best == eos) break;
        out.write(_pieceOf(model, best));
        cur = 0;
        final one = calloc<Int32>(1);
        one[0] = best;
        final next = _decode(ctx, _batchGetOne(one, 1));
        calloc.free(one);
        if (next > 0) break; // context penuh — berhenti rapi
        if (next != 0) throw StateError('decode gagal (rc=$next)');
      }
      return out.toString();
    } finally {
      calloc.free(tokens);
      calloc.free(promptPtr);
    }
  }

  int _eosToken(Pointer<Void> model) {
    _eosFn ??= _lookupEosFn();
    final fn = _eosFn;
    if (fn == null) return -1;
    return fn(model);
  }

  int Function(Pointer<Void>)? _lookupEosFn() {
    try {
      return _lib
          .lookup<NativeFunction<Int32 Function(Pointer<Void>)>>(
              'llama_token_eos')
          .asFunction<int Function(Pointer<Void>)>();
    } catch (_) {
      return null; // simbol opsional; loop berhenti pada batas token saja.
    }
  }

  String _pieceOf(Pointer<Void> model, int token) {
    final buf = calloc<Uint8>(768);
    try {
      final n = _tokenToPiece(model, token, buf, 768, 0, false);
      if (n <= 0) return '';
      return utf8.decode(buf.asTypedList(n), allowMalformed: true);
    } catch (_) {
      return ''; // piece tidak dapat didekode — lewati. // best-effort
    } finally {
      calloc.free(buf);
    }
  }
}

/// `llama_model_params` — head stabil (3×int32, lalu pointer) + tail padding
/// lega; diterima dari `llama_model_default_params()` dan diteruskan kembali
/// byte-identik (opaque).
final class LlamaModelParams extends Struct {
  @Int32()
  external int nGpuLayers;

  @Int32()
  external int splitMode;

  @Int32()
  external int mainGpu;

  @IntPtr()
  external int tail0;

  @IntPtr()
  external int tail1;

  @IntPtr()
  external int tail2;

  @IntPtr()
  external int tail3;

  @IntPtr()
  external int tail4;

  @IntPtr()
  external int tail5;

  @IntPtr()
  external int tail6;

  @IntPtr()
  external int tail7;

  @IntPtr()
  external int tail8;

  @IntPtr()
  external int tail9;

  @IntPtr()
  external int tail10;

  @IntPtr()
  external int tail11;

  @IntPtr()
  external int tail12;

  @IntPtr()
  external int tail13;

  @IntPtr()
  external int tail14;

  @IntPtr()
  external int tail15;

}

/// `llama_context_params` — head stabil (4×uint32) + tail padding; hanya
/// `n_ctx` yang ditulis, sisanya byte default library (opaque).
final class LlamaContextParams extends Struct {
  @Uint32()
  external int nCtx;

  @Uint32()
  external int nBatch;

  @Uint32()
  external int nUbatch;

  @Uint32()
  external int nSeqMax;

  @IntPtr()
  external int tail0;

  @IntPtr()
  external int tail1;

  @IntPtr()
  external int tail2;

  @IntPtr()
  external int tail3;

  @IntPtr()
  external int tail4;

  @IntPtr()
  external int tail5;

  @IntPtr()
  external int tail6;

  @IntPtr()
  external int tail7;

  @IntPtr()
  external int tail8;

  @IntPtr()
  external int tail9;

  @IntPtr()
  external int tail10;

  @IntPtr()
  external int tail11;

  @IntPtr()
  external int tail12;

  @IntPtr()
  external int tail13;

  @IntPtr()
  external int tail14;

  @IntPtr()
  external int tail15;

  @IntPtr()
  external int tail16;

  @IntPtr()
  external int tail17;

  @IntPtr()
  external int tail18;

  @IntPtr()
  external int tail19;

}

/// `llama_batch` — layout eksak (stabil sejak lama):
/// int32 n_tokens + padding + 6 pointer.
final class LlamaBatch extends Struct {
  @Int32()
  external int nTokens;

  @IntPtr()
  external int tokenPtr;

  @IntPtr()
  external int embdPtr;

  @IntPtr()
  external int posPtr;

  @IntPtr()
  external int nSeqIdPtr;

  @IntPtr()
  external int seqIdPtr;

  @IntPtr()
  external int logitsPtr;
}
