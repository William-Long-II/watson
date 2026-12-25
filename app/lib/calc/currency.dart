import 'dart:convert';

import 'expression.dart';

/// Exchange rates for one day: how much of each currency one euro buys.
class Rates {
  const Rates({
    required this.day,
    required this.fetched,
    required this.perEuro,
  });

  /// The day the rates were set, not the day they were fetched.
  final DateTime day;

  /// When they were fetched, so they are fetched at most once a day.
  final DateTime fetched;
  final Map<String, double> perEuro;

  /// From the European Central Bank's daily file; null if it is not one.
  static Rates? fromEcb(String xml, DateTime fetched) {
    final day = _day.firstMatch(xml);
    final perEuro = {'EUR': 1.0};
    for (final rate in _rate.allMatches(xml)) {
      final value = double.tryParse(rate.group(2)!);
      if (value != null && value > 0) perEuro[rate.group(1)!] = value;
    }
    if (day == null || perEuro.length < 2) return null;
    final date = DateTime.tryParse(day.group(1)!);
    return date == null
        ? null
        : Rates(day: date, fetched: fetched, perEuro: perEuro);
  }

  static final _day = RegExp(r'''time=['"](\d{4}-\d\d-\d\d)['"]''');
  static final _rate = RegExp(
    r'''currency=['"]([A-Z]{3})['"]\s+rate=['"]([0-9.]+)['"]''',
  );

  String toJson() => jsonEncode({
    'day': day.toIso8601String(),
    'fetched': fetched.toIso8601String(),
    'perEuro': perEuro,
  });

  /// Null for anything that is not what [toJson] wrote.
  static Rates? fromJson(String text) {
    try {
      final json = jsonDecode(text) as Map<String, dynamic>;
      final day = DateTime.parse(json['day'] as String);
      final fetched = DateTime.parse(json['fetched'] as String);
      final perEuro = {
        for (final MapEntry(:key, :value)
            in (json['perEuro'] as Map<String, dynamic>).entries)
          key: (value as num).toDouble(),
      }..removeWhere((_, rate) => !(rate > 0 && rate.isFinite));
      return Rates(day: day, fetched: fetched, perEuro: perEuro);
    } on Object {
      return null;
    }
  }
}

/// An amount in one currency, converted to another.
class CurrencyConversion {
  const CurrencyConversion({
    required this.value,
    required this.code,
    required this.fromValue,
    required this.fromCode,
  });

  final double value;
  final String code;
  final double fromValue;
  final String fromCode;
}

/// The currencies the European Central Bank sets a rate for, in the
/// order of its daily file, the euro first. A test checks them against
/// a copy of that file, test/calc/ecb_daily.xml.
const currencyCodes = {
  'EUR', 'USD', 'JPY', 'CZK', 'DKK', 'GBP', 'HUF', 'PLN', 'RON', 'SEK', //
  'CHF', 'ISK', 'NOK', 'TRY', 'AUD', 'BRL', 'CAD', 'CNY', 'HKD', 'IDR',
  'ILS', 'INR', 'KRW', 'MXN', 'MYR', 'NZD', 'PHP', 'SGD', 'THB', 'ZAR',
};

const _symbols = {'€': 'EUR', r'$': 'USD', '£': 'GBP', '¥': 'JPY', '₹': 'INR'};

/// The two currencies and the amount in "100 USD to EUR" or "€20 in
/// gbp", or null when [input] is not that.
({double amount, String from, String to})? readCurrency(String input) {
  final match = _shape.firstMatch(input.trim().toLowerCase());
  if (match == null) return null;
  final symbol = match.group(1);
  final code = match.group(3);
  // One way of saying what the amount is in, not two.
  if ((symbol == null) == (code == null)) return null;
  final from = symbol != null ? _symbols[symbol]! : code!.toUpperCase();
  final to = match.group(4)!.toUpperCase();
  final amountText = match.group(2)!.trim();
  // A comma only between thousands: "1,5" may mean one and a half.
  if (_notThousands.hasMatch(amountText)) return null;
  final amount = parseNumber(amountText) ?? evaluate(amountText);
  if (amount == null ||
      !currencyCodes.contains(from) ||
      !currencyCodes.contains(to)) {
    return null;
  }
  return (amount: amount, from: from, to: to);
}

final _notThousands = RegExp(r',(?!\d{3}(?!\d))');

final _shape = RegExp(
  '^([${_symbols.keys.map(RegExp.escape).join()}])?\\s*'
  r'([0-9(.][0-9.,+\-*/() ]*?)\s*([a-z]{3})?\s+(?:to|in)\s+([a-z]{3})$',
);

/// [input] converted at [rates], or null when it is not a conversion
/// or [rates] has no rate for one of its currencies.
CurrencyConversion? convertCurrency(String input, Rates rates) {
  final asked = readCurrency(input);
  if (asked == null) return null;
  final from = rates.perEuro[asked.from];
  final to = rates.perEuro[asked.to];
  if (from == null || to == null) return null;
  final value = asked.amount / from * to;
  if (!value.isFinite) return null;
  return CurrencyConversion(
    value: value,
    code: asked.to,
    fromValue: asked.amount,
    fromCode: asked.from,
  );
}

/// [value] as money is written: two decimals, a comma between
/// thousands; below one, three significant digits, so a yen in pounds
/// is not 0.00.
String formatMoney(double value, {bool grouped = true}) {
  final size = value.abs();
  if (size < 1) return formatNumber(double.parse(value.toStringAsPrecision(3)));
  if (size >= 1e15) return formatNumber(value, significant: 7);
  final fixed = size.toStringAsFixed(2);
  final point = fixed.indexOf('.');
  final whole = formatNumber(
    double.parse(fixed.substring(0, point)),
    grouped: grouped,
  );
  return '${value < 0 ? '-' : ''}$whole${fixed.substring(point)}';
}

const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

/// "7 Dec 2026", for saying how old rates are.
String formatDay(DateTime day) =>
    '${day.day} ${_months[day.month - 1]} ${day.year}';
