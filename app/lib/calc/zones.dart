import 'dates.dart';

/// The world's time zones, from the data the OS keeps.
abstract interface class ZoneData {
  /// Every zone it knows, by IANA name such as `Europe/London`; empty
  /// until they have been loaded.
  List<String> get zones;

  /// [zone]'s offset from UTC at [utc], or null for a zone it does not
  /// know.
  Duration? offsetAt(String zone, DateTime utc);

  /// Notes that a time was asked about, so [loadIfWanted] loads.
  void want();

  /// Loads the zones if a time asked for them and they are not loaded;
  /// true when there are new ones to answer from.
  Future<bool> loadIfWanted();
}

/// The folders of the IANA names a city's zone has; the rest are
/// aliases and odd ones, such as `US/Pacific` or `Japan`.
const zoneRegions = {
  'Africa',
  'America',
  'Antarctica',
  'Asia',
  'Atlantic',
  'Australia',
  'Europe',
  'Indian',
  'Pacific',
};

/// A time worked out from what was typed: what to show, what was asked,
/// and what Enter copies.
typedef TimeAnswer = ({String title, String subtitle, String copy});

/// Whether [input] asks about a time somewhere: `time in Tokyo`, `now
/// in UTC`, `3pm PST in London`, `15:30 in New York`.
bool asksTime(String input) => _ask.hasMatch(_tidy(input));

/// Answers what [asksTime] accepts, from [zones]; null when a place is
/// not known or the zones are not loaded.
TimeAnswer? answerTime(
  String input, {
  required ZoneData zones,
  required DateTime now,
  required DateOrder order,
}) {
  final ask = _ask.firstMatch(_tidy(input));
  if (ask == null) return null;
  final to = _place(ask[5]!, zones);
  if (to == null) return null;

  final DateTime utc;
  final String? from;
  // The day "tomorrow" is counted from: here now, or where the time was
  // given.
  DateTime since;
  if (ask[1] != null) {
    utc = now.toUtc();
    from = null;
    since = now;
  } else {
    final clock = _clock(ask[2]!);
    if (clock == null) return null;
    final place = ask[4] == null ? null : _place(ask[4]!, zones);
    if (ask[4] != null && place == null) return null;
    // The day is the one it is now where the time was given.
    final there = place == null
        ? now
        : now.toUtc().add(place.offset(now.toUtc()));
    final wall = DateTime.utc(
      there.year,
      there.month,
      there.day,
      clock.$1,
      clock.$2,
    );
    utc = place == null
        ? DateTime(
            there.year,
            there.month,
            there.day,
            clock.$1,
            clock.$2,
          ).toUtc()
        : place.utcOf(wall);
    from = '${_time(wall, order)} ${place?.name ?? 'here'}';
    since = wall;
  }

  final offset = to.offset(utc);
  final wall = utc.add(offset);
  final days = DateTime.utc(
    wall.year,
    wall.month,
    wall.day,
  ).difference(DateTime.utc(since.year, since.month, since.day)).inDays;
  final day = switch (days) {
    0 => '',
    1 => ' tomorrow',
    -1 => ' yesterday',
    _ => ' ${_weekdays[wall.weekday - 1]}',
  };
  final time = _time(wall, order);
  return (
    title: '$time$day in ${to.name}',
    subtitle: [
      '${_weekdays[wall.weekday - 1]}, ${_utc(offset)}',
      if (from != null) 'from $from',
    ].join(' · '),
    copy: time,
  );
}

String _tidy(String input) =>
    input.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

const _clockPattern =
    r'(noon|midnight|\d{1,2}(?::\d{2})? ?[ap]\.?m\.?|\d{1,2}:\d{2})';
final _ask = RegExp(
  '^(?:(time|now)|$_clockPattern( ([a-z][a-z_/+:0-9 -]*?))?) (?:in|to) '
  r'([a-z][a-z_/+:0-9 -]*)$',
);

/// Hours and minutes of `3pm`, `3:30 p.m.`, `15:00`, noon or midnight.
(int, int)? _clock(String written) {
  if (written == 'noon') return (12, 0);
  if (written == 'midnight') return (0, 0);
  final match = RegExp(r'^(\d{1,2})(?::(\d{2}))? ?([ap])?')
      .firstMatch(written)!;
  var hour = int.parse(match[1]!);
  final minute = int.parse(match[2] ?? '0');
  final half = match[3];
  if (minute > 59) return null;
  if (half == null) return hour > 23 ? null : (hour, minute);
  if (hour < 1 || hour > 12) return null;
  hour = hour % 12 + (half == 'p' ? 12 : 0);
  return (hour, minute);
}

