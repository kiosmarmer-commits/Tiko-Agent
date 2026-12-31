import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:agent_core/agent_core.dart';
import 'package:agent_gateway/agent_gateway.dart';
import 'package:agent_scheduler/agent_scheduler.dart';
import 'package:agent_tools/agent_tools.dart';
import 'package:tiko_runtime/tiko_runtime.dart';

import 'runtime_skill_api.dart';

const _usage = '''
agentd — daemon host TikoAgent (gateways + scheduler + HTTP)

  agentd [opsi]

Opsi:
  --cli         mode CLI interaktif (default bila tanpa --api/--telegram)
  --api, --ui   aktifkan HTTP API/UI (atau env API_TOKEN / AGENT_UI=1)
  --telegram    aktifkan gateway Telegram (atau env TG_TOKEN)
  --acp         sajikan agent via ACP (JSON-RPC 2.0 stdio, atau TIKO_ACP=1)
  --no-safe     matikan mode safe
  --help, -h    tampilkan bantuan ini

Config: env TIKO_CONFIG (default config/agent.yaml)
''';

/// Moderasi chat (opsional) — aktif dengan TIKO_MOD_ENABLED=true.
/// Konfigurasi env: TIKO_MOD_BANNED_WORDS (koma), TIKO_MOD_MAX_LINKS,
/// TIKO_MOD_AUTO_DELETE_CHATS (koma; fail-closed — kosong berarti moderasi
/// hanya mencatat + escalate, tidak pernah menghapus pesan).
ChatModerator? _buildModerator(String dataDir) {
  if (Platform.environment['TIKO_MOD_ENABLED'] != 'true') return null;
  final banned = (Platform.environment['TIKO_MOD_BANNED_WORDS'] ?? '')
      .split(',')
      .map((e) => e.trim())
      .where((e) => e.isNotEmpty)
      .toList();
  final autoChats = (Platform.environment['TIKO_MOD_AUTO_DELETE_CHATS'] ?? '')
      .split(',')
      .map((e) => e.trim())
      .where((e) => e.isNotEmpty)
      .toList();
  final maxLinks =
      int.tryParse(Platform.environment['TIKO_MOD_MAX_LINKS'] ?? '') ?? 3;
  stdout.writeln(
    'Moderasi chat aktif (banned: ${banned.length}, auto-delete chats: ${autoChats.length})',
  );
  return ChatModerator(
    config: ChatModerationConfig(
      bannedWords: banned,
      maxLinks: maxLinks < 0 ? 3 : (maxLinks > 20 ? 20 : maxLinks),
      autoDeleteChats: autoChats,
    ),
    ledger: ModerationLedger(path: '$dataDir/moderation_ledger.jsonl'),
  );
}

