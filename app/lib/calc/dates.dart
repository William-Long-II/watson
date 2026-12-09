/// The order a locale writes a date's numbers in.
enum DateOrder {
  dayMonthYear,
  monthDayYear,
  yearMonthDay;

  /// The order [locale] (such as `en_US`, `de-DE` or `zh-Hans-CN`)
  /// writes dates in.
  static DateOrder of(String locale) {
    final parts = locale.toLowerCase().split(RegExp('[-_.@]'));
    final language = parts.first;
    // The country is the first two-letter part after the language; a
    // script such as Hans or Latn has four.
    final country = parts
        .skip(1)
        .firstWhere((part) => part.length == 2, orElse: () => '');
    if (const {'ja', 'zh', 'ko', 'hu', 'lt', 'mn', 'sv'}.contains(language) ||
        country == 'ca' && (language == 'en' || language == 'fr')) {
      return yearMonthDay;
    }
    if (language == 'en' &&
        const {'us', 'ph', 'pr', 'as', 'gu', 'um', 'vi'}.contains(country)) {
      return monthDayYear;
    }
    return dayMonthYear;
  }
}

/// A date worked out from what was typed: what to show, what was asked,
/// and what Enter copies.
typedef DateAnswer = ({String title, String subtitle, String copy});

/// Answers `today + 45d`, `2026-12-08 - 90 days`, `days until
/// 2027-03-01`, `days since 1/2/2026`, `weekday of 2027-01-01`,
/// `2027-03-01 - today`, or a bare date; null for anything else, and
/// for a day before 1583 or after 9999.
DateAnswer? answerDate(
  String input, {
  required DateTime today,
  required DateOrder order,
}) {
  final text = input.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
  final now = DateTime.utc(today.year, today.month, today.day);
  DateTime? date(String written) => _readDate(written, now, order);

  final count = _count.firstMatch(text);
  if (count != null) {
    final then = date(count[2]!);
    if (then == null) return null;
    final since = count[1] == 'since';
    final days = since ? _daysBetween(then, now) : _daysBetween(now, then);
    return (
      title: _days(days, ahead: !since),
      subtitle: '${since ? 'since' : 'until'} ${_long(then, order)}',
      // The count as the title says it: "7 days ago" is 7.
      copy: '${days.abs()}',
    );
  }

  final weekday = _weekday.firstMatch(text);
  if (weekday != null) {
    final then = date(weekday[1]!);
    if (then == null) return null;
    return (
      title: _weekdays[then.weekday - 1],
      subtitle: _long(then, order),
      copy: _weekdays[then.weekday - 1],
    );
  }

  final shift = _shift.firstMatch(text);
  if (shift != null) {
    final from = date(shift[1]!);
    final amount = int.tryParse(shift[3]!);
    final unit = _units[shift[4]!];
    // Ten thousand years and more is past the calendars this reads.
    final then = from == null || amount == null || unit == null
        ? null
        : amount * unit.$2 > (unit.$1 ? 120000 : 3652500)
        ? null
        : _add(from, (shift[2] == '-' ? -amount : amount) * unit.$2, unit.$1);
    if (from != null && then != null && _inRange(then.year)) {
      return (
        title: _long(then, order),
        subtitle: '${_long(from, order)} ${shift[2]} $amount ${shift[4]}',
        copy: _iso(then),
      );
    }
  }

  final between = _between.firstMatch(text);
  if (between != null) {
    final later = date(between[1]!);
    final earlier = date(between[2]!);
    if (later != null && earlier != null) {
      final days = _daysBetween(earlier, later);
      return (
        title: '$days ${days.abs() == 1 ? 'day' : 'days'}',
        subtitle: 'from ${_long(earlier, order)} to ${_long(later, order)}',
        copy: '$days',
      );
    }
  }

  // A date alone is a date, not the sum it looks like.
  final alone = _numeric.hasMatch(text) ? date(text) : null;
  if (alone == null) return null;
  return (
    title: _long(alone, order),
    subtitle: input.trim(),
    copy: _iso(alone),
  );
}

