import 'package:flutter/material.dart';

/// Shared motion preference for Flutter surfaces. Covers Android/web's
/// disableAnimations and platform Reduce Motion (including iOS/macOS).
bool prefersReducedMotion(BuildContext context) {
  final media = MediaQuery.of(context);
  return media.disableAnimations ||
      WidgetsBinding
          .instance
          .platformDispatcher
          .accessibilityFeatures
          .reduceMotion;
}

/// UI-UX-M1 (P4): token gerak terpusat — satu sumber durasi/curve untuk
/// seluruh animasi chat agar ritme transisi konsisten dan mudah
/// di-tuning (120-300 ms = responsif, tidak dramatis; 900/1400 ms khusus
/// animasi ambience berulang). Lihat Nielsen Norman, "Animation for
/// Attention and Comprehension".
abstract final class TikoMotion {
  static const durationXs = Duration(milliseconds: 120);
  static const durationSm = Duration(milliseconds: 160);
  static const durationMd = Duration(milliseconds: 200);
  static const durationLg = Duration(milliseconds: 300);
  static const durationTypingWave = Duration(milliseconds: 900);
  static const durationSweep = Duration(milliseconds: 1400);
  static const Curve easeOut = Curves.easeOutCubic;
  static const Curve easeIn = Curves.easeIn;
}

/// UI-UX (docs/108): splash factory hormat reduce motion. InkSparkle
/// (default tema) tidak otomatis berhenti saat reduce-motion aktif —
/// pilih NoSplash bila preferensi gerak minimal terdeteksi. Feedback
/// tekan tidak hilang: highlight dan tap state Material tetap bekerja.
InteractiveInkFeatureFactory tikoSplashFor(bool reduceMotion) =>
    reduceMotion ? NoSplash.splashFactory : InkSparkle.splashFactory;

double _contrastRatio(Color first, Color second) {
  final firstLuminance = first.computeLuminance();
  final secondLuminance = second.computeLuminance();
  final lighter = firstLuminance > secondLuminance
      ? firstLuminance
      : secondLuminance;
  final darker = firstLuminance > secondLuminance
      ? secondLuminance
      : firstLuminance;
  return (lighter + 0.05) / (darker + 0.05);
}

Color _accessibleAccentForeground(Brightness brightness, Color accent) {
  final background = TikoTheme.surface(brightness);
  if (_contrastRatio(accent, background) >= 4.5) return accent;
  final source = HSLColor.fromColor(accent);
  for (var step = 1; step <= 50; step++) {
    final amount = step * 0.015;
    final lightness = brightness == Brightness.light
        ? (source.lightness - amount).clamp(0.0, 1.0).toDouble()
        : (source.lightness + amount).clamp(0.0, 1.0).toDouble();
    final candidate = source.withLightness(lightness).toColor();
    if (_contrastRatio(candidate, background) >= 4.5) return candidate;
  }
  return brightness == Brightness.light ? Colors.black : Colors.white;
}

Color _onAccent(Color accent) =>
    _contrastRatio(Colors.black, accent) >= _contrastRatio(Colors.white, accent)
    ? Colors.black
    : Colors.white;

/// ScrollBehavior aplikasi: scrollbar tematik tampil di semua platform —
/// desktop adalah target utama dan pengguna mouse butuh indikator posisi
/// scroll pada daftar panjang.
class TikoScrollBehavior extends MaterialScrollBehavior {
  const TikoScrollBehavior();

  @override
  Widget buildScrollbar(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) => Scrollbar(controller: details.controller, child: child);
}

/// Shared Tiko design tokens for web and responsive Flutter surfaces.
abstract final class TikoTheme {
  // Layout breakpoints shared by the app shell and feature panels.
  static const desktopBreakpoint = 1100.0;

