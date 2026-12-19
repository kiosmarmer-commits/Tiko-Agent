# File safety terpadu dan I/O file besar

**Status:** implemented untuk surface yang tercantum di bawah; batas dan validasi host dicatat eksplisit.
**Tanggal:** 2026-12

## Tujuan

Perbaikan ini menutup gap dari audit CRUD file: policy sensitif-file tidak lagi hanya ada pada `read_file`, `write_file`, dan `patch_file`, sedangkan operation file lain, artifacts, dan Termux dapat melewatinya. Secara paralel, jalur baca/preview/diff/artifacts diubah agar file besar tidak selalu dimuat utuh ke memori atau diproses secara sinkron.

## Kebijakan file

`PathSafety.resolveInRoot` tetap menjadi jail workspace yang symlink-aware dan fail-closed. `file_safety.dart` menambahkan defense-in-depth untuk:

- env proyek dan store kredensial melalui `readBlockError`/`writeDenial`;
- state runtime `.tiko/` untuk pembacaan agent dan penulisan agent;
- pencegahan scanning file sensitif pada `grep`, browser glob, listing, dan artifacts.

Policy diterapkan pada `read_file`, `write_file`, `patch_file`, `list_dir`, `probe`, `grep`, `file_browser`, `file_info`, `move_copy`, `diff_files`, `delete_file`, `data_parse`, artifacts runtime/API, dan aksi file `TermuxTool`. `move_copy` memeriksa sumber untuk pembacaan serta sumber/tujuan untuk mutasi. `delete_file` menolak path sensitif dan tidak boleh memindahkan folder ke dalam trash-nya sendiri.

Ini tetap defense-in-depth, bukan security boundary untuk shell OS. `TermuxTool.run_command` tetap dapat menjalankan perintah sistem; tool kini ber-`risk: high` dan aksi file-nya di-jail ke workspace. Jangan menganggap jail tool sebagai sandbox OS yang lengkap.

## Mutasi, permission, dan undo

- `delete_file` dan `move_copy` ditambahkan ke mutation tracking, checkpoint batch, footer verifikasi, dan indikator undo Flutter.
- `move_copy` mencatat baik `src` maupun `dest`; SSE dan kartu file Flutter menerima metadata tersebut.
- `CapabilityToken.operationForTool` menambahkan operasi `delete` dan `move`. `boundRoots` mengikat path untuk write/patch/delete serta sumber dan tujuan move; aksi file Termux dengan path juga mendapat binding yang sesuai.
- Default `requireConfirm` dan capability gate mencakup `delete_file` dan `move_copy` agar kebijakan mutasi tidak bergantung pada nama tool yang tidak dikenal.
- `CheckpointStore` kini dapat menyimpan pohon directory beserta JSON-nya. Restore menangani file, directory, dan entity yang sebelumnya belum ada. Snapshot tetap fail-open bila melewati `maxFileBytes`, `maxBatchFiles`, symlink, atau entity yang tidak didukung; dalam kondisi itu undo tidak diklaim tersedia.

## I/O besar dan asynchronous

Utilitas baru `packages/agent_tools/lib/src/file_io.dart` menyediakan:

- pembacaan prefix berbatas melalui `RandomAccessFile` dan chunk 64 KiB;
- paging baris streaming dengan memori untuk baris yang diminta saja dan batas 64 KiB per baris;
- mode paging besar (`exactTotal: false`) berhenti setelah halaman plus satu baris; total yang belum eksak ditandai dengan `+` dan metadata `totalKnown`/`hasMore`;
- penghitungan baris dan SHA-256 streaming, dengan penghitungan baris `file_info` dibatasi untuk file sampai 2 MiB;
- pembacaan baris bounded untuk diff kecil, serta fallback bounded untuk file besar.

`read_file` tidak lagi memuat seluruh file ke memori hanya untuk offset/limit atau paging otomatis; untuk file di atas 2 MiB ia hanya memindai prefix yang diperlukan, sedangkan file sampai 2 MiB tetap memakai total baris eksak untuk kompatibilitas. `file_browser.preview`, `probe`, `grep`, dan `file_info` menggunakan I/O asynchronous berbatas. `diff_files` memakai LCS hanya ketika ukuran middle cukup kecil; file besar menghasilkan ringkasan streaming yang jelas dan tidak membangun matriks LCS raksasa atau memindai seluruh file hanya untuk menghitung total.

Runtime artifacts mempertahankan metode sinkron lama untuk kompatibilitas, tetapi menambahkan `artifactsReadAsync`, `artifactsPublishAsync`, `artifactsDownloadAsync`, dan `artifactsDiffAsync`. Daemon HTTP memakai varian asynchronous tersebut. Read dibatasi pada prefix yang diperlukan, publish memakai `File.copy`, dan download/publish tetap menolak file di atas 8 MiB. Diff sinkron menolak file di atas 2 MiB dengan pesan yang jelas; diff asynchronous memakai halaman berbatas untuk file besar.

Referensi API Dart yang dipakai:

- [Dart `File.openRead`](https://api.dart.dev/dart-io/File/openRead.html) untuk streaming chunk;
- [Dart `RandomAccessFile.read`](https://api.dart.dev/dart-io/RandomAccessFile/read.html) untuk prefix berbatas;
- [Dart `File.copy`](https://api.dart.dev/dart-io/File/copy.html) untuk salinan tanpa membangun byte array penuh di dart;
- [Dart `StreamIterator`](https://api.dart.dev/dart-async/StreamIterator-class.html) untuk konsumsi stream yang terkendali.

## Batas yang tidak diklaim

- Tidak ada janji bahwa semua ukuran file dapat diproses tanpa memori. Output, prefix, baris tunggal, download, publish, dan checkpoint tetap memiliki batas.
- Diff file besar adalah ringkasan bounded, bukan unified diff lengkap untuk setiap baris.
- Checkpoint directory gagal terbuka bila batas atau jenis entity tidak didukung; aplikasi tetap dapat mengeksekusi mutasi yang sudah disetujui, tetapi `/undo` mungkin tidak tersedia untuk mutasi tersebut.
- Flutter analyze/test/build memerlukan Flutter SDK dan QA perangkat; source wiring tidak otomatis dianggap sebagai validasi perangkat.

## Test dan verifikasi

Regression baru:

- `packages/agent_tools/test/file_safety_large_io_test.dart`
- `packages/agent_core/test/file_mutation_checkpoints_test.dart`
- `packages/tiko_runtime/test/artifacts_async_test.dart`
- penambahan kasus `move_copy`/`delete_file` pada test Flutter chat dan turn progress.

Test existing terkait juga dijalankan: read range, file safety, file browser, tool parity, phase10 checkpoints, dan artifacts. `dart analyze` pada paket Dart yang disentuh tidak memiliki error; `git diff --check` dan `python3 scripts/audit_empty_catch.py .` lulus.

Pembaruan validasi 2026-12-19: Flutter 3.47.5 diinstal lokal; `flutter analyze` melaporkan `No issues found`, full `flutter test` lulus 706 test, dan `flutter build web --release` berhasil. Regression panel chat menambahkan `chat_files_panel_test.dart` serta kasus mutasi gagal pada `chat_controller_test.dart`; QA perangkat Android/macOS tetap host-only.
