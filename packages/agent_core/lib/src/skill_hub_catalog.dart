/// Katalog kureasi Skills Hub offline (docs/106): daftar skill referensi
/// dari riset eksternal (anthropics/skills, superpowers, awesome-lists,
/// marketplace SKILL.md) yang layak diadopsi ke `skills/` — supaya
/// `tiko skills hub catalog` tetap berguna tanpa server hub
/// (`TIKO_SKILLS_HUB_URL` kosong). Tanpa network: katalog dibundel di repo.
library;

import 'dart:convert';
import 'dart:io';

import 'package:yaml/yaml.dart';

/// Satu entri katalog: slug referensi + sumber + deskripsi singkat.
class HubCatalogEntry {
  const HubCatalogEntry({
    required this.slug,
    required this.name,
    required this.category,
    required this.source,
    required this.description,
  });

  final String slug;
  final String name;
  final String category;
  final String source;
  final String description;

  /// Cocok untuk filter query CLI (substring, case-insensitive).
  bool matches(String query) {
    final q = query.toLowerCase();
    if (q.isEmpty) return true;
    return slug.toLowerCase().contains(q) ||
        name.toLowerCase().contains(q) ||
        category.toLowerCase().contains(q) ||
        description.toLowerCase().contains(q);
  }
}

/// Muat katalog dari YAML list (`slug/name/category/source/description`).
/// Melempar [FormatException] bila struktur tidak valid (fail-closed —
/// katalog yang rusak tidak boleh diam-diam kosong).
List<HubCatalogEntry> loadHubCatalog(String path) {
  final decoded = loadYaml(File(path).readAsStringSync(), sourceUrl: Uri.file(path));
  if (decoded is! YamlList || decoded.isEmpty) {
    throw const FormatException('katalog harus berupa list tidak kosong');
  }
  final entries = <HubCatalogEntry>[];
  final slugs = <String>{};
  for (var i = 0; i < decoded.length; i++) {
    final row = decoded[i];
    if (row is! Map) {
      throw FormatException('katalog #${i + 1} bukan mapping');
    }
    final m = Map<Object?, Object?>.from(row);
    String str(String key, {bool required_ = true}) {
      final v = m[key]?.toString().trim() ?? '';
      if (required_ && v.isEmpty) {
        throw FormatException('katalog #${i + 1}: "$key" wajib diisi');
      }
      return v;
    }

    final slug = str('slug');
    if (!RegExp(r'^[a-z0-9][a-z0-9-]{0,62}$').hasMatch(slug)) {
      throw FormatException('katalog #${i + 1}: slug tidak valid: $slug');
    }
    if (!slugs.add(slug)) {
      throw FormatException('katalog: slug duplikat: $slug');
    }
    final source = str('source');
    final uri = Uri.tryParse(source);
    if (uri == null || !uri.hasScheme || !uri.isScheme('https')) {
      throw FormatException('katalog $slug: source harus URL https');
    }
    entries.add(HubCatalogEntry(
      slug: slug,
      name: str('name'),
      category: str('category'),
      source: source,
      description: str('description'),
    ));
  }
  return List.unmodifiable(entries);
}

/// Encode aman untuk output CLI (bebas kontrol karakter).
String hubCatalogLine(HubCatalogEntry e) => const LineSplitter().convert(
      '${e.slug}\t${e.category}\t${e.name}: ${e.description}\t${e.source}',
    ).join(' ');