/// Whether [input] is written as a date, with a year, a month and a
/// day that could be one, so it is not read as a sum even when no
/// calendar has that day: 2027-02-30. 1500/5/3 is a sum.
bool looksLikeDate(String input, DateOrder order) {
  final text = input.trim();
  if (!_numeric.hasMatch(text)) return false;
  final (year, month, day) = _reading(text, order);
  return _inRange(year) && month >= 1 && month <= 12 && day >= 1 && day <= 31;
}

/// The Gregorian calendar's years, as four figures.
bool _inRange(int year) => year >= 1583 && year <= 9999;

const _date = r'(today|tomorrow|yesterday|\d{1,4}[-/.]\d{1,2}[-/.]\d{1,4})';
final _count = RegExp('^days? (until|till|to|since) $_date\$');
final _weekday = RegExp('^(?:week)?day of $_date\$');
final _shift = RegExp('^$_date ?([+-]) ?(\\d+) ?([a-z]+)\$');
final _between = RegExp('^$_date - $_date\$');
final _numeric = RegExp(r'^\d{1,4}[-/.]\d{1,2}[-/.]\d{1,4}$');

/// Each name a span answers to: days, or months, and how many of them.
const _units = <String, (bool, int)>{
  'd': (false, 1), 'day': (false, 1), 'days': (false, 1), //
  'w': (false, 7), 'wk': (false, 7), 'week': (false, 7), 'weeks': (false, 7),
  'mo': (true, 1), 'month': (true, 1), 'months': (true, 1),
  'y': (true, 12), 'yr': (true, 12), 'year': (true, 12), 'years': (true, 12),
};

/// [written] as a day: a word for one near today, ISO, or the locale's
/// order with a four-figure year. Null for a day no calendar has.
DateTime? _readDate(String written, DateTime today, DateOrder order) {
  switch (written) {
    case 'today':
      return today;
    case 'tomorrow':
      return today.add(const Duration(days: 1));
    case 'yesterday':
      return today.subtract(const Duration(days: 1));
  }
  final (year, month, day) = _reading(written, order);
  if (!_inRange(year) || month < 1 || month > 12 || day < 1) return null;
  final made = DateTime.utc(year, month, day);
  return made.month == month ? made : null;
}

/// Year, month and day of a numeric date: ISO when it starts with four
/// figures, the locale's order when not.
(int, int, int) _reading(String written, DateOrder order) {
  final parts = written.split(RegExp('[-/.]'));
  final numbers = parts.map(int.parse).toList();
  if (parts.first.length == 4 || order == DateOrder.yearMonthDay) {
    return (numbers[0], numbers[1], numbers[2]);
  }
  return order == DateOrder.monthDayYear
      ? (numbers[2], numbers[0], numbers[1])
      : (numbers[2], numbers[1], numbers[0]);
}

/// [from] moved by [amount] days, or months when [months]. A month on
/// from 31 January is the last day of February.
DateTime _add(DateTime from, int amount, bool months) {
  if (!months) return from.add(Duration(days: amount));
  final first = DateTime.utc(from.year, from.month + amount);
  final last = DateTime.utc(first.year, first.month + 1, 0).day;
  return DateTime.utc(
    first.year,
    first.month,
    from.day > last ? last : from.day,
  );
}

int _daysBetween(DateTime from, DateTime to) => to.difference(from).inDays;

String _days(int days, {required bool ahead}) {
  if (days == 0) return 'Today';
  final count = '${days.abs()} ${days.abs() == 1 ? 'day' : 'days'}';
  if (days > 0) return count;
  return ahead ? '$count ago' : 'in $count';
}

String _iso(DateTime day) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${day.year}-${two(day.month)}-${two(day.day)}';
}

/// "Friday 1 January 2027", in the order the locale puts the month.
String _long(DateTime day, DateOrder order) {
  final weekday = _weekdays[day.weekday - 1];
  final month = _months[day.month - 1];
  return switch (order) {
    DateOrder.monthDayYear => '$weekday, $month ${day.day}, ${day.year}',
    DateOrder.dayMonthYear => '$weekday ${day.day} $month ${day.year}',
    DateOrder.yearMonthDay => '${_iso(day)} ($weekday)',
  };
}

const _weekdays = [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
];
const _months = [
  'January', 'February', 'March', 'April', 'May', 'June', //
  'July', 'August', 'September', 'October', 'November', 'December',
];