  /// Density resmi untuk baris aksi inline (pesan chat, panel sempit);
  /// satu-satunya pengecualian dari density standar tema.
  static const denseControls = VisualDensity.compact;
  static const multiPaneBreakpoint = 1360.0;
  static const wideGridBreakpoint = 720.0;
  // Dark palette (default) — suhu hangat-hijau sesuai laporan UI/UX
  // Grok (Des 2026): hierarki lewat suhu warna, bukan elevation.
  static const bg = Color(0xFF11130F);
  static const panel = Color(0xFF181B15);
  static const accent = Color(0xFF3DDC97);
  static const userBubble = Color(0xFF243028);
  static const botBubble = Color(0xFF22271E);
  static const border = Color(0xFF343A2E);
  static const muted = Color(0xFFA8A496);
  static const warn = Color(0xFFE6B15A);
  static const danger = Color(0xFFE07A5F);

  // Extended surface states (GUI-P0-01): raised cards, hover/selected rows
  // and the modal scrim.
  static const surfaceRaised = Color(0xFF22271E);
  static const surfaceHover = Color(0xFF2A3128);
  static const surfaceSelected = Color(0xFF333B2F);
  static const surfaceOverlay = Color(0x99000000);

  // Status colours beyond warning/danger.
  static const success = Color(0xFF57B48A);
  static const info = Color(0xFF5B9BD5);

  // Light palette.
  static const bgLight = Color(0xFFF3EFE6);
  static const panelLight = Color(0xFFFBF9F4);
  static const userBubbleLight = Color(0xFFE4E8DC);
  static const botBubbleLight = Color(0xFFEFEDE6);
  static const borderLight = Color(0xFFD9D1C3);
  static const mutedLight = Color(0xFF6E6A5E);

  /// WCAG 1.4.3 AA di light bg: 5.02:1 (vs `#9C6F08` lama yang hanya 4.14:1).
  static const warnLight = Color(0xFF8A6306);
  static const dangerLight = Color(0xFFB23A24);

  // Extended surface states, light variant.
  static const surfaceRaisedLight = Color(0xFFFAFBFC);
  static const surfaceHoverLight = Color(0xFFEDE8DD);
  static const surfaceSelectedLight = Color(0xFFDFE5D8);
  static const surfaceOverlayLight = Color(0x66000000);

  // Status colours, light variant.
  static const successLight = Color(0xFF1E7A4F);
  static const infoLight = Color(0xFF2264A5);

  // Spacing scale.
  static const s = 4.0;
  static const m = 8.0;
  static const l = 12.0;
  static const xl = 16.0;
  static const xxl = 24.0;
  static const xxxl = 32.0;

  // Radius scale.
  static const radiusSmall = 8.0;
  static const radius = 12.0;
  static const radiusLarge = 16.0;
  static const radiusPill = 24.0;

  // High-contrast body text (flat design keeps hierarchy on surfaces).
  static const textHigh = Color(0xFFEBE7DC);
  static const textHighLight = Color(0xFF1A1814);

  static Color surface(Brightness brightness) =>
      brightness == Brightness.dark ? panel : panelLight;

  static Color background(Brightness brightness) =>
      brightness == Brightness.dark ? bg : bgLight;

  /// P0.2 aksesibilitas: mode kontras tinggi memperkuat border dan teks
  /// sekunder. Nilai diuji >= 3:1 terhadap latar dark/light (WCAG 1.4.11
  /// non-text); dark `#787E70` = 4.95:1, light `#6B7280` = 4.47:1.
  static Color outline(Brightness brightness, {bool highContrast = false}) =>
      highContrast
      ? (brightness == Brightness.dark
            ? const Color(0xFF787E70)
            : const Color(0xFF6B7280))
      : (brightness == Brightness.dark ? border : borderLight);

  static Color mutedText(Brightness brightness, {bool highContrast = false}) =>
      highContrast
      ? (brightness == Brightness.dark
            ? const Color(0xFFD6D2C6)
            : const Color(0xFF44473C))
      : (brightness == Brightness.dark ? muted : mutedLight);

  static Color bubble(Brightness brightness, {required bool user}) =>
      brightness == Brightness.dark
      ? (user ? userBubble : botBubble)
      : (user ? userBubbleLight : botBubbleLight);

  static Color warning(Brightness brightness) =>
      brightness == Brightness.dark ? warn : warnLight;