/// agentd — thin host around [TikoRuntime] (gateways + scheduler + HTTP).
Future<void> main(List<String> args) async {
  if (args.contains('--help') || args.contains('-h')) {
    stdout.write(_usage);
    return;
  }
  final useTelegram =
      args.contains('--telegram') || Platform.environment['TG_TOKEN'] != null;
  final useApi =
      args.contains('--api') ||
      args.contains('--ui') ||
      Platform.environment['API_TOKEN'] != null ||
      Platform.environment['AGENT_UI'] == '1';
  final forceCli = args.contains('--cli');
  final configPath = Platform.environment['TIKO_CONFIG'] ?? 'config/agent.yaml';
  final safe = !args.contains('--no-safe');

  late final TikoRuntime rt;
  try {
    rt = await TikoRuntime.create(configPath: configPath, safe: safe);
  } on ConfigValidationException catch (error) {
    stderr.writeln(error);
    exit(1);
  }
  final lock = RuntimeLock('${rt.dataDir}/tiko.lock');
  final portOverrideText = Platform.environment['API_PORT'];
  final portOverride = int.tryParse(portOverrideText ?? '');
  if (useApi &&
      portOverrideText != null &&
      (portOverride == null || portOverride < 1 || portOverride > 65535)) {
    stderr.writeln('API_PORT harus berupa integer 1 sampai 65535.');
    await rt.close();
    exit(1);
  }
  final port = portOverride ?? rt.config.apiPort;

  // Instance lock (do not kill other processes)
  try {
    await lock.acquire(
      profile: rt.config.profile,
      version: tikoVersion,
      port: port,
    );
  } on LockHeldException catch (e) {
    stderr.writeln('$e');
    await rt.close();
    exit(1);
  }

  // Only a newly locked daemon process may expire leftover approvals. CLI
  // readers can safely inspect the same ledger while this daemon is alive.
  try {
    await rt.approvals.expirePendingOnStartup();
  } catch (error) {
    stderr.writeln('Gagal memulihkan approval ledger: $error');
    await rt.close();
    await lock.release();
    exit(1);
  }

  // G4 (docs/39) — discovery UDP opt-in: jawab probe `tiko discover` agar
  // klien lain bisa menemukan daemon ini di jaringan lokal. Default mati;
  // hanya aktif bila `api.discovery: true` di config.
  DiscoveryResponder? discoveryResponder;
  if (rt.config.apiDiscovery) {
    final responder = DiscoveryResponder(
      port: rt.config.discoveryPort,
      instanceName: 'tiko-agent',
      version: tikoVersion,
      apiPort: port,
    );
    try {
      await responder.start();
      discoveryResponder = responder;
      stdout.writeln('discovery aktif di UDP :${rt.config.discoveryPort}');
    } catch (error) {
      stderr.writeln('discovery gagal dimulai (abaikan): $error');
    }
  }

  // ACP agent side over stdio: IDEs that speak ACP (Zed, VS Code extensions)
  // drive the same TikoRuntime through JSON-RPC 2.0, with session/load
  // replaying stored conversation history.
  final useAcp =
      args.contains('--acp') || Platform.environment['TIKO_ACP'] == '1';
  if (useAcp) {
    final acp = AcpAgent(
      handler: (sid, prompt) => rt.chat(
        prompt,
        sessionId: 'acp:$sid',
        channel: 'acp',
        userKey: 'acp',
      ),
      sessionLoader: (sid) => _loadAcpSession(rt, sid),
    );
    stdout.writeln(
      'agentd ACP siap (stdio) \u2014 SIGINT/SIGTERM untuk berhenti',
    );
    final acpServe = acp.serve();
    ProcessSignal.sigint.watch().listen((_) => acp.stop());
    try {
      ProcessSignal.sigterm.watch().listen((_) => acp.stop());
    } catch (_) {} // best-effort
    await acpServe;
    try {
      await discoveryResponder?.stop();
    } catch (_) {} // best-effort
    await rt.close();
    await lock.release();
    return;
  }

  try {
    final mcpCount = await rt.toolOps.startMcp();
    if (mcpCount > 0) {
      stdout.writeln('$mcpCount MCP tool(s) aktif dalam sandbox OS');
    }
  } catch (error) {
    stderr.writeln('MCP startup gagal secara fail-closed: $error');
  }

  // Resolve and persist the API credential before starting any gateway or
  // scheduler. A daemon without a safely persisted token would be alive but
  // unreachable by its local CLI/Flutter clients, so fail closed instead.
  final configuredToken = Platform.environment['API_TOKEN']?.trim();
  final apiToken = !useApi
      ? null
      : (configuredToken == null || configuredToken.isEmpty
            ? _randomToken()
            : configuredToken);
  if (apiToken != null) {
    if (apiToken.length < 32) {
      stderr.writeln(
        'API_TOKEN terlalu pendek; minimal 32 karakter (128-bit).',
      );
      await rt.close();
      await lock.release();
      exit(1);
    }
    try {
      await ApiTokenStore.write(rt.dataDir, apiToken);
    } catch (error) {
      stderr.writeln(
        'Token API tidak dapat disimpan dengan permission aman: $error',
      );
      await rt.close();
      await lock.release();
      exit(1);
    }
    if (configuredToken == null || configuredToken.isEmpty) {
      stdout.writeln('API token acak dibuat dan disimpan secara lokal.');
    }
  }

  final shutdownSignal = Completer<void>();

  stdout.writeln('agentd $tikoVersion via TikoRuntime');
  stdout.writeln(
    'provider=${rt.config.defaultProvider} memory=${rt.memoryBackend} '
    'profile=${rt.resourceProfile} workspace=${rt.workspace}',
  );
  if (Platform.environment['TIKO_LOG_FORMAT'] == 'json') {
    stdout.writeln(
      jsonEncode({
        'ts': DateTime.now().toUtc().toIso8601String(),
        'event': 'daemon_start',
        'version': tikoVersion,
        'provider': rt.config.defaultProvider,
        'memory': rt.memoryBackend,
        'profile': rt.resourceProfile,
        'workspace': rt.workspace,
      }),
    );
  }

  // Jobs/scheduler/tools are owned by the shared TikoRuntime.
  rt.registry.register(PlanTaskTool(PlanExecute(_primaryLlm(rt))));

  final rateLimiter = RateLimiter(maxPerMinute: 20);

  // Bot Mode: routing grup memakai BotStore yang sama dengan slash `/bot`
  // (satu sumber kebenaran). Tanpa profil bot, semua channel berperilaku
  // seperti biasa.
  final botRouter = BotGroupRouter(rt.botStore);
  if (rt.botStore.list().isNotEmpty) {
    stdout.writeln('Bot Mode aktif: ${rt.botStore.list().length} bot');
  }
  final gateways = <Gateway>[];
  void addGateway(Gateway gateway) {
    gateways.add(ResilientGateway(gateway));
  }

  TelegramGateway? tg;
  DiscordGateway? discord;
  EmailGateway? email;
  ImapPoller? imap;
  StreamSubscription<ImapEmail>? imapSub;
  HttpApiServer? api;

  // docs/86 + docs/89 — balasan suara per-channel: bila config `voice:`
  // mengikat provider TTS dan `voice.reply_voice` aktif, balasan ke chat
  // yang pesan terakhirnya suara dikirim sebagai audio; gagal jatuh balik
  // ke teks (fail-open). Berlaku untuk Telegram, Discord, dan WhatsApp.
  final TtsProvider? ttsForReply = rt.voiceProvider;
  OpenAiCompatServer? openAiServer;

  final sttVoice = rt.config.voice;
  final sttApiKey =
      TikoConfig.resolveSecretRef(
        sttVoice.sttApiKeyRef,
        env: Platform.environment,
      ) ??
      '';
  final sttClient = SttClient.fromEnvironment(
    Platform.environment,
    provider: sttVoice.sttProvider,
    apiKey: sttApiKey,
    baseUrl: sttVoice.sttBaseUrl,
    model: sttVoice.sttModel,
  );
  final SttClient? stt = sttClient.hasActiveProvider ? sttClient : null;

  // Discord
  final discordWebhook = Platform.environment['DISCORD_WEBHOOK'];
  final discordBot = Platform.environment['DISCORD_BOT_TOKEN'];
  if ((discordWebhook != null && discordWebhook.isNotEmpty) ||
      (discordBot != null && discordBot.isNotEmpty)) {
    final allow = (Platform.environment['DISCORD_ALLOW'] ?? '')
        .split(',')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toSet();
    discord = DiscordGateway(
      webhookUrl: discordWebhook,
      botToken: discordBot,
      allowedUserIds: allow,
      applicationId: Platform.environment['DISCORD_APP_ID'],
      registerSlash: Platform.environment['DISCORD_SLASH'] != '0',
      stt: stt,
      // docs/89 — balasan suara per-channel: knob `voice.reply_voice`
      // yang sama dengan Telegram (docs/86); butuh provider TTS aktif.
      tts: ttsForReply,
      replyVoice: ttsForReply != null && rt.config.voice.replyVoice,
      replyVoiceMaxChars: rt.config.voice.replyVoiceMaxChars,
    );
    addGateway(discord);
    if (discordBot != null && discordBot.isNotEmpty) {
      await discord.start();
      stdout.writeln('Discord aktif');
    }
  }

  // Email
  final emailFrom = Platform.environment['EMAIL_FROM'];
  if (emailFrom != null && emailFrom.isNotEmpty) {
    email = EmailGateway(
      from: emailFrom,
      host: Platform.environment['SMTP_HOST'] ?? '127.0.0.1',
      port: int.tryParse(Platform.environment['SMTP_PORT'] ?? '25') ?? 25,
      toAllowlist: (Platform.environment['EMAIL_ALLOW'] ?? '')
          .split(',')
          .map((s) => s.trim())
          .where((s) => s.isNotEmpty)
          .toSet(),
      defaultTo: Platform.environment['EMAIL_TO'],
      useStartTls: Platform.environment['SMTP_STARTTLS'] == '1',
      username: Platform.environment['SMTP_USER'],
      password: Platform.environment['SMTP_PASS'],
    );
    addGateway(email);
    stdout.writeln('Email SMTP aktif');
  }

  // Email inbound via IMAP poll (TLS-only, allowlist wajib).
  final imapHost = Platform.environment['IMAP_HOST'];
  if (imapHost != null && imapHost.isNotEmpty) {
    final imapUser = Platform.environment['IMAP_USER'] ?? '';
    final imapPass = Platform.environment['IMAP_PASSWORD'] ?? '';
    final imapAllow = (Platform.environment['IMAP_ALLOW'] ?? '')
        .split(',')
        .map((s) => s.trim().toLowerCase())
        .where((s) => s.isNotEmpty)
        .toSet();
    if (imapUser.isEmpty || imapPass.isEmpty || imapAllow.isEmpty) {
      stderr.writeln('IMAP_USER, IMAP_PASSWORD, dan IMAP_ALLOW wajib');
      exit(1);
    }
    if (email == null) {
      stderr.writeln(
        'IMAP_HOST butuh jalur balasan SMTP: set EMAIL_FROM/SMTP_HOST juga',
      );
      exit(1);
    }
    final emailGateway = email;
    imap = ImapPoller(
      host: imapHost,
      port: int.tryParse(Platform.environment['IMAP_PORT'] ?? '') ?? 993,
      username: imapUser,
      password: imapPass,
      allowSenders: imapAllow,
      pollInterval: Duration(
        seconds:
            int.tryParse(Platform.environment['IMAP_POLL_SEC'] ?? '') ?? 60,
      ),
      onError: stderr.writeln,
    );
    imapSub = imap.emails.listen((m) {
      emailGateway.pushInbound(
        fromAddr: m.from,
        subject: m.subject,
        body: m.body,
      );
    });
    imap.start();
    stdout.writeln('Email IMAP inbound aktif (${imap.host}:${imap.port})');
  }

  // Telegram
  if (useTelegram) {
    final token = Platform.environment['TG_TOKEN'];
    if (token == null || token.isEmpty) {
      stderr.writeln('TG_TOKEN wajib');
      exit(1);
    }
    final allow = (Platform.environment['TG_ALLOW'] ?? '')
        .split(',')
        .map((s) => int.tryParse(s.trim()))
        .whereType<int>()
        .toSet();
    if (allow.isEmpty) {
      stderr.writeln('TG_ALLOW wajib');
      exit(1);
    }
    // docs/86 — lihat ttsForReply di atas (knob `voice.reply_voice`).
    tg = TelegramGateway(
      token: token,
      allowedUserIds: allow,
      stt: stt,
      tts: ttsForReply,
      replyVoice: ttsForReply != null && rt.config.voice.replyVoice,
      replyVoiceMaxChars: rt.config.voice.replyVoiceMaxChars,
      offsetStatePath: '${rt.dataDir}/telegram_offset.txt',
      moderator: _buildModerator(rt.dataDir),
    );
    addGateway(tg);
    await tg.start();
    stdout.writeln('Telegram aktif');
  }

  // Fase 42 — X (Twitter) mentions polling + reply (X API v2).
  // Fail-closed: token + bot user id + allowlist author wajib.
  final xBearer = Platform.environment['X_BEARER_TOKEN'];
  final xBotUser = Platform.environment['X_BOT_USER_ID'];
  if (xBearer != null && xBearer.isNotEmpty) {
    if (xBotUser == null || xBotUser.isEmpty) {
      stderr.writeln('X_BOT_USER_ID wajib saat X_BEARER_TOKEN diatur');
      exit(1);
    }
    final xAllow = (Platform.environment['X_ALLOW'] ?? '')
        .split(',')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toSet();
    if (xAllow.isEmpty) {
      stderr.writeln('X_ALLOW wajib (author id yang boleh memicu agent)');
      exit(1);
    }
    final xGateway = XGateway(
      bearerToken: xBearer,
      botUserId: xBotUser,
      allowedUserIds: xAllow,
      pollIntervalSec:
          int.tryParse(Platform.environment['X_POLL_SEC'] ?? '') ?? 60,
    );
    addGateway(xGateway);
    await xGateway.start();
    stdout.writeln('X (Twitter) aktif');
  }

  // WhatsApp + Slack webhooks (inbound via HttpApiServer, HMAC-verified).
  final waPhoneId = Platform.environment['WHATSAPP_PHONE_NUMBER_ID'];
  final waAccessToken = Platform.environment['WHATSAPP_ACCESS_TOKEN'];
  final waVerifyToken = Platform.environment['WHATSAPP_VERIFY_TOKEN'];
  final waAppSecret = Platform.environment['WHATSAPP_APP_SECRET'];
  WhatsAppGateway? wa;
  if (waPhoneId != null &&
      waPhoneId.isNotEmpty &&
      waAccessToken != null &&
      waAccessToken.isNotEmpty &&
      waVerifyToken != null &&
      waVerifyToken.isNotEmpty &&
      waAppSecret != null &&
      waAppSecret.isNotEmpty) {
    final appSecret = waAppSecret;
    final gateway = WhatsAppGateway(
      phoneNumberId: waPhoneId,
      accessToken: waAccessToken,
      verifyToken: waVerifyToken,
      signatureVerifier: (raw, header) => WebhookSignature.verifyMeta(
        rawBody: raw,
        headerValue: header,
        appSecret: appSecret,
      ),
      stt: stt,
      // docs/89 — balasan suara per-channel: knob `voice.reply_voice`
      // yang sama dengan Telegram (docs/86); butuh provider TTS aktif.
      tts: ttsForReply,
      replyVoice: ttsForReply != null && rt.config.voice.replyVoice,
      replyVoiceMaxChars: rt.config.voice.replyVoiceMaxChars,
    );
    wa = gateway;
    addGateway(
      _WhatsAppReplyGateway(
        gateway,
        tts: ttsForReply,
        replyVoice: ttsForReply != null && rt.config.voice.replyVoice,
        replyVoiceMaxChars: rt.config.voice.replyVoiceMaxChars,
      ),
    );
    stdout.writeln('WhatsApp webhook aktif');
  } else if ((waPhoneId != null && waPhoneId.isNotEmpty) ||
      (waAccessToken != null && waAccessToken.isNotEmpty)) {
    stdout.writeln(
      'WhatsApp webhook dilewati: WHATSAPP_PHONE_NUMBER_ID, '
      'WHATSAPP_ACCESS_TOKEN, WHATSAPP_VERIFY_TOKEN, dan '
      'WHATSAPP_APP_SECRET wajib lengkap',
    );
  }

  // LINE webhook: verify inbound signatures and reply with LINE's
  // single-use reply token, falling back to a push to the source chat.
  final lineAccessToken = Platform.environment['LINE_CHANNEL_ACCESS_TOKEN'];
  final lineChannelSecret = Platform.environment['LINE_CHANNEL_SECRET'];
  LineGateway? lineGw;
  if (lineAccessToken != null &&
      lineAccessToken.isNotEmpty &&
      lineChannelSecret != null &&
      lineChannelSecret.isNotEmpty) {
    lineGw = LineGateway(
      channelAccessToken: lineAccessToken,
      channelSecret: lineChannelSecret,
    );
    addGateway(lineGw);
    stdout.writeln('LINE webhook aktif');
  } else if ((lineAccessToken?.isNotEmpty ?? false) ||
      (lineChannelSecret?.isNotEmpty ?? false)) {
    stdout.writeln(
      'LINE webhook dilewati: LINE_CHANNEL_ACCESS_TOKEN dan '
      'LINE_CHANNEL_SECRET wajib lengkap',
    );
  }

  final slackWebhookUrl = Platform.environment['SLACK_WEBHOOK_URL'];
  final slackBotToken = Platform.environment['SLACK_BOT_TOKEN'];
  final slackSigningSecret = Platform.environment['SLACK_SIGNING_SECRET'];
  SlackGateway? slackGw;
  if (slackSigningSecret != null &&
      slackSigningSecret.isNotEmpty &&
      (slackWebhookUrl != null && slackWebhookUrl.isNotEmpty ||
          slackBotToken != null && slackBotToken.isNotEmpty)) {
    final slack = SlackGateway(
      webhookUrl: slackWebhookUrl,
      botToken: slackBotToken,
    );
    slackGw = slack;
    addGateway(_SlackReplyGateway(slack));
    stdout.writeln('Slack webhook aktif');
  } else if (slackSigningSecret != null && slackSigningSecret.isNotEmpty) {
    stdout.writeln(
      'Slack webhook dilewati: SLACK_WEBHOOK_URL atau SLACK_BOT_TOKEN '
      'wajib diisi',
    );
  }

  // Signal (signal-cli JSON-RPC daemon, poll-based).
  final signalRpcUrl = Platform.environment['SIGNAL_RPC_URL'];
  final signalAccount = Platform.environment['SIGNAL_ACCOUNT'];
  final signalAllow = (Platform.environment['SIGNAL_ALLOW'] ?? '')
      .split(',')
      .map((s) => s.trim())
      .where((s) => s.isNotEmpty)
      .toSet();
  if (signalRpcUrl != null && signalRpcUrl.isNotEmpty) {
    if (signalAccount == null || signalAccount.isEmpty) {
      stderr.writeln('SIGNAL_ACCOUNT wajib');
      exit(1);
    }
    if (signalAllow.isEmpty) {
      stderr.writeln('SIGNAL_ALLOW wajib');
      exit(1);
    }
    final signal = SignalGateway(
      rpcUrl: signalRpcUrl,
      account: signalAccount,
      allowedSenders: signalAllow,
    );
    addGateway(signal);
    await signal.start();
    stdout.writeln('Signal aktif');
  }

  // Matrix (client-server API v3, /sync long-poll).
  final matrixHomeserver = Platform.environment['MATRIX_HOMESERVER'];
  final matrixToken = Platform.environment['MATRIX_ACCESS_TOKEN'];
  final matrixAllow = (Platform.environment['MATRIX_ALLOW'] ?? '')
      .split(',')
      .map((s) => s.trim())
      .where((s) => s.isNotEmpty)
      .toSet();
  if (matrixHomeserver != null && matrixHomeserver.isNotEmpty) {
    if (matrixToken == null || matrixToken.isEmpty) {
      stderr.writeln('MATRIX_ACCESS_TOKEN wajib');
      exit(1);
    }
    if (matrixAllow.isEmpty) {
      stderr.writeln('MATRIX_ALLOW wajib');
      exit(1);
    }
    final matrix = MatrixGateway(
      homeserverUrl: matrixHomeserver,
      accessToken: matrixToken,
      allowedRooms: matrixAllow,
    );
    addGateway(matrix);
    await matrix.start();
    stdout.writeln('Matrix aktif');
  }

  Gateway? gatewayForChannel(String channel) {
    for (final g in gateways) {
      if (g.channel == channel) return g;
    }
    return null;
  }

  await rt.startSmartHomeServices(
    messageSender: (channel, sessionKey, text, idempotencyKey) async {
      final target = gatewayForChannel(channel);
      if (target == null) {
        throw StateError('No gateway configured for channel: $channel');
      }
      await target.send(
        OutboundMessage(
          sessionKey: sessionKey,
          text: text,
          idempotencyKey: idempotencyKey,
        ),
      );
    },
  );

  /// Parses `/feedback <slug> up|down` (also 👍/👎, +1/-1) and applies it to
  /// the skill registry. `/feedback up|down` without a slug rates the whole
  /// last turn (C1): skills of that turn get durable metrics and the
  /// self-evolution trajectory ledger re-blends its reward. Returns the
  /// reply text, or null when [m] is not a feedback command.
  Future<String?> maybeHandleFeedbackCommand(InboundMessage m) async {
    final text = m.text.trim();
    if (!text.toLowerCase().startsWith('/feedback')) return null;
    final parts = text.split(RegExp(r'\s+'));
    bool? parseVote(String raw) {
      final up = raw == 'up' || raw == '👍' || raw == '+1' || raw == 'yes';
      final down = raw == 'down' || raw == '👎' || raw == '-1' || raw == 'no';
      if (up) return true;
      if (down) return false;
      return null;
    }

    if (parts.length == 2) {
      final vote = parseVote(parts[1].toLowerCase());
      if (vote == null) {
        return 'Format: /feedback <slug> up|down (atau 👍/👎), '
            'atau /feedback up|down untuk turn terakhir.';
      }
      final skills = await rt.applyTurnFeedback(
        sessionId: m.sessionKey,
        positive: vote,
        actor: 'chat:${m.channel}',
      );
      final skillNote = skills.isEmpty
          ? 'tidak ada skill pada turn terakhir'
          : 'skill: ${skills.join(", ")}';
      return 'Feedback ${vote ? '👍' : '👎'} untuk turn terakhir dicatat '
          '($skillNote).';
    }
    if (parts.length < 3) {
      return 'Format: /feedback <slug> up|down (atau 👍/👎)';
    }
    final slug = parts[1];
    final raw = parts[2].toLowerCase();
    final positive = parseVote(raw);
    final negative = positive != null;
    if (!negative) {
      return 'Nilai feedback tidak dikenal: "$raw". Gunakan up|down.';
    }
    final skill = rt.skills.get(slug);
    if (skill == null) return 'Skill "$slug" tidak dikenal.';
    if (skill.status == SkillStatus.draft ||
        skill.status == SkillStatus.retired) {
      return 'Skill "$slug" berstatus ${skill.status.name}; '
          'feedback hanya berlaku untuk skill aktif.';
    }
    rt.skills.applyFeedback(slug, positive: positive);
    return 'Feedback ${positive ? '👍' : '👎'} untuk skill "$slug" dicatat.';
  }

  Future<void> handleMessage(
    InboundMessage m, {
    Gateway? replyVia,
    void Function(String toolName)? onToolStart,
    void Function(ToolCall call)? onToolCallStart,
    void Function(ToolCallTrace trace)? onToolTrace,
    void Function(String delta)? onTextDelta,
    void Function({
      required int tokensUsed,
      required int promptTokens,
      required int completionTokens,
    })?
    onTurnUsage,
  }) async {
    if (!rateLimiter.allow(m.userKey)) {
      await replyVia?.send(
        OutboundMessage(
          sessionKey: m.sessionKey,
          text: 'Rate limit — coba lagi nanti.',
        ),
      );
      return;
    }

    // Bot Mode runs before any approval prompt or live message is created,
    // so a dropped group message leaves no side effect on the platform.
    // Dispatch = ikat sesi ke bot yang di-mention (semantik `/bot use`);
    // persona + model bot kemudian disuntik otomatis oleh funnel chat.
    final botRoute = botRouter.route(
      text: m.text,
      isGroup: BotModeGate.isGroup(m),
    );
    if (botRoute.drops) {
      return;
    }
    if (botRoute.dispatches) {
      await rt.botStore.bind(m.sessionKey, botRoute.target!.id);
    }

    Future<bool> Function(ToolCall call, Session session, String approvalId)?
    confirm;
    if (tg != null && m.channel == 'telegram') {
      confirm = (call, sess, approvalId) => tg!.requestConfirm(
        sessionKey: m.sessionKey,
        requesterKey: m.userKey,
        prompt:
            'Izinkan *${call.name}*?\n`${call.args}`\n'
            'ID approval: `$approvalId` '
            '(bisa juga disetujui dari web/Flutter atau `tiko approve`)',
      );
    } else if (m.channel == 'cli' && stdin.hasTerminal) {
      confirm = (call, sess, approvalId) async {
        stdout.writeln(
          'Confirm ${call.name}? args=${call.args} id=$approvalId [y/N]',
        );
        final line = stdin.readLineSync()?.trim().toLowerCase();
        return line == 'y' || line == 'yes';
      };
    } else if (m.channel != 'http' && m.channel != 'web') {
      // Channels without an approval UI fail closed. HTTP/Flutter deliberately
      // use the shared ApprovalBroker through /v1/approvals.
      confirm = (call, sess, approvalId) async => false;
    }

    final gw = replyVia ?? gatewayForChannel(m.channel);
    final replyMeta = m.channel == 'line'
        ? <String, Object?>{
            if (m.meta['reply_token'] != null)
              'reply_token': m.meta['reply_token'],
            if (m.meta['to'] != null) 'to': m.meta['to'],
          }
        : const <String, Object?>{};

    // Closed feedback loop: chat users on any channel can rate the skill(s)
    // of the previous turn with `/feedback <slug> up|down` (or 👍/👎).
    final feedbackReply = await maybeHandleFeedbackCommand(m);
    if (feedbackReply != null) {
      await (gw?.send(
            OutboundMessage(sessionKey: m.sessionKey, text: feedbackReply),
          ) ??
          Future.value());
      if (gw == null && m.channel == 'cli') {
        stdout.writeln('assistant> $feedbackReply');
      }
      return;
    }

    // P1-4 progressive streaming: telegram/discord get one live message that
    // is edited in place as deltas arrive; other channels keep the plain
    // send-once path.
    ProgressiveStreamer? streamer;
    if (gw is TelegramGateway) {
      final chatId = m.sessionKey.startsWith('tg:')
          ? m.sessionKey.substring(3)
          : m.sessionKey;
      final live = TelegramLiveMessage(
        token: gw.token,
        chatId: chatId,
        httpClient: gw.httpClient,
      );
      streamer = ProgressiveStreamer(
        create: live.create,
        update: live.update,
        maxLen: 3500,
      );
    } else if (gw is DiscordGateway && gw.botToken != null) {
      final channelId = m.sessionKey.startsWith('discord:')
          ? m.sessionKey.substring('discord:'.length)
          : m.sessionKey;
      final live = DiscordLiveMessage(
        botToken: gw.botToken!,
        channelId: channelId,
      );
      streamer = ProgressiveStreamer(
        create: live.create,
        update: live.update,
        maxLen: 1900,
        minInterval: const Duration(milliseconds: 1200),
      );
    }

    final run = await rt.chatWithStatus(
      m.text,
      sessionId: m.sessionKey,
      channel: m.channel,
      userKey: m.userKey,
      confirm: confirm,
      onTextDelta: onTextDelta ?? streamer?.add,
      onToolStart: onToolStart,
      onToolCallStart: onToolCallStart,
      onToolTrace: onToolTrace,
      attachments: m.attachments,
    );
    final answer = run.text;
    onTurnUsage?.call(
      tokensUsed: run.tokensUsed,
      promptTokens: run.promptTokens,
      completionTokens: run.completionTokens,
    );

    if (streamer != null && gw != null) {
      final ids = await streamer.finish(answer);
      if (ids.isEmpty) {
        // Live edits never landed (network/platform): fall back to plain send.
        await gw.send(
          OutboundMessage(
            sessionKey: m.sessionKey,
            text: answer,
            meta: replyMeta,
          ),
        );
      }
    } else if (gw != null) {
      await gw.send(
        OutboundMessage(
          sessionKey: m.sessionKey,
          text: answer,
          meta: replyMeta,
        ),
      );
    } else if (m.channel == 'cli') {
      stdout.writeln('assistant> $answer');
    } else {
      // Scheduler/job without matching gateway: log only (F-14 fixed)
      stdout.writeln('[${m.channel}] $answer');
    }
    rt.events.emit('message.done', {
      'session': m.sessionKey,
      'channel': m.channel,
    });
  }

  // Output job mengalir lewat antrean delivery durabel milik runtime:
  // scheduler me-retry kegagalan gateway dengan backoff dan hanya meng-ack
  // run setelah gateway tujuan menerima pesan. Channel tanpa gateway yang
  // cocok tetap menyimpan hasil di sesi (ack lokal — tidak pernah
  // dikirim silang ke gateway lain).
  rt.startScheduler(
    deliver: (job, runId, sessionKey, text) async {
      final target = gatewayForChannel(job.channel);
      if (target == null) {
        stdout.writeln(
          '[scheduler:${job.id}] no gateway for "${job.channel}"; '
          'result kept in session $sessionKey',
        );
        return;
      }
      // Idempotency key deterministik (jobId+runId): gateway yang platformnya
      // mendukung dedup (Matrix txnId, SMTP Message-ID) dapat mengenali
      // kirim ulang at-least-once dan tidak menggandakan pesan.
      await target.send(
        OutboundMessage(
          sessionKey: sessionKey,
          text: text,
          idempotencyKey: deliveryIdempotencyKey(job.id, runId),
        ),
      );
    },
  );
  stdout.writeln(
    'Scheduler aktif (dikelola TikoRuntime; delivery ack + retry)',
  );
  // Auto-backup harian (GUI-P4 lanjutan): snapshot config + data pengguna
  // dengan retensi. Opt-out via TIKO_BACKUP_AUTO=false; interval/keep via
  // TIKO_BACKUP_INTERVAL_HOURS / TIKO_BACKUP_KEEP.
  if (Platform.environment['TIKO_BACKUP_AUTO'] != 'false') {
    startAutoBackup(
      rt.dataDir,
      rt.configFilePath,
      intervalHours:
          int.tryParse(
            Platform.environment['TIKO_BACKUP_INTERVAL_HOURS'] ?? '',
          ) ??
          24,
      keep: int.tryParse(Platform.environment['TIKO_BACKUP_KEEP'] ?? '') ?? 7,
    );
    stdout.writeln('Auto-backup aktif (snapshot harian, retensi 7)');
  }
  // Fase 44 (proactive check-ins): tick deterministik tiap menit bila
  // config `proactive_checkins:` enabled; delivery pesan lewat gateway
  // channel tujuan dari event `checkin.proposed` (content-free + template).
  final checkinEngine = rt.proactiveCheckins;
  if (checkinEngine != null) {
    Timer.periodic(const Duration(minutes: 1), (_) {
      unawaited(() async {
        try {
          await checkinEngine.tick();
        } catch (_) {
          // never-raises di engine; jaring pengaman terakhir.
        }
      }());
    });
    rt.events.stream.listen((event) {
      if (event.type != 'checkin.proposed') return;
      final channel = '${event.data['channel'] ?? ''}';
      final sessionKey = '${event.data['session_id'] ?? ''}';
      final message = '${event.data['message'] ?? ''}';
      if (channel.isEmpty || sessionKey.isEmpty || message.isEmpty) return;
      final target = gatewayForChannel(channel);
      if (target == null) return;
      target
          .send(OutboundMessage(sessionKey: sessionKey, text: message))
          .catchError((_) {
            // gagal kirim tidak boleh membunuh daemon.
          });
    });
    stdout.writeln('Proactive check-ins aktif (tick tiap 1 menit)');
  }

  // docs/60 — laporan otonom `report.ready`: log terstruktur ke stdout
  // (selalu, agar operator melihat ringkasan misi) + delivery via gateway
  // channel HANYA bila event membawa `channel` + `session_id` non-kosong.
  // Jangan pernah membuat session palsu: event tanpa session_id tetap
  // di-log, tidak dikirim (jujur — delivery bergantung pada sumber event).
  rt.events.stream.listen((event) {
    if (event.type != 'report.ready') return;
    final source = '${event.data['source'] ?? ''}';
    final title = '${event.data['title'] ?? event.data['card_id'] ?? ''}';
    final success = event.data['success'] == true;
    final summary = '${event.data['summary'] ?? ''}';
    stdout.writeln(
      '[report.ready] source=$source success=$success title=$title '
      'summary=${summary.length > 200 ? '${summary.substring(0, 200)}…' : summary}',
    );
    final channel = '${event.data['channel'] ?? ''}';
    final sessionKey = '${event.data['session_id'] ?? ''}';
    if (channel.isEmpty || sessionKey.isEmpty) return;
    final target = gatewayForChannel(channel);
    if (target == null) return;
    final message = success
        ? '✅ Misi selesai: $title\n$summary'
        : '⚠️ Misi gagal: $title\n$summary';
    target
        .send(OutboundMessage(sessionKey: sessionKey, text: message))
        .catchError((_) {
          // gagal kirim tidak boleh membunuh daemon.
        });
  });

  // Webhook inbound universal (docs/05 §3c): konfigurasi per-endpoint di
  // $dataDir/webhooks_in.json; aktif tanpa gateway platform sekalipun.
  final customWebhooks = CustomWebhookRegistry(
    path: '${rt.dataDir}/webhooks_in.json',
    onMessage: (m) => handleMessage(m),
    jobTrigger: (id) async {
      final job = rt.jobs.runNow(id);
      if (job == null) return false;
      await rt.jobs.save();
      return true;
    },
    emit: rt.events.emit,
  );
  final customWebhookConfigs = customWebhooks.load(
    onIssue: (issue) => stdout.writeln(issue),
  );

  // Adapter webhook GitHub (docs/05 §3d): aktif via env
  // GITHUB_WEBHOOK_SECRET (>= 16 karakter) — delivery diverifikasi HMAC,
  // payload dipetakan ke pesan sesi 'github' + event github.webhook.*.
  GitHubWebhookAdapter? githubAdapter;
  final ghWebhookSecret =
      Platform.environment['GITHUB_WEBHOOK_SECRET']?.trim() ?? '';
  if (ghWebhookSecret.length >= 16) {
    githubAdapter = GitHubWebhookAdapter(
      secret: ghWebhookSecret,
      onMessage: (m) => handleMessage(m),
      emit: rt.events.emit,
    );
    stdout.writeln('Webhook GitHub aktif (/webhooks/github)');
  }

  // Watchlist feed (GUI-P0 Integrations): persist di $dataDir/feeds_watch.json;
  // check-now dieksekusi via FeedCheckTool dengan workspace runtime (state
  // dedupe `.feed_state/` sama dengan saat tool dipanggil agent).
  final feedWatchlist = FeedWatchlistRegistry(
    path: defaultFeedWatchlistPath(rt.dataDir),
  );
  Future<Map<String, dynamic>> feedCheckById(String id) async {
    final entry = feedWatchlist.list().where((e) => e.id == id).toList();
    if (entry.isEmpty) {
      throw ApiRequestException(404, 'not_found', 'feed tidak ditemukan');
    }
    final tool = FeedCheckTool();
    final result = await tool.run(
      {'url': entry.single.url},
      ToolContext(
        session: Session(id: 'feeds', channel: 'api', userKey: 'system'),
        workspacePath: rt.workspace,
      ),
    );
    return {
      'status': result.isError ? 'error' : 'ok',
      'content': result.content,
    };
  }

  String maskedSecretTail(String secret) {
    if (secret.length <= 4) return '****';
    return '****${secret.substring(secret.length - 4)}';
  }

  final webhooks =
      (wa != null ||
          slackGw != null ||
          lineGw != null ||
          customWebhookConfigs.isNotEmpty ||
          githubAdapter != null)
      ? WebhookEndpoint(
          whatsapp: wa,
          whatsappAppSecret: waAppSecret,
          slack: slackGw,
          slackSigningSecret: slackSigningSecret,
          line: lineGw,
          lineChannelSecret: lineChannelSecret,
          custom: customWebhookConfigs.isNotEmpty ? customWebhooks : null,
          github: githubAdapter,
          onMessage: (m) => handleMessage(m),
        )
      : null;

  // Agent manager (P2-05): shared kanban board and audit logs. A second
  // KanbanBoard instance is safe: every mutation is guarded by the same
  // CrossProcessLock as the tool instance.
  final tasksBoard = KanbanBoard('${rt.dataDir}/kanban.json');
  final logsDirectory = Directory(rt.audit.directory);
  if (useApi) {
    // apiToken was validated and persisted before any background service ran.
    final token = apiToken!;
    // Training pipeline (T0–T5, docs/21): consent ledger + builder + inducer
    // + unlearning untuk endpoint /v1/training*. Gate fail-closed tetap di
    // runtime (training_data.enabled + consent scope) — endpoint hanya pintu.
    final trainingConsent = TrainingConsentLedger(
      path: '${rt.dataDir}/training_consent.json',
    );
    await trainingConsent.load();
    String trainingTrajectoryDir() => '${rt.dataDir}/trajectories';

    Future<Map<String, dynamic>> trainingBuild(
      Map<String, dynamic> body,
    ) async {
      final outPath = body['out']?.toString().trim() ?? '';
      if (outPath.isEmpty) {
        throw ArgumentError('field "out" wajib diisi (file .jsonl)');
      }
      final fmt =
          body['format']?.toString().trim() ?? rt.config.trainingData.format;
      var minQuality = rt.config.trainingData.minQuality;
      final minQualityRaw = (body['min_quality'] as num?)?.toInt();
      if (minQualityRaw != null) {
        if (minQualityRaw < 0 || minQualityRaw > 100) {
          throw ArgumentError('min_quality harus 0..100');
        }
        minQuality = minQualityRaw;
      }
      final files = [
        for (final f in (body['files'] as List? ?? const [])) f.toString(),
      ];
      final result = await TrainingDatasetBuilder(
        trajectoryDir: trainingTrajectoryDir(),
        outPath: outPath,
        consent: trainingConsent,
        configEnabled: rt.config.trainingData.enabled,
        format: fmt,
        minQuality: minQuality,
        includeFailures:
            body['include_failures'] == true ||
            rt.config.trainingData.includeFailures,
        memoryFactsPath: body['include_memory'] == true
            ? '${rt.dataDir}/facts.json'
            : null,
        includeMemory: body['include_memory'] == true,
        filePaths: files,
        sensitive: body['sensitive'] == true,
      ).build();
      return result.toJson();
    }

    Future<Map<String, dynamic>> trainingInduce(
      Map<String, dynamic> body,
    ) async {
      final outPath = body['out']?.toString().trim() ?? '';
      if (outPath.isEmpty) {
        throw ArgumentError('field "out" wajib diisi (file .jsonl)');
      }
      final inducer = WorkflowInducer(
        trajectoryDir: trainingTrajectoryDir(),
        consent: trainingConsent,
        configEnabled: rt.config.trainingData.enabled,
        minOccurrences: (body['min_occurrences'] as num?)?.toInt() ?? 3,
        maxCandidates: (body['max_candidates'] as num?)?.toInt() ?? 20,
      );
      final result = await inducer.induce();
      final candidates = result['candidates'] as List<dynamic>;
      final sink = File(outPath).openWrite(mode: FileMode.write);
      for (final c in candidates) {
        sink.writeln(jsonEncode(c));
      }
      await sink.flush();
      await sink.close();
      final skillDir = body['emit_skill_md']?.toString().trim() ?? '';
      final skillsWritten = skillDir.isEmpty
          ? 0
          : inducer.emitSkillDrafts(skillDir, candidates);
      return {
        ...result,
        'out': outPath,
        'skill_drafts_written': skillsWritten,
        if (skillDir.isNotEmpty) 'skill_drafts_dir': skillDir,
      };
    }

    // Typed GenUI actions (GUI-P0-04): spesifikasi yang dirender agen
    // didaftarkan per sesi sehingga POST /v1/ui/actions bisa memvalidasi
    // ownership, expiry, single-use, dan nilai form sebelum diteruskan.
    final uiActions = GenUiActionRegistry();

    /// Fase E (A2UI): daftarkan surface yang dirender agen dari balasan
    /// chat agar state tersimpan, event `surface.*` dipancarkan, dan aksi
    /// tombol bisa divalidasi (anti-replay) di POST /v1/ui/actions.
    void ingestA2uiSurfaces(String sessionKey, String reply) {
      for (final block in extractA2uiBlocks(reply)) {
        try {
          rt.a2ui.ingest(sessionKey, block.messages);
        } on FormatException {
          // event surface.rejected sudah dipancarkan bridge; balasan chat
          // tetap terkirim tanpa mengunci turn (fail-closed).
        }
      }
    }

    Future<String> httpMessage(InboundMessage m) async {
      final c = Completer<String>();
      await handleMessage(m, replyVia: _CollectGateway(c));
      String reply;
      try {
        reply = await c.future.timeout(const Duration(seconds: 180));
      } catch (_) {
        return '(timeout)';
      }
      for (final block in extractGenUiBlocks(reply)) {
        uiActions.register(m.sessionKey, block.spec);
      }
      ingestA2uiSurfaces(m.sessionKey, reply);
      return reply;
    }

    /// C4 Chat-UX: jalur WS dengan frame progress live — status mulai/selesai
    /// turn, nama tool yang mulai dieksekusi, dan per-tool selesai (durasi
    /// nyata, args tersanitasi runtime; hanya `path` yang diteruskan untuk
    /// kartu file). Socket ditutup gateway setelah `done` seperti biasa.
    Future<String> wsMessage(
      InboundMessage m,
      void Function(Map<String, dynamic> frame) progress,
    ) async {
      progress({
        'type': 'chat.status',
        'state': 'running',
        'session': m.sessionKey,
      });
      final c = Completer<String>();
      await handleMessage(
        m,
        replyVia: _CollectGateway(c),
        onToolCallStart: (call) => progress({
          'type': 'chat.toolStart',
          'call_id': call.id,
          'name': call.name,
          if (call.args['path'] is String) 'path': call.args['path'],
          if (call.args['src'] is String) 'src': call.args['src'],
          if (call.args['dest'] is String) 'dest': call.args['dest'],
        }),
        onTextDelta: (d) =>
            progress(<String, dynamic>{'type': 'chat.delta', 'text': d}),
        onToolTrace: (t) => progress({
          'type': 'chat.tool',
          'call_id': t.callId,
          'name': t.name,
          'is_error': t.isError,
          'duration_ms': t.durationMs,
          if (t.args['path'] is String) 'path': t.args['path'],
          if (t.args['src'] is String) 'src': t.args['src'],
          if (t.args['dest'] is String) 'dest': t.args['dest'],
          // docs/115: ekor output tersanitasi (fail-open untuk daemon lama
          // sebaliknya — UI lama mengabaikan field ini).
          if (t.outputTail != null) 'output_tail': t.outputTail,
        }),
        onTurnUsage:
            ({
              required int tokensUsed,
              required int promptTokens,
              required int completionTokens,
            }) => progress({
              'type': 'chat.usage',
              'tokens': tokensUsed,
              if (promptTokens > 0) 'prompt': promptTokens,
              if (completionTokens > 0) 'completion': completionTokens,
            }),
      );
      String reply;
      try {
        reply = await c.future.timeout(const Duration(seconds: 180));
      } catch (_) {
        reply = '(timeout)';
      }
      for (final block in extractGenUiBlocks(reply)) {
        uiActions.register(m.sessionKey, block.spec);
      }
      ingestA2uiSurfaces(m.sessionKey, reply);
      progress({
        'type': 'chat.status',
        'state': 'done',
        'session': m.sessionKey,
      });
      return reply;
    }

    final webRootDir = _findWebRoot();
    // docs/82 — bootstrap CA lokal + sertifikat leaf (api.tls opt-in,
    // HTTP fallback hanya boleh aktif bila mTLS tidak diwajibkan.
    LocalCaManager? tlsManager;
    if (rt.config.apiTls) {
      tlsManager = await _setupTlsIfNeeded(rt);
    }
    if (rt.config.apiMtls && tlsManager == null) {
      stderr.writeln(
          'error: api.mtls=true tetapi api.tls non-aktif/gagal bootstrap; '
          'listener HTTP biasa ditolak (fail-closed).');
    }
    try {
      api = HttpApiServer(
        authToken: token,
        apiKeys: parseApiKeysSpec(Platform.environment['TIKO_API_KEYS'] ?? ''),
        apiClientIds: parseApiClientIds(
            Platform.environment['TIKO_API_KEYS'] ?? ''),
        host: Platform.environment['API_HOST'] ?? rt.config.apiHost,
        port: port,
        allowedHosts: [
          ...rt.config.apiAllowedHosts,
          ...?_envAllowedHosts(),
        ],
        uiCookieLan: rt.config.apiUiCookieLan,
        securityContext: tlsManager
            ?.buildSecurityContext(trustClientCerts: rt.config.apiMtls),
        tlsPort: tlsManager != null ? rt.config.apiTlsPort : 0,
        requireMtls: rt.config.apiMtls,
        caCertProvider: tlsManager == null
            ? null
            : () async => tlsManager!.caCertPem(),
        tlsTrustInstaller: tlsManager == null
            ? null
            : () => _installTrustedCa(_tlsCaDir(rt)),
        tlsStatusProvider: tlsManager == null
            ? null
            : () => tlsManager!.status(
                  tlsEnabled: true,
                  tlsPort: rt.config.apiTlsPort,
                  clientCertsEnabled: rt.config.apiClientCerts,
                  hostname: rt.config.apiMdnsHostname,
                ),
        mobileConfigProvider: tlsManager == null
            ? null
            : () async => tlsManager!.iosMobileconfig(),
        clientCertsLister: (tlsManager == null || !rt.config.apiClientCerts)
            ? null
            : () => tlsManager!.listClientCerts(),
        clientCertIssuer: (tlsManager == null || !rt.config.apiClientCerts)
            ? null
            : (body) => _issueClientCert(tlsManager!, body),
        clientMobileConfigProvider:
            (tlsManager == null || !rt.config.apiClientCerts)
                ? null
                : (body) async {
                    final deviceId =
                        (body['device_id'] as String?)?.trim() ?? '';
                    final password = body['password'] is String
                        ? body['password'] as String
                        : '';
                    final days = body['days'] is int &&
                            (body['days'] as int) >= 1 &&
                            (body['days'] as int) <= 3650
                        ? body['days'] as int
                        : 365;
                    return tlsManager!.clientMobileconfig(
                      deviceId: deviceId,
                      days: days,
                      p12Password: password,
                    );
                  },
        deviceChallengeIssuer: (tlsManager == null || !rt.config.apiClientCerts)
            ? null
            : (deviceId) => tlsManager!.issueChallenge(deviceId: deviceId),
        deviceAuthVerifier: (tlsManager == null || !rt.config.apiClientCerts)
            ? null
            : (deviceId, nonce, signature) => tlsManager!.verifyProof(
                  deviceId: deviceId,
                  nonce: nonce,
                  signatureBase64: signature,
                ),
        webhookEndpoint: webhooks,
        webRoot: webRootDir,
        onMessage: httpMessage,
        onMessageWithProgress: wsMessage,
        onCancelTurn: (sessionKey) async => rt.cancelTurn(sessionKey),
        surfacesProvider: (sessionKey) async => rt.a2ui.list(sessionKey),
        surfaceGetter: (id) async => rt.a2ui.get(id),
        surfaceCreator: (body) => rt.a2ui.create(body),
        surfaceDeleter: (id) => rt.a2ui.delete(id),
        uiActionHandler: (sessionKey, actionId, values, {surfaceId}) async {
          final openUrl = actionId == 'open_url'
              ? values['url']?.toString() ?? ''
              : null;
          if (openUrl != null &&
              !A2uiOpenUrlPolicy(
                allow: rt.config.a2uiOpenUrlAllow,
              ).allows(openUrl)) {
            throw const GenUiActionRejected(
              'url tidak diizinkan oleh allowlist a2ui.open_url_allow',
            );
          }
          if (surfaceId != null && actionId == 'a2ui_input') {
            // Update input form (Fase E6): tulis balik @path ke data model
            // surface + teruskan aksi onChanged (bila komponen membawanya)
            // ke percakapan. Repeatable — tidak memakai hak sekali-pakai.
            final componentId = values['componentId']?.toString() ?? '';
            if (componentId.isEmpty || componentId.length > 64) {
              throw const GenUiActionRejected('componentId tidak valid');
            }
            try {
              final result = rt.a2ui.applyInput(
                sessionKey,
                surfaceId,
                componentId,
                values['value'],
              );
              if (result.action == null) {
                return {'ok': true, 'text': 'Isian form tersimpan ke surface.'};
              }
              final text =
                  '/surface $surfaceId ${result.action} ${jsonEncode({'value': values['value']})}';
              final answer = await httpMessage(
                InboundMessage(
                  channel: 'http',
                  userKey: 'ui-action',
                  sessionKey: sessionKey,
                  text: text,
                ),
              );
              return {'ok': true, 'text': answer};
            } on FormatException catch (e) {
              throw GenUiActionRejected(e.message);
            }
          }
          if (surfaceId != null) {
            // Aksi dari surface A2UI: validasi ownership + anti-replay via
            // surface bridge; gagal → GenUiActionRejected (400 di gateway).
            if (!rt.a2ui.consumeAction(sessionKey, surfaceId, actionId)) {
              throw const GenUiActionRejected(
                'aksi surface tidak dikenal untuk sesi ini (tidak pernah '
                'dirender, sudah dipakai, atau surface sudah dihapus)',
              );
            }
            if (openUrl != null) {
              rt.events.emit('ui.open_url', {
                'session_key': sessionKey,
                'surface_id': surfaceId,
                'url': openUrl,
              });
              return {
                'ok': true,
                'open_url': openUrl,
                'text': 'Link dibuka: $openUrl',
              };
            }
            final text = values.isEmpty
                ? '/surface $surfaceId $actionId'
                : '/surface $surfaceId $actionId ${jsonEncode(values)}';
            final answer = await httpMessage(
              InboundMessage(
                channel: 'http',
                userKey: 'ui-action',
                sessionKey: sessionKey,
                text: text,
              ),
            );
            return {'ok': true, 'text': answer};
          }
          uiActions.validateAndConsume(sessionKey, actionId, values);
          final text = values.isEmpty
              ? '/ui $actionId'
              : '/ui $actionId ${jsonEncode(values)}';
          final answer = await httpMessage(
            InboundMessage(
              channel: 'http',
              userKey: 'ui-action',
              sessionKey: sessionKey,
              text: text,
            ),
          );
          return {'ok': true, 'text': answer};
        },
        listSessions: () async {
          final list = await rt.sessions.list();
          return list
              .map(
                (s) => {
                  'id': s.id,
                  'channel': s.channel,
                  'title': s.title,
                  'updated_at': s.updatedAt.toIso8601String(),
                  'turns': s.turns,
                  if (s.createdAt != null)
                    'created_at': s.createdAt!.toIso8601String(),
                  if (s.provider != null) 'provider': s.provider,
                  if (s.model != null) 'model': s.model,
                  'pinned': s.pinned,
                  'archived': s.archived,
                  'last_failed': s.lastFailed,
                },
              )
              .toList();
        },
        sessionSearch: (query, {required int limit}) async {
          final hits = await rt.sessions.searchSessions(query, limit: limit);
          return [for (final h in hits) h.toJson()];
        },
        sessionMessages: (id, {required int limit, required int offset}) async {
          // recent(limit + offset) returns the most recent window oldest
          // first; dropping the last `offset` messages yields the page that
          // ends `offset` messages before the newest one.
          final window = await rt.sessions.recent(
            id,
            limit: ((limit + offset).clamp(1, 400)).toInt(),
          );
          if (offset >= window.length) return <Map<String, dynamic>>[];
          final ending = window.sublist(0, window.length - offset);
          final start = ending.length > limit ? ending.length - limit : 0;
          return [
            for (final m in ending.sublist(start))
              {'role': m.role, 'content': m.content},
          ];
        },
        deleteSession: (id) => rt.sessions.delete(id),
        renameSession: (id, title) => rt.sessions.rename(id, title),
        updateSession: (id, {title, pinned, archived}) async {
          var ok = true;
          if (pinned != null) {
            ok &= await rt.sessions.setPinned(id, pinned);
          }
          if (archived != null) {
            ok &= await rt.sessions.setArchived(id, archived);
          }
          if (title != null && title.trim().isNotEmpty) {
            ok &= await rt.sessions.rename(id, title.trim());
          }
          return ok;
        },
        deleteSessions: (ids) => rt.sessions.deleteMany(ids),
        // F5 (docs/36): fork sesi lewat runtime — opsional membuat worktree
        // git tertaut (config `agent.session_fork_worktree`) + event
        // `session.forked`. Return null bila sesi sumber tidak ada.
        duplicateSession: (id) async => await rt.forkSession(id),
        exportSession: (id, format) async {
          final session = await rt.sessions.get(id);
          if (session == null) return null;
          final messages = await rt.sessions.recent(id, limit: 400);
          final title = session.title ?? id;
          final exported = switch (format) {
            'json' => jsonEncode({
              'session_id': id,
              'title': title,
              'channel': session.channel,
              'provider': session.provider,
              'model': session.model,
              'exported_at': DateTime.now().toUtc().toIso8601String(),
              'messages': [
                for (final m in messages)
                  {'role': m.role, 'content': m.content},
              ],
            }),
            'txt' => [
              title,
              '=' * title.length,
              for (final m in messages) '[${m.role}]\n${m.content}\n',
            ].join('\n'),
            _ => [
              '# $title',
              '',
              for (final m in messages)
                '## ${m.role == 'user' ? 'User' : 'Assistant'}\n\n${m.content}\n',
            ].join('\n'),
          };
          return {'content': exported, 'format': format};
        },
        listMemories: () => rt.listMemories(),
        deleteMemory: (id) => rt.deleteMemory(id),
        reviewMemory: (id, {required approve}) =>
            rt.reviewMemory(id, approve ? 'approve' : 'reject'),
        editMemory: (id, {required text, ownerKey}) =>
            rt.editMemory(id, text: text, ownerKey: ownerKey),
        doctorProvider: () async {
          final ownLock = await lock.read();
          final checks = await rt.doctor(
            probe: false,
            apiPort: port,
            lock: ownLock,
          );
          return checks.map((c) => c.toJson()).toList();
        },
        eventsProvider: () => rt.events.recent(),
        eventStream: rt.events.stream.map((event) => event.toJson()),
        listApprovals: () async =>
            (await rt.approvals.all()).map((a) => a.toJson()).toList(),
        decideApproval: (id, allow, {actor}) async {
          final r = await rt.decideApproval(
            id,
            approve: allow,
            actor: actor ?? 'api',
          );
          return r != null;
        },
        // P2 plan gate (docs/26 §P2): daftar + keputusan rencana oleh user.
        listPlans: (sessionId) async => [
          for (final plan in rt.planGate.list(sessionId: sessionId))
            plan.toJson(),
        ],
        decidePlan: (id, allow, {actor, reason}) async {
          final r = rt.planGate.decide(
            id,
            approve: allow,
            actor: actor ?? 'api',
            reason: reason,
          );
          return r == null
              ? null
              : {
                  ...r.toJson(),
                  'decision_reason': r.decisionReason,
                };
        },
        onShutdown: () async {
          if (!shutdownSignal.isCompleted) shutdownSignal.complete();
        },
        skillApi: RuntimeSkillApi(rt),
        tasksProvider: () async =>
            (await tasksBoard.list()).map((t) => t.toJson()).toList(),
        taskMutator: (action, id, body) async {
          if (action == 'add') {
            final task = await tasksBoard.add(
              (body['title'] as String).trim(),
              createdBy: (body['created_by'] as String?) ?? 'gui',
            );
            return task.toJson();
          }
          if (id == null) return null;
          switch (action) {
            case 'claim':
              final task = await tasksBoard.claim(
                id,
                claimer: (body['claimer'] as String?) ?? 'gui',
              );
              return task?.toJson();
            case 'complete':
              final task = await tasksBoard.complete(
                id,
                result: (body['result'] as String?) ?? '',
              );
              return task?.toJson();
            case 'fail':
              final task = await tasksBoard.fail(
                id,
                result: (body['result'] as String?) ?? '',
              );
              return task?.toJson();
            case 'delete':
              return {'deleted': await tasksBoard.delete(id)};
          }
          return null;
        },
        researchRunsProvider: () async => [
          for (final r in rt.researchRunStore.runs) r.toJson(),
        ],
        researchRunGetter: (runId) async {
          final record = rt.researchRunStore.get(runId);
          if (record == null) return null;
          final report = await rt.researchRunStore.readReport(
            record.reportName,
          );
          return {'run': record.toJson(), 'report': report};
        },
        researchStarter: (body) => rt
            .runResearch(
              question: (body['question'] as String).trim(),
              maxConcurrency: (body['max_concurrency'] as int?) ?? 3,
            )
            .then((r) => r.toJson()),
        logsProvider: () async {
          if (!await logsDirectory.exists()) return <Map<String, dynamic>>[];
          final files = <File>[];
          await for (final entity in logsDirectory.list()) {
            if (entity is File &&
                _baseName(entity.path).startsWith('audit-') &&
                entity.path.endsWith('.jsonl')) {
              files.add(entity);
            }
          }
          files.sort((a, b) => b.path.compareTo(a.path));
          return [
            for (final f in files)
              {'name': _baseName(f.path), 'bytes': await f.length()},
          ];
        },
        logContentProvider: (name) async {
          if (!name.startsWith('audit-') || !name.endsWith('.jsonl')) {
            return null;
          }
          final file = File('${logsDirectory.path}/$name');
          if (!await file.exists()) return null;
          const maxBytes = 64 * 1024;
          final length = await file.length();
          final start = length > maxBytes ? length - maxBytes : 0;
          final raf = await file.open();
          try {
            await raf.setPosition(start);
            var content = utf8.decode(
              await raf.read(maxBytes),
              allowMalformed: true,
            );
            if (start > 0) {
              final nl = content.indexOf('\n');
              if (nl >= 0) content = content.substring(nl + 1);
            }
            return {
              'name': name,
              'bytes': length,
              'truncated': start > 0,
              'content': content,
            };
          } finally {
            await raf.close();
          }
        },
        listBots: () async =>
            rt.botStore.list().map((b) => b.toJson()).toList(),
        getBot: (id) async => rt.botStore.get(id)?.toJson(),
        createBot: (body) async {
          final id = body['id'] as String;
          if (rt.botStore.get(id) != null) {
            throw ApiRequestException(409, 'conflict', 'bot "$id" sudah ada');
          }
          final profile = await rt.botStore.create(
            id: id,
            name: (body['name'] as String).trim(),
            persona: (body['persona'] as String?) ?? '',
            model: body['model'] as String?,
            greeting: (body['greeting'] as String?) ?? '',
            owner: (body['owner'] as String?)?.trim() ?? '',
          );
          final allowlist = (body['tool_allowlist'] as List?)
              ?.cast<String>()
              .toList();
          final paused = body['paused'] as bool?;
          final creditLimit = (body['daily_credit_limit_usd'] as num?)
              ?.toDouble();
          if ((allowlist == null || allowlist.isEmpty) &&
              paused != true &&
              creditLimit == null) {
            return profile.toJson();
          }
          final updated = await rt.botStore.update(
            id,
            (b) => b.copyWith(
              toolAllowlist: allowlist,
              paused: paused ?? false,
              dailyCreditLimitUsd: creditLimit ?? 0,
            ),
          );
          return updated.toJson();
        },
        updateBot: (id, body) async {
          final current = rt.botStore.get(id);
          if (current == null) return null;
          final updated = current.copyWith(
            name: (body['name'] as String?)?.trim(),
            persona: body['persona'] as String?,
            model: body['model'] as String?,
            clearModel: body.containsKey('model') && body['model'] == null,
            greeting: body['greeting'] as String?,
            toolAllowlist: (body['tool_allowlist'] as List?)
                ?.cast<String>()
                .toList(),
            owner: (body['owner'] as String?)?.trim(),
            clearOwner:
                body.containsKey('owner') &&
                (body['owner'] as String?)?.trim().isEmpty == true,
            sharedWith: (body['shared_with'] as List?)?.cast<String>(),
            clearSharedWith:
                body.containsKey('shared_with') &&
                (body['shared_with'] as List?)?.isEmpty == true,
            paused: body['paused'] as bool?,
            dailyCreditLimitUsd: (body['daily_credit_limit_usd'] as num?)
                ?.toDouble(),
            clearDailyCreditLimitUsd:
                body.containsKey('daily_credit_limit_usd') &&
                (body['daily_credit_limit_usd'] as num?) == 0,
          );
          final saved = await rt.botStore.update(id, (_) => updated);
          return saved.toJson();
        },
        deleteBot: (id) async {
          if (rt.botStore.get(id) == null) return false;
          await rt.botStore.delete(id);
          return true;
        },
        listBotBindings: () async => rt.botStore.bindings(),
        bindBot: (botId, sessionId) async {
          if (rt.botStore.get(botId) == null) return false;
          await rt.botStore.bind(sessionId, botId);
          return true;
        },
        unbindBot: (botId, sessionId) async {
          if (rt.botStore.get(botId) == null ||
              rt.botStore.boundBotId(sessionId) != botId) {
            return false;
          }
          await rt.botStore.unbind(sessionId);
          return true;
        },
        missionExecutor: (cardId) async =>
            rt.runMissionExecute(cardId: cardId).then((r) => r.toJson()),
        missionScanner: () async => rt.runMissionScan().then((r) => r.toJson()),
        missionAutopilotSnapshot: () async => rt.missionAutopilotSnapshot(),
        missionAutopilotPause: () async => rt.missionAutopilotPause(),
        missionAutopilotResume: () async => rt.missionAutopilotResume(),
        missionRetentionProvider: () async => {
          'enabled': rt.config.missionRetention.enabled,
          'max_followups_per_source':
              rt.config.missionRetention.maxFollowupsPerSource,
          'cooldown_sec': rt.config.missionRetention.cooldownSec,
          'entries': await rt.missionRetentionEntries(),
        },
        missionRetentionReset: (key) async =>
            rt.missionRetentionReset(key: key),
        swarmSnapshotProvider: () async {
          final file = File('${rt.dataDir}/swarm/snapshot.json');
          if (!file.existsSync()) return null;
          try {
            return jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
          } catch (_) {
            return null;
          }
        },
        teamsProvider: () async => [
          for (final t in rt.botTeamStore.list()) t.toJson(),
        ],
        getTeam: (id) async => rt.botTeamStore.get(id)?.toJson(),
        createTeam: (body) async {
          final id = body['id'] as String;
          if (rt.botTeamStore.get(id) != null) {
            throw ApiRequestException(409, 'conflict', 'team "$id" sudah ada');
          }
          return (await _saveTeam(rt, id, body)).toJson();
        },
        updateTeam: (id, body) async {
          final current = rt.botTeamStore.get(id);
          if (current == null) return null;
          final members = body.containsKey('members')
              ? _parseTeamMembers(body['members'])
              : current.members;
          final name = ((body['name'] as String?) ?? current.name).trim();
          if (name.isEmpty) {
            throw ApiRequestException(
              400,
              'invalid_request',
              'name wajib diisi',
            );
          }
          final doc = BotTeamDoc(
            id: id,
            name: name,
            description:
                (body['description'] as String?) ?? current.description,
            members: members,
          );
          await rt.botTeamStore.save(doc);
          return doc.toJson();
        },
        deleteTeam: (id) => rt.botTeamStore.delete(id),
        teamRunsProvider: () => rt.botTeamStore.listRunReports(),
        teamRunStarter: (body) => rt
            .runBotTeam(
              goal: (body['goal'] as String).trim(),
              teamId: body['team_id'] as String?,
              verifyCommand: body['verify_command'] as String?,
              maxConcurrency: (body['max_concurrency'] as int?) ?? 4,
            )
            .then((r) => r.toJson()),
        teamLiveProvider: () async => rt.swarmControl.snapshot(),
        cancelTeamRun: (runId) async => rt.cancelTeamRun(runId),
        providersProvider: () async {
          final health = rt.providerHealth();
          return {
            'default': rt.defaultProviderId,
            'providers': [
              for (final id in rt.providerIds())
                {
                  'id': id,
                  if (rt.providerById(id) != null)
                    'capabilities': {
                      'tool_calling': rt
                          .providerById(id)!
                          .capabilities
                          .toolCalling,
                      'vision': rt.providerById(id)!.capabilities.vision,
                      'streaming': rt.providerById(id)!.capabilities.streaming,
                      'max_context': rt
                          .providerById(id)!
                          .capabilities
                          .maxContext,
                    },
                  'health': health[id],
                  'model': rt.configuredModelOf(id),
                  'can_pull': rt.canPullModel(id),
                },
            ],
            'tiers': {
              for (final e in rt.config.tierProviders.entries)
                '${e.key}': e.value,
            },
            'session_overrides': rt.sessionModelOverrides(),
            'session_model_choices': rt.sessionModelChoices(),
          };
        },
        providerModels: (providerId) => rt.discoverProviderModels(providerId),
        allProviderModelsProvider: () => rt.discoverAllProviderModels(),
        providerModelPullHandler: (providerId, model) async {
          try {
            return await rt.pullProviderModel(providerId, model);
          } on ArgumentError catch (e) {
            throw ApiRequestException(
              400,
              'invalid_request',
              '${e.message ?? e}',
            );
          } on StateError catch (e) {
            throw ApiRequestException(409, 'conflict', '$e');
          }
        },
        mcpRegistrySearchHandler: (query, limit, name) async {
          final tool = McpRegistrySearchTool();
          final r = await tool.run({
            'query': query,
            'limit': limit,
            if (name != null) 'name': name,
          }, ToolContext(
            session: Session(id: 'mcp-registry', channel: 'gui', userKey: 'local'),
            workspacePath: rt.workspace,
          ));
          return r.isError
              ? throw ApiRequestException(502, 'upstream_error', r.content)
              : jsonDecode(r.content) as Map<String, dynamic>;
        },
        mcpRegistryPreviewHandler: (name, allow, risk, enabled) async {
          final tool = McpRegistryPreviewTool();
          final r = await tool.run({
            'name': name,
            'allow': allow,
            'risk': risk,
            'enabled': enabled,
          }, ToolContext(
            session: Session(id: 'mcp-registry', channel: 'gui', userKey: 'local'),
            workspacePath: rt.workspace,
          ));
          return r.isError
              ? throw ApiRequestException(400, 'invalid_request', r.content)
              : jsonDecode(r.content) as Map<String, dynamic>;
        },
        sessionProviderSetter: (sessionId, arg, model) async {
          if (arg.toLowerCase() == 'default') {
            rt.clearSessionProvider(sessionId);
            return true;
          }
          return rt.setSessionModel(sessionId, arg.toLowerCase(), model);
        },
        voiceTtsProvidersProvider: () async => [
          for (final info in TtsProviderCatalog.providers)
            {
              'id': info.id,
              'label': info.label,
              'kind': info.kind,
              'requires_api_key': info.requiresApiKey,
              if (rt.voiceProvider?.id == info.id) 'active': true,
            },
        ],
        voiceTtsProvider: (text, voice, model) async {
          final tts = rt.voiceProvider;
          if (tts == null) {
            throw ApiRequestException(
              501,
              'not_implemented',
              'voice tidak dikonfigurasi (voice.tts_provider kosong)',
            );
          }
          return tts.synthesize(text, voice: voice, model: model);
        },
        providerConfigProvider: () async =>
            rt.providerConfigManager?.snapshot() ??
            (throw ApiRequestException(
              501,
              'not_implemented',
              'config file tidak tersedia untuk runtime ini',
            )),
        providerConfigWriter: (body) async {
          final manager = rt.providerConfigManager;
          if (manager == null) {
            throw ApiRequestException(
              501,
              'not_implemented',
              'config file tidak tersedia untuk runtime ini',
            );
          }
          try {
            return await manager.upsert(body);
          } on ArgumentError catch (e) {
            throw ApiRequestException(
              400,
              'invalid_request',
              '${e.message ?? e}',
            );
          } on StateError catch (e) {
            throw ApiRequestException(409, 'conflict', '$e');
          }
        },
        providerDefaultWriter: (id) async {
          final manager = rt.providerConfigManager;
          if (manager == null) {
            throw ApiRequestException(
              501,
              'not_implemented',
              'config file tidak tersedia untuk runtime ini',
            );
          }
          try {
            return await manager.setDefault(id);
          } on ArgumentError catch (e) {
            throw ApiRequestException(
              400,
              'invalid_request',
              '${e.message ?? e}',
            );
          } on StateError catch (e) {
            throw ApiRequestException(409, 'conflict', '$e');
          }
        },
        providerRevisionsProvider: () async {
          final manager = rt.providerConfigManager;
          if (manager == null) {
            throw ApiRequestException(
              501,
              'not_implemented',
              'config file tidak tersedia untuk runtime ini',
            );
          }
          return manager.history();
        },
        providerRollbackHandler: (revision) async {
          final manager = rt.providerConfigManager;
          if (manager == null) {
            throw ApiRequestException(
              501,
              'not_implemented',
              'config file tidak tersedia untuk runtime ini',
            );
          }
          try {
            return await manager.rollback(revision);
          } on ArgumentError catch (e) {
            throw ApiRequestException(
              400,
              'invalid_request',
              '${e.message ?? e}',
            );
          } on StateError catch (e) {
            throw ApiRequestException(409, 'conflict', '$e');
          }
        },
        providerConfigDeleter: (id) async {
          final manager = rt.providerConfigManager;
          if (manager == null) {
            throw ApiRequestException(
              501,
              'not_implemented',
              'config file tidak tersedia untuk runtime ini',
            );
          }
          try {
            return await manager.remove(id);
          } on ArgumentError catch (e) {
            throw ApiRequestException(
              400,
              'invalid_request',
              '${e.message ?? e}',
            );
          } on StateError catch (e) {
            throw ApiRequestException(404, 'not_found', '$e');
          }
        },
        providerTestHandler: (body) async {
          final manager = rt.providerConfigManager;
          if (manager == null) {
            throw ApiRequestException(
              501,
              'not_implemented',
              'config file tidak tersedia untuk runtime ini',
            );
          }
          try {
            return await manager.testConnection(body);
          } on ArgumentError catch (e) {
            throw ApiRequestException(
              400,
              'invalid_request',
              '${e.message ?? e}',
            );
          }
        },
        providerPresetsProvider: () async => {
          'presets': rt.providerConfigManager?.presets() ?? const [],
        },
        providerReloadHandler: () => rt.reloadProviderConfig(),
        mcpConfigProvider: () async =>
            rt.mcpConfigManager?.snapshot() ??
            (throw ApiRequestException(
              501,
              'not_implemented',
              'config file tidak tersedia untuk runtime ini',
            )),
        // docs/115: health server MCP read-only (status loader per server).
        mcpHealthProvider: () async => rt.mcpSnapshot(),
        mcpConfigWriter: (body) async {
          final manager = rt.mcpConfigManager;
          if (manager == null) {
            throw ApiRequestException(
              501,
              'not_implemented',
              'config file tidak tersedia untuk runtime ini',
            );
          }
          try {
            return await manager.upsert(body);
          } on ArgumentError catch (e) {
            throw ApiRequestException(
              400,
              'invalid_request',
              '${e.message ?? e}',
            );
          } on StateError catch (e) {
            throw ApiRequestException(409, 'conflict', '$e');
          }
        },
        mcpConfigDeleter: (id) async {
          final manager = rt.mcpConfigManager;
          if (manager == null) {
            throw ApiRequestException(
              501,
              'not_implemented',
              'config file tidak tersedia untuk runtime ini',
            );
          }
          try {
            return await manager.remove(id);
          } on ArgumentError catch (e) {
            throw ApiRequestException(
              400,
              'invalid_request',
              '${e.message ?? e}',
            );
          } on StateError catch (e) {
            throw ApiRequestException(404, 'not_found', '$e');
          }
        },
        mcpEnabledSetter: (id, enabled) async {
          final manager = rt.mcpConfigManager;
          if (manager == null) {
            throw ApiRequestException(
              501,
              'not_implemented',
              'config file tidak tersedia untuk runtime ini',
            );
          }
          try {
            return await manager.setEnabled(id, enabled);
          } on ArgumentError catch (e) {
            throw ApiRequestException(
              400,
              'invalid_request',
              '${e.message ?? e}',
            );
          } on StateError catch (e) {
            throw ApiRequestException(404, 'not_found', '$e');
          }
        },
        toolEnabledSetter: (tool, enabled) async {
          try {
            return await rt.toolOps.setToolDisabled(tool, !enabled);
          } on StateError catch (e) {
            throw ApiRequestException(404, 'not_found', '$e');
          }
        },
        agentConfigProvider: () async {
          final configPath = rt.configFilePath;
          if (configPath == null) {
            throw ApiRequestException(
              501,
              'not_implemented',
              'config file tidak tersedia untuk runtime ini',
            );
          }
          return AgentConfigApi(
            configPath: configPath,
            revisionsDir: '${rt.dataDir}/config_revisions',
          ).snapshot();
        },
        agentConfigWriter: (body) async {
          final configPath = rt.configFilePath;
          if (configPath == null) {
            throw ApiRequestException(
              501,
              'not_implemented',
              'config file tidak tersedia untuk runtime ini',
            );
          }
          final api = AgentConfigApi(
            configPath: configPath,
            revisionsDir: '${rt.dataDir}/config_revisions',
          );
          try {
            final result = await api.patch(body);
            // Fase 56 (Fase D) — subset flag aman langsung aktif di runtime
            // berjalan; sisanya tetap `pending_restart` (all-or-nothing).
            final updates = body['updates'];
            final reload = await rt.reloadAgentConfigFlags(
              updates is Map ? updates.keys.cast<String>() : const <String>[],
            );
            return {
              ...result,
              'applied': reload['applied'],
              if (reload['reason'] != null) 'reason': reload['reason'],
            };
          } on ArgumentError catch (e) {
            throw ApiRequestException(
              400,
              'invalid_request',
              '${e.message ?? e}',
            );
          } on StateError catch (e) {
            throw ApiRequestException(409, 'conflict', '$e');
          }
        },
        pluginProvider: () async {
          final base = rt.pluginSnapshot();
          return {
            'plugins': base['plugins'],
            'events': base['events'],
            'tools': rt.toolOps.toolCatalog(),
            'mcp': rt.mcpSnapshot(),
            'hooks': rt.hookSnapshot(),
            'idle_compaction': rt.idleCompactionSnapshot(),
            'mission_autopilot': rt.missionAutopilotSnapshot(),
          };
        },
        channelsProvider: () async => channelsSnapshot({
          'telegram': tg != null,
          'discord': gatewayForChannel('discord') != null,
          'email': email != null,
          'imap': imap != null,
          'whatsapp': wa != null,
          'slack': slackGw != null,
          'line': lineGw != null,
          'signal': gatewayForChannel('signal') != null,
          'matrix': gatewayForChannel('matrix') != null,
          'openai': openAiServer != null,
          'http': api != null,
        }, rt.dataDir),
        channelEnvSetter: (channel, values) =>
            setChannelEnv(channel, values, rt.dataDir),
        backupExportHandler: () async {
          final configPath = rt.configFilePath;
          if (configPath == null) {
            throw ApiRequestException(
              501,
              'not_implemented',
              'config file tidak tersedia untuk runtime ini',
            );
          }
          return exportBackup(rt.dataDir, configPath);
        },
        backupListProvider: () => listBackups(rt.dataDir),
        backupRestoreHandler: (name, sections) async {
          final configPath = rt.configFilePath;
          if (configPath == null) {
            throw ApiRequestException(
              501,
              'not_implemented',
              'config file tidak tersedia untuk runtime ini',
            );
          }
          return restoreBackup(
            rt.dataDir,
            configPath,
            name,
            sections: sections,
          );
        },
        backupDataExportHandler: () => exportDataBackup(rt.dataDir),
        backupDataRestoreHandler: (name) => restoreDataBackup(rt.dataDir, name),
        backupContentProvider: (name) => backupContent(rt.dataDir, name),
        estopProvider: () async => {
          'engaged': rt.estop.isEngaged(),
          ...?rt.estop.readPayload(),
        },
        estopSetter: (engaged, reason) async {
          if (engaged) {
            rt.estop.engage(reason);
          } else {
            rt.estop.release();
          }
          return {
            'ok': true,
            'engaged': rt.estop.isEngaged(),
            ...?rt.estop.readPayload(),
          };
        },
        insightsProvider: (days) async => rt.usageInsights(days: days),
        listingDraftProvider: (body) async {
          // docs/76 — REST untuk tool listing_draft (docs/73 jalur B):
          // eksekusi paritas turn agent, workspace runtime sama. Fail-closed
          // bila `agent.listing_draft` false — endpoint 501 di http_api.
          final result = await ListingDraftTool().run(
            body,
            ToolContext(
              session: Session(
                id: 'api:listing-draft',
                channel: 'api',
                userKey: 'api',
              ),
              workspacePath: rt.workspace,
            ),
          );
          final decoded = jsonDecode(result.content) as Map;
          if (result.isError) {
            throw StateError('${decoded['error'] ?? 'listing draft gagal'}');
          }
          return Map<String, dynamic>.from(decoded);
        },
        lessonsProvider: () async => [
          // docs/77 — paritas `/lessons` TUI: daftar lesson refleksi.
          for (final lesson in rt.reflectionEngine?.all ?? const [])
            Map<String, dynamic>.from(lesson.toJson()),
        ],
        lessonDistillProvider: (body) async {
          // docs/77 — REST distilasi lesson → draft skill (opsi
          // `min_reinforce`, default 1). Deterministik, hasil draft.
          return rt.distillLessonSkills(
            minReinforce: body['min_reinforce'] is int
                ? body['min_reinforce'] as int
                : null,
          );
        },
        assetUploadProvider: (bytes, mime, filename) async {
          // docs/80 — asset host internal: simpan + URL publik deterministik.
          // Fail-closed: `agent.assets` off → StateError → 400 di http_api
          // (provider tetap ter-wiring; status 501 hanya saat runtime tanpa
          // fitur ini sama sekali, mis. versi lama).
          return rt.saveAsset(bytes, mime, filename: filename);
        },
        assetGetProvider: (id) async => rt.readAsset(id),
        sessionCompactor: (id) async {
          final exists = (await rt.sessions.list()).any((s) => s.id == id);
          if (!exists) {
            throw StateError('session tidak ditemukan: $id');
          }
          final r = await rt.compactSessionNow(id);
          return {'ok': r.ok, 'message': r.message};
        },
        pluginConsentSetter: (plugin, action) async {
          final result = action == 'grant'
              ? await rt.grantPluginConsent(plugin)
              : await rt.revokePluginConsent(plugin);
          return {'ok': result.ok, 'message': result.message};
        },
        governanceProvider: () => rt.governance.snapshot(),
        governanceInitialize: () => rt.governance.initialize(),
        governanceIncidentStarter: (body) async {
          final engageRaw = body['engage_estop'];
          if (engageRaw != null && engageRaw is! bool) {
            throw ArgumentError('engage_estop harus boolean');
          }
          return rt.governance.createIncident(
            type: body['type']?.toString() ?? '',
            severity: body['severity']?.toString() ?? '',
            summary: body['summary']?.toString() ?? '',
            actor: body['actor']?.toString() ?? 'api',
            engageEstop: (engageRaw as bool?) ?? true,
          );
        },
        governanceIncidentResolver: (id, body) => rt.governance.resolveIncident(
          id,
          actor: body['actor']?.toString() ?? 'api',
          resolution: body['resolution']?.toString() ?? '',
        ),
        governanceEvaluationStarter: (body) async {
          final score = body['score'];
          final baselineScore = body['baseline_score'];
          if (score != null && score is! num) {
            throw ArgumentError('score harus number');
          }
          if (baselineScore != null && baselineScore is! num) {
            throw ArgumentError('baseline_score harus number');
          }
          return rt.governance.recordEvaluation(
            suite: body['suite']?.toString() ?? '',
            status: body['status']?.toString() ?? '',
            actor: body['actor']?.toString() ?? 'api',
            score: score as num?,
            baselineScore: baselineScore as num?,
            notes: body['notes']?.toString(),
          );
        },
        trainingStatusProvider: () async => {
          'ok': true,
          'config': {
            'enabled': rt.config.trainingData.enabled,
            'min_quality': rt.config.trainingData.minQuality,
            'format': rt.config.trainingData.format,
          },
          ...trainingConsent.status(),
        },
        trainingConsentSetter: (action, scope, actor) async {
          if (action == 'grant') {
            await trainingConsent.grant(scope, actor: actor);
          } else {
            await trainingConsent.revoke(scope, actor: actor);
          }
          return trainingConsent.status();
        },
        trainingBuildStarter: trainingBuild,
        trainingInduceStarter: trainingInduce,
        trainingUnlearnHandler: (body) async {
          final scope = body['scope']?.toString() ?? '';
          final dataset = body['dataset']?.toString() ?? '';
          if (dataset.trim().isEmpty) {
            throw ArgumentError('field "dataset" wajib diisi');
          }
          return TrainingUnlearning.unlearn(
            ledger: trainingConsent,
            datasetPath: dataset,
            scope: scope,
            actor: body['actor']?.toString() ?? 'gui',
          );
        },
        hooksSnapshotProvider: () async => rt.hookSnapshot(),
        integrationsProvider: () async => {
          'ok': true,
          'github_webhook': {
            'active': githubAdapter != null,
            'route': '/webhooks/github',
            'secret_env': 'GITHUB_WEBHOOK_SECRET',
          },
          'webhooks_in': [
            for (final c in customWebhookConfigs)
              {
                'id': c.id,
                'mode': c.mode,
                'target': c.target,
                'secret_masked': maskedSecretTail(c.secret),
              },
          ],
          'feeds': {
            'count': feedWatchlist.list().length,
            'max': feedWatchlist.maxEntries,
          },
        },
        feedsProvider: () async => {
          'ok': true,
          'feeds': [for (final e in feedWatchlist.list()) e.toJson()],
        },
        feedAddHandler: (url) async {
          try {
            final entry = feedWatchlist.add(url);
            return entry.toJson();
          } on ArgumentError catch (e) {
            throw ApiRequestException(400, 'invalid_request', '$e');
          } on StateError catch (e) {
            throw ApiRequestException(409, 'conflict', '$e');
          }
        },
        feedDeleteHandler: (id) async => feedWatchlist.remove(id),
        feedCheckHandler: feedCheckById,
        digestProvider: () async => {
          'ok': true,
          'digest': await rt.buildDailyDigest(),
        },
        hookAddProvider: (body) async {
          try {
            return await rt.hookAddRule(body);
          } on RangeError {
            throw ApiRequestException(
              404,
              'not_found',
              'indeks hook tidak ada',
            );
          } on ArgumentError catch (e) {
            throw ApiRequestException(400, 'invalid_request', '$e');
          } on StateError catch (e) {
            throw ApiRequestException(500, 'persist_failed', '$e');
          }
        },
        hookUpdateProvider: (index, body) async {
          try {
            return await rt.hookUpdateRule(index, body);
          } on RangeError {
            throw ApiRequestException(
              404,
              'not_found',
              'indeks hook tidak ada',
            );
          } on ArgumentError catch (e) {
            throw ApiRequestException(400, 'invalid_request', '$e');
          } on StateError catch (e) {
            throw ApiRequestException(500, 'persist_failed', '$e');
          }
        },
        hookDeleteProvider: (index) async {
          try {
            return await rt.hookRemoveRule(index);
          } on RangeError {
            throw ApiRequestException(
              404,
              'not_found',
              'indeks hook tidak ada',
            );
          } on StateError catch (e) {
            throw ApiRequestException(500, 'persist_failed', '$e');
          }
        },
        toolHooksSnapshotProvider: () async => rt.toolOps.toolHookSnapshot(),
        toolHookAddProvider: (body) async {
          try {
            return await rt.toolOps.toolHookAddRule(body);
          } on ArgumentError catch (e) {
            throw ApiRequestException(400, 'invalid_request', '$e');
          } on StateError catch (e) {
            throw ApiRequestException(500, 'persist_failed', '$e');
          }
        },
        toolHookUpdateProvider: (index, body) async {
          try {
            return await rt.toolOps.toolHookUpdateRule(index, body);
          } on RangeError {
            throw ApiRequestException(
              404,
              'not_found',
              'indeks tool hook tidak ada',
            );
          } on ArgumentError catch (e) {
            throw ApiRequestException(400, 'invalid_request', '$e');
          } on StateError catch (e) {
            throw ApiRequestException(500, 'persist_failed', '$e');
          }
        },
        toolHookDeleteProvider: (index) async {
          try {
            return await rt.toolOps.toolHookRemoveRule(index);
          } on RangeError {
            throw ApiRequestException(
              404,
              'not_found',
              'indeks tool hook tidak ada',
            );
          } on StateError catch (e) {
            throw ApiRequestException(500, 'persist_failed', '$e');
          }
        },
        hookTestProvider: (index) async {
          try {
            return await rt.hookTestRule(index);
          } on RangeError {
            throw ApiRequestException(
              404,
              'not_found',
              'indeks hook tidak ada',
            );
          }
        },
        jobsProvider: () async => [
          // (wiring teams berada di atas; helper _saveTeam di bawah)
          for (final job in rt.jobs.all)
            {
              'id': job.id,
              'cron': job.cron,
              'prompt': job.prompt,
              'channel': job.channel,
              'user_key': job.userKey,
              'enabled': job.enabled,
              'missed_policy': job.missedPolicy.name,
              'timezone': job.timezone,
              'next_run': job.nextRun.toUtc().toIso8601String(),
              'last_run': job.lastRun?.toUtc().toIso8601String(),
              'delivery_state': job.deliveryState,
              'dead_letter_run_id': job.deadLetterRunId,
              'paused': job.paused,
              'skill': job.skill,
              'last_status': job.lastStatus,
              'last_error': job.lastError,
              'failure_streak': job.failureStreak,
            },
        ],
        createJob: (body) async {
          try {
            final job = await rt.jobs.addAndSave(
              cron: body['cron'] as String,
              prompt: body['prompt'] as String,
              channel: (body['channel'] as String?)?.trim() ?? 'http',
              userKey: (body['user_key'] as String?)?.trim() ?? 'admin',
              missedPolicy: _missedPolicy(body['missed_policy'] as String?),
              timezone:
                  ((body['timezone'] as String?)?.trim().isNotEmpty ?? false)
                  ? (body['timezone'] as String).trim()
                  : 'UTC',
              skill: (body['skill'] as String?)?.trim(),
              bot: (body['bot'] as String?)?.trim(),
              team: (body['team'] as String?)?.trim(),
              contextFrom: (body['context_from'] as List?)
                  ?.map((e) => e.toString())
                  .toList(),
              watchProbe: _watchProbe(body['watch']),
            );
            return job.toJson();
          } on FormatException catch (e) {
            throw ApiRequestException(400, 'invalid_request', '$e');
          } on ArgumentError catch (e) {
            throw ApiRequestException(400, 'invalid_request', '$e');
          }
        },
        updateJob: (id, body) async {
          try {
            final job = rt.jobs.update(
              id,
              cron: body['cron'] as String?,
              prompt: body['prompt'] as String?,
              channel: (body['channel'] as String?)?.trim(),
              userKey: (body['user_key'] as String?)?.trim(),
              enabled: body['enabled'] as bool?,
              missedPolicy: body['missed_policy'] as String?,
              timezone: (body['timezone'] as String?)?.trim(),
              paused: body['paused'] as bool?,
              skill: body['skill'] as String?,
              bot: (body['bot'] as String?)?.trim(),
              clearBot: body.containsKey('bot') && body['bot'] == null,
              team: (body['team'] as String?)?.trim(),
              clearTeam: body.containsKey('team') && body['team'] == null,
              contextFrom: (body['context_from'] as List?)
                  ?.map((e) => e.toString())
                  .toList(),
              watchProbe: _watchProbe(body['watch']),
              clearWatch: body.containsKey('watch') && body['watch'] == null,
            );
            return job?.toJson();
          } on FormatException catch (e) {
            throw ApiRequestException(400, 'invalid_request', '$e');
          } on ArgumentError catch (e) {
            throw ApiRequestException(400, 'invalid_request', '$e');
          }
        },
        deleteJob: (id) async {
          final ok = rt.jobs.remove(id);
          if (ok) await rt.jobs.save();
          return ok;
        },
        smartHomeProviders: rt.smartHomeTool == null
            ? null
            : () async => rt.smartHomeTool!.providers.keys.toList(),
        smartHomeDevices: rt.smartHomeTool == null
            ? null
            : (provider) async {
                final providers = rt.smartHomeTool!.providers;
                final names = provider == null
                    ? providers.keys.toList()
                    : (providers.containsKey(provider)
                          ? [provider]
                          : <String>[]);
                final out = <Map<String, dynamic>>[];
                for (final name in names) {
                  try {
                    final devices = await providers[name]!.listDevices();
                    out.addAll([for (final d in devices) d.toJson()]);
                  } catch (_) {
                    // provider gagal (offline/kredensial) — skip fail-soft.
                  }
                }
                return out;
              },
        smartHomeDevice: rt.smartHomeTool == null
            ? null
            : (provider, deviceId) async {
                final p = rt.smartHomeTool!.providers[provider];
                if (p == null) return null;
                final device = await p.getDevice(deviceId);
                return device.toJson();
              },
        smartHomeExecute: rt.smartHomeTool == null
            ? null
            : (provider, deviceId, command) async {
                if (rt.smartHomeTool?.providers[provider] == null) {
                  throw ApiRequestException(
                    404,
                    'not_found',
                    'provider tidak dikenal: $provider',
                  );
                }
                final result = await rt.executeSmartHome(
                  provider,
                  deviceId,
                  command,
                  source: 'rest',
                );
                if (result['ok'] != true) {
                  throw ApiRequestException(
                    403,
                    'approval_denied',
                    'perintah perangkat ditolak atau approval kedaluwarsa',
                  );
                }
                return result;
              },
        smartHomeAutomations: rt.smartHomeAutomations == null
            ? null
            : () async => rt.smartHomeAutomations!.snapshot(),
        createSmartHomeAutomation: rt.smartHomeAutomations == null
            ? null
            : (body) => rt.smartHomeAutomations!.add(body),
        updateSmartHomeAutomation: rt.smartHomeAutomations == null
            ? null
            : (id, body) => rt.smartHomeAutomations!.update(id, body),
        deleteSmartHomeAutomation: rt.smartHomeAutomations == null
            ? null
            : (id) => rt.smartHomeAutomations!.remove(id),
        runSmartHomeAutomation: rt.smartHomeAutomations == null
            ? null
            : (id) => rt.smartHomeAutomations!.run(id),
        smartHomeAutomationRuns: rt.smartHomeAutomations == null
            ? null
            : () async => rt.smartHomeAutomations!.runs,
        runJobNow: (id) async {
          final job = rt.jobs.runNow(id);
          if (job == null) return null;
          await rt.jobs.save();
          return job.toJson();
        },
        pauseJob: (id, paused) async {
          final job = rt.jobs.setPaused(id, paused);
          if (job == null) return null;
          await rt.jobs.save();
          return job.toJson();
        },
        // docs/128 — DLQ scheduler: inspeksi payload gagal kirim, replay
        // (runId/idempotency key sama) atau discard oleh operator.
        deadLettersProvider: () async => [
          for (final job in rt.jobs.deadLetters())
            {
              'job_id': job.id,
              'run_id': job.deadLetterRunId,
              'text': job.deadLetterText,
              'at': job.deadLetterAt?.toUtc().toIso8601String(),
              'error': job.deadLetterError,
              'channel': job.channel,
              'prompt': job.prompt,
            },
        ],
        replayDeadLetter: (id) async {
          try {
            await rt.jobs.replayDeadLetter(id);
          } on StateError catch (e) {
            final message = '$e';
            if (message.contains('pending delivery')) {
              throw ApiRequestException(409, 'conflict', message);
            }
            throw ApiRequestException(404, 'not_found', message);
          }
        },
        discardDeadLetter: (id) async {
          try {
            await rt.jobs.discardDeadLetter(id);
          } on StateError catch (e) {
            throw ApiRequestException(404, 'not_found', '$e');
          }
        },
        securityProvider: () async {
          final snapshot = rt.securitySnapshot();
          snapshot['active_sessions'] = (await rt.sessions.list()).length;
          return snapshot;
        },
        auditQueryProvider: (filters) => rt.auditQuery(
          tool: filters['tool'] as String?,
          session: filters['session'] as String?,
          risk: filters['risk'] as String?,
          verdict: filters['verdict'] as String?,
          taint: filters['taint'] as bool?,
          since: filters['since'] as DateTime?,
          until: filters['until'] as DateTime?,
          limit: filters['limit'] as int? ?? 50,
          offset: filters['offset'] as int? ?? 0,
        ),
        artifactsListProvider: (dir) async {
          try {
            return rt.artifactsList(sub: dir);
          } on ArgumentError catch (e) {
            throw ApiRequestException(400, 'invalid_request', '$e');
          }
        },
        artifactsReadProvider: (path) async {
          try {
            return await rt.artifactsReadAsync(path);
          } on ArgumentError catch (e) {
            throw ApiRequestException(400, 'invalid_request', '$e');
          } on StateError catch (e) {
            throw ApiRequestException(404, 'not_found', '$e');
          }
        },
        artifactsDiffProvider: (path) async {
          try {
            return await rt.artifactsDiffAsync(path);
          } on ArgumentError catch (e) {
            throw ApiRequestException(400, 'invalid_request', '$e');
          }
        },
        artifactsPublishProvider: (body) async {
          try {
            return await rt.artifactsPublishAsync(
              '${body['path'] ?? ''}',
              sessionId: '${body['session_id'] ?? ''}',
            );
          } on ArgumentError catch (e) {
            throw ApiRequestException(400, 'invalid_request', '$e');
          } on StateError catch (e) {
            throw ApiRequestException(
              '$e'.contains('tidak ditemukan') ? 404 : 400,
              'invalid_request',
              '$e',
            );
          }
        },
        artifactsDownloadProvider: (path) async {
          try {
            return await rt.artifactsDownloadAsync(path);
          } on ArgumentError catch (e) {
            throw ApiRequestException(400, 'invalid_request', '$e');
          } on StateError catch (e) {
            throw ApiRequestException(404, 'not_found', '$e');
          }
        },
        runsProvider: () async => rt.turnInspectorSnapshot(),
        agentRunsProvider: () async => rt.agentReliabilitySnapshot(),
        agentRunGetter: (id) async => rt.agentRun(id),
        agentRunResume: (id) async {
          final result = await rt.resumeAgentRun(id);
          return {...result.toJson(), 'run_id': id};
        },
        agentRunReplay: (id) async {
          final result = await rt.replayAgentRun(id);
          return {...result.toJson(), 'run_id': id, 'replay_of': id};
        },
        memoryCuratedProvider: () async => rt.memoryExplorer.memoryCuratedGet(),
        memoryCuratedSetProvider: (body) async {
          try {
            return await rt.memoryExplorer.memoryCuratedSet(
              file: body['file'] as String,
              text: body['text'] as String,
            );
          } on ArgumentError catch (e) {
            throw ApiRequestException(400, 'invalid_request', '$e');
          }
        },
        memoryLayersProvider: (filters) async => rt.memoryExplorer.memoryLayersGet(
          query: filters['q'] as String?,
          limit: filters['limit'] as int? ?? 200,
        ),
        memoryLayerAddProvider: (body) async {
          try {
            return await rt.memoryExplorer.memoryLayerAdd(
              layer: body['layer'] as String,
              text: body['text'] as String,
              importance: body['importance'] as double? ?? 0.5,
              tags: [for (final t in (body['tags'] as List? ?? const [])) '$t'],
              ownerKey: body['owner_key'] as String?,
              sourceSession: body['source_session'] as String?,
            );
          } on ArgumentError catch (e) {
            throw ApiRequestException(400, 'invalid_request', '$e');
          }
        },
        memoryLayerDeleteProvider: (id) async {
          try {
            return await rt.memoryExplorer.memoryLayerDelete(id);
          } on StateError catch (e) {
            throw ApiRequestException(404, 'not_found', '$e');
          }
        },
        memoryRagProvider: () async => rt.memoryExplorer.memoryRagSources(),
        // P0.3 (Fase F): status kapabilitas riil (groups + degraded) untuk
        // GUI onboarding; field lama dipertahankan demi kompatibilitas.
        capabilitiesProvider: () => {
          'version': tikoVersion,
          'provider': rt.config.defaultProvider,
          'memory': rt.memoryBackend,
          'resource_profile': rt.resourceProfile,
          'sandbox': rt.sandboxKind.name,
          ...rt.capabilityStatus(),
        },
        statusProvider: () => {
          'ok': true,
          'version': tikoVersion,
          'provider': rt.config.defaultProvider,
          'memory': rt.memoryBackend,
          'safe_mode': rt.safety.safeMode,
          'jobs': rt.jobs.all.length,
          'resource_profile': rt.resourceProfile,
          'sandbox': rt.sandboxKind.name,
          'agent_monitor': rt.agentMonitorStatus(),
          'routing': {
            'default': rt.config.defaultProvider,
            'tiers': {
              for (final e in rt.config.tierProviders.entries)
                e.key.toString(): e.value,
            },
            'providers': rt.providers.keys.toList(growable: false),
            'health': rt.providerHealth(),
          },
          'mcp': {
            'servers': [
              for (final server in rt.config.mcpServers)
                {
                  'id': server.id,
                  'type': server.type,
                  'enabled': server.enabled,
                  'risk': server.risk,
                  if (server.type == 'http') 'url': server.url,
                  if (server.type == 'stdio') 'command': server.command,
                },
            ],
          },
        },
      );
      await api.start();
      await _startMdnsIfNeeded(rt, port);
      if (webRootDir != null) {
        stdout.writeln('UI http://127.0.0.1:$port/');
        if (tlsManager != null) {
          stdout.writeln(
            'UI https://${rt.config.apiMdnsHostname}:${rt.config.apiTlsPort}/ '
            '(CA lokal docs/82 — pasang di perangkat via GET /v1/tls/ca)',
          );
        }
        _openLocalBrowser('http://127.0.0.1:$port/');
        _printLanHint(rt, port);
      } else {
        stderr.writeln(
          'Web UI tidak tersedia: build Flutter Web tidak ditemukan.',
        );
        stderr.writeln(
          'Jalankan: cd apps/agent_flutter && flutter build web --release, '
          'atau set WEB_ROOT=/path/ke/build/web, lalu restart daemon.',
        );
      }
      stdout.writeln(
        'Token tersimpan di ${ApiTokenStore.pathFor(rt.dataDir)} (permission 600).',
      );
    } on SocketException catch (e) {
      stderr.writeln(
        'Gagal bind port $port: $e\n'
        'tiko doctor — atau ubah api.port / hentikan proses lain.',
      );
      await api?.stop();
      await rt.close();
      for (final gateway in gateways) {
        try {
          await gateway.close();
        } catch (_) {} // best-effort
      }
      await lock.release();
      exit(1);
    } catch (error) {
      stderr.writeln('API startup gagal: $error');
      await api?.stop();
      await rt.close();
      for (final gateway in gateways) {
        try {
          await gateway.close();
        } catch (_) {} // best-effort
      }
      await lock.release();
      exit(1);
    }
  }

  // OpenAI-compatible API server (Hermes-style): expose the agent as an
  // OpenAI-format backend so any OpenAI-speaking client can use it.
  final openAiPortText = Platform.environment['OPENAI_API_PORT']?.trim() ?? '';
  if (openAiPortText.isNotEmpty) {
    final openAiPort = int.tryParse(openAiPortText);
    final openAiKey = Platform.environment['OPENAI_API_KEY']?.trim() ?? '';
    if (openAiPort == null || openAiPort < 1 || openAiPort > 65535) {
      stderr.writeln('OPENAI_API_PORT harus berupa integer 1 sampai 65535.');
      await rt.close();
      await lock.release();
      exit(1);
    }
    if (openAiKey.length < 32) {
      stderr.writeln(
        'OPENAI_API_KEY terlalu pendek; minimal 32 karakter (128-bit).',
      );
      await rt.close();
      await lock.release();
      exit(1);
    }
    try {
      openAiServer = OpenAiCompatServer(
        config: OpenAiCompatConfig(port: openAiPort, apiKey: openAiKey),
        handler: (req) => rt.chat(
          req.lastUserText,
          sessionId: 'openai:${req.model}',
          channel: 'openai',
          userKey: 'openai',
        ),
      );
      await openAiServer.start();
      stdout.writeln('OpenAI-compatible API aktif di port $openAiPort');
    } catch (error) {
      stderr.writeln('OpenAI-compatible API gagal start: $error');
      await openAiServer?.stop();
      await rt.close();
      await lock.release();
      exit(1);
    }
  }

  final subs = <StreamSubscription>[];
  for (final gw in gateways) {
    subs.add(
      gw.inbound.listen((m) {
        unawaited(handleMessage(m, replyVia: gw));
      }),
    );
  }

  final interactive =
      !useApi && (forceCli || (stdin.hasTerminal && gateways.isEmpty));

  if (interactive) {
    stdout.writeln('CLI: /quit /doctor /status');
    while (true) {
      stdout.write('you> ');
      final line = stdin.readLineSync();
      if (line == null) break;
      final text = line.trim();
      if (text.isEmpty) continue;
      if (text == '/quit') break;
      if (text == '/doctor') {
        for (final c in await rt.doctor()) {
          stdout.writeln('${c.status.name} ${c.name}: ${c.detail}');
        }
        continue;
      }
      if (text == '/status') {
        stdout.writeln(
          'provider=${rt.config.defaultProvider} memory=${rt.memoryBackend}',
        );
        continue;
      }
      await handleMessage(
        InboundMessage(
          channel: 'cli',
          userKey: 'local',
          sessionKey: 'cli:local',
          text: text,
        ),
      );
    }
  } else {
    stdout.writeln('Daemon siap — SIGINT/SIGTERM untuk berhenti');
    ProcessSignal.sigint.watch().listen((_) {
      if (!shutdownSignal.isCompleted) shutdownSignal.complete();
    });
    try {
      ProcessSignal.sigterm.watch().listen((_) {
        if (!shutdownSignal.isCompleted) shutdownSignal.complete();
      });
    } catch (_) {} // best-effort
    await shutdownSignal.future;
  }

  stdout.writeln('Shutdown…');
  // Close the runtime once: it denies pending approvals, stops scheduled work,
  // and terminates managed MCP child processes before gateway shutdown.
  Future<void> closeAll() async {
    await rt.close();
    for (final s in subs) {
      await s.cancel();
    }
    await tg?.close();
    await discord?.close();
    await imapSub?.cancel();
    await imap?.stop();
    await email?.close();
    await _mdns?.stop();
    await api?.stop();
    await openAiServer?.stop();
    try {
      await discoveryResponder?.stop();
    } catch (_) {} // best-effort
  }

  // Bounded shutdown: a hung close() must never leave a zombie daemon that
  // still owns the lock file and the API port.
  var clean = true;
  try {
    await closeAll().timeout(const Duration(seconds: 20));
  } catch (_) {
    clean = false;
    stderr.writeln('Graceful shutdown timed out; force exiting.');
  }
  try {
    await lock.release();
  } catch (_) {} // best-effort
  // Exit explicitly: lingering signal watchers, timers, or sockets can keep
  // the VM alive after main returns even though shutdown already completed.
  exit(clean ? 0 : 1);
}

