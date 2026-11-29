import 'package:agent_tools/agent_tools.dart';
import 'package:test/test.dart';

void main() {
  final reranker = SpecterLiteReranker();

  test('R10: abstrak relevan mengalahkan snippet generik', () {
    const query = 'transformer attention mechanism efficiency';
    final hits = [
      (
        title: 'Summer sale on shoes',
        url: 'https://a.example/shop',
        content: 'Big discounts on sneakers and sandals this weekend.',
      ),
      (
        title: 'Efficient Attention: Sparse Transformer Architectures',
        url: 'https://b.example/paper',
        content:
            'We study transformer attention mechanisms and propose a sparse '
            'attention method that reduces memory cost while keeping accuracy.',
      ),
      (
        title: 'Home page',
        url: 'https://c.example/',
        content: 'Welcome to our website.',
      ),
    ];
    final ranked = reranker.rerank(query, hits);
    expect(ranked.first.url, 'https://b.example/paper');
  });

  test('R10: boost tahun — paper terbaru unggul saat skor setara', () {
    const query = 'graph neural networks survey';
    final hits = [
      (
        title: 'Graph Neural Networks Survey',
        url: 'https://old.example/2014',
        content: 'A survey of graph neural networks 2014',
      ),
      (
        title: 'Graph Neural Networks Survey',
        url: 'https://new.example/2025',
        content: 'An updated survey of graph neural networks 2025',
      ),
    ];
    final ranked = reranker.rerank(query, hits);
    expect(ranked.first.url, 'https://new.example/2025');
  });

  test('R10: deterministik dan mengurutkan ulang tanpa mengubah isi', () {
    const query = 'retrieval augmented generation evaluation';
    final hits = [
      (
        title: 'RAG evaluation benchmark',
        url: 'https://x.example/1',
        content: 'Evaluating retrieval augmented generation systems.',
      ),
      (
        title: 'Cooking pasta',
        url: 'https://y.example/2',
        content: 'How to cook pasta properly.',
      ),
      (
        title: 'Retrieval-Augmented Generation: An Evaluation Study',
        url: 'https://z.example/3',
        content:
            'We evaluate retrieval augmented generation pipelines with '
            'faithfulness and answer relevance metrics.',
      ),
    ];
    final r1 = reranker.rerank(query, hits);
    final r2 = reranker.rerank(query, hits);
    expect(r1.map((h) => h.url).toList(), r2.map((h) => h.url).toList());
    expect(r1.first.url, 'https://z.example/3');
    expect(r1.toSet().length, 3);
  });

  test('R10: query kosong atau <2 hit tidak berubah', () {
    const hits = [
      (title: 'a', url: 'https://a/1', content: 'x'),
      (title: 'b', url: 'https://b/2', content: 'y'),
    ];
    expect(reranker.rerank('', hits).map((h) => h.url), ['https://a/1', 'https://b/2']);
    expect(
      reranker.rerank('q', [hits.first]),
      [hits.first],
    );
  });
}
