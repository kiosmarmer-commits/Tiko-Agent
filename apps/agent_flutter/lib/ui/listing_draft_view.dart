import 'package:flutter/material.dart';
import 'package:tiko_widgets/tiko_widgets.dart';

import '../l10n/loc.dart';
import 'link_launcher.dart';
import 'page_header.dart';

/// docs/76 — halaman draft listing marketplace (docs/73 jalur B):
/// form produk → paket per platform (judul/deskripsi/hashtag/deep-link)
/// via `POST /v1/listing/draft`. Posting tetap manual via deep-link
/// (kepatuhan ToS platform); tool tidak pernah memakai jaringan.
class ListingDraftPage extends StatefulWidget {
  const ListingDraftPage({
    super.key,
    required this.online,
    required this.onCreate,
  });

  final bool online;

  /// Membuat draft via repository; melempar [ApiError] bila endpoint
  /// tidak tersedia (agent.listing_draft off → 501) atau input ditolak.
  final Future<Map<String, dynamic>> Function(Map<String, dynamic> body)
      onCreate;

  @override
  State<ListingDraftPage> createState() => _ListingDraftPageState();
}

class _ListingDraftPageState extends State<ListingDraftPage> {
  static const List<(String, String)> kPlatforms = [
    ('facebook_marketplace', 'Facebook Marketplace'),
    ('instagram', 'Instagram'),
    ('tiktok', 'TikTok'),
    ('youtube', 'YouTube'),
    ('x', 'X'),
    ('linkedin', 'LinkedIn'),
    ('pinterest', 'Pinterest'),
    ('blogger', 'Blogger'),
    ('wordpress', 'WordPress'),
  ];

  static const List<String> kConditions = ['baru', 'seperti_baru', 'bekas'];

  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _price = TextEditingController();
  final _tags = TextEditingController();
  final _location = TextEditingController();
  final _category = TextEditingController();
  final _description = TextEditingController();
  String _currency = 'IDR';
  String _condition = 'baru';
  final Set<String> _platforms = {for (final p in kPlatforms) p.$1};
  bool _submitting = false;
  String? _error;
  Map<String, dynamic>? _result;

