import 'package:agent_flutter/ui/chat_search_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Chat-UX P1: pencarian dalam sesi chat — helper filter murni
/// [ChatSearchBar.matchIndices] + widget bar (render, ketik, counter, close).
void main() {
  final messages = <Map<String, String>>[
    {'role': 'user', 'text': 'Halo Dunia'},
    {'role': 'assistant', 'text': 'Selamat pagi!'},
    {'role': 'user', 'text': 'Analisa data penjualan'},
    {'role': 'assistant'}, // tanpa key text — harus di-skip
    {'role': 'user', 'text': 'Buang sampah'},
  ];

  group('ChatSearchBar.matchIndices', () {
    test('query kosong → semua indeks', () {
      expect(ChatSearchBar.matchIndices(messages, ''), [0, 1, 2, 3, 4]);
      expect(ChatSearchBar.matchIndices(messages, '   '), [0, 1, 2, 3, 4]);
    });

    test('case-insensitive', () {
      expect(ChatSearchBar.matchIndices(messages, 'HALO DUNIA'), [0]);
      expect(ChatSearchBar.matchIndices(messages, 'analisa'), [2]);
    });

    test('pesan tanpa key text di-skip', () {
      expect(ChatSearchBar.matchIndices(messages, 'assistant'), isEmpty);
    });

    test('tidak ada cocok → list kosong', () {
      expect(ChatSearchBar.matchIndices(messages, 'xyz-tidak-ada'), isEmpty);
    });
  });

  group('ChatSearchBar.highlightSpans', () {
    const base = TextStyle(fontSize: 14);
    final hi = base.copyWith(backgroundColor: Colors.yellow);

    test('query kosong → satu span penuh gaya base', () {
      final spans = ChatSearchBar.highlightSpans('Halo', '', base, hi);
      expect(spans.length, 1);
      expect(spans.single.text, 'Halo');
      expect(spans.single.style!.backgroundColor, isNull);
    });

    test('tidak ada cocok → satu span penuh gaya base', () {
      final spans = ChatSearchBar.highlightSpans('Halo', 'xyz', base, hi);
      expect(spans.length, 1);
      expect(spans.single.text, 'Halo');
    });

    test('satu cocok case-insensitive di tengah', () {
      final spans = ChatSearchBar.highlightSpans('Buat FILE x', 'file', base, hi);
      expect(spans.map((s) => s.text).toList(), ['Buat ', 'FILE', ' x']);
      expect(spans[1].style!.backgroundColor, Colors.yellow);
      expect(spans[0].style!.backgroundColor, isNull);
    });

    test('beberapa cocok + match di awal dan akhir', () {
      final spans = ChatSearchBar.highlightSpans('ab ab ab', 'ab', base, hi);
      expect(
        spans.where((s) => s.style!.backgroundColor == Colors.yellow).length,
        3,
      );
      expect(spans.first.text, 'ab');
      expect(spans.last.text, 'ab');
    });

    test('cocok berdampingan (query berulang)', () {
      final spans = ChatSearchBar.highlightSpans('aaaa', 'aa', base, hi);
      expect(spans.where((s) => s.style!.backgroundColor == Colors.yellow).length, 2);
    });
  });

  group('ChatSearchBar widget', () {
    Widget host({required String query, required int resultCount, String resultsText = '0 cocok'}) =>
        MaterialApp(
          home: Scaffold(
            body: ChatSearchBar(
              query: query,
              resultCount: resultCount,
              totalCount: messages.length,
              hintText: 'Cari pesan…',
              resultsText: resultsText,
              noResultsText: 'tidak ada hasil',
              closeTooltip: 'Tutup pencarian',
              onChanged: (_) {},
              onClose: () {},
            ),
          ),
        );

    testWidgets('render bar dengan hint dan counter hasil', (tester) async {
      await tester.pumpWidget(host(query: 'halo', resultCount: 1, resultsText: '1 cocok'));
      expect(find.byKey(const Key('chat-search-bar')), findsOneWidget);
      expect(find.byKey(const Key('chat-search-field')), findsOneWidget);
      expect(find.text('1 cocok'), findsOneWidget);
    });

    testWidgets('query non-kosong tanpa hasil menampilkan noResultsText', (
      tester,
    ) async {
      await tester.pumpWidget(host(query: 'xyz', resultCount: 0));
      expect(find.text('tidak ada hasil'), findsOneWidget);
    });

    testWidgets('ketik memicu onChanged', (tester) async {
      String? last;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ChatSearchBar(
              query: '',
              resultCount: 0,
              totalCount: messages.length,
              hintText: 'Cari pesan…',
              resultsText: '{count} cocok',
              noResultsText: 'tidak ada hasil',
              closeTooltip: 'Tutup pencarian',
              onChanged: (v) => last = v,
              onClose: () {},
            ),
          ),
        ),
      );
      await tester.enterText(
        find.byKey(const Key('chat-search-field')),
        'penjualan',
      );
      await tester.pump();
      expect(last, 'penjualan');
    });

    testWidgets('tombol close memicu onClose', (tester) async {
      var closed = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ChatSearchBar(
              query: 'halo',
              resultCount: 1,
              totalCount: messages.length,
              hintText: 'Cari pesan…',
              resultsText: '{count} cocok',
              noResultsText: 'tidak ada hasil',
              closeTooltip: 'Tutup pencarian',
              onChanged: (_) {},
              onClose: () => closed = true,
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const Key('chat-search-close')));
      await tester.pump();
      expect(closed, isTrue);
    });
  });
}
