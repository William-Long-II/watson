import 'dart:ffi';

import 'package:ffi/ffi.dart';

import '../../calc/zones.dart';

/// Time zones from the ICU Windows has carried since 10 (1903), which
/// Windows Update keeps current. Asked in memory, so nothing is loaded.
class IcuZoneData implements ZoneData {
  IcuZoneData();

  static final _icu = DynamicLibrary.open('icu.dll');
  static final _open = _icu
      .lookupFunction<
        Pointer<Void> Function(
          Pointer<Utf16>,
          Int32,
          Pointer<Utf8>,
          Int32,
          Pointer<Int32>,
        ),
        Pointer<Void> Function(
          Pointer<Utf16>,
          int,
          Pointer<Utf8>,
          int,
          Pointer<Int32>,
        )
      >('ucal_open');
  static final _setMillis = _icu
      .lookupFunction<
        Void Function(Pointer<Void>, Double, Pointer<Int32>),
        void Function(Pointer<Void>, double, Pointer<Int32>)
      >('ucal_setMillis');
  static final _get = _icu
      .lookupFunction<
        Int32 Function(Pointer<Void>, Int32, Pointer<Int32>),
        int Function(Pointer<Void>, int, Pointer<Int32>)
      >('ucal_get');
  static final _openZones = _icu
      .lookupFunction<
        Pointer<Void> Function(Pointer<Int32>),
        Pointer<Void> Function(Pointer<Int32>)
      >('ucal_openTimeZones');
  static final _next = _icu
      .lookupFunction<
        Pointer<Utf8> Function(Pointer<Void>, Pointer<Int32>, Pointer<Int32>),
        Pointer<Utf8> Function(Pointer<Void>, Pointer<Int32>, Pointer<Int32>)
      >('uenum_next');
  static final _closeEnumeration = _icu
      .lookupFunction<
        Void Function(Pointer<Void>),
        void Function(Pointer<Void>)
      >('uenum_close');

  /// ICU's calendar kind for the Gregorian calendar, and the fields that
  /// hold a zone's standard and summer offsets in milliseconds.
  static const _gregorian = 1;
  static const _zoneOffset = 15;
  static const _summerOffset = 16;

  /// A calendar per zone asked about, kept: the few a person asks for.
  final _calendars = <String, Pointer<Void>>{};
  final _status = calloc<Int32>();

  @override
  late final List<String> zones = _list();

  late final _known = zones.toSet();

  /// The zones ICU knows under [zoneRegions]; none if Windows has no ICU,
  /// as before 10 (1903).
  List<String> _list() {
    final found = <String>[];
    final Pointer<Void> all;
    try {
      _status.value = 0;
      all = _openZones(_status);
    } on ArgumentError {
      return found;
    }
    if (all == nullptr) return found;
    final length = calloc<Int32>();
    try {
      for (
        var id = _next(all, length, _status);
        id != nullptr;
        id = _next(all, length, _status)
      ) {
        final name = id.toDartString();
        if (zoneRegions.contains(name.split('/').first)) found.add(name);
      }
    } finally {
      calloc.free(length);
      _closeEnumeration(all);
    }
    return found;
  }

  @override
  Duration? offsetAt(String zone, DateTime utc) {
    if (!_known.contains(zone)) return null;
    final calendar = _calendars[zone] ??= _calendar(zone);
    if (calendar == nullptr) return null;
    _status.value = 0;
    _setMillis(calendar, utc.millisecondsSinceEpoch.toDouble(), _status);
    final milliseconds =
        _get(calendar, _zoneOffset, _status) +
        _get(calendar, _summerOffset, _status);
    return _status.value > 0 ? null : Duration(milliseconds: milliseconds);
  }

  Pointer<Void> _calendar(String zone) {
    final id = zone.toNativeUtf16();
    try {
      _status.value = 0;
      final calendar = _open(id, zone.length, nullptr, _gregorian, _status);
      return _status.value > 0 ? nullptr : calendar;
    } finally {
      calloc.free(id);
    }
  }

  @override
  void want() {}

  @override
  Future<bool> loadIfWanted() async => false;
}
