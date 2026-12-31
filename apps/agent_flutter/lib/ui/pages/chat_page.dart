import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart'
    show Clipboard, ClipboardData, LogicalKeyboardKey;

import '../../agent_api_client.dart';
import '../../data/models.dart';
import '../../l10n/generated/app_localizations.dart';
import '../../l10n/loc.dart';
import '../../ui/theme.dart';
import '../chat_artifact_panel.dart';
import '../chat_controller.dart';
import '../approval_card.dart';
import '../../attachment_picker.dart';
import '../chat_search_bar.dart';
import '../page_header.dart';
import '../tiko_mark.dart';
import '../context_ref_suggest.dart';
import '../file_card.dart';
import '../turn_progress_strip.dart';
import '../activity/streaming_caret.dart';
import '../voice_service.dart';
import '../result_snack.dart';
import 'provider_model_picker.dart';
import '../api_error_present.dart';
import 'package:tiko_widgets/tiko_widgets.dart';

// ——— Halaman chat (diekstrak dari main.dart agar tetap terkelola) ———

class ChatPage extends StatefulWidget {
  const ChatPage({
    super.key,
    required this.chat,
    required this.sessionKey,
    required this.voice,
    this.voiceReply = false,
    this.multiPane = false,
    this.inspectorVisible = false,
    this.onToggleInspector,
    this.providerSnapshot,
    this.onNewChat,
    this.onSelectProvider,
    this.artifactsListing,
    this.artifactsDir = '',
    this.artifactsLoading = false,
    this.artifactsError,
    this.previewContent,
    this.previewDiff,
    this.previewLoading = false,
    this.previewShowDiff = false,
    this.onLoadArtifacts,
    this.onOpenArtifactDir,
    this.onOpenArtifactFile,
    this.onOpenArtifactDiff,
    this.onCloseArtifactFile,
    this.onListWorkspace,
    this.sessionStartedAt = '',
    this.sessionLabel,
    this.onLoadArtifactImage,
    this.onDownloadArtifact,
    this.onPublishArtifact,
    this.onOpenPalette,
    this.extraStarterPrompts = const <String>[],
    this.onOpenLogs,
    this.onOpenCheatsheet,
  });
  final ChatController chat;
  final String sessionKey;
  final VoiceService voice;
  final bool voiceReply;
  final bool multiPane;
  final bool inspectorVisible;
  final VoidCallback? onToggleInspector;
  final ProvidersSnapshot? providerSnapshot;
  final VoidCallback? onNewChat;
  final Future<void> Function(String providerId)? onSelectProvider;

  /// C3 Chat-UX: panel file artifacts terintegrasi di chat (read-only).
  final ArtifactsListing? artifactsListing;
  final String artifactsDir;
  final bool artifactsLoading;
  final String? artifactsError;
  final ArtifactContent? previewContent;
  final ArtifactDiff? previewDiff;
  final bool previewLoading;
  final bool previewShowDiff;
  final VoidCallback? onLoadArtifacts;
  final ValueChanged<String>? onOpenArtifactDir;
  final ValueChanged<String>? onOpenArtifactFile;
  final ValueChanged<String>? onOpenArtifactDiff;
  final VoidCallback? onCloseArtifactFile;

  /// SETTINGS-CONTEXT-REFS: daftar path file workspace untuk autocomplete
  /// chip `@file:`/`@dir:` di composer (null = autocomplete nonaktif).
  final Future<List<String>> Function(String dir)? onListWorkspace;

  /// Hermes S7: binding panel artifacts ke sesi — waktu mulai sesi aktif
  /// untuk filter "Sesi ini", loader gambar inline, unduh, dan publish.
  final String sessionStartedAt;
  final String? sessionLabel;
  final Future<List<int>?> Function(String path)? onLoadArtifactImage;
  final void Function(String path)? onDownloadArtifact;
  final void Function(String path)? onPublishArtifact;

  /// UIUX-41: buka command palette (Ctrl/Cmd+K) langsung dari header chat
  /// agar palette lebih mudah ditemukan (discoverability). Null = tombol
  /// tidak dirender.
  final VoidCallback? onOpenPalette;

  /// UIUX-NEWUSER: starter prompt kontekstual dari status kapabilitas
  /// (demo tanpa key, web, memory, schedule) — ditambahkan ke chip "Coba
  /// mulai di sini" pada empty state chat. Kosong = tidak ada chip ekstra.
  final List<String> extraStarterPrompts;

  /// UIUX-NEWUSER: buka halaman log dari banner offline chat agar pengguna
  /// baru tahu ke mana melihat saat daemon tidak terjangkau. Null = tombol
  /// tidak dirender.
  final VoidCallback? onOpenLogs;

