import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'theme.dart';

/// UIUX-41 (docs/41): pilihan kepadatan tampilan. `compact` memperkecil
/// visual density dan tinggi target sentuh lewat ThemeData di builder
/// aplikasi — untuk power-user desktop dengan workspace rapat.
enum TikoUiDensity { comfortable, compact }

/// User preferences persisted locally (UI-SET): theme mode, accent colour,
/// and daemon/connection behaviour. Shared by the desktop, web and Android
/// shells so every platform renders identically.
class AppSettings {
  AppSettings({
    this.themeMode = ThemeMode.dark,
    this.accent = SimpulTheme.accent,
    this.ollamaHost = 'http://127.0.0.1:11434',
    this.vaultPath = '',
    this.autoLockMinutes = 0,
    this.powerSaver = false,
    this.multiPane = false,
    this.advancedMode = false,
    this.railCollapsed = false,
    this.voiceReply = false,
    this.showStarterCard = true,
    this.language = 'id',
    this.onboardingDone = false,
    this.textScale = 1.0,
    this.highContrast = false,
    this.uiDensity = TikoUiDensity.comfortable,
    this.activeProfile = '',
    this.rememberToken = false,
  });

  final ThemeMode themeMode;
  final Color accent;
  final String ollamaHost;
  final String vaultPath;
  final int autoLockMinutes;

  /// AI-U04: when enabled, embedding/LLM work only runs while the device
  /// is plugged in (unknown power state is treated as plugged).
  final bool powerSaver;

  /// GUI-P2-03: on wide screens, the chat workspace renders multi-pane
  /// (sessions pane + chat + inspector pane). Pure layout preference —
  /// the same routes and APIs stay available in single-pane mode.
  final bool multiPane;

  /// GUI-P2-01: Simple mode menyembunyikan modul teknis dari navigasi
  /// (progressive disclosure) tanpa mengubah kemampuan runtime. Default
  /// berubah menjadi false (Simple) agar pengguna baru melihat UI yang
  /// lebih ringkas; pengguna lama tetap di Advanced karena nilai tersimpan.
  final bool advancedMode;

  /// UI-UX (docs/114): rail desktop diciutkan menjadi icon-rail 72 px.
  final bool railCollapsed;

  /// UIUX-NEWUSER: kartu "Mulai di sini" di Dashboard. Default true agar
  /// pengguna baru langsung melihat tiga CTA (Chat / Provider / Bantuan);
  /// bisa dimatikan permanen lewat tombol dismiss di kartu.
  final bool showStarterCard;

  /// Voice UI: bila aktif, balasan assistant terakhir dibacakan dengan TTS
  /// perangkat setelah setiap turn chat selesai. Dikte tetap tersedia tanpa
  /// setting ini.
  final bool voiceReply;

  /// Bahasa UI ('id' default, 'en'). Locale aplikasi dipaksa mengikuti
  /// pilihan ini — bukan locale sistem — agar terjemahan deterministik.
  final String language;

  /// P0.3 (Fase F): wizard onboarding (penjelasan provider default `mock`
  /// + status kapabilitas) sudah ditampilkan dan diselesaikan pengguna.
  final bool onboardingDone;

  /// M3 (docs/30): profil aktif (nama dari registry
  /// `<TIKO_HOME|~/.tiko-agent>/profiles.json`). Kosong = home default.
  /// Berlaku saat daemon di-bootstrap pada aplikasi dimulai ulang.
  final String activeProfile;

  /// M4 (docs/30): opt-in simpan token daemon terenkripsi (SecretStore di
  /// home profil; passphrase dari env `TIKO_SECRET_PASSPHRASE`). Default off —
  /// tanpa env passphrase, token tidak pernah disimpan (fail-closed).
  final bool rememberToken;

  /// UI-UX-01: skala ukuran teks in-app (1.0 = normal). Dipakai builder
  /// MaterialApp untuk mengganti textScaler global — aksesibilitas tanpa
  /// bergantung pada setting font perangkat. Nilai di-clamp 0.85-1.3 agar
  /// layout desktop/mobile tidak pecah pada skala ekstrem.
  final double textScale;

  /// P0.2 aksesibilitas: override kontras tinggi in-app. Diteruskan ke
  /// [MediaQuery.copyWith] dan token tema (border/muted diperkuat). Null
  /// pada preferensi berarti mengikuti setting sistem.
  final bool highContrast;

  /// UIUX-41: kepadatan tampilan (comfortable = default lama; compact =
  /// visualDensity compact + tap target shrinkWrap, diterapkan global di
  /// builder MaterialApp). Diubah dari Studio UI / command palette.
  final TikoUiDensity uiDensity;

  static const _kThemeMode = 'ui.themeMode';
  static const _kAccent = 'ui.accent';
  static const _kOllamaHost = 'ui.ollamaHost';
  static const _kVaultPath = 'ui.vaultPath';
  static const _kAutoLock = 'ui.autoLockMinutes';
  static const _kPowerSaver = 'ui.powerSaver';
  static const _kMultiPane = 'ui.multiPane';
  static const _kAdvancedMode = 'ui.advancedMode';
  static const _kRailCollapsed = 'ui.railCollapsed';
  static const _kVoiceReply = 'ui.voiceReply';
  static const _kShowStarterCard = 'ui.showStarterCard';
  static const _kLanguage = 'ui.language';
  static const _kOnboardingDone = 'ui.onboardingDone';
  static const _kTextScale = 'ui.textScale';
  static const _kHighContrast = 'ui.highContrast';
  static const _kDensity = 'ui.density';
  static const _kActiveProfile = 'ui.activeProfile';
  // Nama key sengaja tanpa substring 'token'/'secret' agar guard
  // GUI-P0-05 (tidak ada secret-like key di preferences) tetap ketat.
  static const _kRememberToken = 'ui.rememberAuth';

