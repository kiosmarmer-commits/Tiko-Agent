import 'package:flutter/material.dart';

/// Label string user-visible milik pustaka tiko_widgets.
///
/// Semua string hardcoded (tooltip, tombol, placeholder, pesan error render)
/// dikumpulkan di sini supaya aplikasi host dapat menimpanya via
/// [TikoWidgetLabelsScope] — pola yang sama dengan [StatusLabels].
/// Default berbahasa Indonesia (bahasa default repo); host bisa memasok
/// terjemahan lain tanpa mengubah 30+ call site di pustaka ini.
class TikoWidgetLabels {
  const TikoWidgetLabels({
    this.sendTooltip = 'Kirim',
    this.sendButton = 'Kirim',
    this.busyHint = 'Memproses…',
    this.codeCopyTooltip = 'Salin kode',
    this.codeCopied = 'Kode tersalin',
    this.imageFailed = '[gambar gagal dimuat]',
    this.imagePrefix = '[gambar:',
    this.videoLabel = 'Video',
    this.audioLabel = 'Audio',
    this.webPlaybackNotice = 'Pemutaran media tersedia di GUI Flutter Web.',
    this.a2uiBuilding = 'Surface sedang dibuat... (A2UI)',
    this.a2uiRenderFailed = 'a2ui: surface tidak dapat dirender',
    this.a2uiErrorPrefix = 'a2ui:',
    this.genUiRenderFailed = 'genui: spesifikasi tidak dapat dirender',
    this.modalDefaultTitle = 'Detail',
    this.buttonDefaultLabel = 'Aksi',
    this.dateDefaultLabel = 'Waktu',
    this.dateNotSet = 'belum diatur',
  });

  final String sendTooltip;
  final String sendButton;
  final String busyHint;
  final String codeCopyTooltip;
  final String codeCopied;
  final String imageFailed;
  final String imagePrefix;
  final String videoLabel;
  final String audioLabel;
  final String webPlaybackNotice;
  final String a2uiBuilding;
  final String a2uiRenderFailed;
  final String a2uiErrorPrefix;
  final String genUiRenderFailed;
  final String modalDefaultTitle;
  final String buttonDefaultLabel;
  final String dateDefaultLabel;
  final String dateNotSet;

  static const fallback = TikoWidgetLabels();

  static TikoWidgetLabels of(BuildContext context) {
    final scope = context
        .dependOnInheritedWidgetOfExactType<TikoWidgetLabelsScope>();
    return scope?.labels ?? fallback;
  }

  String imagePlaceholder(String alt) =>
      alt.isEmpty ? imageFailed : '$imagePrefix $alt]';

  String unknownGenUiType(String type) => 'genui: tipe tidak dikenal ($type)';

  String genUiRenderFailedMessage([String? detail]) =>
      detail == null ? genUiRenderFailed : '$genUiRenderFailed ($detail)';

  String a2uiRenderFailedMessage([String? detail]) =>
      detail == null ? a2uiRenderFailed : '$a2uiRenderFailed ($detail)';

  String a2uiError(String message) => '$a2uiErrorPrefix $message';

  String unsupportedA2uiComponent(String type) =>
      'komponen tidak didukung ($type)';

  String fieldRequired(String label) => '$label wajib diisi';

  String choiceRequired(String label) => '$label wajib dipilih';

  String mustBeNumber(String label) => '$label harus angka';
}

class TikoWidgetLabelsScope extends InheritedWidget {
  const TikoWidgetLabelsScope({
    super.key,
    required this.labels,
    required super.child,
  });

  final TikoWidgetLabels labels;

  @override
  bool updateShouldNotify(TikoWidgetLabelsScope oldWidget) =>
      labels != oldWidget.labels;
}
