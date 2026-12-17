import 'package:flutter/material.dart';

/// Pencarian dalam sesi chat (Chat-UX P1): bar pencarian + helper filter
/// murni. Mode "filter ke pesan cocok" — sederhana, deterministik, tanpa
/// estimasi offset scroll; menutup bar mengembalikan daftar penuh.
class ChatSearchBar extends StatefulWidget {
  const ChatSearchBar({
    super.key,
    required this.query,
    required this.resultCount,
    required this.totalCount,
    required this.hintText,
    required this.resultsText,
    required this.noResultsText,
    required this.closeTooltip,
    this.onChanged,
    this.onClose,
  });

  final String query;
  final int resultCount;
  final int totalCount;
  final String hintText;
  final String resultsText;
  final String noResultsText;
  final String closeTooltip;
  final ValueChanged<String>? onChanged;
  final VoidCallback? onClose;

  /// Filter murni: indeks pesan yang teksnya memuat [query]
  /// (case-insensitive). Query kosong → semua indeks.
  static List<int> matchIndices(
    List<Map<String, String>> messages,
    String query,
  ) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) {
      return List<int>.generate(messages.length, (i) => i);
    }
    return [
      for (var i = 0; i < messages.length; i++)
        if ((messages[i]['text'] ?? '').toLowerCase().contains(q)) i,
    ];
  }

  /// Pecah [text] menjadi TextSpan: segmen yang cocok dengan [query]
  /// (case-insensitive) memakai [highlightStyle], sisanya [baseStyle].
  /// Murni — tidak menyentuh state; dipakai untuk bubble teks biasa.
  static List<TextSpan> highlightSpans(
    String text,
    String query,
    TextStyle baseStyle,
    TextStyle highlightStyle,
  ) {
    final q = query.trim().toLowerCase();
    final lower = text.toLowerCase();
    if (q.isEmpty || !lower.contains(q)) {
      return [TextSpan(text: text, style: baseStyle)];
    }
    final spans = <TextSpan>[];
    var start = 0;
    while (true) {
      final idx = lower.indexOf(q, start);
      if (idx < 0) {
        if (start < text.length) {
          spans.add(TextSpan(text: text.substring(start), style: baseStyle));
        }
        break;
      }
      if (idx > start) {
        spans.add(TextSpan(text: text.substring(start, idx), style: baseStyle));
      }
      spans.add(
        TextSpan(
          text: text.substring(idx, idx + q.length),
          style: highlightStyle,
        ),
      );
      start = idx + q.length;
    }
    return spans;
  }

  @override
  State<ChatSearchBar> createState() => _ChatSearchBarState();
}

class _ChatSearchBarState extends State<ChatSearchBar> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.query);
  }

  @override
  void didUpdateWidget(covariant ChatSearchBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.query != widget.query && _controller.text != widget.query) {
      _controller.text = widget.query;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final hasQuery = widget.query.trim().isNotEmpty;
    return Container(
      key: const Key('chat-search-bar'),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: Theme.of(context).dividerColor),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              key: const Key('chat-search-field'),
              autofocus: true,
              controller: _controller,
              onChanged: widget.onChanged,
              decoration: InputDecoration(
                hintText: widget.hintText,
                isDense: true,
                prefixIcon: const Icon(Icons.search_outlined, size: 20),
                border: const OutlineInputBorder(),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            hasQuery
                ? (widget.resultCount == 0
                      ? widget.noResultsText
                      : widget.resultsText)
                : '',
            style: Theme.of(context).textTheme.labelSmall,
          ),
          IconButton(
            key: const Key('chat-search-close'),
            tooltip: widget.closeTooltip,
            icon: const Icon(Icons.close_outlined, size: 20),
            onPressed: widget.onClose,
          ),
        ],
      ),
    );
  }
}
