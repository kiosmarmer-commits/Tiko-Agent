import 'package:flutter/material.dart';

import '../l10n/loc.dart';
import 'settings_store.dart';
import 'theme.dart';

/// UIUX-41: galeri komponen & token tema ("Studio UI") — QA visual cepat
/// tanpa menyusuri puluhan route, plus kontrol kepadatan tampilan.
/// Dibuka dari command palette (Ctrl/Cmd+K) melalui
/// `AppLocalizations.uiuxStudioOpen`.
class ComponentGalleryPage extends StatefulWidget {
  const ComponentGalleryPage({
    super.key,
    required this.density,
    required this.onDensityChanged,
  });

  final TikoUiDensity density;
  final ValueChanged<TikoUiDensity> onDensityChanged;

  @override
  State<ComponentGalleryPage> createState() => _ComponentGalleryPageState();
}

class _ComponentGalleryPageState extends State<ComponentGalleryPage> {
  bool _demoSwitch = false;

  Widget _sectionTitle(BuildContext context, String text) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
        child: Text(
          text.toUpperCase(),
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: context.simpulMuted,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.0,
              ),
        ),
      );

  Widget _swatch(BuildContext context, String name, Color color) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                color: color,
                shape: BoxShape.circle,
                border: Border.all(color: context.simpulBorder),
              ),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name, style: const TextStyle(fontSize: 12)),
                Text(
                  '#${color.toARGB32().toRadixString(16)}',
                  style: TextStyle(
                    fontSize: 10,
                    fontFamily: 'monospace',
                    color: context.simpulMuted,
                  ),
                ),
              ],
            ),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final labels = locOf(context);
    return Scaffold(
      backgroundColor: context.simpulPanel,
      appBar: AppBar(
        title: Text(labels.uiuxStudioTitle),
        actions: [
          TextButton(
            key: const Key('btn-gallery-close'),
            onPressed: () => Navigator.of(context).maybePop(),
            child: Text(labels.close),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
        children: [
          const SizedBox(height: 4),
          Text(
            labels.uiuxStudioSubtitle,
            style: TextStyle(color: context.simpulMuted, height: 1.4),
          ),
          _sectionTitle(context, labels.uiuxSectionBehavior),
          Container(
            key: const Key('gallery-density'),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: context.simpulSurfaceHover,
              borderRadius: BorderRadius.circular(SimpulTheme.radius),
              border: Border.all(color: context.simpulBorder),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  labels.uiuxDensityTitle,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 4),
                Text(
                  labels.uiuxDensityHint,
                  style: TextStyle(fontSize: 12, color: context.simpulMuted),
                ),
                const SizedBox(height: 8),
                SegmentedButton<TikoUiDensity>(
                  selected: {widget.density},
                  segments: [
                    ButtonSegment(
                      value: TikoUiDensity.comfortable,
                      label: Text(labels.uiuxDensityComfortable),
                    ),
                    ButtonSegment(
                      value: TikoUiDensity.compact,
                      label: Text(
                        labels.uiuxDensityCompact,
                        key: const Key('gallery-density-compact'),
                      ),
                    ),
                  ],
                  onSelectionChanged: (selection) =>
                      widget.onDensityChanged(selection.first),
                ),
              ],
            ),
          ),
          _sectionTitle(context, labels.uiuxSectionTokens),
          Wrap(
            children: [
              _swatch(context, 'accent', SimpulTheme.accent),
              _swatch(context, 'panel', context.simpulPanel),
              _swatch(context, 'surfaceHover', context.simpulSurfaceHover),
              _swatch(
                context,
                'surfaceSelected',
                context.simpulSurfaceSelected,
              ),
              _swatch(context, 'border', context.simpulBorder),
              _swatch(context, 'muted', context.simpulMuted),
              _swatch(context, 'userBubble', context.simpulUserBubble),
              _swatch(context, 'success', context.simpulSuccess),
              _swatch(context, 'warn', context.simpulWarn),
              _swatch(context, 'danger', context.simpulDanger),
            ],
          ),
          _sectionTitle(context, labels.uiuxSectionTypography),
          const Text(
            'Display 28',
            style: TextStyle(fontSize: 28, fontWeight: FontWeight.w600),
          ),
          const Text(
            'Page title 20',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
          ),
          const Text('Body — teks utama antarmuka', style: SimpulTheme.body),
          Text(
            'Label 12 · muted',
            style: TextStyle(fontSize: 12, color: context.simpulMuted),
          ),
          _sectionTitle(context, labels.uiuxSectionComponents),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                onPressed: () {},
                icon: const Icon(Icons.send, size: 16),
                label: Text(labels.close),
              ),
              OutlinedButton.icon(
                onPressed: () {},
                icon: const Icon(Icons.refresh_outlined, size: 16),
                label: Text(labels.close),
              ),
              TextButton(onPressed: () {}, child: Text(labels.close)),
              const ActionChip(
                avatar: Icon(Icons.auto_awesome_outlined, size: 15),
                label: Text('ActionChip'),
              ),
              InputChip(label: const Text('InputChip'), onDeleted: () {}),
              Badge(
                isLabelVisible: true,
                label: const Text('3'),
                child: const Icon(Icons.verified_user_outlined),
              ),
              Switch(
                value: _demoSwitch,
                onChanged: (v) => setState(() => _demoSwitch = v),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Card(
            color: context.simpulSurfaceHover,
            child: ListTile(
              leading: const Icon(Icons.folder_open_outlined),
              title: const Text('ListTile di dalam Card'),
              subtitle: Text(
                'subtitle muted',
                style: TextStyle(color: context.simpulMuted, fontSize: 12),
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () {},
            ),
          ),
          const SizedBox(height: 12),
          const LinearProgressIndicator(value: 0.4),
        ],
      ),
    );
  }
}