Future<List<AcpHistoryEntry>?> _loadAcpSession(
  TikoRuntime rt,
  String sid,
) async {
  final key = 'acp:$sid';
  final all = await rt.sessions.list();
  if (!all.any((s) => s.id == key)) return null;
  final recent = await rt.sessions.recent(key, limit: 50);
  return [
    for (final m in recent)
      if (m.role == 'user' || m.role == 'assistant')
        AcpHistoryEntry(role: m.role, text: m.content),
  ];
}

LlmProvider _primaryLlm(TikoRuntime rt) {
  final id = rt.config.defaultProvider;
  return rt.providers[id] ?? rt.providers.values.first;
}

String _randomToken() {
  final r = Random.secure();
  final bytes = List<int>.generate(16, (_) => r.nextInt(256));
  return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
}

/// GUI-P1-09: normalisasi missed_policy dari HTTP (skip | run_once |
/// catch_up, case-insensitive) ke enum [MissedPolicy].
MissedPolicy _missedPolicy(String? name) {
  if (name == null) return MissedPolicy.runOnce;
  final normalized = name.replaceAll('_', '').toLowerCase();
  for (final candidate in MissedPolicy.values) {
    if (candidate.name.toLowerCase() == normalized) return candidate;
  }
  throw ArgumentError('invalid missed_policy: $name');
}

