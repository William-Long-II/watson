import 'package:material_ui/material_ui.dart';

/// Every colour the app draws with. Widgets read these through
/// [Palette.of] and never name a colour themselves.
///
/// The look follows Shush's "Refined" palette, so the two apps read as
/// one family: a cool dark or warm-paper surface, accent for the one
/// thing in focus, and three strengths of text.
class Palette extends ThemeExtension<Palette> {
  const Palette({
    required this.brightness,
    required this.surface,
    required this.side,
    required this.rowSelected,
    required this.line,
    required this.text,
    required this.dim,
    required this.faint,
    required this.accent,
    required this.warnText,
    required this.inkBase,
  });

  static const dark = Palette(
    brightness: Brightness.dark,
    surface: Color(0xFF2B2C32),
    side: Color(0xFF26272C),
    rowSelected: Color(0xFF3A2F1E),
    line: Color(0xFF3A3B42),
    text: Color(0xFFE9E8E4),
    dim: Color(0xFF8D9098),
    faint: Color(0xFF6B6E76),
    accent: Color(0xFFE8A33D),
    warnText: Color(0xFFEDBB6E),
    inkBase: Color(0xFFFFFFFF),
  );

  /// Warm paper rather than stark white, with the same accent.
  static const light = Palette(
    brightness: Brightness.light,
    surface: Color(0xFFFFFFFF),
    side: Color(0xFFF3F1EC),
    rowSelected: Color(0xFFF7E8CB),
    line: Color(0xFFE1DFDA),
    text: Color(0xFF1E1F23),
    dim: Color(0xFF686B73),
    faint: Color(0xFF9B9DA4),
    accent: Color(0xFFD08B1F),
    warnText: Color(0xFFA0640F),
    inkBase: Color(0xFF000000),
  );

  final Brightness brightness;

  /// The window background.
  final Color surface;

  /// The sidebar in Settings.
  final Color side;

  /// The highlighted row: the surface warmed toward accent.
  final Color rowSelected;

  /// Dividers and key-cap outlines.
  final Color line;

  /// Titles and what the user typed.
  final Color text;

  /// Labels and resting icons.
  final Color dim;

  /// Headings, hints and placeholder text.
  final Color faint;

  /// The cursor, the selection marker and matched letters: amber in
  /// Watson's own colours, something else in most other schemes.
  final Color accent;
  final Color warnText;

  /// White on dark, black on light; see [ink].
  final Color inkBase;

  /// A faint overlay of [alpha] (0-255) for fills and outlines.
  Color ink(int alpha) => inkBase.withAlpha(alpha);

  /// The fill of a card of settings.
  Color get card => ink(brightness == Brightness.dark ? 0x08 : 0x05);

  /// The window outline: [ink] at 12% laid over [surface], as 0xRRGGBB.
  int get borderRgb =>
      Color.alphaBlend(ink(0x1F), surface).toARGB32() & 0xFFFFFF;

  static Palette of(BuildContext context) =>
      Theme.of(context).extension<Palette>()!;

  @override
  Palette copyWith() => this;

  @override
  Palette lerp(Palette? other, double t) => t < 0.5 ? this : other ?? this;
}

/// Sizes shared between widgets. The bar's window is a fixed size, so
/// these also decide how many rows fit.
abstract final class Metrics {
  static const searchHeight = 50.0;
  static const headerHeight = 28.0;
  static const rowHeight = 38.0;
  static const footerHeight = 34.0;
  static const listPadding = 6.0;
  static const iconSize = 20.0;
}

abstract final class Motion {
  /// The bar's contents arriving after the hotkey.
  static const appear = Duration(milliseconds: 110);

  /// A switch sliding over.
  static const toggle = Duration(milliseconds: 140);
}

const monoFamily = 'JetBrains Mono';

/// Monospace text: key caps and the quieter half of a row.
TextStyle mono({required double size, required Color color}) => TextStyle(
  fontFamily: monoFamily,
  fontSize: size,
  color: color,
  height: 1.3,
);

ThemeData watsonTheme(Palette palette) {
  final brightness = palette.brightness;
  final base = ThemeData(
    brightness: brightness,
    useMaterial3: true,
    scaffoldBackgroundColor: palette.surface,
    splashFactory: NoSplash.splashFactory,
    highlightColor: Colors.transparent,
    focusColor: Colors.transparent,
    visualDensity: VisualDensity.compact,
    extensions: [palette],
  );
  return base.copyWith(
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: palette.accent,
      selectionColor: palette.accent.withValues(alpha: 0.30),
    ),
    scrollbarTheme: ScrollbarThemeData(
      thickness: const WidgetStatePropertyAll(6),
      radius: const Radius.circular(3),
      thumbColor: WidgetStatePropertyAll(
        palette.ink(brightness == Brightness.dark ? 0x24 : 0x2E),
      ),
    ),
  );
}