  @override
  void dispose() {
    _name.dispose();
    _price.dispose();
    _tags.dispose();
    _location.dispose();
    _category.dispose();
    _description.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    final parsedPrice = num.tryParse(_price.text.trim().replaceAll(',', ''));
    if (parsedPrice == null || parsedPrice < 0) {
      setState(() => _error = locOf(context).listingDraftPriceInvalid);
      return;
    }
    setState(() {
      _submitting = true;
      _error = null;
      _result = null;
    });
    try {
      final result = await widget.onCreate({
        'action': 'create',
        'name': _name.text.trim(),
        'price': parsedPrice,
        'currency': _currency,
        'condition': _condition,
        'platforms': [..._platforms],
        'tags': [
          for (final t in _tags.text.split(','))
            if (t.trim().isNotEmpty) t.trim(),
        ],
        'location': _location.text.trim(),
        'category': _category.text.trim(),
        'description': _description.text.trim(),
      });
      setState(() => _result = result);
    } catch (error) {
      setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = locOf(context);
    final packages =
        (_result?['packages'] as List<dynamic>? ?? const <dynamic>[])
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
    return Column(
      children: [
        PageHeader(
          title: 'Listing drafts',
          subtitle: loc.listingDraftSubtitle,
          online: widget.online,
        ),
        if (_submitting) StatusViews.loadingBanner(context, label: loc.listingDraftSubmitting),
        if (_error != null) StatusViews.errorBanner(context, _error!),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            children: [
              Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextFormField(
                      controller: _name,
                      decoration: InputDecoration(
                        labelText: loc.listingDraftName,
                        border: const OutlineInputBorder(),
                      ),
                      validator: (v) =>
                          (v == null || v.trim().isEmpty)
                              ? loc.listingDraftNameRequired
                              : null,
                    ),
                    const SizedBox(height: 12),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          flex: 2,
                          child: TextFormField(
                            controller: _price,
                            keyboardType: TextInputType.number,
                            decoration: InputDecoration(
                              labelText: loc.listingDraftPrice,
                              border: const OutlineInputBorder(),
                            ),
                            validator: (v) =>
                                (v == null || v.trim().isEmpty)
                                    ? loc.listingDraftPriceInvalid
                                    : null,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            initialValue: _currency,
                            decoration: InputDecoration(
                              labelText: loc.listingDraftCurrency,
                              border: const OutlineInputBorder(),
                            ),
                            items: const [
                              DropdownMenuItem(value: 'IDR', child: Text('IDR')),
                              DropdownMenuItem(value: 'USD', child: Text('USD')),
                              DropdownMenuItem(value: 'EUR', child: Text('EUR')),
                              DropdownMenuItem(value: 'SGD', child: Text('SGD')),
                            ],
                            onChanged: (v) =>
                                setState(() => _currency = v ?? 'IDR'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      initialValue: _condition,
                      decoration: InputDecoration(
                        labelText: loc.listingDraftCondition,
                        border: const OutlineInputBorder(),
                      ),
                      items: [
                        for (final c in kConditions)
                          DropdownMenuItem(value: c, child: Text(c)),
                      ],
                      onChanged: (v) =>
                          setState(() => _condition = v ?? 'baru'),
                    ),
                    const SizedBox(height: 16),
                    Text(loc.listingDraftPlatforms),
                    Wrap(
                      spacing: 8,
                      runSpacing: 0,
                      children: [
                        for (final (id, label) in kPlatforms)
                          FilterChip(
                            label: Text(label),
                            selected: _platforms.contains(id),
                            onSelected: (selected) => setState(() {
                              if (selected) {
                                _platforms.add(id);
                              } else {
                                _platforms.remove(id);
                              }
                            }),
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _tags,
                      decoration: InputDecoration(
                        labelText: loc.listingDraftTags,
                        hintText: loc.listingDraftTagsHint,
                        border: const OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextFormField(
                            controller: _location,
                            decoration: InputDecoration(
                              labelText: loc.listingDraftLocation,
                              border: const OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextFormField(
                            controller: _category,
                            decoration: InputDecoration(
                              labelText: loc.listingDraftCategory,
                              border: const OutlineInputBorder(),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _description,
                      maxLines: 3,
                      decoration: InputDecoration(
                        labelText: loc.listingDraftDescription,
                        border: const OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 16),
                    FilledButton.icon(
                      onPressed: _submitting ? null : _submit,
                      icon: const Icon(Icons.storefront),
                      label: Text(loc.listingDraftSubmit),
                    ),
                  ],
                ),
              ),
              if (packages.isNotEmpty) ...[
                const SizedBox(height: 24),
                Text(
                  '${loc.listingDraftResultTitle} '
                  '${_result?['total_platforms'] ?? packages.length}',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                for (final pkg in packages)
                  _PackageCard(
                    pkg: pkg,
                    onOpenLink: (raw) {
                      final uri = safeExternalUri(raw);
                      if (uri != null) {
                        openExternalLink(context, uri);
                      }
                    },
                  ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _PackageCard extends StatelessWidget {
  const _PackageCard({required this.pkg, required this.onOpenLink});

  final Map<String, dynamic> pkg;
  final void Function(String rawUrl) onOpenLink;

  @override
  Widget build(BuildContext context) {
    final loc = locOf(context);
    final link = '${pkg['deep_link'] ?? ''}';
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${pkg['platform'] ?? '-'}'
                    ' · ${pkg['price_display'] ?? ''}',
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                ),
                if (pkg['title_chars'] is int)
                  Text(
                    '${pkg['title_chars']}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
              ],
            ),
            if ('${pkg['title'] ?? ''}'.isNotEmpty) ...[
              const SizedBox(height: 4),
              SelectableText('${pkg['title']}'),
            ],
            const SizedBox(height: 4),
            SelectableText('${pkg['body'] ?? ''}'),
            if ((pkg['hashtags'] as List<dynamic>? ?? const []).isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: SelectableText(
                  (pkg['hashtags'] as List<dynamic>).join(' '),
                ),
              ),
            if (link.isNotEmpty)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: () => onOpenLink(link),
                  icon: const Icon(Icons.open_in_new, size: 16),
                  label: Text(loc.listingDraftOpenDeepLink),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
