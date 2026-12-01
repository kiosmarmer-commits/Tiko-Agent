import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:agent_core/agent_core.dart';
import 'package:ffi/ffi.dart';

/// Provider LLM lokal via FFI ke `libllama.so` (F22, P2; v2 di F24):
/// inferensi on-device tanpa subprocess — sejalan dengan tujuan
/// "AI agent mandiri dan independen".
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
///
/// v2 (F24) — worker isolate persisten:
/// - Model dimuat **sekali per provider** di worker isolate berumur panjang
///   (v1: `Isolate.run` per turn → spawn isolate + `llama_model_load_from_file`
///   setiap panggilan; pada loop agent, pemuatan model/prefill mendominasi
///   waktu step).
/// - Protokol JSON-map via SendPort/ReceivePort; request serial ber-id
///   korelasi; context dibuat/dibebaskan per request, model tetap hidup.
/// - Worker mati/crash → semua request pending gagal rapi; isolate baru
///   di-spawn otomatis pada panggilan berikutnya (respawn-on-crash).
/// - [close] menghentikan worker dan membebaskan model (idempoten).
/// - Format prompt opsional `prompt_format`: `chatml` (template ChatML
///   eksplisit) atau `plain` (default — byte-identik dengan format v1).
///
/// Batas jujur (diteruskan dari v1, dokumentasi disengaja):
/// - Chat template bawaan model (`llama_chat_apply_template`) tidak di-bind:
///   dua varian ABI simbol bernama sama berdampingan antar versi llama.cpp —
///   probing berisiko segfault, melanggar prinsip fail-closed. ChatML
///   opsional adalah jalur aman yang deterministik.
/// - Embedding via FFI tidak tersedia (`embed()` tetap kosong): memerlukan
///   flip flag `embeddings` di tengah `llama_context_params` yang offset-nya
///   rapuh antar versi — melanggar prinsip opaque-params.
/// - Tool calling tetap `false`; KV-cache lintas-turn dan speculative
///   decoding ditunda ke PR lanjutan.
class LlamaCppProvider implements LlmProvider {
  LlamaCppProvider._({
    required this.id,
    required this.modelPath,
    this.contextTokens = 0,
    this.libPathOverride,
    this.promptFormat = 'plain',
  });

  @override
  final String id;

  /// Path file model `.gguf`.
  final String modelPath;

  /// Override ukuran context; 0 = pakai default params libllama.
  final int contextTokens;

  /// Path library eksplisit (seam test); null = kandidat env/system.
  final String? libPathOverride;

  /// Format prompt: `plain` (default, format v1) atau `chatml`.
  final String promptFormat;

  bool get _chatml => promptFormat == 'chatml';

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

  /// Worker isolate persisten (dibuat malas pada [chat] pertama).
  _LlamaWorkerHost? _host;

  static LlamaCppProvider? tryCreate({
    required String id,
    required String modelPath,
    int contextTokens = 0,
    String? libPathOverride,
    String? promptFormat,
  }) {
    final lib = _LlamaLib.openFor(libPathOverride);
    if (lib == null) return null;
    final format = promptFormat == 'chatml' ? 'chatml' : 'plain';
    return LlamaCppProvider._(
      id: id,
      modelPath: modelPath,
      contextTokens: contextTokens,
      libPathOverride: libPathOverride,
      promptFormat: format,
    );
  }

