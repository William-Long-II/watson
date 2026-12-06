import 'package:material_ui/material_ui.dart';

import '../state/custom_scheme.dart';
import 'theme.dart';

/// A set of colours the user can pick in Settings.
class Scheme {
  const Scheme(this.id, this.name, this.palette);

  /// What `settings.json` records.
  final String id;
  final String name;

  /// Null for the scheme that follows the light or dark theme.
  final Palette? palette;

  /// Watson's own colours, light or dark as the theme says.
  static const watson = Scheme('watson', 'Watson', null);

  /// Every scheme, in the order Settings shows them. The named ones
  /// are the familiar editor palettes, each with its own accent.
  static const all = [
    watson,
    Scheme(
      'solarized-dark',
      'Solarized Dark',
      Palette(
        brightness: Brightness.dark,
        surface: Color(0xFF002B36),
        side: Color(0xFF00242D),
        rowSelected: Color(0xFF0A3F4C),
        line: Color(0xFF0F4856),
        text: Color(0xFFEEE8D5),
        dim: Color(0xFF93A1A1),
        faint: Color(0xFF657B83),
        accent: Color(0xFFB58900),
        warnText: Color(0xFFCB4B16),
        inkBase: Color(0xFFFFFFFF),
      ),
    ),
    Scheme(
      'solarized-light',
      'Solarized Light',
      Palette(
        brightness: Brightness.light,
        surface: Color(0xFFFDF6E3),
        side: Color(0xFFF3ECD8),
        rowSelected: Color(0xFFF2E3B5),
        line: Color(0xFFE2DAC3),
        text: Color(0xFF073642),
        dim: Color(0xFF586E75),
        faint: Color(0xFF93A1A1),
        accent: Color(0xFFB58900),
        warnText: Color(0xFFCB4B16),
        inkBase: Color(0xFF000000),
      ),
    ),
    Scheme(
      'dracula',
      'Dracula',
      Palette(
        brightness: Brightness.dark,
        surface: Color(0xFF282A36),
        side: Color(0xFF21222C),
        rowSelected: Color(0xFF3D3A57),
        line: Color(0xFF3C3F51),
        text: Color(0xFFF8F8F2),
        dim: Color(0xFFA7ABC4),
        faint: Color(0xFF6272A4),
        accent: Color(0xFFBD93F9),
        warnText: Color(0xFFFFB86C),
        inkBase: Color(0xFFFFFFFF),
      ),
    ),
    Scheme(
      'nord',
      'Nord',
      Palette(
        brightness: Brightness.dark,
        surface: Color(0xFF2E3440),
        side: Color(0xFF292E39),
        rowSelected: Color(0xFF3A4658),
        line: Color(0xFF414A5B),
        text: Color(0xFFECEFF4),
        dim: Color(0xFFA5B0C3),
        faint: Color(0xFF6F7B90),
        accent: Color(0xFF88C0D0),
        warnText: Color(0xFFEBCB8B),
        inkBase: Color(0xFFFFFFFF),
      ),
    ),
    Scheme(
      'gruvbox-dark',
      'Gruvbox Dark',
      Palette(
        brightness: Brightness.dark,
        surface: Color(0xFF282828),
        side: Color(0xFF1F2021),
        rowSelected: Color(0xFF45391F),
        line: Color(0xFF45403C),
        text: Color(0xFFEBDBB2),
        dim: Color(0xFFA89984),
        faint: Color(0xFF7C6F64),
        accent: Color(0xFFFABD2F),
        warnText: Color(0xFFFE8019),
        inkBase: Color(0xFFFFFFFF),
      ),
    ),
    Scheme(
      'one-dark',
      'One Dark',
      Palette(
        brightness: Brightness.dark,
        surface: Color(0xFF282C34),
        side: Color(0xFF21252B),
        rowSelected: Color(0xFF2F3D50),
        line: Color(0xFF3B4048),
        text: Color(0xFFD7DAE0),
        dim: Color(0xFF9DA5B4),
        faint: Color(0xFF5C6370),
        accent: Color(0xFF61AFEF),
        warnText: Color(0xFFE5C07B),
        inkBase: Color(0xFFFFFFFF),
      ),
    ),
    Scheme(
      'tokyo-night',
      'Tokyo Night',
      Palette(
        brightness: Brightness.dark,
        surface: Color(0xFF1A1B26),
        side: Color(0xFF16161E),
        rowSelected: Color(0xFF283457),
        line: Color(0xFF2B3045),
        text: Color(0xFFC0CAF5),
        dim: Color(0xFF8F98C2),
        faint: Color(0xFF565F89),
        accent: Color(0xFF7AA2F7),
        warnText: Color(0xFFE0AF68),
        inkBase: Color(0xFFFFFFFF),
      ),
    ),
    Scheme(
      'catppuccin-mocha',
      'Catppuccin Mocha',
      Palette(
        brightness: Brightness.dark,
        surface: Color(0xFF1E1E2E),
        side: Color(0xFF181825),
        rowSelected: Color(0xFF362F4D),
        line: Color(0xFF34364A),
        text: Color(0xFFCDD6F4),
        dim: Color(0xFFA6ADC8),
        faint: Color(0xFF6C7086),
        accent: Color(0xFFCBA6F7),
        warnText: Color(0xFFF9E2AF),
        inkBase: Color(0xFFFFFFFF),
      ),
    ),
    Scheme(
      'github-light',
      'GitHub Light',
      Palette(
        brightness: Brightness.light,
        surface: Color(0xFFFFFFFF),
        side: Color(0xFFF6F8FA),
        rowSelected: Color(0xFFDDF4FF),
        line: Color(0xFFD8DEE4),
        text: Color(0xFF1F2328),
        dim: Color(0xFF656D76),
        faint: Color(0xFF8C959F),
        accent: Color(0xFF0969DA),
        warnText: Color(0xFF9A6700),
        inkBase: Color(0xFF000000),
      ),
    ),
  ];