/// A place a time is told in: a zone with its own rules, or a fixed
/// offset such as PST or UTC+5:30.
class _Place {
  _Place.zone(this.name, String zone, ZoneData data)
    : _offset = ((utc) => data.offsetAt(zone, utc) ?? Duration.zero);
  _Place.fixed(this.name, Duration offset) : _offset = ((_) => offset);

  final String name;
  final Duration Function(DateTime utc) _offset;

  Duration offset(DateTime utc) => _offset(utc);

  /// The moment [wall], read as a clock here, falls on. Asked twice, as
  /// the offset at the guess may differ from the one at the answer.
  DateTime utcOf(DateTime wall) {
    final guess = wall.subtract(offset(wall));
    return wall.subtract(offset(guess));
  }
}

_Place? _place(String written, ZoneData data) {
  final fixed = _fixed[written];
  if (fixed != null) return _Place.fixed(written.toUpperCase(), fixed);
  final shift = RegExp(r'^(?:utc|gmt) ?([+-])(\d{1,2})(?::?(\d{2}))?$')
      .firstMatch(written);
  if (shift != null) {
    final minutes = int.parse(shift[2]!) * 60 + int.parse(shift[3] ?? '0');
    if (minutes > 14 * 60) return null;
    final offset = Duration(minutes: shift[1] == '-' ? -minutes : minutes);
    return _Place.fixed(_utc(offset), offset);
  }
  final alias = _aliases[written];
  for (final zone in data.zones) {
    final city = zone.substring(zone.lastIndexOf('/') + 1);
    final wanted = alias ?? written;
    if (zone.toLowerCase() == wanted ||
        city.toLowerCase().replaceAll('_', ' ') == wanted) {
      return _Place.zone(
        alias == null ? city.replaceAll('_', ' ') : written.toUpperCase(),
        zone,
        data,
      );
    }
  }
  return null;
}

/// Short names for a region's time that keep its summer time.
const _aliases = {
  'pt': 'america/los_angeles',
  'mt': 'america/denver',
  'ct': 'america/chicago',
  'et': 'america/new_york',
};

/// Abbreviations for one offset, summer or winter as each says.
const _fixed = {
  'utc': Duration.zero, 'gmt': Duration.zero, 'z': Duration.zero, //
  'hst': Duration(hours: -10),
  'akst': Duration(hours: -9), 'akdt': Duration(hours: -8),
  'pst': Duration(hours: -8), 'pdt': Duration(hours: -7),
  'mst': Duration(hours: -7), 'mdt': Duration(hours: -6),
  'cst': Duration(hours: -6), 'cdt': Duration(hours: -5),
  'est': Duration(hours: -5), 'edt': Duration(hours: -4),
  'wet': Duration.zero, 'west': Duration(hours: 1),
  'bst': Duration(hours: 1),
  'cet': Duration(hours: 1), 'cest': Duration(hours: 2),
  'eet': Duration(hours: 2), 'eest': Duration(hours: 3),
  'msk': Duration(hours: 3),
  'ist': Duration(hours: 5, minutes: 30),
  'sgt': Duration(hours: 8), 'hkt': Duration(hours: 8),
  'awst': Duration(hours: 8),
  'jst': Duration(hours: 9), 'kst': Duration(hours: 9),
  'acst': Duration(hours: 9, minutes: 30),
  'aest': Duration(hours: 10), 'aedt': Duration(hours: 11),
  'nzst': Duration(hours: 12), 'nzdt': Duration(hours: 13),
};

/// "3:00 PM" where the locale writes dates month first, else "15:00".
String _time(DateTime wall, DateOrder order) {
  final minute = wall.minute.toString().padLeft(2, '0');
  if (order != DateOrder.monthDayYear) {
    return '${wall.hour.toString().padLeft(2, '0')}:$minute';
  }
  final hour = wall.hour % 12 == 0 ? 12 : wall.hour % 12;
  return '$hour:$minute ${wall.hour < 12 ? 'AM' : 'PM'}';
}

/// "UTC+5:30", "UTC−8" or "UTC".
String _utc(Duration offset) {
  if (offset == Duration.zero) return 'UTC';
  final minutes = offset.inMinutes.abs();
  final rest = minutes % 60;
  return 'UTC${offset.isNegative ? '−' : '+'}${minutes ~/ 60}'
      '${rest == 0 ? '' : ':${rest.toString().padLeft(2, '0')}'}';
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