  /// UIUX-NEWUSER: buka cheatsheet pintasan keyboard dari header chat
  /// (tombol '?'). Null = tombol tidak dirender.
  final VoidCallback? onOpenCheatsheet;

  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> {
  late final ScrollController _scrollController;
  bool _filesOpen = false;

  /// Pencarian dalam sesi chat (Chat-UX P1): bar filter di bawah header;
  /// daftar pesan disaring ke pesan cocok saat query non-kosong.
  bool _searchOpen = false;
  String _searchQuery = '';

  /// UX-polish: tombol lompat ke bawah muncul saat user scroll jauh ke atas.
  bool _showJumpToBottom = false;

  /// P0 fix atribusi feedback: 👍/👎 hanya untuk turn terakhir dan sekali
  /// per turn — direset saat turn baru mulai (busy).
  bool? _feedbackSent;

  /// P0 fix performa: hasil parse+decode lampiran dicache per raw JSON
  /// (LRU 32 entri) agar tidak re-decode base64 setiap frame streaming.
  final Map<String, List<({String mime, String name, Uint8List? bytes})>>
  _attachmentCache = {};

  /// C3: buka/tutup panel file; panel pertama kali dibuka memicu muat
  /// daftar artifacts bila belum ada.
  void _toggleFilesPane() {
    final opening = !_filesOpen;
    setState(() => _filesOpen = opening);
    if (opening) widget.onLoadArtifacts?.call();
  }

  void _closeFilesPane() {
    setState(() => _filesOpen = false);
    widget.onCloseArtifactFile?.call();
  }

  @override
  void initState() {
    super.initState();
    _scrollController = ScrollController();
    widget.chat.addListener(_onChatChanged);
    _scrollController.addListener(_onScroll);
  }

  void _onChatChanged() {
    _followLatestMessage();
    if (widget.chat.busy && _feedbackSent != null) {
      setState(() => _feedbackSent = null);
    }
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final position = _scrollController.position;
    final show =
        position.hasContentDimensions &&
        position.maxScrollExtent - position.pixels > 240;
    if (show != _showJumpToBottom) {
      setState(() => _showJumpToBottom = show);
    }
  }

  void _jumpToBottom() {
    if (!_scrollController.hasClients) return;
    final target = _scrollController.position.maxScrollExtent;
    if (prefersReducedMotion(context)) {
      _scrollController.jumpTo(target);
      return;
    }
    _scrollController.animateTo(
      target,
      duration: TikoMotion.durationMd,
      curve: Curves.easeOut,
    );
  }

  String _formatTs(String iso) {
    final time = DateTime.tryParse(iso);
    if (time == null) return iso;
    return '${time.hour.toString().padLeft(2, '0')}:'
        '${time.minute.toString().padLeft(2, '0')}';
  }

  void _followLatestMessage() {
    if (!_scrollController.hasClients) return;
    final position = _scrollController.position;
    final shouldFollow =
        !position.hasContentDimensions ||
        position.maxScrollExtent - position.pixels <= 120;
    if (!shouldFollow) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      final target = _scrollController.position.maxScrollExtent;
      if (prefersReducedMotion(context)) {
        _scrollController.jumpTo(target);
        return;
      }
      _scrollController.animateTo(
        target,
        duration: TikoMotion.durationMd,
        curve: Curves.easeOut,
      );
    });
  }

  /// Voice UI: setelah turn selesai, bacakan balasan assistant terakhir
  /// bila preferensi "balasan suara" aktif.
  Future<void> _onSend(
    String text,
    List<ChatAttachmentPayload> attachments,
  ) async {
    await widget.chat.send(
      text,
      sessionKey: widget.sessionKey,
      attachments: attachments,
    );
    if (!mounted || !widget.voiceReply) return;
    final reply = VoiceService.speakableReply(widget.chat.messages);
    if (reply == null) return;
    await widget.voice.speak(reply);
  }

  /// R1 (UX agent, Amershi et al. CHI 2019 — easy undo): kirim chat command
  /// `/undo` runtime untuk memulihkan checkpoint batch terakhir sesi ini.
  void _onUndoTurn() {
    unawaited(widget.chat.send('/undo', sessionKey: widget.sessionKey));
  }

  /// C1 UX: tombol "Salin" per pesan assistant — salin teks mentah
  /// (termasuk markdown) ke clipboard, feedback lewat SnackBar.
  /// LEARN-01: feedback 👍/👎 turn aktif — skill yang dipakai turn terakhir
  /// dinilai (registry sink durabel) + ledger self-evolution.
  Future<void> _sendTurnFeedback(bool positive) async {
    try {
      await widget.chat.repo.sendSessionFeedback(
        widget.chat.activeSessionKey,
        positive,
      );
    } catch (_) {
      return;
    }
    if (!mounted) return;
    setState(() => _feedbackSent = positive);
    showStatusSnack(
      context,
      ok: positive,
      duration: const Duration(seconds: 1),
      message: positive
          ? locOf(context).feedbackSentGood
          : locOf(context).feedbackSentBad,
    );
  }

  /// Ekspor percakapan aktif (markdown) langsung dari header chat — pola
  /// sama dengan ekspor di halaman Sessions: dialog pratinjau + salin.
  Future<void> _exportCurrentSession() async {
    final loc = AppLocalizations.of(context)!;
    try {
      final content = await widget.chat.repo.exportSession(
        widget.sessionKey,
        format: 'md',
      );
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(loc.exportTitleMd),
          content: SizedBox(
            width: 480,
            child: SingleChildScrollView(
              child: SelectableText(
                content.isEmpty ? loc.emptyContent : content,
                style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
              ),
            ),
          ),
          actions: [
            TextButton.icon(
              key: const Key('btn-chat-export-copy'),
              onPressed: () => Clipboard.setData(ClipboardData(text: content)),
              icon: const Icon(Icons.copy, size: 16),
              label: Text(loc.copyToClipboard),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(loc.close),
            ),
          ],
        ),
      );
    } catch (error) {
      if (!mounted) return;
      showStatusSnack(
        context,
        ok: false,
        message: loc.exportFailed('$error'),
      );
    }
  }

  Future<void> _copyMessage(String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    showStatusSnack(
      context,
      ok: true,
      duration: const Duration(seconds: 1),
      message: AppLocalizations.of(context)!.copiedMessage,
    );
  }

  /// Edit pesan user lalu kirim ulang. Mengedit pesan user TERAKHIR
  /// mengganti turn terakhir secara utuh (branch-on-edit ala ChatGPT):
  /// bubble user + jawaban lamanya dibuang dan prompt baru dikirim dengan
  /// lampiran aslinya. Mengedit pesan lama tetap menambah prompt baru.
  Future<void> _editAndResend(int index, String text) async {
    final edited = await showDialog<String>(
      context: context,
      builder: (dialogContext) => _EditPromptDialog(initialText: text),
    );
    final value = edited?.trim() ?? '';
    if (value.isEmpty || value == text.trim()) return;
    final chat = widget.chat;
    if (chat.busy) return;
    final lastUserIndex = chat.messages.lastIndexWhere(
      (m) => m['role'] == 'user',
    );
    final isLastUser = index == lastUserIndex && index < chat.messages.length;
    final attachments = isLastUser
        ? ChatController.attachmentsFromRaw(chat.messages[index]['attachments'])
        : const <ChatAttachmentPayload>[];
    final prompt = value.trim();
    if (prompt.isEmpty) return;
    if (isLastUser) {
      chat.messages.removeRange(index, chat.messages.length);
      await chat.send(
        prompt,
        sessionKey: widget.sessionKey,
        attachments: attachments,
      );
    } else {
      await _onSend(prompt, const []);
    }
  }

  /// Voice UI: tombol "dengarkan" per pesan assistant; bila sedang berbicara,
  /// tap menghentikan TTS.
  void _speakOrStop(String text) {
    final voice = widget.voice;
    if (voice.speaking) {
      unawaited(voice.stopSpeaking());
      return;
    }
    unawaited(
      voice.speak(text).catchError((Object error) {
        if (!mounted) return;
        showStatusSnack(
          context,
          ok: false,
          message: locOf(context).ttsUnavailable('$error'),
        );
      }),
    );
  }

  /// C3: chip `@file:` — logika parsingnya di `collectFileRefs`
  /// (chat_artifact_panel.dart); karakter berisiko dilewati fail-closed.
  List<String> _collectFileRefs(String text) => collectFileRefs(text);

  /// Pratinjau lampiran user (`message['attachments']` JSON daftar
  /// {name, mime, data_base64}). Gambar dirender sebagai thumbnail
  /// `Image.memory`; lampiran non-gambar tampil sebagai pill nama file.
  /// Hasil parse+decode di-cache per raw JSON agar rebuild streaming tidak
  /// meng-decode ulang base64 setiap frame.
  List<({String mime, String name, Uint8List? bytes})> _parsedAttachments(
    String raw,
  ) {
    final cached = _attachmentCache[raw];
    if (cached != null) return cached;
    final List<dynamic> parsed;
    try {
      parsed = jsonDecode(raw) as List<dynamic>;
    } catch (_) {
      return const [];
    }
    final out = <({String mime, String name, Uint8List? bytes})>[];
    for (final entry in parsed) {
      if (entry is! Map) continue;
      final mime = '${entry['mime'] ?? ''}';
      final name = '${entry['name'] ?? ''}';
      Uint8List? bytes;
      if (mime.startsWith('image/')) {
        try {
          bytes = base64Decode('${entry['data_base64'] ?? ''}');
        } catch (_) {
          bytes = null;
        }
        if (bytes != null && bytes.isEmpty) bytes = null;
      }
      out.add((mime: mime, name: name, bytes: bytes));
    }
    if (_attachmentCache.length > 32) {
      _attachmentCache.remove(_attachmentCache.keys.first);
    }
    _attachmentCache[raw] = out;
    return out;
  }

  List<Widget> _attachmentVisuals(Map<String, String> message, int i) {
    final raw = message['attachments'];
    if (raw == null || raw.isEmpty) return const [];
    final attachments = _parsedAttachments(raw);
    final visuals = <Widget>[];
    for (var j = 0; j < attachments.length; j++) {
      final attachment = attachments[j];
      if (attachment.bytes != null) {
        visuals.add(
          Container(
            margin: const EdgeInsets.only(bottom: 6),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(SimpulTheme.radiusSmall),
              child: Image.memory(
                key: Key('img-attachment-$i-$j'),
                attachment.bytes!,
                width: 180,
                height: 130,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => const SizedBox.shrink(),
              ),
            ),
          ),
        );
      } else {
        visuals.add(
          Container(
            key: Key('chip-file-attachment-$i-$j'),
            margin: const EdgeInsets.only(bottom: 6),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
            decoration: BoxDecoration(
              color: context.simpulSurfaceHover,
              borderRadius: BorderRadius.circular(SimpulTheme.radiusSmall),
              border: Border.all(color: context.simpulBorder),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.insert_drive_file_outlined,
                  size: 14,
                  color: context.simpulMuted,
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    attachment.name.isEmpty ? attachment.mime : attachment.name,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: context.simpulMuted),
                  ),
                ),
              ],
            ),
          ),
        );
      }
    }
    return visuals;
  }

  /// C3: kartu file yang disentuh tool turn aktif (`message['files']` berupa
  /// daftar {path, changed}); wiring sumbernya menyusul di C4 (WS frames).
  List<Widget> _fileCards(Map<String, String> message, int i) {
    List<ChatFileCardData> parsed;
    try {
      parsed = parseMessageFileCards(message['files']);
    } catch (_) {
      return const [];
    }
    if (parsed.isEmpty) return const [];
    return [
      Container(
        margin: const EdgeInsets.only(bottom: 8),
        constraints: const BoxConstraints(maxWidth: 760),
        child: Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (var j = 0; j < parsed.length; j++)
              FileCard(
                key: Key('card-file-$i-$j'),
                path: parsed[j].path,
                changed: parsed[j].changed,
                onOpen: widget.onOpenArtifactFile == null
                    ? null
                    : () => widget.onOpenArtifactFile!(parsed[j].path),
                onOpenDiff: widget.onOpenArtifactFile == null
                    ? null
                    : () => _openArtifactDiffView(parsed[j].path),
              ),
          ],
        ),
      ),
    ];
  }

  void _openArtifactDiffView(String path) {
    // Diff langsung dari kartu chat: panel dibuka dengan tampilan diff
    // (turunan _openArtifact via callback root bila tersedia).
    widget.onOpenArtifactDiff?.call(path);
  }

  String _chatProviderLabel() {
    final snapshot = widget.providerSnapshot;
    if (snapshot == null) return 'default';
    final id =
        snapshot.sessionOverrides[widget.sessionKey] ??
        snapshot.defaultId ??
        'default';
    final model = snapshot.sessionModelChoices[widget.sessionKey];
    return model == null ? id : '$id · $model';
  }

  /// Chip pemilih model/provider gaya chat AI modern (GUI-P3): pill kecil
  /// di header chat membuka menu provider yang tersedia untuk sesi ini.
  Widget _chatModelChip(BuildContext context) {
    final snapshot = widget.providerSnapshot;
    final current = _chatProviderLabel();
    return PopupMenuButton<String>(
      key: const Key('btn-chat-provider-picker'),
      tooltip: locOf(context).pickModelTooltip,
      onSelected: (id) {
        if (id != current) unawaited(widget.onSelectProvider!(id));
      },
      itemBuilder: (context) {
        final defaultId = snapshot?.defaultId;
        return [
          if (defaultId != null && defaultId.isNotEmpty)
            PopupMenuItem<String>(
              value: defaultId,
              child: _providerMenuRow(
                defaultId,
                selected: current == defaultId,
              ),
            ),
          for (final p in snapshot?.providers ?? const [])
            if (p.id != snapshot?.defaultId)
              PopupMenuItem<String>(
                value: p.id,
                child: _providerMenuRow(p.id, selected: current == p.id),
              ),
        ];
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: context.simpulSurfaceHover,
          borderRadius: BorderRadius.circular(SimpulTheme.radiusPill),
          border: Border.all(color: context.simpulBorder),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.tune, size: 14, color: context.simpulMuted),
            const SizedBox(width: 6),
            Text(
              current,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
            ),
            Icon(Icons.arrow_drop_down, size: 16, color: context.simpulMuted),
          ],
        ),
      ),
    );
  }

  Widget _providerMenuRow(String id, {required bool selected}) {
    return Row(
      children: [
        Icon(selected ? Icons.check : Icons.circle_outlined, size: 14),
        const SizedBox(width: 8),
        Text(id, style: const TextStyle(fontSize: 13)),
      ],
    );
  }

  @override
  void dispose() {
    widget.chat.removeListener(_onChatChanged);
    _scrollController.dispose();
    super.dispose();
  }

  /// Banner error provider dari event `provider.fallback`: menampilkan pesan
  /// gagal beserta aksi ganti model, ganti provider, download model (Ollama
  /// loopback), dan coba lagi.
  Widget _buildProviderErrorBanner(
    BuildContext context,
    ChatController chat,
  ) {
    final err = chat.providerError;
    if (err == null) return const SizedBox.shrink();
    final loc = AppLocalizations.of(context)!;
    final from = '${err['from'] ?? ''}';
    final to = '${err['to'] ?? '-'}';
    final lastError = '${err['last_error'] ?? ''}';
    String? configuredModel;
    var canPull = false;
    for (final p in widget.providerSnapshot?.providers ??
        const <ProviderItem>[]) {
      if (p.id == from) {
        configuredModel = p.model;
        canPull = p.canPull;
      }
    }
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      color: context.simpulDanger.withValues(alpha: 0.08),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 120),
                    child: SingleChildScrollView(
                      child: Text(
                        loc.providerFallbackBanner(
                          from,
                          to,
                          _summarizeProviderError(lastError),
                        ),
                        style: TextStyle(
                          fontSize: 13,
                          color: context.simpulDanger,
                        ),
                      ),
                    ),
                  ),
                ),
                // Tombol tutup selalu terlihat di pojok, tidak bergantung scroll.
                IconButton(
                  key: const Key('btn-provider-dismiss-error-icon'),
                  icon: const Icon(Icons.close, size: 20),
                  tooltip: loc.close,
                  onPressed: chat.dismissProviderError,
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 4,
              runSpacing: 4,
              children: [
                if (widget.onSelectProvider != null)
                  TextButton.icon(
                    key: const Key('btn-provider-change-model'),
                    onPressed: () => showProviderModelPicker(
                      context,
                      chat.repo,
                      widget.sessionKey,
                    ),
                    icon: const Icon(Icons.swap_horiz, size: 18),
                    label: Text(loc.actionChangeModel),
                  ),
                TextButton.icon(
                  key: const Key('btn-provider-change-provider'),
                  onPressed: () => _showProviderSheet(context, chat),
                  icon: const Icon(Icons.groups, size: 18),
                  label: Text(loc.actionChangeProvider),
                ),
                if (canPull && configuredModel != null)
                  TextButton.icon(
                    key: const Key('btn-provider-download-model'),
                    onPressed: () => _confirmPullModel(
                      context,
                      chat,
                      from,
                      configuredModel!,
                    ),
                    icon: const Icon(Icons.download, size: 18),
                    label: Text(loc.actionDownloadModel),
                  ),
                TextButton.icon(
                  key: const Key('btn-provider-retry'),
                  onPressed: chat.retryText == null
                      ? null
                      : () => unawaited(
                            chat.retryLast(sessionKey: widget.sessionKey),
                          ),
                  icon: const Icon(Icons.replay, size: 18),
                  label: Text(loc.retry),
                ),
                TextButton(
                  key: const Key('btn-provider-dismiss-error'),
                  onPressed: chat.dismissProviderError,
                  child: Text(loc.close),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// Sheet pilihan provider lain untuk override sesi.
  Future<void> _showProviderSheet(
    BuildContext context,
    ChatController chat,
  ) async {
    final loc = AppLocalizations.of(context)!;
    final providers = widget.providerSnapshot?.providers ??
        const <ProviderItem>[];
    final picked = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final p in providers)
              ListTile(
                key: Key('pick-provider-${p.id}'),
                dense: true,
                title: Text(
                  p.id,
                  style: const TextStyle(fontSize: 13),
                ),
                subtitle: p.model == null
                    ? null
                    : Text(
                        p.model!,
                        style: const TextStyle(fontSize: 11),
                      ),
                onTap: () => Navigator.of(sheetContext).pop(p.id),
              ),
          ],
        ),
      ),
    );
    if (picked == null || !context.mounted) return;
    final ok = await chat.repo.setSessionProvider(widget.sessionKey, picked);
    if (!context.mounted) return;
    chat.dismissProviderError();
    if (!ok) {
      showStatusSnack(
        context,
        ok: false,
        message: loc.providerNotFound(picked),
      );
    }
  }

  /// Konfirmasi + eksekusi download model di provider Ollama lokal.
  Future<void> _confirmPullModel(
    BuildContext context,
    ChatController chat,
    String providerId,
    String model,
  ) async {
    final loc = AppLocalizations.of(context)!;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(loc.pullConfirmTitle(model)),
        content: Text(loc.pullConfirmBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(loc.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(loc.pullConfirmAction),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    final result = await chat.repo.pullProviderModel(providerId, model);
    if (!context.mounted) return;
    final ok = result['ok'] == true;
    final detail = '${result['error'] ?? result['error_output'] ?? result['output'] ?? 'unknown'}';
    showStatusSnack(
      context,
      ok: ok,
      message: ok ? loc.pullOk(model) : loc.pullFailed(detail),
    );
    if (ok) chat.dismissProviderError();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.chat,
      builder: (context, _) => _layoutWithPanel(context, widget.chat),
    );
  }

  /// Indeks pesan yang cocok dengan query pencarian aktif (kosong = semua).
  List<int> get _searchMatches =>
      ChatSearchBar.matchIndices(widget.chat.messages, _searchQuery);

  /// Pencarian aktif — bar terbuka dan query tidak kosong.
  bool get _searchActive => _searchOpen && _searchQuery.trim().isNotEmpty;

  /// C3 Chat-UX: chat dapat memakai panel file di kanan (lebar ≥1100px) atau
  /// overlay penuh (layar sempit). Panel read-only dari data nama yang sama.
  Widget _layoutWithPanel(BuildContext context, ChatController chat) {
    final loc = AppLocalizations.of(context)!;
    final chatColumn = Column(
      children: [
        PageHeader(
          title: loc.navRouteChat,
          subtitle: widget.sessionKey,
          online: chat.online,
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.onOpenPalette != null)
                IconButton(
                  key: const Key('btn-chat-palette'),
                  tooltip: loc.uiuxPaletteHint,
                  icon: const Icon(Icons.keyboard_command_key),
                  onPressed: widget.onOpenPalette,
                ),
              if (widget.onOpenCheatsheet != null)
                IconButton(
                  key: const Key('btn-shortcuts'),
                  tooltip: loc.shortcutsTitle,
                  icon: const Icon(Icons.keyboard_outlined),
                  onPressed: widget.onOpenCheatsheet,
                ),
              IconButton(
                key: const Key('btn-chat-search'),
                tooltip: loc.chatSearchTooltip,
                icon: Icon(_searchOpen ? Icons.search_off : Icons.search_outlined),
                onPressed: () => setState(() {
                  _searchOpen = !_searchOpen;
                  if (!_searchOpen) _searchQuery = '';
                }),
              ),
              IconButton(
                key: const Key('btn-chat-export'),
                tooltip: loc.exportConversationTooltip,
                icon: const Icon(Icons.ios_share_outlined),
                onPressed: () => unawaited(_exportCurrentSession()),
              ),
              if (widget.onNewChat != null)
                IconButton(
                  key: const Key('btn-chat-new-session'),
                  tooltip: loc.newChatTooltip,
                  icon: const Icon(Icons.add_comment_outlined),
                  onPressed: widget.onNewChat,
                ),
              if (widget.onOpenArtifactFile != null)
                IconButton(
                  key: const Key('btn-chat-files'),
                  tooltip: _filesOpen
                      ? loc.closeFilesPanel
                      : loc.openFilesPanel,
                  icon: Icon(
                    _filesOpen ? Icons.close_outlined : Icons.folder_open_outlined,
                  ),
                  onPressed: _toggleFilesPane,
                ),
              if (widget.onSelectProvider != null &&
                  (widget.providerSnapshot?.providers.isNotEmpty ?? false))
                _chatModelChip(context),
              if (widget.multiPane)
                IconButton(
                  tooltip: widget.inspectorVisible
                      ? loc.closeInspector
                      : loc.openInspector,
                  icon: Icon(
                    widget.inspectorVisible
                        ? Icons.chevron_right
                        : Icons.view_column_outlined,
                  ),
                  onPressed: widget.onToggleInspector,
                ),
            ],
          ),
        ),
        if (_searchOpen)
          CallbackShortcuts(
            bindings: {
              const SingleActivator(LogicalKeyboardKey.escape): () =>
                  setState(() {
                    _searchOpen = false;
                    _searchQuery = '';
                  }),
            },
            child: ChatSearchBar(
              query: _searchQuery,
              resultCount: _searchMatches.length,
              totalCount: chat.messages.length,
              hintText: loc.chatSearchHint,
              resultsText: loc.chatSearchResults(_searchMatches.length),
              noResultsText: loc.chatSearchNoResults,
              closeTooltip: loc.chatSearchClose,
              onChanged: (q) => setState(() => _searchQuery = q),
              onClose: () => setState(() {
                _searchOpen = false;
                _searchQuery = '';
              }),
            ),
          ),
        _buildProviderErrorBanner(context, chat),
        Expanded(
          child: chat.messages.isEmpty
              ? _buildEmptyChat(context, chat)
              : Stack(
                  children: [
                    ListView.builder(
                      controller: _scrollController,
                      padding: const EdgeInsets.all(16),
                      itemCount: _searchMatches.length,
                      itemBuilder: (context, i) =>
                          _buildMessageItem(context, chat, _searchMatches[i]),
                    ),
                    if (!chat.online)
                      Positioned(
                        left: 12,
                        right: 12,
                        top: 8,
                        child: Semantics(
                          liveRegion: true,
                          label: loc.daemonUnreachable,
                          child: Container(
                            key: const Key('banner-chat-offline'),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: context.simpulPanel,
                              borderRadius: BorderRadius.circular(
                                SimpulTheme.radiusSmall,
                              ),
                              border: Border.all(color: context.simpulWarn),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.cloud_off_outlined,
                                  size: 15,
                                  color: context.simpulWarn,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    loc.daemonUnreachable,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 12),
                                  ),
                                ),
                                const SizedBox(width: 4),
                                TextButton(
                                  key: const Key('btn-banner-reconnect'),
                                  style: TextButton.styleFrom(
                                    visualDensity: SimpulTheme.denseControls,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                    ),
                                  ),
                                  onPressed: () =>
                                      unawaited(chat.checkOnline()),
                                  child: Text(
                                    loc.checkConnection,
                                    style: const TextStyle(fontSize: 12),
                                  ),
                                ),
                                if (widget.onOpenLogs != null)
                                  TextButton(
                                    key: const Key('btn-banner-logs'),
                                    style: TextButton.styleFrom(
                                      visualDensity: SimpulTheme.denseControls,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                      ),
                                    ),
                                    onPressed: widget.onOpenLogs,
                                    child: Text(
                                      loc.openLogs,
                                      style: const TextStyle(fontSize: 12),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    if (_showJumpToBottom)
                      Positioned(
                        right: 16,
                        bottom: 12,
                        child: FloatingActionButton.small(
                          key: const Key('btn-scroll-bottom'),
                          tooltip: loc.jumpToLastMessage,
                          onPressed: _jumpToBottom,
                          child: const Icon(Icons.arrow_downward_rounded),
                        ),
                      ),
                  ],
                ),
        ),
        AnimatedSize(
          duration: prefersReducedMotion(context) ? Duration.zero : TikoMotion.durationMd,
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: chat.pendingConfirm == null
              ? const SizedBox(width: double.infinity, height: 0)
              : ApprovalCard(
                  confirm: chat.pendingConfirm!,
                  onAllow: () => chat.respondConfirm(true),
                  onDeny: () => chat.respondConfirm(false),
                ),
        ),
        AnimatedBuilder(
          animation: chat,
          builder: (context, _) => AnimatedSwitcher(
            duration: prefersReducedMotion(context) ? Duration.zero : TikoMotion.durationMd,
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeInCubic,
            child: TurnProgressStrip(
              key: ValueKey('${chat.busy}:${chat.lastTurnTrace.isNotEmpty}'),
              chat: chat,
              onUndoTurn: chat.busy ? null : _onUndoTurn,
            ),
          ),
        ),
        _Composer(
          onSend: _onSend,
          drafts: chat.drafts,
          sessionKey: widget.sessionKey,
          voice: widget.voice,
          onListWorkspace: widget.onListWorkspace,
          onDraftChanged: widget.chat.notifyDraftsChanged,
        ),
      ],
    );
    // Laporan Grok: kanvas kanan tertutup sampai giliran punya berkas —
    // terbuka otomatis saat ada preview file (kartu file / @file / agent).
    final filesOpen = _filesOpen || widget.previewContent != null;
    if (!filesOpen || widget.onOpenArtifactFile == null) return chatColumn;
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= TikoTheme.desktopBreakpoint;
        final panel = ChatArtifactPanel(
          online: chat.online,
          listing: widget.artifactsListing,
          dir: widget.artifactsDir,
          listingLoading: widget.artifactsLoading,
          listingError: widget.artifactsError,
          preview: widget.previewContent,
          diff: widget.previewDiff,
          previewLoading: widget.previewLoading,
          previewShowDiff: widget.previewShowDiff,
          onOpenDir: widget.onOpenArtifactDir,
          onOpenFile: widget.onOpenArtifactFile,
          onClosePreview: _closeFilesPane,
          onRefresh: widget.onLoadArtifacts,
          sessionStartedAt: widget.sessionStartedAt,
          sessionLabel: widget.sessionLabel,
          sessionRefs: [
            for (final message in chat.messages)
              ...collectFileRefs(
                message['text'] ?? message['content'] ?? '',
              ),
          ],
          onLoadImage: widget.onLoadArtifactImage,
          onDownload: widget.onDownloadArtifact,
          onPublish: widget.onPublishArtifact,
          onAskAgent: (path) => unawaited(
            _onSend(loc.artifactAskAgentPrompt(path), const []),
          ),
        );
        if (wide) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: chatColumn),
              SizedBox(width: 380, child: Material(child: panel)),
            ],
          );
        }
        return Stack(
          children: [
            Positioned.fill(child: chatColumn),
            Positioned.fill(child: Material(child: panel)),
          ],
        );
      },
    );
  }

  /// Empty state chat: saat daemon offline tampilkan state "tidak
  /// terjangkau" (bukan starter prompt yang tidak bisa jalan); saat online,
  /// tampilkan starter prompt spesifik (pola empty-state produk AI modern).
  Widget _buildEmptyChat(BuildContext context, ChatController chat) {
    final loc = AppLocalizations.of(context)!;
    if (!chat.online) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.cloud_off_outlined,
              size: 44,
              color: context.simpulMuted,
            ),
            const SizedBox(height: 14),
            Text(
              loc.daemonUnreachable,
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 4),
            Text(
              loc.daemonUnreachableHint,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: context.simpulMuted),
            ),
            const SizedBox(height: 16),
            OutlinedButton.icon(
              key: const Key('btn-check-online'),
              onPressed: () => unawaited(chat.checkOnline()),
              icon: const Icon(Icons.refresh_outlined, size: 16),
              label: Text(loc.checkConnection),
            ),
          ],
        ),
      );
    }
    return LayoutBuilder(
      builder: (context, emptyConstraints) => SingleChildScrollView(
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: emptyConstraints.maxHeight),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  color: context.simpulAccent,
                  borderRadius: BorderRadius.circular(SimpulTheme.radiusLarge),
                ),
                child: const Center(child: TikoMark(size: 34)),
              ),
              const SizedBox(height: 16),
              Text(
                loc.startConversation,
                style: TextStyle(color: context.simpulMuted),
              ),
              const SizedBox(height: 4),
              Text(
                loc.riskyToolApproval,
                style: TextStyle(fontSize: 12, color: context.simpulMuted),
              ),
              const SizedBox(height: 20),
              Text(
                loc.tryStartHere,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: context.simpulMuted,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 8,
                runSpacing: 8,
                children: [
                  _starterPrompt(context, loc.starterSummarizeWorkspace),
                  _starterPrompt(context, loc.starterUnderstandProject),
                  _starterPrompt(context, loc.starterAgentStatus),
                  _starterPrompt(context, loc.starterSecurityAudit),
                  _starterPrompt(context, loc.starterRecentChanges),
                  _starterPrompt(context, loc.starterDailyTasks),
                  for (final prompt in widget.extraStarterPrompts)
                    _starterPrompt(context, prompt),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Satu baris pesan chat.
  /// Aksi per pesan (Dengarkan/Salin/Regenerate) hanya untuk bubble
  /// assistant yang bukan placeholder; feedback hanya di turn terakhir
  /// (P0 atribusi); timestamp subtle selalu tampak di bawah bubble;
  /// marker "Dihentikan pengguna" untuk turn yang di-stop.
  Widget _buildMessageItem(BuildContext context, ChatController chat, int i) {
    final loc = AppLocalizations.of(context)!;
    final message = chat.messages[i];
    final user = message['role'] == 'user';
    final isAssistant = message['role'] == 'assistant';
    final rawText = (message['text'] ?? '').toString();
    // Strip envelope internal agar markup mentah (mis. </untrusted_data>
    // dari tool result yang dibungkus redactor) tidak pernah tampil di bubble.
    final messageText =
        isAssistant ? _stripInternalTags(rawText) : rawText;
    // Flag eksplisit dari ChatController — bukan string-matching label,
    // supaya perubahan/l10n label placeholder tidak merusak logika.
    final isPlaceholder = message['pending'] == '1';
    final lastAssistantIndex = chat.messages.lastIndexWhere(
      (m) => m['role'] == 'assistant',
    );
    final isLastAssistant = isAssistant && i == lastAssistantIndex;
    final hasPromptBefore = i >= 1 && chat.messages[i - 1]['role'] == 'user';
    final speakable = isAssistant
        ? VoiceService.speakableReply([message])
        : null;
    final fileRefs = widget.onOpenArtifactFile == null
        ? const <String>[]
        : _collectFileRefs(messageText);
    final ts = message['ts'] ?? '';
    final actions = <Widget>[
      if (isAssistant &&
          !isPlaceholder &&
          speakable != null &&
          speakable.isNotEmpty)
        IconButton(
          key: Key('btn-speak-msg-$i'),
          tooltip: widget.voice.speaking ? loc.stopAudio : loc.listen,
          visualDensity: SimpulTheme.denseControls,
          iconSize: 16,
          color: context.simpulMuted,
          onPressed: () => _speakOrStop(speakable),
          icon: Icon(
            widget.voice.speaking ? Icons.stop : Icons.volume_up_outlined,
          ),
        ),
      if (user && messageText.trim().isNotEmpty)
        IconButton(
          key: Key('btn-edit-msg-$i'),
          tooltip: loc.editResend,
          visualDensity: SimpulTheme.denseControls,
          iconSize: 16,
          color: context.simpulMuted,
          onPressed: () => _editAndResend(i, messageText),
          icon: const Icon(Icons.edit_outlined),
        ),
      if (isAssistant && message['error'] == '1')
        IconButton(
          key: Key('btn-retry-msg-$i'),
          tooltip: loc.retry,
          visualDensity: SimpulTheme.denseControls,
          iconSize: 16,
          color: context.simpulMuted,
          onPressed: chat.retryText == null
              ? null
              : () => unawaited(chat.retryLast(sessionKey: widget.sessionKey)),
          icon: const Icon(Icons.refresh_outlined),
        ),
      if (isAssistant &&
          !isPlaceholder &&
          message['error'] != '1' &&
          isLastAssistant &&
          hasPromptBefore &&
          !chat.busy)
        IconButton(
          key: const Key('btn-chat-regenerate'),
          tooltip: loc.regenerateAnswer,
          visualDensity: SimpulTheme.denseControls,
          iconSize: 16,
          color: context.simpulMuted,
          onPressed: () =>
              unawaited(chat.regenerateLast(sessionKey: widget.sessionKey)),
          icon: const Icon(Icons.replay_rounded),
        ),
      if (isAssistant && !isPlaceholder && messageText.isNotEmpty)
        IconButton(
          key: Key('btn-copy-msg-$i'),
          tooltip: loc.copyMessage,
          visualDensity: SimpulTheme.denseControls,
          iconSize: 16,
          color: context.simpulMuted,
          onPressed: () => _copyMessage(messageText),
          icon: const Icon(Icons.copy_rounded),
        ),
      if (isAssistant &&
          !isPlaceholder &&
          isLastAssistant &&
          !chat.busy &&
          _feedbackSent == null &&
          messageText.isNotEmpty) ...[
        IconButton(
          key: Key('btn-feedback-up-$i'),
          tooltip: loc.feedbackGood,
          visualDensity: SimpulTheme.denseControls,
          iconSize: 16,
          color: context.simpulMuted,
          onPressed: () => _sendTurnFeedback(true),
          icon: const Icon(Icons.thumb_up_outlined),
        ),
        IconButton(
          key: Key('btn-feedback-down-$i'),
          tooltip: loc.feedbackBad,
          visualDensity: SimpulTheme.denseControls,
          iconSize: 16,
          color: context.simpulMuted,
          onPressed: () => _sendTurnFeedback(false),
          icon: const Icon(Icons.thumb_down_outlined),
        ),
      ],
    ];
    final Widget bubbleChild = isAssistant
        ? (isPlaceholder
              ? const _TypingIndicator()
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TikoSurfaceOrMessageView(
                  text: messageText,
                  highlightQuery: _searchActive ? _searchQuery : null,
                  onAction: (actionId, values) {
                    unawaited(
                      chat.sendUiAction(
                        actionId,
                        values,
                        sessionKey: widget.sessionKey,
                      ),
                    );
                  },
                  onSurfaceAction: (surfaceId, actionName, payload) {
                    unawaited(
                      chat.sendUiAction(
                        actionName,
                        payload,
                        sessionKey: widget.sessionKey,
                        surfaceId: surfaceId,
                      ),
                    );
                  },
                ),
                    if (isLastAssistant &&
                        chat.busy &&
                        chat.activityPhase == AgentActivityPhase.writing)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: StreamingCaret(
                          height: 14,
                          color: context.simpulAccent,
                        ),
                      ),
                  ],
                ))
        : Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: user
                ? CrossAxisAlignment.end
                : CrossAxisAlignment.start,
            children: [
              ..._attachmentVisuals(message, i),
              if (_searchActive)
                SelectableText.rich(
                  TextSpan(
                    children: ChatSearchBar.highlightSpans(
                      messageText,
                      _searchQuery,
                      SimpulTheme.body,
                      SimpulTheme.body.copyWith(
                        backgroundColor: context.simpulSurfaceSelected
                            .withValues(alpha: 0.7),
                      ),
                    ),
                  ),
                )
              else
                SelectableText(messageText, style: SimpulTheme.body),
            ],
          );

    return _MessageEntrance(
      child: Align(
        alignment: user ? Alignment.centerRight : Alignment.centerLeft,
        child: Column(
          crossAxisAlignment: user
              ? CrossAxisAlignment.end
              : CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            // Laporan UI/UX (Grok, Des 2026): jawaban asisten tanpa kartu —
            // nama "Tiko" lalu teks langsung di kanvas, lebar ~720.
            // Pesan pengguna: pil kanan yang tenang.
            if (user)
              Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                constraints: const BoxConstraints(maxWidth: 720),
                decoration: BoxDecoration(
                  color: context.simpulUserBubble,
                  borderRadius: BorderRadius.circular(
                    SimpulTheme.radiusLarge,
                  ),
                ),
                child: bubbleChild,
              )
            else
              Container(
                margin: const EdgeInsets.only(bottom: 8),
                constraints: const BoxConstraints(maxWidth: 720),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      TikoTheme.brandName,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: context.simpulMuted,
                      ),
                    ),
                    const SizedBox(height: 4),
                    bubbleChild,
                  ],
                ),
              ),
            if (!user && (message['interrupted'] ?? '').isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.front_hand_outlined,
                      size: 13,
                      color: context.simpulWarn,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      loc.stoppedByUser,
                      style: TextStyle(fontSize: 11, color: context.simpulWarn),
                    ),
                  ],
                ),
              ),
            ..._fileCards(message, i),
            for (var j = 0; j < fileRefs.length; j++)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: ActionChip(
                  key: Key('chip-file-ref-$i-$j'),
                  visualDensity: SimpulTheme.denseControls,
                  label: Text(
                    '@file:${fileRefs[j]}',
                    style: const TextStyle(
                      fontSize: 11,
                      fontFamily: 'monospace',
                    ),
                  ),
                  onPressed: () => widget.onOpenArtifactFile!(fileRefs[j]),
                ),
              ),
            if (ts.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 2),
                child: Text(
                  _formatTs(ts),
                  style: TextStyle(fontSize: 11, color: context.simpulMuted),
                ),
              ),
            if (actions.isNotEmpty)
              Wrap(spacing: 0, runSpacing: 0, children: actions),
            if (isAssistant &&
                isLastAssistant &&
                !isPlaceholder &&
                chat.lastTurnUsage != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 2),
                child: Text(
                  _formatUsage(loc, chat.lastTurnUsage!),
                  key: const Key('text-turn-usage'),
                  style: TextStyle(fontSize: 11, color: context.simpulMuted),
                ),
              ),
            if (isAssistant &&
                isLastAssistant &&
                !isPlaceholder &&
                !chat.busy &&
                hasPromptBefore &&
                _variantsOf(chat.messages[i - 1]).length > 1)
              Builder(
                builder: (context) {
                  final variants = _variantsOf(chat.messages[i - 1]);
                  final index = _variantIndexOf(chat.messages[i], variants);
                  return Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        key: const Key('btn-variant-prev'),
                        tooltip: loc.variantPrev,
                        visualDensity: SimpulTheme.denseControls,
                        iconSize: 14,
                        color: context.simpulMuted,
                        onPressed: index <= 0
                            ? null
                            : () => _cycleVariant(i, -1),
                        icon: const Icon(Icons.chevron_left),
                      ),
                      Text(
                        '${index + 1}/${variants.length}',
                        key: const Key('text-variant-pos'),
                        style: TextStyle(
                          fontSize: 11,
                          color: context.simpulMuted,
                        ),
                      ),
                      IconButton(
                        key: const Key('btn-variant-next'),
                        tooltip: loc.variantNext,
                        visualDensity: SimpulTheme.denseControls,
                        iconSize: 14,
                        color: context.simpulMuted,
                        onPressed: index >= variants.length - 1
                            ? null
                            : () => _cycleVariant(i, 1),
                        icon: const Icon(Icons.chevron_right),
                      ),
                    ],
                  );
                },
              ),
            if (_feedbackSent != null &&
                isAssistant &&
                isLastAssistant &&
                !chat.busy)
              Text(
                _feedbackSent! ? loc.feedbackSentGood : loc.feedbackSentBad,
                style: TextStyle(fontSize: 11, color: context.simpulMuted),
              ),
          ],
        ),
      ),
    );
  }

  /// Varian jawaban turn: daftar seluruh jawaban yang pernah dihasilkan
  /// untuk prompt user ini (JSON dititipkan di pesan user oleh controller).
  List<String> _variantsOf(Map<String, String> user) {
    final raw = user['variants'];
    if (raw == null || raw.isEmpty) return const [];
    try {
      return [for (final v in jsonDecode(raw) as List<dynamic>) '$v'];
    } catch (_) {
      // best-effort
      return const [];
    }
  }

  int _variantIndexOf(Map<String, String> assistant, List<String> variants) {
    final parsed = int.tryParse(assistant['variantIndex'] ?? '');
    if (parsed != null && parsed >= 0 && parsed < variants.length) {
      return parsed;
    }
    final text = (assistant['text'] ?? '').toString();
    final byText = variants.indexOf(text);
    return byText >= 0 ? byText : variants.length - 1;
  }

  /// Navigasi carousel varian jawaban: tampilkan varian lain tanpa mengirim
  /// ulang prompt. Index aktif disimpan di pesan assistant.
  void _cycleVariant(int assistantIndex, int delta) {
    final chat = widget.chat;
    if (assistantIndex < 1 || chat.busy) return;
    final variants = _variantsOf(chat.messages[assistantIndex - 1]);
    if (variants.isEmpty) return;
    final current = _variantIndexOf(chat.messages[assistantIndex], variants);
    final next = (current + delta).clamp(0, variants.length - 1);
    setState(() {
      chat.messages[assistantIndex]['text'] = variants[next];
      chat.messages[assistantIndex]['variantIndex'] = '$next';
    });
  }

  /// Ringkasan usage token turn terakhir: total + rincian prompt/completion
  /// bila daemon mengirimkannya (frame `chat.usage`).
  String _formatUsage(AppLocalizations loc, Map<String, int> usage) {
    final buffer = StringBuffer(loc.tokenCount(usage['tokens'] ?? 0));
    final prompt = usage['prompt'];
    final completion = usage['completion'];
    if (prompt != null && completion != null) {
      buffer.write(' · prompt $prompt · completion $completion');
    }
    return buffer.toString();
  }

  Widget _starterPrompt(BuildContext context, String prompt) {
    return ActionChip(
      avatar: Icon(
        Icons.auto_awesome_outlined,
        size: 15,
        color: context.simpulAccent,
      ),
      label: Text(prompt),
      onPressed: () => unawaited(_onSend(prompt, const [])),
    );
  }
}