/// F5 — parse field `watch` body job (Automation CRUD). Null/absent = null
/// (tanpa perubahan di update); objek tak valid jadi ArgumentError -> 400.
WatchProbe? _watchProbe(Object? raw) {
  if (raw == null) return null;
  final probe = WatchProbe.tryFromJson(raw);
  if (probe == null) {
    throw ArgumentError('invalid watch payload: $raw');
  }
  return probe;
}

/// GUI-P1-07: snapshot status channel gateway (read-only). [active] adalah
/// channel -> status aktif saat daemon start; hanya **nama** variabel env
/// yang diiklankan — nilai rahasia tidak pernah dilewati ke HTTP. GUI-P2:
/// tiap nama env juga disertai flag `env_set` (sudah diisi di process env
/// atau gateway.env) agar GUI bisa menandai kredensial yang lengkap.
Future<Map<String, dynamic>> channelsSnapshot(
  Map<String, bool> active,
  String dataDir,
) async {
  final fileEnv = OnboardingWizard.loadEnvFileSync(dataDir);
  bool envSet(String name) =>
      Platform.environment.containsKey(name) || fileEnv.containsKey(name);
  return {
    'channels': [
      for (final e in active.entries)
        {
          'channel': e.key,
          'active': e.value,
          'env': _channelEnv[e.key] ?? const <String>[],
          'env_set': {
            for (final name in _channelEnv[e.key] ?? const <String>[])
              name: envSet(name),
          },
        },
    ],
  };
}