  /// The scheme saved as [id]; Watson's own for an id this version
  /// does not have.
  static Scheme byId(String id) =>
      all.firstWhere((scheme) => scheme.id == id, orElse: () => watson);

  /// The same, looking among the user's [custom] ones as well.
  static Scheme find(String id, List<CustomScheme> custom) {
    for (final own in custom) {
      if (own.id == id) return Scheme(own.id, own.name, paletteOf(own));
    }
    return byId(id);
  }
}

Color _rgb(int rgb) => Color(0xFF000000 | rgb);

/// Every colour the app draws with, from the five in [custom]. Whether
/// it is a dark scheme follows from its background; the quieter texts
/// are its text faded toward that background.
Palette paletteOf(CustomScheme custom) {
  final surface = _rgb(custom.background);
  final text = _rgb(custom.text);
  final accent = _rgb(custom.accent);
  final dark = surface.computeLuminance() < 0.4;
  return Palette(
    brightness: dark ? Brightness.dark : Brightness.light,
    surface: surface,
    side: Color.alphaBlend(
      const Color(0xFF000000).withValues(alpha: dark ? 0.12 : 0.05),
      surface,
    ),
    rowSelected: _rgb(custom.selected),
    line: _rgb(custom.border),
    text: text,
    dim: Color.lerp(text, surface, 0.45)!,
    faint: Color.lerp(text, surface, 0.62)!,
    accent: accent,
    warnText: Color.lerp(accent, text, 0.35)!,
    inkBase: dark ? const Color(0xFFFFFFFF) : const Color(0xFF000000),
  );
}

/// The five colours that [palette] would be made from, for a scheme
/// of the user's own that starts out as a copy of it.
CustomScheme customFrom(
  Palette palette, {
  required String id,
  required String name,
}) {
  int rgb(Color colour) => colour.toARGB32() & 0xFFFFFF;
  return CustomScheme(
    id: id,
    name: name,
    background: rgb(palette.surface),
    text: rgb(palette.text),
    border: rgb(palette.line),
    selected: rgb(palette.rowSelected),
    accent: rgb(palette.accent),
  );
}