/// Dialog edit prompt. Controller dimiliki dialog (dispose saat unmount)
/// agar tidak dipakai setelah dispose saat animasi tutup dialog berjalan.
class _EditPromptDialog extends StatefulWidget {
  const _EditPromptDialog({required this.initialText});

  final String initialText;

  @override
  State<_EditPromptDialog> createState() => _EditPromptDialogState();
}

class _EditPromptDialogState extends State<_EditPromptDialog> {
  final _controller = TextEditingController();

  @override
  void initState() {
    super.initState();
    _controller.text = widget.initialText;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context)!;
    return AlertDialog(
      title: Text(loc.editPromptTitle),
      content: TextField(
        controller: _controller,
        autofocus: true,
        minLines: 2,
        maxLines: 6,
        decoration: InputDecoration(hintText: loc.rewritePromptHint),
        onSubmitted: (value) => Navigator.pop(context, value),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(loc.cancel),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _controller.text),
          child: Text(loc.resend),
        ),
      ],
    );
  }
}

class _Composer extends StatefulWidget {
  const _Composer({
    required this.onSend,
    required this.drafts,
    required this.sessionKey,
    this.voice,
    this.onListWorkspace,
    this.onDraftChanged,
  });
  final Future<void> Function(String, List<ChatAttachmentPayload>) onSend;
  final Map<String, String> drafts;
  final String sessionKey;
  final VoiceService? voice;
  final Future<List<String>> Function(String dir)? onListWorkspace;

