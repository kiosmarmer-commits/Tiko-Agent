import 'package:agent_core/agent_core.dart';
import 'package:agent_tools/agent_tools.dart';
import 'package:test/test.dart';

/// R12 (docs/22 #29, acuan ToolRet; Shi et al. 2024) — benchmark mini
/// gaya ToolRet: korpus spesifikasi tool + 15 query dengan ground truth;
/// assert top-1 ≥ 0.6 dan top-3 ≥ 0.8 (regresi kualitas ranking).
ToolSpec _spec(String name, String description) => ToolSpec(
      name: name,
      description: description,
      inputSchema: const {'type': 'object'},
    );

const _corpus = [
  ('read_file', 'Baca isi file dari workspace'),
  ('patch_file', 'Terapkan patch ke file di workspace'),
  ('web_search', 'Cari di web dengan search engine'),
  ('web_fetch', 'Ambil isi halaman web by URL'),
  ('memory_search', 'Cari memori fakta tersimpan'),
  ('memory_update', 'Perbarui fakta memori yang ada'),
  ('session_search', 'Cari riwayat pesan sesi lama'),
  ('code_search', 'Cari kode di basis kode workspace'),
  ('code_semantic_search', 'Pencarian kode semantik hybrid'),
  ('git_status', 'Lihat status git working tree'),
  ('git_commit', 'Commit perubahan git'),
  ('schedule_create', 'Buat tugas terjadwal cron interval'),
  ('job_list', 'Daftar job terjadwal dan statusnya'),
  ('usage_report', 'Laporan pemakaian token dan biaya'),
  ('log_search', 'Cari full-text di log observability'),
  ('db_search', 'Kueri read-only database SQLite'),
  ('rag_query', 'Retrieval hybrid di dokumen terindeks'),
  ('docs_ingest', 'Indeks dokumentasi lokal ke RAG'),
  ('kanban_manage', 'Kelola papan kanban tugas'),
  ('render_ui', 'Render kartu UI generatif ke chat'),
];

const _queries = <String, String>{
  'simpan catatan penting ke memori jangka panjang': 'memory_update',
  'cari fakta yang pernah saya bilang sebelumnya': 'memory_search',
  'lihat isi berbat konfigurasi proyek': 'read_file',
  'ubah baris error di util.dart': 'patch_file',
  'berita terbaru tentang dart': 'web_search',
  'buka dokumentasi api ini dari url': 'web_fetch',
  'siapa yang bertanya soal invoice bulan lalu': 'session_search',
  'temukan definisi kelas PaymentGateway': 'code_search',
  'cari kode yang mirip secara makna dengan retry logic': 'code_semantic_search',
  'apakah ada perubahan belum di-commit': 'git_status',
  'jalankan backup tiap malam': 'schedule_create',
  'berapa token yang terpakai minggu ini': 'usage_report',
  'cari pola error di log observability kemarin': 'log_search',
  'lihat isi tabel orders di database': 'db_search',
  'cari dokumen pdf yang pernah diindeks': 'rag_query',
};

void main() {
  final specs = [for (final (n, d) in _corpus) _spec(n, d)];

  test('R12 ToolRet-lite: top-1 >= 0.6', () {
    var hit = 0;
    for (final entry in _queries.entries) {
      final top = rankToolSpecs(specs, entry.key, k: 1);
      if (top.isNotEmpty && top.first.name == entry.value) hit++;
    }
    final acc = hit / _queries.length;
    expect(acc, greaterThanOrEqualTo(0.6), reason: 'top-1 acc=$acc');
  });

  test('R12 ToolRet-lite: top-3 >= 0.8', () {
    var hit = 0;
    final misses = <String>[];
    for (final entry in _queries.entries) {
      final top = rankToolSpecs(specs, entry.key, k: 3);
      if (top.any((s) => s.name == entry.value)) {
        hit++;
      } else {
        misses.add('${entry.key} -> ${entry.value}');
      }
    }
    final acc = hit / _queries.length;
    expect(acc, greaterThanOrEqualTo(0.8),
        reason: 'top-3 acc=$acc; miss: ${misses.join('; ')}');
  });

  test('R12 ToolRet-lite: deterministik (dua kali ranking sama)', () {
    final a = rankToolSpecs(specs, 'backup terjadwal malam', k: 5);
    final b = rankToolSpecs(specs, 'backup terjadwal malam', k: 5);
    expect(a.map((s) => s.name).toList(), b.map((s) => s.name).toList());
  });
}
