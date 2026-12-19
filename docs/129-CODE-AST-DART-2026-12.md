# 129 — Full AST untuk file Dart di code_context / code_search

**Status:** Implemented (Dart, Fase 1) — audit 2026-12-19 working tree
**Strategi:** bertahap — Fase 1 full AST untuk Dart via `package:analyzer`;
Fase 2 (tree-sitter multi-bahasa) dievaluasi terpisah. Lihat
[63-STATUS-GAP.md](63-STATUS-GAP.md).

## 1. Yang berubah

Sebelumnya `code_context` dan `code_search` memakai heuristic regex/brace-depth
untuk semua bahasa ("AST-lite"): komentar dan string bisa menghasilkan simbol,
referensi, atau call edge palsu; signature multi-baris tidak terdeteksi sebagai
definsi tersendiri; invoke top-level diatribusikan ke region fungsi sebelumnya.

Sekarang file **`.dart` di-index dengan full AST** dari parser resmi Dart
(`package:analyzer`):

- `map` / `find`: simbol dari node deklarasi (class, mixin, enum, extension,
  function, method, getter, setter) dengan rentang node yang sebenarnya.
- `refs`: identifier + situs invoke — komentar dan string literal **tidak**
  ikut; situs definisi tetap disertakan.
- `graph`: edge dari node invoke aktual (`MethodInvocation`,
  `FunctionExpressionInvocation`, `InstanceCreationExpression`) dengan caller =
  fungsi/metode terdalam. Invoke di luar fungsi/metode (top-level, inisialisasi
  field) dikategorikan caller **`<top-level>`**.
- `code_search`: region chunking dari rentang node deklarasi; signature
  multi-baris dan nested function terdeteksi benar.

Bahasa non-Dart (Python, JS/TS, Go, Rust, Java, Kotlin, dsb.) tetap memakai
jalur regex/AST-lite lama — Fase 1 tidak mengklaim full AST untuk mereka.
`SemanticCodeIndexer` tetap window-baris + boost definisi (di luar scope Fase 1).

## 2. Dependency dan SDK

- `packages/agent_tools/pubspec.yaml`: menambah `analyzer: ^12.1.0` (pure Dart,
  sudah ada di workspace lock sebagai dependency transitif) dan menaikkan
  constraint SDK paket menjadi `^3.9.0` (persyaratan analyzer 12.1.0). CI
  memakai Dart 3.13.4 sehingga kompatibel. Tidak ada dependency native — aman
  untuk CI Termux/eco host.
- Helper baru: `packages/agent_tools/lib/src/dart_ast_index.dart`
  (`DartAstIndex.tryParse`) — parse best-effort; kegagalan parse → `null` dan
  pemanggil fallback ke jalur regex lama (fail-soft).

## 3. Batas jujur

- Callee **belum di-resolve secara semantik**: pencocokan edge ke definisi
  tetap berbasis nama (bukan resolusi tipe/element). Graph lebih bersih dari
  noise komentar/string, tetapi bukan call graph semantik penuh.
- Full AST hanya untuk **Dart**. Bahasa lain tetap heuristic sampai Fase 2.
- Perubahan perilaku yang disengaja (test terkait diperbarui):
  - invoke top-level sekarang caller `<top-level>`, bukan diatribusikan ke
    region fungsi sebelumnya;
  - signature multi-baris menjadi region definisi tersendiri (contoh: region
    class `1-9` lama → method `2-8`);
  - edge graph dihitung unik per pasangan caller→callee.

## 4. Test

- `packages/agent_tools/test/code_ast_dart_test.dart` (baru): simbol dari AST,
  find/refs mengecualikan komentar & string, graph dari invoke aktual +
  `<top-level>`, sintaks rusak fail-soft, region signature multi-baris, dan
  fallback regex untuk Python.
- `code_context_test.dart` / `code_search_tool_test.dart`: ekspektasi graph dan
  region multi-baris diperbarui sesuai perilaku AST baru; sisanya kompatibel.