  /// Dipanggil tiap draft berubah (setelah ditulis ke [drafts]) agar host
  /// dapat memicu persistensi.
  final VoidCallback? onDraftChanged;
  @override
  State<_Composer> createState() => _ComposerState();
}

class _ComposerState extends State<_Composer> {
  final c = TextEditingController();
  bool busy = false;
  VoiceService? _ownedVoice;
  final attachments = <ChatAttachmentPayload>[];

  /// SETTINGS-CONTEXT-REFS: chip visual + autocomplete `@file:`/`@dir:`/
  /// `@url:`/`@git:` saat mengetik. Entri workspace di-fetch debounced via
  /// [widget.onListWorkspace] dan dicache per direktori.
  List<ContextRefToken> _contextRefs = const [];
  ContextRefSuggestion _suggestion = const ContextRefSuggestion();
  Timer? _entriesDebounce;
  List<String> _workspaceEntries = const [];
  String _entriesDir = '';

  VoiceService get voice => widget.voice ?? _ownedVoice!;

  @override
  void initState() {
    super.initState();
    if (widget.voice == null) _ownedVoice = VoiceService();
    c.text = widget.drafts[widget.sessionKey] ?? '';
    c.addListener(_onTextChanged);
    _onTextChanged();
  }

  @override
  void didUpdateWidget(_Composer oldWidget) {
    super.didUpdateWidget(oldWidget);
    final draft = widget.drafts[widget.sessionKey] ?? '';
    if (oldWidget.sessionKey != widget.sessionKey) {
      c.text = draft;
      c.selection = TextSelection.collapsed(offset: c.text.length);
      _onTextChanged();
    } else if (draft != c.text && draft.isNotEmpty) {
      // Draft dimuat asinkron dari storage: sinkronkan field. Draft kosong
      // tidak pernah menghapus teks yang sedang diketik pengguna.
      c.text = draft;
      c.selection = TextSelection.collapsed(offset: c.text.length);
    }
  }