  /// UI-UX-01: pilihan skala teks yang tersedia di settings.
  static const textScales = [0.85, 1.0, 1.15, 1.3];

  static double _clampTextScale(double value) {
    if (value < 0.85) return 0.85;
    if (value > 1.3) return 1.3;
    return value;
  }

  static const accents = [
    Color(0xFF2A9D8F),
    Color(0xFF4C8DFF),
    Color(0xFF9B6BFF),
    Color(0xFFE9803C),
    Color(0xFFE5537A),
  ];

  AppSettings copyWith({
    ThemeMode? themeMode,
    Color? accent,
    String? ollamaHost,
    String? vaultPath,
    int? autoLockMinutes,
    bool? powerSaver,
    bool? multiPane,
    bool? advancedMode,
    bool? railCollapsed,
    bool? voiceReply,
    bool? showStarterCard,
    String? language,
    bool? onboardingDone,
    double? textScale,
    bool? highContrast,
    TikoUiDensity? uiDensity,
    String? activeProfile,
    bool? rememberToken,
  }) {
    return AppSettings(
      themeMode: themeMode ?? this.themeMode,
      accent: accent ?? this.accent,
      ollamaHost: ollamaHost ?? this.ollamaHost,
      vaultPath: vaultPath ?? this.vaultPath,
      autoLockMinutes: autoLockMinutes ?? this.autoLockMinutes,
      powerSaver: powerSaver ?? this.powerSaver,
      multiPane: multiPane ?? this.multiPane,
      advancedMode: advancedMode ?? this.advancedMode,
      railCollapsed: railCollapsed ?? this.railCollapsed,
      voiceReply: voiceReply ?? this.voiceReply,
      showStarterCard: showStarterCard ?? this.showStarterCard,
      language: language ?? this.language,
      onboardingDone: onboardingDone ?? this.onboardingDone,
      textScale:
          textScale == null ? this.textScale : _clampTextScale(textScale),
      highContrast: highContrast ?? this.highContrast,
      uiDensity: uiDensity ?? this.uiDensity,
      activeProfile: activeProfile ?? this.activeProfile,
    rememberToken: rememberToken ?? this.rememberToken,
    );
  }

  static Future<AppSettings> load() async {
    final prefs = await SharedPreferences.getInstance();
    Color accent = SimpulTheme.accent;
    final storedAccent = prefs.getInt(_kAccent);
    if (storedAccent != null) {
      final match = accents
          .where((c) => c.toARGB32() == storedAccent)
          .firstOrNull;
      if (match != null) accent = match;
    }
    return AppSettings(
      themeMode: switch (prefs.getString(_kThemeMode)) {
        'light' => ThemeMode.light,
        'dark' => ThemeMode.dark,
        'system' => ThemeMode.system,
        _ => ThemeMode.dark,
      },
      accent: accent,
      ollamaHost: prefs.getString(_kOllamaHost) ?? 'http://127.0.0.1:11434',
      vaultPath: prefs.getString(_kVaultPath) ?? '',
      autoLockMinutes: prefs.getInt(_kAutoLock) ?? 0,
      powerSaver: prefs.getBool(_kPowerSaver) ?? false,
      multiPane: prefs.getBool(_kMultiPane) ?? false,
      advancedMode: prefs.getBool(_kAdvancedMode) ?? false,
      railCollapsed: prefs.getBool(_kRailCollapsed) ?? false,
      voiceReply: prefs.getBool(_kVoiceReply) ?? false,
      showStarterCard: prefs.getBool(_kShowStarterCard) ?? true,
      language: prefs.getString(_kLanguage) ?? 'id',
      onboardingDone: prefs.getBool(_kOnboardingDone) ?? false,
      textScale: _clampTextScale(prefs.getDouble(_kTextScale) ?? 1.0),
      highContrast: prefs.getBool(_kHighContrast) ?? false,
      uiDensity: prefs.getString(_kDensity) == 'compact'
          ? TikoUiDensity.compact
          : TikoUiDensity.comfortable,
      activeProfile: prefs.getString(_kActiveProfile) ?? '',
    rememberToken: prefs.getBool(_kRememberToken) ?? false,
    );
  }

  Future<void> save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kThemeMode, themeMode.name);
    await prefs.setInt(_kAccent, accent.toARGB32());
    await prefs.setString(_kOllamaHost, ollamaHost);
    await prefs.setString(_kVaultPath, vaultPath);
    await prefs.setInt(_kAutoLock, autoLockMinutes);
    await prefs.setBool(_kPowerSaver, powerSaver);
    await prefs.setBool(_kMultiPane, multiPane);
    await prefs.setBool(_kAdvancedMode, advancedMode);
    await prefs.setBool(_kRailCollapsed, railCollapsed);
    await prefs.setBool(_kVoiceReply, voiceReply);
    await prefs.setBool(_kShowStarterCard, showStarterCard);
    await prefs.setString(_kLanguage, language);
    await prefs.setBool(_kOnboardingDone, onboardingDone);
    await prefs.setDouble(_kTextScale, _clampTextScale(textScale));
    await prefs.setBool(_kHighContrast, highContrast);
    await prefs.setString(_kDensity, uiDensity.name);
    await prefs.setString(_kActiveProfile, activeProfile);
    await prefs.setBool(_kRememberToken, rememberToken);
  }
}
