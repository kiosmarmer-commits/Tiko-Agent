import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// [Process.run] dengan timeout yang membunuh proses anak. `.timeout()` di
/// [Process.run] hanya mengabaikan future — proses yang hang tetap jalan
/// (orphan) di host/docker setelah pemanggil melaporkan timeout. Kembalikan
/// `(result, timedOut)`; hasil palsu `-1` saat timeout (output parsial
/// dibuang, selaras perilaku lama).
Future<(ProcessResult, bool)> runProcessWithTimeout(
  String executable,
  List<String> args, {
  String? workingDirectory,
  Map<String, String>? environment,
  required Duration timeout,
}) async {
  final process = await Process.start(
    executable,
    args,
    workingDirectory: workingDirectory,
    environment: environment,
  );
  var timedOut = false;
  final stdoutBuf = BytesBuilder();
  final stderrBuf = BytesBuilder();
  final stdoutDone = Completer<void>();
  final stderrDone = Completer<void>();
  void completeWhenPending(Completer<void> c) {
    if (!c.isCompleted) c.complete();
  }

  final stdoutSub = process.stdout.listen(
    stdoutBuf.add,
    onDone: () => completeWhenPending(stdoutDone),
    onError: (Object _) => completeWhenPending(stdoutDone),
    cancelOnError: true,
  );
  final stderrSub = process.stderr.listen(
    stderrBuf.add,
    onDone: () => completeWhenPending(stderrDone),
    onError: (Object _) => completeWhenPending(stderrDone),
    cancelOnError: true,
  );
  final killTimer = Timer(timeout, () {
    timedOut = true;
    process.kill(ProcessSignal.sigkill);
    // Proses cucu (mis. `sleep` di bawah `sh -c`) bisa masih memegang
    // pipa stdout/stderr — EOF tak pernah datang. Paksa selesai.
    unawaited(stdoutSub.cancel());
    unawaited(stderrSub.cancel());
    completeWhenPending(stdoutDone);
    completeWhenPending(stderrDone);
  });
  try {
    final exitCode = await process.exitCode;
    await Future.wait([stdoutDone.future, stderrDone.future]);
    if (timedOut) {
      return (ProcessResult(-1, -1, '', ''), true);
    }
    final decode = const Utf8Codec(allowMalformed: true);
    return (
      ProcessResult(
        process.pid,
        exitCode,
        decode.decode(stdoutBuf.takeBytes()),
        decode.decode(stderrBuf.takeBytes()),
      ),
      false,
    );
  } finally {
    killTimer.cancel();
  }
}