/// GUI-P2 — form kredensial channel: validasi lalu simpan nilai env var
/// channel ke gateway.env (0600, atomik). Nilai tidak pernah di-echo balik;
/// channel memakainya setelah daemon restart.
Future<Map<String, dynamic>> setChannelEnv(
  String channel,
  Map<String, String> values,
  String dataDir,
) async {
  final allowed = _channelEnv[channel];
  if (allowed == null) {
    throw StateError('channel tidak dikenal: $channel');
  }
  for (final e in values.entries) {
    if (!allowed.contains(e.key)) {
      throw ArgumentError(
        'env var "${e.key}" tidak berlaku untuk channel $channel',
      );
    }
    final v = e.value.trim();
    if (v.isEmpty) {
      throw ArgumentError('nilai "${e.key}" wajib diisi');
    }
    if (v.contains('\n') || v.contains('\r')) {
      throw ArgumentError('nilai "${e.key}" harus satu baris');
    }
  }
  await OnboardingWizard.upsertEnvFileEntries(dataDir, values);
  return {
    'ok': true,
    'channel': channel,
    'env_vars': values.keys.toList()..sort(),
    'restart_required': true,
    'note':
        'env disimpan ke gateway.env (0600); restart daemon agar channel memakainya',
  };
}

/// GUI-P2 — backup/export settings: tulis snapshot config (YAML + meta
/// revisi + nama env channel, tanpa nilai secret) ke `<dataDir>/backups/`.
/// Secret tetap hanya di gateway.env — file backup berisi referensi nama
/// env, bukan nilainya.
Future<Map<String, dynamic>> exportBackup(
  String dataDir,
  String configPath,
) async {
  final configFile = File(configPath);
  if (!configFile.existsSync()) {
    throw StateError('config tidak ditemukan: $configPath');
  }
  final backupsDir = Directory('$dataDir/backups');
  await backupsDir.create(recursive: true);
  final store = ConfigStore(
    configPath: configPath,
    revisionsDir: '$dataDir/config_revisions',
  );
  final metas = await store.history(limit: 500);
  final ts = DateTime.now()
      .toUtc()
      .toIso8601String()
      .replaceAll(':', '-')
      .replaceAll('.', '_');
  final file = File('${backupsDir.path}/config-$ts.json');
  final payload = {
    'created_at': DateTime.now().toUtc().toIso8601String(),
    'config_path': configPath,
    'config_yaml': configFile.readAsStringSync(),
    'revision_count': metas.length,
    'revisions_meta': metas,
    'channels_env_names': {for (final e in _channelEnv.entries) e.key: e.value},
    'note': 'nilai secret (gateway.env) tidak disertakan — hanya nama env',
  };
  await file.writeAsString(const JsonEncoder.withIndent('  ').convert(payload));
  await pruneBackups(dataDir);
  final backups =
      backupsDir
          .listSync()
          .whereType<File>()
          .map((f) => f.path.split(Platform.pathSeparator).last)
          .toList()
        ..sort();
  return {
    'ok': true,
    'path': file.path,
    'size_bytes': await file.length(),
    'revision_count': metas.length,
    'backups': backups,
  };
}