  @override
  Stream<LlmEvent> chat(ChatRequest req) async* {
    if (req.messages.isEmpty) {
      yield const LlmError('llama_cpp: messages kosong',
          code: 'invalid_request');
      return;
    }
    final maxTokens = (req.maxTokens ?? 256).clamp(1, 1024);
    try {
      final host = _host ??= _LlamaWorkerHost(
        modelPath: modelPath,
        contextTokens: contextTokens,
        libPathOverride: libPathOverride,
        chatml: _chatml,
      );
      final text = await host.complete(req.messages, maxTokens);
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

  /// Menghentikan worker isolate dan membebaskan model. Idempoten.
  Future<void> close() async {
    await _host?.close();
    _host = null;
  }

  /// Raw completion prompt bergaya chat sederhana (tanpa template model).
  static String _promptFromMessages(
    List<ChatMessage> messages, {
    required bool chatml,
  }) {
    final buf = StringBuffer();
    if (chatml) {
      for (final m in messages) {
        buf.write('<|im_start|>${m.role}\n${m.content}<|im_end|>\n');
      }
      buf.write('<|im_start|>assistant\n');
      return buf.toString();
    }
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
}

/// Host worker di isolate utama: spawn isolate [_llamaWorkerMain], kirim
/// request ber-id, gagal-kan pending saat worker mati, respawn pada
/// panggilan berikutnya. Semua native (pointer model/context) tetap di
/// dalam worker — pointer tidak dapat menyeberang antar isolate.
class _LlamaWorkerHost {
  _LlamaWorkerHost({
    required this.modelPath,
    required this.contextTokens,
    required this.chatml,
    this.libPathOverride,
  });

  final String modelPath;
  final int contextTokens;
  final bool chatml;
  final String? libPathOverride;

  Isolate? _isolate;
  SendPort? _toWorker;
  ReceivePort? _fromWorker;
  final Map<int, Completer<String>> _pending = {};
  var _nextId = 0;
  Completer<SendPort>? _ready;

  static const _initTimeout = Duration(minutes: 10);

  Future<SendPort> _ensure() {
    final existing = _toWorker;
    if (existing != null) return Future.value(existing);
    final inFlight = _ready;
    if (inFlight != null) {
      return inFlight.future.timeout(_initTimeout,
          onTimeout: () =>
              throw StateError('llama_cpp: worker tidak siap (timeout init)'));
    }
    final ready = Completer<SendPort>();
    _ready = ready;
    final fromWorker = ReceivePort();
    _fromWorker = fromWorker;
    unawaited(() async {
      try {
        _isolate = await Isolate.spawn(_llamaWorkerMain, <dynamic, dynamic>{
          'ready': fromWorker.sendPort,
          'libPath': libPathOverride,
          'modelPath': modelPath,
          'contextTokens': contextTokens,
        });
      } catch (e) {
        if (!ready.isCompleted) {
          ready.completeError(StateError('llama_cpp: gagal spawn worker: $e'));
        }
        _resetPorts();
      }
    }());
    fromWorker.listen(
      (msg) => _onMessage(msg as Map, ready),
      onDone: () {
        // Worker mati/crash: gagal-kan semua pending; [_ensure] berikutnya
        // spawn ulang otomatis (respawn-on-crash).
        _failAllPending(StateError('worker isolate keluar'));
        if (!ready.isCompleted) {
          ready.completeError(StateError('worker isolate keluar saat init'));
        }
        _resetPorts();
      },
      onError: (Object e) {
        _failAllPending(StateError('worker error: $e'));
        if (!ready.isCompleted) ready.completeError(StateError('$e'));
        _resetPorts();
      },
    );
    return ready.future.timeout(_initTimeout,
        onTimeout: () =>
            throw StateError('llama_cpp: worker tidak siap (timeout init)'));
  }

  void _onMessage(Map msg, Completer<SendPort> ready) {
    switch (msg['type'] as String?) {
      case 'ready':
        _toWorker = msg['reply'] as SendPort;
        if (!ready.isCompleted) ready.complete(_toWorker);
      case 'result':
        final c = _pending.remove(msg['id']);
        if (c == null || c.isCompleted) return;
        if (msg['ok'] == true) {
          c.complete(msg['text'] as String? ?? '');
        } else {
          c.completeError(StateError('${msg['error'] ?? 'kesalahan worker'}'));
        }
      case 'fatal':
        final err = StateError('${msg['error'] ?? 'worker fatal'}');
        if (!ready.isCompleted) ready.completeError(err);
        _failAllPending(err);
        _resetPorts();
      default:
        break; // Pesan tak dikenal diabaikan (toleran evolusi protokol).
    }
  }

  void _failAllPending(Object error) {
    for (final c in _pending.values) {
      if (!c.isCompleted) c.completeError(error);
    }
    _pending.clear();
  }

  void _resetPorts() {
    _toWorker = null;
    _ready = null;
    _fromWorker?.close();
    _fromWorker = null;
    _isolate = null;
  }

  /// Satu turn chat: pastikan worker hidup, kirim prompt terformat, tunggu
  /// hasil. Diproses serial oleh event-loop worker.
  Future<String> complete(List<ChatMessage> messages, int maxTokens) async {
    final toWorker = await _ensure();
    final id = _nextId++;
    final prompt =
        LlamaCppProvider._promptFromMessages(messages, chatml: chatml);
    final c = Completer<String>();
    _pending[id] = c;
    toWorker.send(<dynamic, dynamic>{
      'id': id,
      'prompt': prompt,
      'maxTokens': maxTokens,
    });
    return c.future;
  }

  Future<void> close() async {
    _failAllPending(StateError('provider ditutup'));
    final isolate = _isolate;
    _resetPorts();
    isolate?.kill(priority: Isolate.immediate);
  }
}

/// Entry point worker isolate (top-level agar dapat di-spawn). Memuat model
/// sekali, lalu melayani request `{'id','prompt','maxTokens'}` dengan result
/// `{'type':'result','id','ok','text'|'error'}`. Kesalahan per-request tidak
/// mematikan worker; kegagalan init (lib/model) → pesan `fatal`.
void _llamaWorkerMain(Map<dynamic, dynamic> init) {
  final readyPort = init['ready'] as SendPort;
  final libPath = init['libPath'] as String?;
  final modelPath = init['modelPath'] as String;
  final contextOverride = init['contextTokens'] as int? ?? 0;

  void fatal(String error) {
    readyPort.send(<dynamic, dynamic>{'type': 'fatal', 'error': error});
  }

  final opened = _LlamaLib.openExact(libPath);
  if (opened == null) {
    fatal('libllama tidak tersedia (path: ${libPath ?? 'env/system'})');
    return;
  }
  final lib = _LlamaLib(opened);
  if (!lib.bindSymbols()) {
    fatal('ABI libllama tidak cocok (simbol wajib hilang)');
    return;
  }
  lib.initBackend();
  final model = lib.loadModel(modelPath);
  if (model == nullptr) {
    fatal('gagal memuat model: $modelPath');
    return;
  }

  final reply = ReceivePort();
  readyPort.send(<dynamic, dynamic>{'type': 'ready', 'reply': reply.sendPort});
  reply.listen((msg) {
    final map = msg as Map;
    final id = map['id'] as int;
    void sendResult(bool ok, {String? text, String? error}) {
      readyPort.send(<dynamic, dynamic>{
        'type': 'result',
        'id': id,
        'ok': ok,
        'text': text,
        'error': error,
      });
    }

    var ctx = Pointer<Void>.fromAddress(0);
    try {
      ctx = lib.createContext(model, contextOverride);
      if (ctx == nullptr) {
        throw StateError('gagal membuat context');
      }
      final text = lib.generateWith(
        ctx,
        model,
        map['prompt'] as String,
        map['maxTokens'] as int,
      );
      sendResult(true, text: text);
    } catch (e) {
      sendResult(false, error: '$e');
    } finally {
      if (ctx != nullptr) lib.freeContext(ctx);
    }
  });
}

/// Subset C API llama.cpp (pin ABI late-2025). Pointer model/context opaque
/// (`Pointer<Void>`) — tidak ada struct internal yang di-bind.
class _LlamaLib {
  _LlamaLib(this._lib);

  final DynamicLibrary _lib;

  static DynamicLibrary? _cached;

  /// Buka library untuk gating [LlamaCppProvider.tryCreate]: path eksplisit
  /// (seam test) atau kandidat env/system (cached).
  static DynamicLibrary? openFor(String? libPathOverride) =>
      openExact(libPathOverride) ?? open();

  /// Buka path eksplisit (tanpa cache); null → kandidat env/system.
  static DynamicLibrary? openExact(String? path) {
    if (path == null || path.isEmpty) return null;
    try {
      final lib = DynamicLibrary.open(path);
      if (_LlamaLib(lib).bindSymbols()) return lib;
    } catch (_) {
      // best-effort
    }
    return null;
  }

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
        if (_LlamaLib(lib).bindSymbols()) {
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

  bool bindSymbols() {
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

  void initBackend() {
    if (!_backendReady) {
      _backendInit();
      _backendReady = true;
    }
  }

  Pointer<Void> loadModel(String path) {
    final pathPtr = path.toNativeUtf8();
    try {
      return _loadModel(pathPtr, _defaultModelParams());
    } finally {
      calloc.free(pathPtr);
    }
  }

  void freeModel(Pointer<Void> model) {
    if (model != nullptr) _modelFree(model);
  }

  Pointer<Void> createContext(Pointer<Void> model, int contextOverride) {
    final ctxParams = _defaultContextParams();
    if (contextOverride > 0) {
      ctxParams.nCtx = contextOverride;
    }
    return _initContext(model, ctxParams);
  }

  void freeContext(Pointer<Void> ctx) {
    if (ctx != nullptr) _ctxFree(ctx);
  }

  String generateWith(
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