  void _onTextChanged() {
    widget.drafts[widget.sessionKey] = c.text;
    widget.onDraftChanged?.call();
    final caret = c.selection.baseOffset;
    final text = c.text;
    setState(() {
      _contextRefs = parseContextRefs(text);
      _suggestion = caret >= 0 && caret <= text.length
          ? suggestAt(text, caret)
          : const ContextRefSuggestion();
    });
    _maybeLoadEntries(_suggestion);
  }

  void _maybeLoadEntries(ContextRefSuggestion suggestion) {
    final callback = widget.onListWorkspace;
    if (callback == null) return;
    final kind = suggestion.activeKind;
    if (kind != 'file' && kind != 'dir') return;
    final prefix = suggestion.targetPrefix;
    final slash = prefix.lastIndexOf('/');
    final dir = slash < 0 ? '' : prefix.substring(0, slash);
    if (dir == _entriesDir) return;
    _entriesDebounce?.cancel();
    _entriesDebounce = Timer(const Duration(milliseconds: 180), () {
      unawaited(_loadEntries(dir, callback));
    });
  }

  Future<void> _loadEntries(
    String dir,
    Future<List<String>> Function(String) fetch,
  ) async {
    try {
      final entries = await fetch(dir);
      if (!mounted) return;
      setState(() {
        _entriesDir = dir;
        _workspaceEntries = entries;
      });
    } catch (_) {
      // Listing workspace gagal: autocomplete tetap jalan tanpa entri.
    }
  }