/// Himpunan file data pengguna yang ikut backup data (path relatif ke
/// dataDir): sesi chat, memori layered, fakta, memori kurasi, dan jobs.
const List<String> _dataBackupFiles = [
  'sessions.json',
  'layered_memory.json',
  'facts.json',
  'memories/MEMORY.md',
  'memories/USER.md',
  'jobs.json',
];

/// Daftar backup tersedia (config + data) — untuk alur restore GUI.
/// `backups` = nama file (urut), `details` = meta per file termasuk
/// section top-level config untuk restore selektif.
Future<Map<String, dynamic>> listBackups(String dataDir) async {
  final backupsDir = Directory('$dataDir/backups');
  if (!backupsDir.existsSync()) {
    return {'backups': <String>[], 'details': <Map<String, dynamic>>[]};
  }
  final names =
      backupsDir
          .listSync()
          .whereType<File>()
          .map((f) => f.path.split(Platform.pathSeparator).last)
          .where((n) => n.endsWith('.json'))
          .toList()
        ..sort();
  final details = <Map<String, dynamic>>[];
  for (final name in names) {
    final f = File('${backupsDir.path}/$name');
    final entry = <String, dynamic>{
      'name': name,
      'kind': name.startsWith('config-') ? 'config' : 'data',
      'size_bytes': f.lengthSync(),
    };
    if (entry['kind'] == 'config') {
      try {
        final payload =
            jsonDecode(f.readAsStringSync()) as Map<String, dynamic>;
        final yaml = payload['config_yaml'];
        if (yaml is String) {
          final root = ConfigStore.parseTopLevel(yaml);
          if (root != null) {
            entry['sections'] = root.keys.toList()..sort();
            entry['created_at'] = payload['created_at'];
          }
        }
      } catch (_) {
        // detail best-effort; file rusak tetap terdaftar
      }
    }
    details.add(entry);
  }
  return {'backups': names, 'details': details};
}

