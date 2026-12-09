import 'dart:math' as math;

/// The value of an arithmetic expression such as `2 * (3 + 4)`,
/// `15% of 80` or `sqrt(2) ^ 2`.
///
/// Null when [input] is not arithmetic, is unfinished, or has no finite
/// answer. A bare number or name is not arithmetic either: `7` and `pi`
/// are things a user types on the way to an app's name. A number in
/// another base, such as `0xFF`, is answered alone. `ans` names [ans], when given.
double? evaluate(String input, {double? ans}) {
  final parser = _Parser(input.toLowerCase(), ans: ans);
  try {
    final value = parser.parseAll();
    if (parser.operations == 0 && parser.based == 0) return null;
    if (!value.isFinite) return null;
    return value;
  } on FormatException {
    return null;
  }
}

/// A plain number such as `12`, `1,250.5`, `-3` or `ans`, or null.
double? parseNumber(String input, {double? ans}) {
  final parser = _Parser(input.toLowerCase(), ans: ans);
  try {
    final value = parser.parseAll();
    return parser.operations == 0 && parser.names == 0 ? value : null;
  } on FormatException {
    return null;
  }
}

const _constants = {'pi': math.pi, 'π': math.pi, 'e': math.e};

final _functions = <String, double Function(double)>{
  'sqrt': math.sqrt,
  'abs': (x) => x.abs(),
  'sin': math.sin,
  'cos': math.cos,
  'tan': math.tan,
  'ln': math.log,
  'log': (x) => math.log(x) / math.ln10,
  'round': (x) => x.roundToDouble(),
  'floor': (x) => x.floorToDouble(),
  'ceil': (x) => x.ceilToDouble(),
};

/// Recursive descent, loosest binding first:
/// sum, product, sign, power, percent, then a number, name or brackets.
class _Parser {
  _Parser(this._text, {this.ans});

  final String _text;

  /// The last answer, which `ans` names; without it `ans` is unknown.
  final double? ans;
  int _at = 0;

  /// How many operators and functions were applied.
  int operations = 0;

  /// How many constants were read.
  int names = 0;

  /// How many numbers were written in another base, such as `0b1010`.
  int based = 0;

  static const _bases = {'x': 16, 'b': 2, 'o': 8};

  static final _digits = RegExp(r'[0-9]');
  static final _letters = RegExp(r'[a-zπ]');

  double parseAll() {
    final value = _sum();
    _skipSpaces();
    if (_at != _text.length) throw const FormatException('trailing text');
    return value;
  }

  void _skipSpaces() {
    while (_at < _text.length && _text[_at] == ' ') {
      _at++;
    }
  }

  /// Consumes [symbol] if it is next.
  bool _take(String symbol) {
    _skipSpaces();
    if (!_text.startsWith(symbol, _at)) return false;
    _at += symbol.length;
    return true;
  }

  /// Consumes [word] if it is next and is a whole word, so `mod` does
  /// not match the start of `mode`.
  bool _takeWord(String word) {
    _skipSpaces();
    if (!_text.startsWith(word, _at)) return false;
    final end = _at + word.length;
    if (end < _text.length && _letters.hasMatch(_text[end])) return false;
    _at = end;
    return true;
  }

  double _sum() {
    var value = _product();
    while (true) {
      if (_take('+')) {
        value += _product();
      } else if (_take('-') || _take('−')) {
        value -= _product();
      } else {
        return value;
      }
      operations++;
    }
  }

  double _product() {
    var value = _sign();
    while (true) {
      if (_take('*') || _take('×') || _takeWord('of')) {
        value *= _sign();
      } else if (_take('/') || _take('÷')) {
        value /= _sign();
      } else if (_takeWord('mod')) {
        value %= _sign();
      } else {
        return value;
      }
      operations++;
    }
  }

  // Below power, so that -2^2 is -4 as it is on paper.
  double _sign() {
    if (_take('-') || _take('−')) return -_sign();
    if (_take('+')) return _sign();
    return _power();
  }

  double _power() {
    final base = _percent();
    if (!_take('^')) return base;
    operations++;
    // Right to left, and the exponent may carry its own sign.
    return math.pow(base, _sign()).toDouble();
  }

  double _percent() {
    var value = _primary();
    while (_take('%')) {
      value /= 100;
      operations++;
    }
    return value;
  }