  /// UIUX-NEWUSER: lampirkan file dari workspace tanpa dialog file sistem —
  /// pilih dari daftar entri workspace lalu sisipkan token `@file:` ke
  /// composer (pipeline context-ref eksisting yang sudah dipahami agentd).
  Future<void> _attachWorkspaceFile() async {
    final list = widget.onListWorkspace;
    if (list == null) return;
    final path = await showDialog<String>(
      context: context,
      builder: (dialogContext) =>
          _WorkspaceAttachDialog(onListWorkspace: list),
    );
    if (path == null || path.isEmpty) return;
    final token = '@file:$path';
    final offset = _caret.clamp(0, c.text.length);
    final before = c.text.substring(0, offset);
    final after = c.text.substring(offset);
    final needsSpace =
        before.isNotEmpty && !before.endsWith(' ') && !before.endsWith('\n');
    final insert = "${needsSpace ? ' ' : ''}$token ";
    c.text = "$before$insert$after";
    c.selection = TextSelection.collapsed(
      offset: before.length + insert.length,
    );
    _onTextChanged();
  }

  int get _caret {
    final offset = c.selection.baseOffset;
    return offset < 0 ? c.text.length : offset;
  }

  /// Pasangan (path penuh, label) saran workspace sesuai kind aktif.
  /// Path relatif terhadap [_entriesDir].
  List<(String, String)> get _entrySuggestions {
    final suggestion = _suggestion;
    final kind = suggestion.activeKind;
    if (kind != 'file' && kind != 'dir') return const [];
    final dir = _entriesDir;
    final prefix = suggestion.targetPrefix;
    var rel = prefix;
    if (dir.isNotEmpty) {
      if (prefix.startsWith('$dir/')) {
        rel = prefix.substring(dir.length + 1);
      } else {
        return const [];
      }
    }
    final lower = rel.toLowerCase();
    final files = [
      for (final e in _workspaceEntries)
        if (e.toLowerCase().startsWith(lower)) e,
    ];
    if (kind == 'file') return [for (final f in files) (f, f)];
    return [for (final d in parentDirsOf(files)) (d, d)];
  }

  /// Sisipkan newline pada posisi caret (Shift+Enter) tanpa mengirim pesan.
  void _insertNewline() {
    final caret = _caret;
    c.value = c.value.copyWith(
      text: c.text.replaceRange(caret, caret, '\n'),
      selection: TextSelection.collapsed(offset: caret + 1),
    );
  }

  void _removeContextRef(ContextRefToken token) {
    final text = removeRange(c.text, token.start, token.end);
    final collapsed = text.replaceAll(RegExp(r'\s{2,}'), ' ');
    final caret = token.start.clamp(0, collapsed.length);
    c.value = c.value.copyWith(
      text: collapsed,
      selection: TextSelection.collapsed(offset: caret),
    );
  }