/// Restore/import backup settings (GUI-P4 lanjutan): baca snapshot backup,
/// validasi fail-closed via ConfigStore (TikoConfig.load internal sebelum
/// commit), lalu tulis atomik + revisi baru. [sections] kosong/null =
/// restore penuh; bila diisi, hanya key top-level itu yang ditimpa dari
/// backup (config lain tetap dari config aktif). Secret gateway.env tidak
/// tersentuh — restore hanya menimpa config YAML.
Future<Map<String, dynamic>> restoreBackup(
  String dataDir,
  String configPath,
  String name, {
  List<String>? sections,
}) async {
  final safe = RegExp(r'^[A-Za-z0-9][A-Za-z0-9._-]*$').firstMatch(name);
  if (safe == null || name.contains('..')) {
    throw ArgumentError('nama backup tidak valid: $name');
  }
  final file = File('$dataDir/backups/$name');
  if (!file.existsSync()) {
    throw StateError('backup tidak ditemukan: $name');
  }
  if (name.startsWith('data-')) {
    throw ArgumentError('backup data direstore via /v1/backup/restore-data');
  }
  final Map<String, dynamic> payload;
  try {
    payload = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
  } on FormatException catch (e) {
    throw ArgumentError('backup bukan JSON valid: ${e.message}');
  }
  final yaml = payload['config_yaml'];
  if (yaml is! String || yaml.trim().isEmpty) {
    throw ArgumentError('backup tidak memuat config_yaml');
  }
  final store = ConfigStore(
    configPath: configPath,
    revisionsDir: '$dataDir/config_revisions',
  );
  final selected = (sections == null || sections.isEmpty)
      ? null
      : sections
            .where((s) => s.trim().isNotEmpty)
            .map((s) => s.trim())
            .toList();
  final ({int revision, List<ConfigIssue> issues}) result;
  try {
    if (selected == null) {
      result = await store.writeFull(
        yaml,
        actor: 'gui-restore',
        note: 'restore dari backup $name',
      );
    } else {
      final backupRoot = ConfigStore.parseTopLevel(yaml);
      if (backupRoot == null) {
        throw ArgumentError('YAML pada backup bukan mapping');
      }
      final unknown = selected
          .where((s) => !backupRoot.containsKey(s))
          .toList();
      if (unknown.isNotEmpty) {
        throw ArgumentError('section tidak ada di backup: $unknown');
      }
      result = await store.replaceKeys(
        {for (final s in selected) s: backupRoot[s]},
        actor: 'gui-restore',
        note: 'restore selektif dari backup $name',
      );
    }
  } on FormatException catch (e) {
    throw ArgumentError('YAML pada backup tidak dapat diparse: ${e.message}');
  }
  final fatal = result.issues.where((i) => i.fatal).toList();
  if (fatal.isNotEmpty) {
    throw ArgumentError(
      'config pada backup tidak valid: '
      '${fatal.map((i) => '${i.path}: ${i.message}').join('; ')}',
    );
  }
  return {
    'ok': true,
    'restored_from': name,
    'sections': selected,
    'revision': result.revision,
    'note': selected == null
        ? 'config YAML direstore penuh; secret gateway.env tidak berubah; '
              'restart daemon agar berlaku penuh'
        : 'hanya section ${selected.join(', ')} yang ditimpa; '
              'restart daemon agar berlaku penuh',
  };
}

/// Backup data pengguna: kumpulkan file data (sesi, memori, jobs) yang
/// ada ke satu snapshot `data-<ts>.json` di `data/backups/`. File vektor
/// sqlite tidak disertakan (index dapat dibangun ulang dari sumber).
Future<Map<String, dynamic>> exportDataBackup(String dataDir) async {
  final backupsDir = Directory('$dataDir/backups');
  await backupsDir.create(recursive: true);
  final files = <String, String>{};
  for (final rel in _dataBackupFiles) {
    final f = File('$dataDir/$rel');
    if (f.existsSync()) {
      files[rel] = await f.readAsString();
    }
  }
  final ts = DateTime.now()
      .toUtc()
      .toIso8601String()
      .replaceAll(':', '-')
      .replaceAll('.', '_');
  final file = File('${backupsDir.path}/data-$ts.json');
  final payload = {
    'created_at': DateTime.now().toUtc().toIso8601String(),
    'kind': 'data',
    'files': files,
    'file_count': files.length,
    'note':
        'snapshot data pengguna (sesi + memori + jobs); '
        'file vektor sqlite tidak disertakan',
  };
  await file.writeAsString(const JsonEncoder.withIndent('  ').convert(payload));
  await pruneBackups(dataDir);
  return {
    'ok': true,
    'path': file.path,
    'size_bytes': await file.length(),
    'file_count': files.length,
    'files': files.keys.toList()..sort(),
  };
}

/// Restore data pengguna dari snapshot `data-*.json`: tulis ulang tiap
/// file secara atomik (temp + rename) ke dataDir. Key file divalidasi
/// terhadap whitelist — path traversal diblokir. Store sesi memuat ulang
/// dari disk pada operasi berikutnya (lock per operasi).
Future<Map<String, dynamic>> restoreDataBackup(
  String dataDir,
  String name,
) async {
  final safe = RegExp(r'^[A-Za-z0-9][A-Za-z0-9._-]*$').firstMatch(name);
  if (safe == null || name.contains('..') || !name.startsWith('data-')) {
    throw ArgumentError('nama backup data tidak valid: $name');
  }
  final file = File('$dataDir/backups/$name');
  if (!file.existsSync()) {
    throw StateError('backup tidak ditemukan: $name');
  }
  final Map<String, dynamic> payload;
  try {
    payload = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
  } on FormatException catch (e) {
    throw ArgumentError('backup bukan JSON valid: ${e.message}');
  }
  final rawFiles = payload['files'];
  if (rawFiles is! Map) {
    throw ArgumentError('backup data tidak memuat peta files');
  }
  final allowed = _dataBackupFiles.toSet();
  final restored = <String>[];
  final skipped = <String>[];
  for (final entry in rawFiles.entries) {
    final rel = '${entry.key}';
    final content = entry.value;
    if (!allowed.contains(rel) || content is! String) {
      skipped.add(rel);
      continue;
    }
    final target = File('$dataDir/$rel');
    await target.parent.create(recursive: true);
    final tmp = File('${target.path}.restore.tmp');
    await tmp.writeAsString(content);
    await tmp.rename(target.path);
    restored.add(rel);
  }
  return {
    'ok': true,
    'restored_from': name,
    'restored': restored..sort(),
    'skipped': skipped..sort(),
    'note':
        'file data ditulis ulang; restart daemon agar sesi/memori '
        'dimuat ulang dari disk',
  };
}

/// Isi file snapshot backup untuk unduhan GUI (base64) — nama divalidasi
/// karakter aman; null bila file tidak ada.
Future<Map<String, dynamic>?> backupContent(
  String dataDir,
  String name,
) async {
  final safe = RegExp(r'^[A-Za-z0-9][A-Za-z0-9._-]*$').firstMatch(name);
  if (safe == null || name.contains('..')) {
    throw ArgumentError('nama backup tidak valid: $name');
  }
  final file = File('$dataDir/backups/$name');
  if (!file.existsSync()) return null;
  final bytes = await file.readAsBytes();
  return {
    'name': name,
    'content_base64': base64Encode(bytes),
    'size_bytes': bytes.length,
  };
}

/// Push snapshot backup terbaru (config + data) ke penyimpanan remote
/// WebDAV/S3-compatible (GUI-P4 lanjutan, 3-2-1 rule). Konfigurasi via env:
/// TIKO_BACKUP_REMOTE_URL (base URL direktori WebDAV, wajib), opsional
/// TIKO_BACKUP_REMOTE_USER + TIKO_BACKUP_REMOTE_PASSWORD (Basic auth).
/// Best-effort — kegagalan jaringan tidak pernah melempar.
Future<Map<String, dynamic>> pushBackupsToRemote(
  String dataDir, {
  String? remoteUrl,
  String? user,
  String? password,
}) async {
  final baseUrl =
      remoteUrl ?? Platform.environment['TIKO_BACKUP_REMOTE_URL'];
  final result = <String, dynamic>{
    'enabled': baseUrl != null && baseUrl.isNotEmpty,
    'pushed': <String>[],
    'failed': <String>[],
  };
  if (baseUrl == null || baseUrl.isEmpty) return result;
  final backupsDir = Directory('$dataDir/backups');
  if (!backupsDir.existsSync()) return result;
  final latest = <String>[];
  for (final prefix in ['config-', 'data-']) {
    final files = backupsDir
        .listSync()
        .whereType<File>()
        .map((f) => f.path.split(Platform.pathSeparator).last)
        .where((n) => n.startsWith(prefix) && n.endsWith('.json'))
        .toList()
      ..sort();
    if (files.isNotEmpty) latest.add(files.last);
  }
  final client = HttpClient();
  try {
    for (final name in latest) {
      try {
        final uri = Uri.parse(
          baseUrl.endsWith('/') ? '$baseUrl$name' : '$baseUrl/$name',
        );
        final req = await client.openUrl('PUT', uri);
        req.headers.set('content-type', 'application/json');
        final authUser =
            user ?? Platform.environment['TIKO_BACKUP_REMOTE_USER'];
        final authPass =
            password ?? Platform.environment['TIKO_BACKUP_REMOTE_PASSWORD'];
        if (authUser != null && authUser.isNotEmpty) {
          req.headers.set(
            'authorization',
            'Basic ${base64Encode(utf8.encode('$authUser:$authPass'))}',
          );
        }
        req.add(await File('${backupsDir.path}/$name').readAsBytes());
        final res = await req.close();
        await res.drain<void>();
        if (res.statusCode >= 200 && res.statusCode < 300) {
          (result['pushed'] as List).add(name);
        } else {
          (result['failed'] as List).add('$name (HTTP ${res.statusCode})');
        }
      } catch (err) {
        (result['failed'] as List).add('$name ($err)');
      }
    }
  } finally {
    client.close(force: true);
  }
  return result;
}

/// Retensi backup: simpan [keep] snapshot terbaru per jenis
/// (config-*.json / data-*.json). Dipanggil setelah tiap backup.
Future<int> pruneBackups(String dataDir, {int keep = 7}) async {
  final backupsDir = Directory('$dataDir/backups');
  if (!backupsDir.existsSync()) return 0;
  var removed = 0;
  for (final prefix in ['config-', 'data-']) {
    final files =
        backupsDir
            .listSync()
            .whereType<File>()
            .where(
              (f) =>
                  f.path.split(Platform.pathSeparator).last.startsWith(prefix),
            )
            .toList()
          ..sort((a, b) => b.path.compareTo(a.path));
    for (final f in files.skip(keep)) {
      try {
        await f.delete();
        removed++;
      } catch (_) {
        // best-effort
      }
    }
  }
  return removed;
}

/// Auto-backup harian (opt-out via TIKO_BACKUP_AUTO=false): tiap jam
/// periksa marker; bila sudah lewat [intervalHours], buat snapshot config
/// + data lalu jalankan retensi (keep default via TIKO_BACKUP_KEEP).
Timer startAutoBackup(
  String dataDir,
  String? configPath, {
  int intervalHours = 24,
  int keep = 7,
}) {
  final markerFile = File('$dataDir/backups/.last_auto_backup');
  Future<void> check() async {
    try {
      if (markerFile.existsSync()) {
        final last = DateTime.tryParse(await markerFile.readAsString());
        if (last != null &&
            DateTime.now().toUtc().difference(last) <
                Duration(hours: intervalHours)) {
          return;
        }
      }
      if (configPath != null) {
        await exportBackup(dataDir, configPath);
      }
      await exportDataBackup(dataDir);
      await pruneBackups(dataDir, keep: keep);
      await markerFile.parent.create(recursive: true);
      await markerFile.writeAsString(DateTime.now().toUtc().toIso8601String());
      final remote = await pushBackupsToRemote(dataDir);
      if (remote['enabled'] == true) {
        stdout.writeln(
          '[auto-backup] remote push: '
          '${(remote['pushed'] as List).length} ok, '
          '${(remote['failed'] as List).length} gagal',
        );
      }
      stdout.writeln('[auto-backup] snapshot config+data dibuat');
    } catch (err) {
      stderr.writeln('[auto-backup] gagal: $err');
    }
  }

  unawaited(check());
  return Timer.periodic(const Duration(hours: 1), (_) => unawaited(check()));
}