  double _primary() {
    _skipSpaces();
    if (_take('(')) {
      final value = _sum();
      if (!_take(')')) throw const FormatException('unclosed bracket');
      return value;
    }
    if (_at < _text.length && _letters.hasMatch(_text[_at])) return _name();
    return _number();
  }

  double _name() {
    final start = _at;
    while (_at < _text.length && _letters.hasMatch(_text[_at])) {
      _at++;
    }
    final name = _text.substring(start, _at);
    final function = _functions[name];
    if (function != null) {
      if (!_take('(')) throw const FormatException('function needs brackets');
      final argument = _sum();
      if (!_take(')')) throw const FormatException('unclosed bracket');
      operations++;
      return function(argument);
    }
    // The last answer stands for a number, as typing it would.
    final ans = this.ans;
    if (name == 'ans' && ans != null) return ans;
    final constant = _constants[name];
    if (constant == null) throw FormatException('unknown name $name');
    names++;
    return constant;
  }

  double _number() {
    // A prefix only when a digit of its base follows: `0of5` is 0 of 5.
    final base = _at + 2 < _text.length && _text[_at] == '0'
        ? _bases[_text[_at + 1]]
        : null;
    if (base != null && int.tryParse(_text[_at + 2], radix: base) != null) {
      return _inBase(base);
    }
    final start = _at;
    var seenPoint = false;
    while (_at < _text.length) {
      final char = _text[_at];
      if (_digits.hasMatch(char)) {
        _at++;
      } else if (char == '.' && !seenPoint) {
        seenPoint = true;
        _at++;
      } else if (char == ',' &&
          !seenPoint &&
          _at > start &&
          _at + 1 < _text.length &&
          _digits.hasMatch(_text[_at + 1])) {
        // A thousands separator: 1,250.
        _at++;
      } else {
        break;
      }
    }
    final value = double.tryParse(
      _text.substring(start, _at).replaceAll(',', ''),
    );
    if (value == null) throw const FormatException('expected a number');
    return value;
  }

  /// A whole number after its `0x`, `0b` or `0o`, no larger than a
  /// double holds exactly.
  double _inBase(int base) {
    _at += 2;
    final start = _at;
    while (_at < _text.length &&
        int.tryParse(_text[_at], radix: base) != null) {
      _at++;
    }
    final value = int.tryParse(_text.substring(start, _at), radix: base);
    if (value == null || value > maxExact) {
      throw const FormatException('expected a number in base');
    }
    based++;
    return value.toDouble();
  }
}

/// The largest whole number below which every whole number is a double
/// exactly, 2^53 - 1; at 2^53 a sum may already have been rounded.
const maxExact = 9007199254740991;

/// [value] written for a person: at most [significant] digits and
/// twelve decimal places, no trailing zeros, and with [grouped] a comma between thousands.
String formatNumber(
  double value, {
  int significant = 14,
  bool grouped = false,
}) {
  if (value == 0) return '0';
  final size = value.abs();
  if (size >= 1e15 || size < 1e-9) {
    // "2.500000e-12" becomes "2.5e-12", and "e+20" becomes "e20".
    final text = value.toStringAsExponential(6);
    final e = text.indexOf('e');
    final exponent = text.substring(e + 1).replaceFirst('+', '');
    return '${_trimZeros(text.substring(0, e))}e$exponent';
  }
  // Counted from the first figure that is not 0, so 1e-8 is not "0".
  final firstDigit = (math.log(size) / math.ln10).floor();
  final decimals = (significant - 1 - firstDigit).clamp(0, 12);
  var text = _trimZeros(value.toStringAsFixed(decimals));
  if (text == '-0') text = '0';
  if (!grouped) return text;

  final point = text.indexOf('.');
  final whole = point < 0 ? text : text.substring(0, point);
  final rest = point < 0 ? '' : text.substring(point);
  final negative = whole.startsWith('-');
  final figures = negative ? whole.substring(1) : whole;
  final out = StringBuffer(negative ? '-' : '');
  for (var i = 0; i < figures.length; i++) {
    if (i > 0 && (figures.length - i) % 3 == 0) out.write(',');
    out.write(figures[i]);
  }
  return '$out$rest';
}

String _trimZeros(String text) {
  if (!text.contains('.')) return text;
  var end = text.length;
  while (text[end - 1] == '0') {
    end--;
  }
  if (text[end - 1] == '.') end--;
  return text.substring(0, end);
}