  /// Sisipkan token builtin (`@file:`, `@git:diff`, ...) — mengganti partial
  /// `@fi` bila caret masih menempel, atau menyisipkan posisi caret.
  void _insertBuiltin(String token) {
    final caret = _caret;
    if (caret > 0) {
      final at = c.text.lastIndexOf('@', caret - 1);
      if (at >= 0) {
        final partial = c.text.substring(at, caret);
        if (partial.length >= 2 &&
            !partial.contains(' ') &&
            !partial.contains(':')) {
          c.value = c.value.copyWith(
            text: c.text.replaceRange(at, caret, token),
            selection: TextSelection.collapsed(offset: at + token.length),
          );
          return;
        }
      }
    }
    c.value = c.value.copyWith(
      text: c.text.replaceRange(caret, caret, token),
      selection: TextSelection.collapsed(offset: caret + token.length),
    );
  }

  /// Terima saran path workspace: ganti target token aktif dengan path
  /// penuh, kind (`@file:`/`@dir:`) dipertahankan.
  void _acceptEntry(String path) {
    final active = activeTokenAt(c.text, _caret);
    if (active == null) return;
    final targetStart = active.start + active.kind.length + 2;
    c.value = c.value.copyWith(
      text: c.text.replaceRange(targetStart, active.end, path),
      selection: TextSelection.collapsed(offset: targetStart + path.length),
    );
  }

  IconData _refIcon(String kind) => switch (kind) {
    'file' => Icons.insert_drive_file_outlined,
    'dir' => Icons.folder_outlined,
    'url' => Icons.link_outlined,
    _ => Icons.merge,
  };