/// Nama variabel env per channel (GUI-P1-07) — setup via env + restart.
const Map<String, List<String>> _channelEnv = {
  'telegram': ['TG_TOKEN', 'TG_ALLOW', 'WHISPER_BIN', 'STT_API_KEY'],
  'discord': [
    'DISCORD_WEBHOOK',
    'DISCORD_BOT_TOKEN',
    'DISCORD_ALLOW',
    'DISCORD_APP_ID',
  ],
  'email': ['EMAIL_FROM', 'SMTP_HOST', 'SMTP_PORT', 'EMAIL_ALLOW'],
  'imap': [
    'IMAP_HOST',
    'IMAP_PORT',
    'IMAP_USER',
    'IMAP_PASSWORD',
    'IMAP_ALLOW',
    'IMAP_POLL_SEC',
  ],
  'whatsapp': [
    'WHATSAPP_PHONE_NUMBER_ID',
    'WHATSAPP_ACCESS_TOKEN',
    'WHATSAPP_VERIFY_TOKEN',
    'WHATSAPP_APP_SECRET',
  ],
  'slack': ['SLACK_WEBHOOK_URL', 'SLACK_BOT_TOKEN', 'SLACK_SIGNING_SECRET'],
  'line': ['LINE_CHANNEL_ACCESS_TOKEN', 'LINE_CHANNEL_SECRET'],
  'signal': ['SIGNAL_RPC_URL', 'SIGNAL_ACCOUNT', 'SIGNAL_ALLOW'],
  'matrix': ['MATRIX_HOMESERVER', 'MATRIX_ACCESS_TOKEN', 'MATRIX_ALLOW'],
  'openai': ['OPENAI_API_PORT', 'OPENAI_API_KEY'],
  'http': ['API_HOST', 'API_PORT'],
};

/// docs/81 — responder mDNS daemon-lifecycle (opt-in `api.mdns`).
MdnsResponder? _mdns;

/// Hostname tambahan dari env `API_ALLOWED_HOSTS` (dipisah koma) —
/// digabung dengan config `api.allowed_hosts`.
List<String>? _envAllowedHosts() {
  final raw = Platform.environment['API_ALLOWED_HOSTS'];
  if (raw == null || raw.trim().isEmpty) return null;
  return [
    for (final part in raw.split(','))
      if (part.trim().isNotEmpty) part.trim().toLowerCase(),
  ];
}

/// docs/81 — mulai mDNS bila `api.mdns: true`. Fail-honest: kegagalan
/// socket (port terpakai, permission) hanya dilaporkan ke stderr; daemon
/// tetap hidup dan dashboard tetap bisa diakses via IP.
/// docs/82 — direktori CA lokal: `api.tls_ca_dir` atau default `<dataDir>/tls`.
String _tlsCaDir(TikoRuntime rt) {
  final configured = rt.config.apiTlsCaDir;
  if (configured.isNotEmpty) return configured;
  return '${rt.dataDir}/tls';
}

/// docs/82 — bootstrap CA lokal + issue/renew sertifikat leaf saat daemon
/// start (api.tls opt-in). Return null bila fitur off atau gagal
/// (fail-honest: pesan ke stderr, HTTP biasa tetap jalan).
Future<LocalCaManager?> _setupTlsIfNeeded(TikoRuntime rt) async {
  final caDir = _tlsCaDir(rt);
  final ips = await lanIpAddresses();
  final ca = LocalCaManager(
    caDir: caDir,
    hostname: rt.config.apiMdnsHostname,
    ipAddresses: [for (final a in ips) a.address],
  );
  final error = await ca.ensure();
  if (error != null) {
    stderr.writeln('api.tls: $error');
    return null;
  }
  stdout.writeln(
    'api.tls: CA lokal siap di $caDir — HTTPS di port '
    '${rt.config.apiTlsPort} (renewal otomatis < ${ca.renewMarginDays} hari).',
  );
  return ca;
}

/// docs/83 — terbitkan sertifikat klien via LocalCaManager; bungkus hasil
/// menjadi respons endpoint (p12 base64 + PEM + kedaluwarsa).
Future<Map<String, dynamic>> _issueClientCert(
  LocalCaManager ca,
  Map<String, dynamic> body,
) async {
  final deviceId = (body['device_id'] as String?)?.trim() ?? '';
  final password = body['password'] is String
      ? body['password'] as String
      : '';
  final days = body['days'] is int && (body['days'] as int) >= 1 && (body['days'] as int) <= 3650
      ? body['days'] as int
      : 365;
  final error = await ca.issueClientCert(
    deviceId: deviceId,
    days: days,
    p12Password: password,
  );
  if (error != null) {
    throw StateError(error);
  }
  final slug = clientCertSlug(deviceId);
  final crt = File('${ca.caDir}/clients/$slug.crt');
  final p12 = File('${ca.caDir}/clients/$slug.p12');
  final notAfter = await ca.leafNotAfter();
  return {
    'ok': true,
    'device_id': slug,
    'days': days,
    'crt_pem': crt.existsSync() ? crt.readAsStringSync() : null,
    'p12_base64':
        p12.existsSync() ? base64Encode(p12.readAsBytesSync()) : null,
    'password_protected': password.isNotEmpty,
    'issued_at': DateTime.now().toUtc().toIso8601String(),
    if (notAfter != null) 'ca_not_after': notAfter.toIso8601String(),
  };
}

/// docs/82 — pasang root CA ke trust store OS. Dijalankan hanya dari
/// endpoint loopback `/v1/tls/install-trust` (fail-closed di gateway);
/// OS menampilkan prompt admin/UAC — by design tidak bisa senyap.
Future<Map<String, dynamic>> _installTrustedCa(String caDir) async {
  final crtPath = '$caDir/ca.crt';
  if (!File(crtPath).existsSync()) {
    return {'ok': false, 'error': 'ca.crt tidak ditemukan di $caDir'};
  }
  final os = Platform.operatingSystem;
  try {
    ProcessResult result;
    if (os == 'macos') {
      final escaped = crtPath.replaceAll("'", r"'\''");
      result = await Process.run('/usr/bin/osascript', <String>[
        '-e',
        'do shell script "security add-trusted-cert -d -r trustRoot '
            '-k /Library/Keychains/System.keychain \'$escaped\'" '
            'with administrator privileges',
      ]);
    } else if (os == 'windows') {
      result = await Process.run('powershell', <String>[
        '-NoProfile',
        '-Command',
        "Start-Process certutil -ArgumentList '-addstore','-f','Root',"
            "'$crtPath' -Verb RunAs -Wait",
      ]);
    } else {
      // docs/84 — Linux bervariasi: Debian/Ubuntu pakai
      // update-ca-certificates; Fedora/RHEL/openSUSE pakai update-ca-trust.
      // Coba keduanya, jujur bila keduanya tidak ada (fail-closed).
      final deb = await Process.run('pkexec', <String>[
        'sh',
        '-c',
        'cp "$crtPath" /usr/local/share/ca-certificates/tiko-local-ca.crt '
            '&& update-ca-certificates',
      ]);
      if (deb.exitCode == 0) {
        return {'ok': true, 'os': os};
      }
      final debErr = '${deb.stderr}'.trim();
      final rh = await Process.run('pkexec', <String>[
        'sh',
        '-c',
        'cp "$crtPath" /etc/pki/ca-trust/source/anchors/tiko-local-ca.crt '
            '&& update-ca-trust extract',
      ]);
      if (rh.exitCode == 0) {
        return {'ok': true, 'os': os};
      }
      final rhErr = '${rh.stderr}'.trim();
      return {
        'ok': false,
        'os': os,
        'error': 'update-ca-certificates: ${debErr.isEmpty ? deb.exitCode : debErr}; '
            'update-ca-trust: ${rhErr.isEmpty ? rh.exitCode : rhErr} — '
            'lihat docs/82 §5 untuk langkah manual',
      };
    }
    if (result.exitCode != 0) {
      final stderrText = '${result.stderr}'.trim();
      return {
        'ok': false,
        'os': os,
        'error': stderrText.isEmpty
            ? 'installer exit ${result.exitCode} — lihat docs/82 §5 '
                'untuk langkah manual'
            : stderrText,
      };
    }
    return {'ok': true, 'os': os};
  } catch (e) {
    return {'ok': false, 'os': os, 'error': '$e'};
  }
}

Future<void> _startMdnsIfNeeded(TikoRuntime rt, int port) async {
  if (!rt.config.apiMdns) return;
  final bindHost = (Platform.environment['API_HOST'] ?? rt.config.apiHost)
      .toLowerCase();
  if (const {'127.0.0.1', 'localhost', '::1'}.contains(bindHost)) {
    stderr.writeln(
      'api.mdns aktif tetapi bind masih loopback ($bindHost) — perangkat '
      'lain tidak akan bisa terhubung. Set API_HOST=0.0.0.0 (atau '
      'api.host) agar LAN bisa mengakses ${rt.config.apiMdnsHostname}.',
    );
    return;
  }
  final responder = MdnsResponder(
    hostname: rt.config.apiMdnsHostname,
    addressProvider: lanIpAddresses,
  );
  final error = await responder.start();
  if (error != null) {
    stderr.writeln('$error — akses via nama mungkin tidak berfungsi; '
        'gunakan IP LAN atau hosts file manual.');
    return;
  }
  _mdns = responder;
  stdout.writeln(
    'mDNS: ${rt.config.apiMdnsHostname} di-announce di LAN '
    '(dashboard: http://${rt.config.apiMdnsHostname}:$port/).',
  );
}

/// docs/81 — hint akses LAN saat bind non-loopback.
void _printLanHint(TikoRuntime rt, int port) {
  final bindHost = (Platform.environment['API_HOST'] ?? rt.config.apiHost)
      .toLowerCase();
  if (const {'127.0.0.1', 'localhost', '::1'}.contains(bindHost)) return;
  final extra = [
    ...rt.config.apiAllowedHosts,
    ...?_envAllowedHosts(),
  ];
  final names = extra.isEmpty
      ? '(set api.allowed_hosts atau API_ALLOWED_HOSTS untuk nama custom '
          'seperti tiko.local)'
      : 'nama diizinkan: ${extra.join(', ')}';
  stderr.writeln(
    'Bind non-loopback ($bindHost): dashboard bisa diakses perangkat LAN '
    'via IP/Nama host. Perhatian: cookie sesi UI ${rt.config.apiUiCookieLan
        ? 'AKTIF otomatis (api.ui_cookie_lan: true) — dashboard terbuka '
            'untuk seisi jaringan'
        : 'tidak diterbitkan otomatis — perangkat LAN wajib memakai bearer '
            'token'}; $names.',
  );
}

/// Auto-open the web dashboard after the HTTP server starts (Jalur A fase 2).
/// Hanya untuk bind loopback; daemon yang di-spawn app Flutter desktop /
/// scheduler lain menyetel TIKO_NO_BROWSER=1 agar tidak ada tab ekstra.
void _openLocalBrowser(String url) {
  final env = Platform.environment;
  if (env['TIKO_NO_BROWSER'] == '1' || env['TIKO_OPEN_BROWSER'] == '0') {
    return;
  }
  final bind = (env['API_HOST'] ?? '127.0.0.1').toLowerCase();
  if (bind != '127.0.0.1' && bind != 'localhost' && bind != '::1') return;
  final command = Platform.isWindows
      ? 'cmd'
      : Platform.isMacOS
      ? 'open'
      : 'xdg-open';
  final arguments = Platform.isWindows ? ['/c', 'start', '', url] : [url];
  Process.run(command, arguments).ignore();
}

String? _findWebRoot() {
  // Jalur A fase 3: satu-satunya web UI adalah hasil `flutter build web`;
  // dashboard vanilla apps/agentd/web sudah dipensiunkan (lihat docs/10).
  final env = Platform.environment['WEB_ROOT'];
  if (env != null && env.isNotEmpty && File('$env/index.html').existsSync()) {
    return env;
  }
  for (final c in [
    'apps/agent_flutter/build/web',
    '${Directory.current.path}/apps/agent_flutter/build/web',
    '../apps/agent_flutter/build/web',
    // cwd = apps/agent_flutter (build langsung di direktori project Flutter)
    'build/web',
  ]) {
    if (File('$c/index.html').existsSync()) return c;
  }
  return null;
}

class _WhatsAppReplyGateway implements Gateway {
  _WhatsAppReplyGateway(
    this.gateway, {
    this.tts,
    this.replyVoice = false,
    this.replyVoiceMaxChars = 1000,
  });
  final WhatsAppGateway gateway;

  /// docs/89 — balasan suara per-channel (docs/86): bila knob aktif,
  /// provider TTS terpasang, pesan terakhir nomor ini suara, teks pendek,
  /// dan tanpa tombol, kirim sebagai audio; gagal jatuh balik ke teks
  /// (fail-open — balasan tidak pernah hilang).
  final TtsProvider? tts;
  final bool replyVoice;
  final int replyVoiceMaxChars;

  @override
  String get channel => 'whatsapp';

  @override
  Stream<InboundMessage> get inbound => const Stream.empty();

  @override
  Future<void> send(OutboundMessage m) async {
    final session = m.sessionKey.startsWith('wa:')
        ? m.sessionKey.substring(3)
        : '';
    if (session.isEmpty) return;
    if (replyVoice &&
        tts != null &&
        gateway.lastMessageWasVoice(session) &&
        m.buttons.isEmpty &&
        m.text.trim().isNotEmpty &&
        m.text.trim().length <= replyVoiceMaxChars) {
      try {
        final bytes = await tts!.synthesize(m.text);
        await gateway.sendAudio(session, bytes);
        return;
      } catch (_) {
        // fail-open: lanjut ke jalur teks biasa.
      }
    }
    await gateway.sendText(session, m.text);
  }

  @override
  Future<void> sendTyping(String sessionKey) async {}

  @override
  Future<void> close() async {}
}

class _SlackReplyGateway implements Gateway {
  _SlackReplyGateway(this.gateway);
  final SlackGateway gateway;

  @override
  String get channel => 'slack';

  @override
  Stream<InboundMessage> get inbound => const Stream.empty();

  @override
  Future<void> send(OutboundMessage m) async {
    final channel = m.sessionKey.startsWith('slack:')
        ? m.sessionKey.substring(6)
        : '';
    if (channel.isEmpty) return;
    await gateway.send(m.text, channel: channel);
  }

  @override
  Future<void> sendTyping(String sessionKey) async {}

  @override
  Future<void> close() async {}
}

class _CollectGateway implements Gateway {
  _CollectGateway(this.completer);
  final Completer<String> completer;

  @override
  String get channel => 'http';

  @override
  Stream<InboundMessage> get inbound => const Stream.empty();

  @override
  Future<void> send(OutboundMessage m) async {
    if (!completer.isCompleted) completer.complete(m.text);
  }

  @override
  Future<void> sendTyping(String sessionKey) async {}

  @override
  Future<void> close() async {}
}

String _baseName(String path) {
  final idx = path.lastIndexOf('/');
  return idx < 0 ? path : path.substring(idx + 1);
}

/// Fase C — mapper payload tim REST → [BotTeamDoc] tersimpan. Persona
/// wajib (satu-satunya pembeda perilaku antar anggota); tanpa allowlist
/// berarti anggota berjalan tanpa tool (fail-closed, kontrak agent_team).
Future<BotTeamDoc> _saveTeam(
  TikoRuntime rt,
  String id,
  Map<String, dynamic> body,
) async {
  final name = ((body['name'] as String?) ?? '').trim();
  final membersBody = body['members'];
  final members = membersBody is List
      ? _parseTeamMembers(membersBody)
      : const <AgentSpec>[];
  if (name.isEmpty) {
    throw ApiRequestException(400, 'invalid_request', 'name wajib diisi');
  }
  if (members.isEmpty) {
    throw ApiRequestException(
      400,
      'invalid_request',
      'members wajib berupa daftar 1..12 anggota ({id, prompt, ...})',
    );
  }
  final doc = BotTeamDoc(
    id: id,
    name: name,
    description: (body['description'] as String?) ?? '',
    members: members,
  );
  await rt.botTeamStore.save(doc);
  return doc;
}

List<AgentSpec> _parseTeamMembers(Object? raw) {
  if (raw is! List) {
    throw ApiRequestException(
      400,
      'invalid_request',
      'members wajib berupa daftar',
    );
  }
  if (raw.isEmpty || raw.length > 12) {
    throw ApiRequestException(
      400,
      'invalid_request',
      'members wajib 1..12 anggota',
    );
  }
  final out = <AgentSpec>[];
  for (final item in raw) {
    if (item is! Map) {
      throw ApiRequestException(400, 'invalid_request', 'member harus objek');
    }
    final m = Map<String, dynamic>.from(item);
    m['system_prompt'] ??= m.remove('prompt');
    m['tool_allowlist'] ??= m.remove('tools');
    m['model_tier'] ??= m.remove('tier');
    m['max_turns'] ??= m.remove('max_turns');
    final spec = AgentSpec.fromJson(m);
    if (spec.id.trim().isEmpty || spec.systemPrompt.trim().isEmpty) {
      throw ApiRequestException(
        400,
        'invalid_request',
        'member butuh id dan prompt',
      );
    }
    out.add(
      AgentSpec(
        id: spec.id.trim(),
        role: spec.role,
        systemPrompt: spec.systemPrompt.trim(),
        toolAllowlist: spec.toolAllowlist,
        modelTier: spec.modelTier,
        maxTurns: spec.maxTurns,
      ),
    );
  }
  return out;
}