  static Color dangerColor(Brightness brightness) =>
      brightness == Brightness.dark ? danger : dangerLight;

  static Color raised(Brightness brightness) =>
      brightness == Brightness.dark ? surfaceRaised : surfaceRaisedLight;

  static Color hover(Brightness brightness) =>
      brightness == Brightness.dark ? surfaceHover : surfaceHoverLight;

  static Color selected(Brightness brightness) =>
      brightness == Brightness.dark ? surfaceSelected : surfaceSelectedLight;

  static Color overlay(Brightness brightness) =>
      brightness == Brightness.dark ? surfaceOverlay : surfaceOverlayLight;

  static Color successColor(Brightness brightness) =>
      brightness == Brightness.dark ? success : successLight;

  static Color infoColor(Brightness brightness) =>
      brightness == Brightness.dark ? info : infoLight;

  static Color bodyText(Brightness brightness) =>
      brightness == Brightness.dark ? textHigh : textHighLight;

  static TextTheme textTheme(Brightness brightness) => const TextTheme(
    titleLarge: pageTitle,
    titleMedium: sectionTitle,
    bodyMedium: body,
    bodySmall: caption,
    labelLarge: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
  ).apply(bodyColor: bodyText(brightness), displayColor: bodyText(brightness));

  static OutlineInputBorder _inputBorder(
    Brightness brightness, {
    Color? color,
    double width = 1,
  }) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(radius),
    borderSide: BorderSide(color: color ?? outline(brightness), width: width),
  );

  static ThemeData theme(
    Brightness brightness,
    Color accentColor, {
    bool highContrast = false,
  }) {
    final accentForeground = _accessibleAccentForeground(
      brightness,
      accentColor,
    );
    final onAccent = _onAccent(accentColor);
    final scheme =
        ColorScheme.fromSeed(
          seedColor: accentColor,
          brightness: brightness,
        ).copyWith(
          primary: accentColor,
          onPrimary: onAccent,
          surface: surface(brightness),
          outline: outline(brightness, highContrast: highContrast),
          outlineVariant: outline(brightness, highContrast: highContrast),
          onSurface: bodyText(brightness),
          onSurfaceVariant: mutedText(brightness),
        );
    final border = outline(brightness, highContrast: highContrast);
    final onSelect = selected(brightness);
    return ThemeData(
      brightness: brightness,
      scaffoldBackgroundColor: background(brightness),
      colorScheme: scheme,
      visualDensity: VisualDensity.standard,
      dividerColor: border,
      dividerTheme: DividerThemeData(color: border, thickness: 1, space: 1),
      useMaterial3: true,
      splashFactory: InkSparkle.splashFactory,
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
          TargetPlatform.iOS: FadeForwardsPageTransitionsBuilder(),
          TargetPlatform.linux: FadeForwardsPageTransitionsBuilder(),
          TargetPlatform.macOS: FadeForwardsPageTransitionsBuilder(),
          TargetPlatform.windows: FadeForwardsPageTransitionsBuilder(),
        },
      ),
      textTheme: textTheme(brightness),
      iconTheme: IconThemeData(
        color: mutedText(brightness, highContrast: highContrast),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: background(brightness),
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: pageTitle.copyWith(color: bodyText(brightness)),
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: 68,
        backgroundColor: surface(brightness),
        indicatorColor: selected(brightness),
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        labelTextStyle: WidgetStateProperty.resolveWith(
          (states) => TextStyle(
            color: states.contains(WidgetState.selected)
                ? bodyText(brightness)
                : mutedText(brightness),
            fontSize: 12,
            fontWeight: states.contains(WidgetState.selected)
                ? FontWeight.w600
                : FontWeight.w500,
          ),
        ),
        iconTheme: WidgetStateProperty.resolveWith(
          (states) => IconThemeData(
            color: states.contains(WidgetState.selected)
                ? bodyText(brightness)
                : mutedText(brightness),
          ),
        ),
      ),
      listTileTheme: ListTileThemeData(
        selectedColor: bodyText(brightness),
        selectedTileColor: selected(brightness),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusSmall),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          minimumSize: const Size.square(44),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radiusSmall),
          ),
        ),
      ),
      cardTheme: CardThemeData(
        color: raised(brightness),
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusLarge),
          side: BorderSide(color: border),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: raised(brightness),
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusLarge),
          side: BorderSide(color: border),
        ),
        titleTextStyle: pageTitle.copyWith(color: bodyText(brightness)),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: brightness == Brightness.dark
            ? surfaceHover
            : surfaceHoverLight,
        contentTextStyle: body.copyWith(color: bodyText(brightness)),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radius),
          side: BorderSide(color: border),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: brightness == Brightness.dark
            ? surfaceHover
            : surfaceHoverLight,
        hintStyle: TextStyle(color: mutedText(brightness)),
        helperStyle: TextStyle(color: mutedText(brightness)),
        contentPadding: const EdgeInsets.symmetric(horizontal: xl, vertical: l),
        border: _inputBorder(brightness),
        enabledBorder: _inputBorder(brightness),
        focusedBorder: _inputBorder(
          brightness,
          color: accentForeground,
          width: 1.5,
        ),
        errorBorder: _inputBorder(brightness, color: dangerColor(brightness)),
        focusedErrorBorder: _inputBorder(
          brightness,
          color: dangerColor(brightness),
          width: 1.5,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: accentColor,
          foregroundColor: onAccent,
          elevation: 0,
          minimumSize: const Size(0, 40),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radius),
          ),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: raised(brightness),
          foregroundColor: bodyText(brightness),
          elevation: 0,
          minimumSize: const Size(0, 40),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radius),
            side: BorderSide(color: border),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: bodyText(brightness),
          minimumSize: const Size(0, 40),
          side: BorderSide(color: border),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radius),
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: accentForeground,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radiusSmall),
          ),
        ),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: Colors.transparent,
        elevation: 0,
        indicatorColor: onSelect,
        selectedIconTheme: IconThemeData(color: bodyText(brightness)),
        unselectedIconTheme: IconThemeData(color: mutedText(brightness)),
        selectedLabelTextStyle: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: bodyText(brightness),
        ),
        unselectedLabelTextStyle: TextStyle(
          color: mutedText(brightness),
          fontSize: 12,
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: raised(brightness),
        side: BorderSide(color: border),
        shape: const StadiumBorder(),
        labelStyle: TextStyle(color: bodyText(brightness), fontSize: 12),
        padding: const EdgeInsets.symmetric(horizontal: l, vertical: 2),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: raised(brightness),
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radius),
          side: BorderSide(color: border),
        ),
        textStyle: TextStyle(color: bodyText(brightness), fontSize: 14),
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: brightness == Brightness.dark
              ? surfaceHover
              : surfaceHoverLight,
          borderRadius: BorderRadius.circular(radiusSmall),
          border: Border.all(color: border),
        ),
        textStyle: TextStyle(color: bodyText(brightness), fontSize: 12),
      ),
      tabBarTheme: TabBarThemeData(
        labelColor: accentForeground,
        unselectedLabelColor: mutedText(brightness),
        indicatorColor: accentForeground,
        dividerColor: border,
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: accentForeground,
        linearTrackColor: hover(brightness),
        circularTrackColor: hover(brightness),
      ),
      scrollbarTheme: ScrollbarThemeData(
        thickness: WidgetStateProperty.all(6),
        radius: const Radius.circular(radiusPill),
        thumbColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.hovered)
              ? mutedText(brightness)
              : border,
        ),
      ),
    );
  }

  static BoxDecoration panelBox(Brightness brightness) => BoxDecoration(
    color: surface(brightness),
    borderRadius: BorderRadius.circular(radius),
    border: Border.all(color: outline(brightness)),
  );

  // Typography scale (GUI-P0-01). Keputusan terdokumentasi (Des 2026):
  // font TTF TIDAK dibundel — fontFamily berfungsi sebagai nama preferred
  // font dan jatuh ke fallback sistem bila tidak tersedia. Visual golden
  // dan layout deterministik tanpa aset biner; kalau suatu saat dibundel,
  // tambahkan blok `fonts:` di pubspec tanpa mengubah konstanta ini.
  static const fontDisplay = 'Newsreader';
  static const fontUi = 'Outfit';
  static const fontMono = 'IBM Plex Mono';
  static const TextStyle display = TextStyle(
    fontSize: 28,
    fontWeight: FontWeight.w600,
    height: 1.2,
    fontFamily: fontDisplay,
  );
  static const TextStyle pageTitle = TextStyle(
    fontSize: 22,
    fontWeight: FontWeight.w600,
    height: 1.25,
    fontFamily: fontDisplay,
  );
  static const TextStyle sectionTitle = TextStyle(
    fontSize: 16,
    fontWeight: FontWeight.w600,
    height: 1.3,
    fontFamily: fontUi,
  );
  static const TextStyle body = TextStyle(
    fontSize: 16,
    height: 1.5,
    fontFamily: fontUi,
  );
  static const TextStyle caption = TextStyle(
    fontSize: 12,
    height: 1.3,
    fontFamily: fontUi,
  );
  /// Nama brand asisten — dipakai label pesan di halaman chat.
  /// Sengaja bukan kunci l10n: nama merek tidak diterjemahkan.
  static const String brandName = 'Tiko';

  // UI-UX (docs/114): tabular figures pada teks mono — angka dinamis
  // (token, durasi, biaya, detik) tidak "goyang" saat nilainya berubah.
  static const TextStyle mono = TextStyle(
    fontSize: 13,
    height: 1.45,
    fontFamily: fontMono,
    fontFeatures: [FontFeature.tabularFigures()],
  );
}

