/// Lampiran chat (C2 Chat-UX + docs/80). Pemilih file aktif di Web via
/// `package:web` dan di desktop via dialog native OS (`Process.run`, tanpa
/// dependency baru); platform lain gagal jujur lewat stub — pengguna
/// diarahkan ke referensi `@file:` dari P3.
library;

export 'attachment_picker_model.dart';
export 'attachment_picker_stub.dart'
    if (dart.library.js_interop) 'attachment_picker_web.dart'
    if (dart.library.io) 'attachment_picker_desktop.dart';
