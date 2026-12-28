/// Makes the local time for a date and a time of day; [DateTime.new]
/// unless a test stands in a clock with its own summer time.
typedef LocalTime = DateTime Function(
  int year,
  int month,
  int day,
  int hour,
  int minute,
);

DateTime _local(int year, int month, int day, int hour, int minute) =>
    DateTime(year, month, day, hour, minute);

/// When a scene starts by itself: at a time of day on chosen days.
class SceneStart {
  const SceneStart({
    required this.scene,
    required this.hour,
    required this.minute,
    this.days = weekdays,
  });

  /// The name of the scene it starts.
  final String scene;
  final int hour;
  final int minute;

  /// The days it starts on, as [DateTime.weekday] numbers: 1 is Monday.
  final Set<int> days;

  static const weekdays = {1, 2, 3, 4, 5};
  static const _dayNames = [
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
    'Sunday',
  ];

  /// The name of day [weekday], 1 being Monday.
  static String dayName(int weekday) => _dayNames[weekday - 1];

  /// The time as it is written, such as `09:00`.
  String get at => '${_two(hour)}:${_two(minute)}';

  static String _two(int n) => n.toString().padLeft(2, '0');

  static final _time = RegExp(r'^(\d{1,2})[:.](\d{2})$');

  /// The time [text] names, such as `9:00` or `21.30`; null when it
  /// names none.
  static ({int hour, int minute})? parseTime(String text) {
    final match = _time.firstMatch(text.trim());
    if (match == null) return null;
    final hour = int.parse(match[1]!);
    final minute = int.parse(match[2]!);
    if (hour > 23 || minute > 59) return null;
    return (hour: hour, minute: minute);
  }

  /// The days in words: "every day", "Monday to Friday", "weekends",
  /// or each one's short name.
  String get dayWords {
    final sorted = days.toList()..sort();
    if (sorted.length == 7) return 'every day';
    if (_same(sorted, const [1, 2, 3, 4, 5])) return 'Monday to Friday';
    if (_same(sorted, const [6, 7])) return 'weekends';
    if (sorted.length == 1) return '${dayName(sorted.single)}s';
    return [for (final day in sorted) dayName(day).substring(0, 3)].join(', ');
  }

  /// What it does, in words, such as "At 09:00, Monday to Friday".
  String get words => 'At $at, $dayWords';

  static bool _same(List<int> a, List<int> b) =>
      a.length == b.length &&
      Iterable<int>.generate(a.length).every((i) => a[i] == b[i]);

  /// What it is set to, whatever scene it belongs to: a change to it
  /// makes it a new start, whose earlier times do not count.
  String get setting => '$at ${(days.toList()..sort()).join(',')}';

  /// The moment it comes due on [day] (only its date is read), or the
  /// first minute after that time when the clocks skip it that day.
  DateTime dueOn(DateTime day, {LocalTime local = _local}) {
    bool fits(DateTime t, int h, int m) =>
        t.year == day.year &&
        t.month == day.month &&
        t.day == day.day &&
        t.hour == h &&
        t.minute == m;
    final exact = local(day.year, day.month, day.day, hour, minute);
    if (fits(exact, hour, minute)) return exact;
    // Gone forward an hour, or however much: the first minute that is.
    for (var at = hour * 60 + minute + 1; at < 24 * 60; at++) {
      final later = local(day.year, day.month, day.day, at ~/ 60, at % 60);
      if (fits(later, at ~/ 60, at % 60)) return later;
    }
    return local(day.year, day.month, day.day + 1, 0, 0);
  }

  /// The date [days] from [now]'s, as a date with no time of day.
  static DateTime _date(DateTime now, int days) =>
      DateTime.utc(now.year, now.month, now.day + days);

  /// The latest time it came due at or before [now], over the last
  /// week, with the date it was due for; null when none.
  ({DateTime date, DateTime due})? lastDue(
    DateTime now, {
    LocalTime local = _local,
  }) {
    for (var back = 0; back <= 7; back++) {
      final date = _date(now, -back);
      if (!days.contains(date.weekday)) continue;
      final due = dueOn(date, local: local);
      if (!due.isAfter(now)) return (date: date, due: due);
    }
    return null;
  }

  /// The next time it comes due after [now]; null when it has no days.
  DateTime? nextDue(DateTime now, {LocalTime local = _local}) {
    for (var ahead = 0; ahead <= 8; ahead++) {
      final date = _date(now, ahead);
      if (!days.contains(date.weekday)) continue;
      final due = dueOn(date, local: local);
      if (due.isAfter(now)) return due;
    }
    return null;
  }

  /// Names the time it was due on [date], so each is run once however
  /// often it is looked at, and once when the clocks go back and the
  /// time comes round twice.
  String dueId(DateTime date) =>
      '${date.year}-${_two(date.month)}-${_two(date.day)} $at';

  Map<String, Object> toJson() => {
    'scene': scene,
    'at': at,
    'days': days.toList()..sort(),
  };

  /// Null when [json] is not a start this version can use.
  static SceneStart? fromJson(Object? json) {
    if (json is! Map) return null;
    final scene = json['scene'];
    final at = json['at'];
    final days = json['days'];
    if (scene is! String || scene.trim().isEmpty) return null;
    if (at is! String || days is! List) return null;
    final time = parseTime(at);
    final chosen = {
      for (final day in days)
        if (day is int && day >= 1 && day <= 7) day,
    };
    if (time == null || chosen.isEmpty) return null;
    return SceneStart(
      scene: scene,
      hour: time.hour,
      minute: time.minute,
      days: chosen,
    );
  }

  /// Whether it belongs to the scene called [name].
  bool belongsTo(String name) => scene.toLowerCase() == name.toLowerCase();

  @override
  bool operator ==(Object other) =>
      other is SceneStart && other.scene == scene && other.setting == setting;

  @override
  int get hashCode => Object.hash(scene, setting);
}

/// When a scene starts by itself: when a chosen screen is connected.
class ScreenStart {
  const ScreenStart({
    required this.scene,
    required this.screen,
    required this.name,
  });

  /// The name of the scene it starts.
  final String scene;

  /// [Screen.id] of the screen it waits for.
  final String screen;

  /// What the screen was called when it was chosen, for showing while
  /// it is not connected.
  final String name;

  /// What it does, in words.
  String get words => 'When $name connects';

  Map<String, Object> toJson() => {
    'scene': scene,
    'screen': {'id': screen, 'name': name},
  };

  /// Null when [json] is not a screen start this version can use.
  static ScreenStart? fromJson(Object? json) {
    if (json is! Map) return null;
    final scene = json['scene'];
    final screen = json['screen'];
    if (scene is! String || scene.trim().isEmpty || screen is! Map) {
      return null;
    }
    final id = screen['id'];
    final name = screen['name'];
    if (id is! String || id.isEmpty) return null;
    return ScreenStart(
      scene: scene,
      screen: id,
      name: name is String && name.trim().isNotEmpty ? name.trim() : id,
    );
  }

  /// Whether it belongs to the scene called [name].
  bool belongsTo(String name) => scene.toLowerCase() == name.toLowerCase();

  @override
  bool operator ==(Object other) =>
      other is ScreenStart &&
      other.scene == scene &&
      other.screen == screen &&
      other.name == name;

  @override
  int get hashCode => Object.hash(scene, screen, name);
}
