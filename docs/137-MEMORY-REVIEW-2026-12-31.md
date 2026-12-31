# Kurasi Kandidat Memori dan Verifikasi Tulis

> Status: implementasi source pada branch kerja; validasi Dart/Flutter penuh melalui CI.
> Bukti produksi pada mesin pengguna masih memerlukan daemon dan binary yang sudah diperbarui.

## Masalah yang teramati

`memory_add` dapat mengembalikan pesan sukses walaupun store menolak fakta
secara diam-diam karena panjang teks atau pola kredensial. Backend JSON juga
memiliki filter yang lebih luas daripada SQLite. Selain itu, kandidat dengan
state `pending` tidak memiliki aksi tinjau di Flutter, sehingga pengguna tidak
bisa membedakan catatan yang tersimpan dari klaim model.

`GET /v1/memories` yang mengembalikan daftar kosong membuktikan kandidat tidak
ada di store yang dibaca endpoint admin. Output tersebut saja tidak cukup untuk
menyimpulkan backend, dataDir, atau versi binary yang digunakan daemon.

## Perbaikan

- Validasi teks diseragamkan untuk SQLite, JSON fallback, dan in-memory store.
  Penolakan kini melempar error yang diteruskan sebagai `ToolResult(isError=true)`;
  kata biasa seperti “password” tanpa penugasan kredensial tetap dapat disimpan.
- `memory_add` membuat ID kandidat, menulis sebagai `pending` dengan provenance
  `agent`, lalu membaca ID tersebut kembali. Store tanpa kontrak lookup atau
  tulisan yang tidak terverifikasi tidak lagi dilaporkan berhasil. Teks yang
  jelas berupa perintah/rencana user ditolak, bukan disimpan sebagai fakta.
- Permintaan cari informasi lalu simpan hasil menggunakan jawaban final sebagai
  kandidat `pending/agent`; prompt user tidak disalin ke fakta. Pernyataan
  faktual/preferensi eksplisit diekstrak tanpa prefix perintah.
- Store mendukung review eksplisit. Persetujuan pengguna mengatur state `active`
  dan provenance `user`; penolakan mengatur state `rejected` tanpa menghapus
  riwayat atau metadata fakta.
- Endpoint autentikasi `POST /v1/memories/<id>/review` menerima
  `{ "approve": true|false }`. Flutter menampilkan state/provenance dan tombol
  Setujui/Tolak pada kandidat `pending`, dengan string ARB `id` dan `en`.

## Batas dan validasi

- Kandidat yang sudah hilang karena penulisan lama tidak dipulihkan otomatis;
  pengguna perlu mengulang permintaan simpan setelah daemon diperbarui.
- Test regression mencakup penolakan tulis, verifikasi kandidat, review SQLite
  dan JSON, runtime admin, kontrak HTTP, repository Flutter, dan view Flutter.
- CI harus menjalankan `dart analyze --fatal-warnings`, test paket yang disentuh,
  serta analyze/test Flutter. Hasil host production tidak diklaim dari test
  loopback.
