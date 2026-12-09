import '../search/result.dart';
import '../search/source.dart';
import 'bases.dart';
import 'currency.dart';
import 'currency_rates.dart';
import 'dates.dart';
import 'zones.dart';
import 'expression.dart';
import 'units.dart';

/// Answers arithmetic, dates, times, unit, currency and base
/// conversions typed into the bar. Enter copies the answer.
class CalculatorSource implements SearchSource {
  CalculatorSource({
    this.currency,
    this.now = DateTime.now,
    this.dateOrder = DateOrder.dayMonthYear,
    this.zones,
    this.lastAnswer,
  });

  /// The last answer copied from here, which `ans` names.
  final double? Function()? lastAnswer;

  /// An operator that carries on from the last answer, as `* 2` does.
  /// Not `-`, which starts a negative number.
  static final _carriesOn = RegExp(r'^(?:[*/×÷^+]|mod)', caseSensitive: false);
  static final _ans = RegExp('(?<![a-z])ans(?![a-z])', caseSensitive: false);

  /// The world's time zones; without them no time is told.
  final ZoneData? zones;

  /// Rates for currency conversions; without them none are answered.
  final CurrencyRates? currency;

  /// Today, for dates counted from it.
  final DateTime Function() now;

  /// How the user's locale writes a date such as 1/2/2027.
  final DateOrder dateOrder;

  /// Above any app match, so the answer is the first row.
  static const score = 20000;

  @override
  Future<void> refresh() async {}

  @override
  List<SearchResult> search(String query) {
    final text = query.trim();
    if (text.isEmpty) return const [];

    final date = answerDate(text, today: now(), order: dateOrder);
    if (date != null) {
      return [
        _result(title: date.title, subtitle: date.subtitle, copy: date.copy),
      ];
    }
    if (looksLikeDate(text, dateOrder)) return const [];

    final zones = this.zones;
    if (zones != null && asksTime(text)) {
      zones.want();
      final time = answerTime(text, zones: zones, now: now(), order: dateOrder);
      // A place not known, or zones still loading: nothing to say.
      if (time == null) return const [];
      return [
        _result(title: time.title, subtitle: time.subtitle, copy: time.copy),
      ];
    }

    final currency = this.currency;
    if (currency != null && readCurrency(text) != null) {
      currency.want();
      final rates = currency.rates;
      final money = rates == null ? null : convertCurrency(text, rates);
      // With no rates yet there is nothing to say until they come.
      if (rates == null || money == null) return const [];
      return [
        _result(
          title: '${formatMoney(money.value)} ${money.code}',
          subtitle:
              '${formatMoney(money.fromValue)} ${money.fromCode}'
              ' · rates of ${formatDay(rates.day)}',
          copy: formatMoney(money.value, grouped: false),
        ),
      ];
    }

    final ans = lastAnswer?.call();
    final sum = ans != null && _carriesOn.hasMatch(text) ? 'ans $text' : text;
    // Which number `ans` was, when it was used.
    final note = ans != null && _ans.hasMatch(sum)
        ? ' · ans = ${formatNumber(ans, grouped: true)}'
        : '';

    final based = answerBase(sum, ans: ans);
    if (based != null) {
      return [
        _result(
          title: based.title,
          subtitle: '${based.subtitle}$note',
          copy: based.copy,
        ),
      ];
    }

    final conversion = convert(text);
    if (conversion != null) {
      final plain = formatNumber(conversion.value, significant: 7);
      final shown = formatNumber(
        conversion.value,
        significant: 7,
        grouped: true,
      );
      final from = formatNumber(conversion.fromValue, grouped: true);
      return [
        _result(
          title: '$shown ${conversion.unit}',
          subtitle: '$from ${conversion.fromUnit}',
          copy: plain,
        ),
      ];
    }

    final value = evaluate(sum, ans: ans);
    if (value == null) return const [];
    return [
      _result(
        title: formatNumber(value, grouped: true),
        subtitle: '$sum$note',
        copy: formatNumber(value),
      ),
    ];
  }

  SearchResult _result({
    required String title,
    required String subtitle,
    required String copy,
  }) {
    return SearchResult(
      id: 'calc',
      title: title,
      subtitle: subtitle,
      kind: ResultKind.calculator,
      action: CopyText(copy),
      score: score,
      remembered: false,
    );
  }
}