  Widget? _buildSuggestionRow(BuildContext context) {
    if (busy) return null;
    final loc = AppLocalizations.of(context)!;
    final builtins = _suggestion.builtins;
    final entries = _entrySuggestions;
    if (builtins.isEmpty && entries.isEmpty) return null;
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 0),
      child: SizedBox(
        height: 36,
        child: ListView(
          scrollDirection: Axis.horizontal,
          children: [
            for (final b in builtins)
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: ActionChip(
                  key: Key('chip-suggest-builtin-$b'),
                  label: Text(b, style: const TextStyle(fontSize: 12)),
                  tooltip: loc.insertFormat(b),
                  onPressed: () => _insertBuiltin(b),
                ),
              ),
            for (final (path, label) in entries.take(12))
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: ActionChip(
                  key: Key('chip-suggest-entry-$label'),
                  label: Text(label, style: const TextStyle(fontSize: 12)),
                  tooltip: path,
                  onPressed: () => _acceptEntry(path),
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// C2 Chat-UX: pilih lampiran (Web: input file native browser; platform
  /// lain gagal jujur dan mengarahkan ke referensi `@file:`).
  Future<void> _pickAttachments() async {
    try {
      final picked = await pickChatAttachments();
      if (!mounted || picked.isEmpty) return;
      setState(
        () => attachments.addAll([
          for (final p in picked)
            ChatAttachmentPayload(
              name: p.name,
              mime: p.mime,
              dataBase64: p.dataBase64,
            ),
        ]),
      );
    } on AttachmentPickerException catch (e) {
      if (mounted) {
        showStatusSnack(context, ok: false, message: '$e');
      }
    } on UnsupportedError catch (e) {
      if (mounted) {
        showStatusSnack(context, ok: false, message: '${e.message}');
      }
    }
  }

  void _removeAttachment(int index) {
    setState(() => attachments.removeAt(index));
  }

  /// Voice UI: toggle dikte; hasil final STT mengganti isi text field agar
  /// pengguna masih bisa menyunting sebelum mengirim.
  Future<void> _toggleMic() async {
    try {
      await voice.toggleListening(
        onFinal: (text) {
          if (!mounted || text.trim().isEmpty) return;
          c.text = text.trim();
        },
      );
    } catch (error) {
      if (mounted) {
        showStatusSnack(
          context,
          ok: false,
          message: locOf(context).voiceUnavailable('$error'),
        );
      }
    }
  }

  @override
  void dispose() {
    _entriesDebounce?.cancel();
    _ownedVoice
      ?..stopListening()
      ..stopSpeaking()
      ..dispose();
    c.dispose();
    super.dispose();
  }

  Future<void> _submit(String value) async {
    final text = value.trim();
    if (text.isEmpty || busy) return;
    setState(() => busy = true);
    try {
      await widget.onSend(text, List.of(attachments));
      if (!mounted) return;
      // Field dibersihkan hanya bila isinya masih persis teks yang
      // dikirim — teks baru yang diketik pengguna saat turn berjalan
      // tidak boleh hilang.
      if (c.text.trim() == text) c.clear();
      setState(attachments.clear);
    } catch (error) {
      if (mounted) {
        // docs/116: retry hanya ditawarkan bila kegagalannya memang
        // retryable (network/timeout/5xx/429) — error permintaan invalid
        // akan gagal identik bila diulang.
        final retryable = apiErrorRetryable(error);
        showResultSnack(
          context,
          locOf(context)
              .sendMessageFailed(describeApiError(locOf(context), error)),
          actionLabel: retryable ? locOf(context).retry : null,
          onAction: retryable ? () => unawaited(_submit(text)) : null,
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context)!;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      decoration: BoxDecoration(
        color: context.simpulPanel,
        border: Border(top: BorderSide(color: context.simpulBorder)),
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: AnimatedBuilder(
            animation: voice,
            builder: (context, _) {
              return Container(
                decoration: BoxDecoration(
                  color: context.simpulSurfaceHover,
                  borderRadius: BorderRadius.circular(SimpulTheme.radiusPill),
                  border: Border.all(color: context.simpulBorder),
                ),
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (attachments.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(8, 6, 8, 0),
                        child: Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          children: [
                            for (var i = 0; i < attachments.length; i++)
                              InputChip(
                                key: Key('chip-attachment-$i'),
                                label: Text(
                                  attachments[i].name,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                tooltip:
                                    '${attachments[i].name} • ${attachments[i].mime}',
                                onDeleted: () => _removeAttachment(i),
                              ),
                          ],
                        ),
                      ),
                    if (_contextRefs.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(8, 6, 8, 0),
                        child: Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          children: [
                            for (var i = 0; i < _contextRefs.length; i++)
                              InputChip(
                                key: Key('chip-context-ref-$i'),
                                avatar: Icon(
                                  _refIcon(_contextRefs[i].kind),
                                  size: 16,
                                ),
                                label: Text(
                                  _contextRefs[i].fullLabel,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                tooltip: locOf(context).contextRefTooltip(
                                  _contextRefs[i].kind,
                                  _contextRefs[i].target,
                                ),
                                onDeleted: () =>
                                    _removeContextRef(_contextRefs[i]),
                              ),
                          ],
                        ),
                      ),
                    if ((_suggestion.builtins.isNotEmpty ||
                            _entrySuggestions.isNotEmpty) &&
                        !busy)
                      _buildSuggestionRow(context)!,
                    Row(
                      children: [
                        IconButton(
                          key: const Key('btn-slash-help'),
                          tooltip: loc.slashHelpTooltip,
                          onPressed: busy
                              ? null
                              : () => showSlashCommandHelp(context),
                          icon: const Icon(Icons.terminal),
                        ),
                        IconButton(
                          key: const Key('btn-attach'),
                          tooltip: loc.attachTooltip,
                          onPressed: busy ? null : _pickAttachments,
                          icon: const Icon(Icons.attach_file),
                        ),
                        if (widget.onListWorkspace != null)
                          IconButton(
                            key: const Key('btn-attach-workspace'),
                            tooltip: loc.attachWorkspaceTitle,
                            onPressed: busy ? null : _attachWorkspaceFile,
                            icon: const Icon(Icons.folder_open_outlined),
                          ),
                        IconButton(
                          key: const Key('btn-voice-mic'),
                          tooltip: voice.listening
                              ? loc.dictationStop
                              : loc.dictationStart,
                          onPressed: _toggleMic,
                          icon: Icon(
                            voice.listening ? Icons.mic : Icons.mic_none,
                            color: voice.listening
                                ? context.simpulDanger
                                : null,
                          ),
                        ),
                        Expanded(
                          child: CallbackShortcuts(
                            bindings: {
                              // Shift+Enter menyisipkan newline agar prompt
                              // multi-baris bisa diketik; Enter polos mengirim
                              // (binding diperlukan — tanpa ini Enter jatuh ke
                              // TextField dan menyisipkan newline, bukan submit).
                              SingleActivator(
                                LogicalKeyboardKey.enter,
                                shift: true,
                              ): _insertNewline,
                              // UI-UX (docs/108): Enter keypad angka juga
                              // submit (dan Shift+numpad Enter newline),
                              // konsisten dengan Enter utama.
                              SingleActivator(
                                LogicalKeyboardKey.numpadEnter,
                                shift: true,
                              ): _insertNewline,
                              SingleActivator(LogicalKeyboardKey.enter): () =>
                                  _submit(c.text),
                              SingleActivator(
                                LogicalKeyboardKey.numpadEnter,
                              ): () => _submit(c.text),
                              SingleActivator(
                                LogicalKeyboardKey.enter,
                                control: true,
                              ): () =>
                                  _submit(c.text),
                              SingleActivator(
                                LogicalKeyboardKey.enter,
                                meta: true,
                              ): () =>
                                  _submit(c.text),
                            },
                            child: TextField(
                              controller: c,
                              minLines: 1,
                              maxLines: 4,
                              decoration: InputDecoration(
                                hintText: voice.listening
                                    ? loc.listeningHint
                                    : loc.messageHint,
                                helperText:
                                    voice.listening && voice.partial.isNotEmpty
                                    ? voice.partial
                                    : null,
                                filled: false,
                                border: InputBorder.none,
                                enabledBorder: InputBorder.none,
                                focusedBorder: InputBorder.none,
                                isDense: true,
                              ),
                              onSubmitted: (value) => _submit(value),
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        IconButton.filled(
                          tooltip: loc.sendMessage,
                          onPressed: busy ? null : () => _submit(c.text),
                          icon: AnimatedSwitcher(
                            duration: prefersReducedMotion(context)
                                ? Duration.zero
                                : TikoMotion.durationSm,
                            child: busy
                                ? const SizedBox(
                                    key: ValueKey('composer-busy'),
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(
                                    Icons.send,
                                    key: ValueKey('composer-send'),
                                  ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

/// Dialog bantuan slash command runtime (GUI-P4): paritas `/help` TUI.
/// Perintah diketik langsung di kolom chat — diproses runtime internal.
Future<void> showSlashCommandHelp(BuildContext context) async {
  final loc = locOf(context);
  final commands = <(String, String)>[
    ('/btw <pertanyaan>', loc.slashHelpBtw),
    ('/compact', loc.slashHelpCompact),
    ('/plan <tugas>', loc.slashHelpPlan),
    ('/insights [hari]', loc.slashHelpInsights),
    ('/pause [alasan]', loc.slashHelpPause),
    ('/resume', loc.slashHelpResume),
    ('/fast [provider]', loc.slashHelpFast),
    ('/reasoning <mode>', loc.slashHelpReasoning),
    ('/feedback \ud83d\udc4d/\ud83d\udc4e', loc.slashHelpFeedback),
    (
      '/plan-execute <tujuan>',
      'Susun + eksekusi rencana langkah-per-langkah (opt-in: agent.plan_execute).',
    ),
  ];
  await showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(loc.slashHelpTitle),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(loc.slashHelpIntro, style: const TextStyle(height: 1.4)),
              const SizedBox(height: 10),
              for (final (cmd, desc) in commands)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: RichText(
                    text: TextSpan(
                      style: DefaultTextStyle.of(dialogContext).style,
                      children: [
                        TextSpan(
                          text: '$cmd  ',
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontFamily: 'monospace',
                          ),
                        ),
                        TextSpan(text: desc),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: Text(loc.closeButton),
        ),
      ],
    ),
  );
}

/// Micro-interaction: pesan baru fade + slide kecil sekali saat pertama
/// muncul di daftar. Reduce motion -> langsung tampil tanpa animasi.
class _MessageEntrance extends StatefulWidget {
  const _MessageEntrance({required this.child});

  final Widget child;

  @override
  State<_MessageEntrance> createState() => _MessageEntranceState();
}

class _MessageEntranceState extends State<_MessageEntrance>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: TikoMotion.durationSm,
  );

  late final Animation<double> _fade = CurvedAnimation(
    parent: _controller,
    curve: Curves.easeOutCubic,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (prefersReducedMotion(context)) {
      _controller.value = 1;
      return widget.child;
    }
    if (_controller.status != AnimationStatus.completed) {
      _controller.forward();
    }
    return FadeTransition(
      opacity: _fade,
      child: SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0, 0.08),
          end: Offset.zero,
        ).animate(_fade),
        child: widget.child,
      ),
    );
  }
}

/// Micro-interaction: indikator mengetik — tiga titik berdenyut bergelombang
/// selama jawaban asisten belum mengalir (placeholder `pending`). Reduce
/// motion -> titik statis penuh tanpa denyut.
class _TypingIndicator extends StatefulWidget {
  const _TypingIndicator();

  @override
  State<_TypingIndicator> createState() => _TypingIndicatorState();
}

class _TypingIndicatorState extends State<_TypingIndicator>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: TikoMotion.durationTypingWave,
  );

  @override
  void initState() {
    super.initState();
    _controller.repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  double _wave(double t, int phase) {
    final raw = 0.5 + 0.5 * math.sin(2 * math.pi * (t - phase * 0.18));
    return 0.35 + 0.65 * raw;
  }

  @override
  Widget build(BuildContext context) {
    Widget dots(List<double> opacities) => Row(
      key: const Key('chat-typing-indicator'),
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final opacity in opacities)
          Opacity(
            opacity: opacity,
            child: Container(
              width: 7,
              height: 7,
              margin: const EdgeInsets.only(right: 4),
              decoration: BoxDecoration(
                color: context.simpulMuted,
                shape: BoxShape.circle,
              ),
            ),
          ),
      ],
    );

        // P4 (UX agent): indikator mengetik diumumkan ke screen reader
    // sebagai live region kecil — konsisten dengan strip proses turn.
    return Semantics(
      liveRegion: true,
      label: AppLocalizations.of(context)!.chatTyping,
      child: prefersReducedMotion(context)
          ? dots(const [1, 1, 1])
          : AnimatedBuilder(
              animation: _controller,
              builder: (context, _) {
                final t = _controller.value;
                return dots([_wave(t, 0), _wave(t, 1), _wave(t, 2)]);
              },
            ),
    );
  }
}

/// UIUX-NEWUSER: dialog pilih file workspace untuk tombol paperclip composer.
/// Daftar entri diambil via [onListWorkspace] (API listing workspace yang
/// sama dengan autocomplete `@file:`); hasil pilihan dikembalikan sebagai
/// path relatif workspace. Tanpa dependensi file-sistem — golden-safe.
class _WorkspaceAttachDialog extends StatefulWidget {
  const _WorkspaceAttachDialog({required this.onListWorkspace});

  final Future<List<String>> Function(String dir) onListWorkspace;

  @override
  State<_WorkspaceAttachDialog> createState() =>
      _WorkspaceAttachDialogState();
}

class _WorkspaceAttachDialogState extends State<_WorkspaceAttachDialog> {
  final _dir = TextEditingController();
  List<String> _entries = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  @override
  void dispose() {
    _dir.dispose();
    super.dispose();
  }

  Future<void> _reload() async {
    setState(() => _loading = true);
    try {
      final entries = await widget.onListWorkspace(_dir.text);
      if (!mounted) return;
      setState(() {
        _entries = entries;
        _loading = false;
      });
    } catch (_) {
      // Listing gagal (mis. direktori tidak ada): tampilkan daftar kosong,
      // dialog tetap bisa dipakai untuk direktori lain.
      if (!mounted) return;
      setState(() {
        _entries = const [];
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context)!;
    return AlertDialog(
      title: Text(loc.attachWorkspaceTitle),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              loc.attachWorkspaceHint,
              style: const TextStyle(fontSize: 12),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _dir,
              decoration: InputDecoration(
                prefixText: '/',
                hintText: loc.attachWorkspaceHint,
                isDense: true,
                suffixIcon: IconButton(
                  key: const Key('btn-attach-workspace-reload'),
                  tooltip: loc.checkConnection,
                  icon: const Icon(Icons.refresh_outlined, size: 18),
                  onPressed: _reload,
                ),
              ),
              onSubmitted: (_) => _reload(),
            ),
            const SizedBox(height: 8),
            if (_loading)
              const Padding(
                padding: EdgeInsets.all(16),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_entries.isEmpty)
              Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  loc.attachWorkspaceEmpty,
                  style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(context).hintColor,
                  ),
                ),
              )
            else
              Flexible(
                child: SizedBox(
                  height: 280,
                  child: ListView.builder(
                    itemCount: _entries.length,
                    itemBuilder: (context, i) {
                      final entry = _entries[i];
                      final isDir = entry.endsWith('/');
                      return ListTile(
                        dense: true,
                        leading: Icon(
                          isDir
                              ? Icons.folder_outlined
                              : Icons.insert_drive_file_outlined,
                          size: 18,
                        ),
                        title: Text(
                          entry,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 13),
                        ),
                        onTap: isDir
                            ? () {
                                _dir.text = entry;
                                _reload();
                              }
                            : () => Navigator.of(context).pop(entry),
                      );
                    },
                  ),
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(loc.cancel),
        ),
      ],
    );
  }
}

/// Strip envelope internal `<untrusted_data>` (termasuk varian escaped
/// `<\/untrusted_data>`) dari teks assistant agar markup mentah dari tool
/// result yang dibungkus redactor tidak pernah tampil di bubble chat.
String _stripInternalTags(String text) => text.replaceAll(
      RegExp(r'<\\?/?untrusted_data[^>]*>'),
      '',
    );

/// Ringkas error provider agar banner tidak menampilkan JSON mentah yang
/// panjang: ekstrak `error.message` dari body JSON bila ada, lalu potong.
String _summarizeProviderError(String raw) {
  var text = raw.trim();
  final brace = text.indexOf('{');
  if (brace >= 0) {
    try {
      final json = jsonDecode(text.substring(brace)) as Map<String, dynamic>;
      final err = json['error'];
      if (err is Map && err['message'] is String) {
        final status = text.startsWith('HTTP')
            ? text.substring(0, brace).trim()
            : '';
        text = '$status ${err['message']}'.trim();
      }
    } catch (_) {} // best-effort: fallback ke truncate teks mentah
  }
  const maxChars = 240;
  if (text.length > maxChars) {
    text = '${text.substring(0, maxChars).trimRight()}…';
  }
  return text;
}
