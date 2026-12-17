import 'package:flutter/material.dart';
import 'package:tiko_widgets/tiko_widgets.dart';

import '../l10n/loc.dart';
import '../ui/api_error_present.dart';
import 'page_header.dart';
import 'refresh_icon_button.dart';
import 'theme.dart';

/// docs/77 — halaman Lessons (paritas `/lessons [distill]` TUI):
/// daftar lesson refleksi dari `GET /v1/lessons` + aksi distilasi ke
/// draft skill via `POST /v1/lessons/distill`. Hasil distilasi selalu
/// draft — aktivasi tetap lewat halaman Skills (gate evaluate/approve).
class LessonsPage extends StatefulWidget {
  const LessonsPage({
    super.key,
    required this.online,
    required this.onLoad,
    required this.onDistill,
  });

  final bool online;

  /// Memuat daftar lesson; melempar [ApiError] bila endpoint tidak
  /// tersedia (daemon lama / provider belum di-wiring → 501).
  final Future<List<Map<String, dynamic>>> Function() onLoad;

  /// Distilasi lesson menjadi draft skill; mengembalikan ringkasan
  /// `LessonDistillResult.toJson` (distilled/skipped/findings).
  final Future<Map<String, dynamic>> Function({int? minReinforce}) onDistill;

  @override
  State<LessonsPage> createState() => _LessonsPageState();
}

class _LessonsPageState extends State<LessonsPage> {
  List<Map<String, dynamic>>? _lessons;
  bool _loading = false;
  bool _distilling = false;
  String? _error;
  String? _distillSummary;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final lessons = await widget.onLoad();
      if (!mounted) return;
      setState(() {
        _lessons = lessons;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = describeApiError(locOf(context), e);
        _loading = false;
      });
    }
  }

  Future<void> _distill() async {
    setState(() {
      _distilling = true;
      _distillSummary = null;
      _error = null;
    });
    try {
      final result = await widget.onDistill();
      if (!mounted) return;
      final distilled =
          (result['distilled'] as List<dynamic>? ?? const []).length;
      final findings =
          ((result['findings'] as List<dynamic>? ?? const []).isNotEmpty)
              ? ' (ada temuan)'
              : '';
      setState(() {
        _distillSummary = '$distilled draft skill dibuat$findings';
        _distilling = false;
      });
      await _load();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = describeApiError(locOf(context), e);
        _distilling = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = locOf(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        PageHeader(
            title: loc.lessonsPageTitle,
            subtitle: loc.lessonsSubtitle,
            online: widget.online,
            trailing: Wrap(
              spacing: 4,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                RefreshIconButton(
                  key: const Key('lessons-refresh'),
                  tooltip: loc.lessonsPageTitle,
                  onPressed: _loading ? null : _load,
                  refreshing: _loading,
                ),
                FilledButton.icon(
                  key: const Key('lessons-distill'),
                  onPressed:
                      (_loading || _distilling || !widget.online)
                          ? null
                          : _distill,
                  icon: _distilling
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child:
                              CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.auto_fix_high),
                  label: Text(
                    _distilling
                        ? loc.lessonsDistilling
                        : loc.lessonsDistillButton,
                  ),
                ),
              ],
            ),
          ),
        Expanded(
          child: _body(context),
        ),
      ],
    );
  }

  Widget _body(BuildContext context) {
    final loc = locOf(context);
    if (_loading && _lessons == null) {
      // UI-UX (docs/107): skeleton shimmer alih-alih spinner — layout
      // daftar tidak melompat saat data selesai dimuat.
      return StatusViews.skeletonList(context, rows: 8, rowHeight: 56);
    }
    if (_error != null) {
      return ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(
            '${loc.lessonsError}: $_error',
            style: TextStyle(color: context.simpulDanger),
          ),
        ],
      );
    }
    final lessons = _lessons ?? const <Map<String, dynamic>>[];
    // docs/78: kartu ringkasan distilasi tetap tampil meski list kosong
    // (lesson habis terdistilasi semua) — empty-state hanya tanpa ringkasan.
    if (lessons.isEmpty && _distillSummary == null) {
      return ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(
            loc.lessonsEmpty,
            style: TextStyle(color: context.simpulMuted),
          ),
        ],
      );
    }
    return ListView.builder(
      key: const Key('lessons-list'),
      padding: const EdgeInsets.all(20),
      itemCount: lessons.length + (_distillSummary == null ? 0 : 1),
      itemBuilder: (context, index) {
        if (index >= lessons.length) {
          return Card(
            key: const Key('lessons-distill-result'),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Text(
                locOf(context).lessonsDistillDone(_distillSummary!),
                style: TextStyle(color: context.simpulAccent),
              ),
            ),
          );
        }
        final lesson = lessons[index];
        final kind = lesson['is_successful'] == true ? 'ok' : 'korektif';
        final count = (lesson['times_reinforced'] as num?)?.toInt() ?? 0;
        return Card(
          child: ListTile(
            title: Text(
              locOf(context).lessonsItemLine(
                '${lesson['id'] ?? '?'}',
                kind,
                count,
              ),
            ),
            subtitle: Text(
              '${lesson['insight'] ?? ''} → ${lesson['action'] ?? ''}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        );
      },
    );
  }
}