/// Compatibility alias for feature widgets that still use the historical
/// theme name. New code should use [TikoTheme].
typedef SimpulTheme = TikoTheme;

/// Brightness-aware colour access for widgets: `context.panel` etc. resolve
/// against the current [ThemeData] so light and dark modes stay consistent.
extension SimpulThemeContext on BuildContext {
  Color get simpulBg => SimpulTheme.background(Theme.of(this).brightness);
  Color get simpulPanel => SimpulTheme.surface(Theme.of(this).brightness);
  Color get simpulAccent => Theme.of(this).colorScheme.primary;

  /// Aksen khusus teks/glyph kecil: dijamin kontras >= 4.5:1 terhadap
  /// surface tema (WCAG 1.4.3). Untuk area besar/ikon tetap pakai
  /// [simpulAccent] (ambang non-teks 3:1).
  Color get simpulAccentText => _accessibleAccentForeground(
    Theme.of(this).brightness,
    Theme.of(this).colorScheme.primary,
  );
  Color get simpulUserBubble =>
      SimpulTheme.bubble(Theme.of(this).brightness, user: true);
  Color get simpulBotBubble =>
      SimpulTheme.bubble(Theme.of(this).brightness, user: false);
  Color get simpulBorder => SimpulTheme.outline(
    Theme.of(this).brightness,
    highContrast: MediaQuery.highContrastOf(this),
  );
  Color get simpulMuted => SimpulTheme.mutedText(
    Theme.of(this).brightness,
    highContrast: MediaQuery.highContrastOf(this),
  );
  Color get simpulWarn => SimpulTheme.warning(Theme.of(this).brightness);
  Color get simpulDanger => SimpulTheme.dangerColor(Theme.of(this).brightness);
  Color get simpulSurfaceRaised =>
      SimpulTheme.raised(Theme.of(this).brightness);
  Color get simpulSurfaceHover => SimpulTheme.hover(Theme.of(this).brightness);
  Color get simpulSurfaceSelected =>
      SimpulTheme.selected(Theme.of(this).brightness);
  Color get simpulSurfaceOverlay =>
      SimpulTheme.overlay(Theme.of(this).brightness);
  Color get simpulSuccess =>
      SimpulTheme.successColor(Theme.of(this).brightness);
  Color get simpulInfo => SimpulTheme.infoColor(Theme.of(this).brightness);
}
