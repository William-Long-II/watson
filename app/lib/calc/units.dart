import 'expression.dart';

/// A converted amount, as in "10 km to mi".
class Conversion {
  const Conversion({
    required this.value,
    required this.unit,
    required this.fromValue,
    required this.fromUnit,
  });

  final double value;

  /// The symbol to write after [value], such as `mi`.
  final String unit;
  final double fromValue;
  final String fromUnit;
}

/// Reads "amount unit to unit" (or "in" for "to") and converts it.
/// The amount may be arithmetic: `(3 + 2) ft to m`.
///
/// Null when [input] is not that, or the two units measure different
/// things.
Conversion? convert(String input) {
  final text = input.toLowerCase().trim().replaceAll(_spaces, ' ');
  // The last separator, so "10 in to cm" reads "in" as inches.
  for (final separator in const [' to ', ' in ']) {
    final at = text.lastIndexOf(separator);
    if (at <= 0) continue;
    final target = _units[text.substring(at + separator.length).trim()];
    if (target == null) continue;

    final left = _amountAndUnit.firstMatch(text.substring(0, at).trim());
    if (left == null) continue;
    final source = _units[left.group(2)!];
    if (source == null || source.measure != target.measure) continue;
    final amountText = left.group(1)!.trim();
    final amount = parseNumber(amountText) ?? evaluate(amountText);
    if (amount == null) continue;

    final value = target.fromBase(source.toBase(amount));
    if (!value.isFinite) continue;
    return Conversion(
      value: value,
      unit: target.symbol,
      fromValue: amount,
      fromUnit: source.symbol,
    );
  }
  return null;
}

final _spaces = RegExp(r'\s+');

/// An amount, then a unit name: words such as `km`, `ft2`, `m/s` or
/// `imperial gallons`. The amount is as short as it can be, so the
/// `2` of `5 ft2` belongs to the unit.
final _amountAndUnit = RegExp(
  r'^(.*?[0-9)%])\s*([a-z°μ][a-z0-9°/μ²]*(?: [a-z][a-z0-9/²]*)*)$',
);

enum _Measure { length, area, mass, temperature, volume, time, data, speed }

class _Unit {
  const _Unit(this.measure, this.symbol, this.scale, [this.offset = 0]);

  final _Measure measure;
  final String symbol;

  /// Base units in one of this unit, after adding [offset].
  final double scale;
  final double offset;

  double toBase(double value) => (value + offset) * scale;
  double fromBase(double base) => base / scale - offset;
}

/// Every name a unit answers to. Base units: metre, gram, kelvin,
/// litre, second, byte, metre per second, square metre. Pints, quarts,
/// gallons and fluid ounces are US ones unless called UK or imperial.
final _units = _build();

Map<String, _Unit> _build() {
  final units = <String, _Unit>{};
  void add(
    _Measure measure,
    String symbol,
    double scale,
    List<String> names, {
    double offset = 0,
  }) {
    final unit = _Unit(measure, symbol, scale, offset);
    for (final name in [symbol.toLowerCase(), ...names]) {
      units[name] = unit;
    }
  }

  const length = _Measure.length;
  add(length, 'mm', 0.001, [
    'millimeter',
    'millimeters',
    'millimetre',
    'millimetres',
  ]);
  add(length, 'cm', 0.01, [
    'centimeter',
    'centimeters',
    'centimetre',
    'centimetres',
  ]);
  add(length, 'm', 1, ['meter', 'meters', 'metre', 'metres']);
  add(length, 'km', 1000, [
    'kilometer',
    'kilometers',
    'kilometre',
    'kilometres',
  ]);
  add(length, 'in', 0.0254, ['inch', 'inches']);
  add(length, 'ft', 0.3048, ['foot', 'feet']);
  add(length, 'yd', 0.9144, ['yard', 'yards']);
  add(length, 'mi', 1609.344, ['mile', 'miles']);
  add(length, 'nmi', 1852, ['nautical mile', 'nautical miles']);

  const area = _Measure.area;
  add(area, 'cm²', 0.0001, [
    'cm2',
    'sq cm',
    'square centimeters',
    'square centimetres',
  ]);
  add(area, 'm²', 1, ['m2', 'sqm', 'sq m', 'square meters', 'square metres']);
  add(area, 'km²', 1e6, [
    'km2',
    'sq km',
    'square kilometers',
    'square kilometres',
  ]);
  add(area, 'ha', 10000, ['hectare', 'hectares']);
  add(area, 'in²', 0.00064516, ['in2', 'sq in', 'square inches']);
  add(area, 'ft²', 0.09290304, ['ft2', 'sqft', 'sq ft', 'square feet']);
  add(area, 'yd²', 0.83612736, ['yd2', 'sq yd', 'square yards']);
  add(area, 'acres', 4046.8564224, ['acre', 'ac']);
  add(area, 'mi²', 2589988.110336, ['mi2', 'sq mi', 'square miles']);

  const mass = _Measure.mass;
  add(mass, 'mg', 0.001, ['milligram', 'milligrams']);
  add(mass, 'g', 1, ['gram', 'grams']);
  add(mass, 'kg', 1000, ['kilo', 'kilos', 'kilogram', 'kilograms']);
  add(mass, 'oz', 28.349523125, ['ounce', 'ounces']);
  add(mass, 'lb', 453.59237, ['lbs', 'pound', 'pounds']);
  add(mass, 'st', 6350.29318, ['stone', 'stones']);
  add(mass, 't', 1e6, ['tonne', 'tonnes', 'metric ton', 'metric tons']);
  add(mass, 'US tons', 907184.74, ['ton', 'tons', 'short ton', 'short tons']);
  add(mass, 'UK tons', 1016046.9088, [
    'uk ton',
    'long ton',
    'long tons',
    'imperial ton',
    'imperial tons',
  ]);

  const temperature = _Measure.temperature;
  add(temperature, '°C', 1, ['c', 'celsius', 'centigrade'], offset: 273.15);
  add(temperature, '°F', 5 / 9, ['f', 'fahrenheit'], offset: 459.67);
  add(temperature, 'K', 1, ['kelvin']);

  const volume = _Measure.volume;
  add(volume, 'ml', 0.001, [
    'milliliter',
    'milliliters',
    'millilitre',
    'millilitres',
  ]);
  add(volume, 'l', 1, ['liter', 'liters', 'litre', 'litres']);
  add(volume, 'tsp', 0.00492892159375, ['teaspoon', 'teaspoons']);
  add(volume, 'tbsp', 0.01478676478125, ['tablespoon', 'tablespoons']);
  add(volume, 'fl oz', 0.0295735295625, ['floz']);
  add(volume, 'cup', 0.2365882365, ['cups']);
  add(volume, 'pt', 0.473176473, ['pint', 'pints']);
  add(volume, 'qt', 0.946352946, ['quart', 'quarts']);
  add(volume, 'gal', 3.785411784, ['gallon', 'gallons']);
  for (final name in ['fl oz', 'pt', 'pint', 'qt', 'quart', 'gal', 'gallon']) {
    units['us $name'] = units[name]!;
    if (name.length > 3) units['us ${name}s'] = units[name]!;
  }
  add(volume, 'UK fl oz', 0.0284130625, [
    'uk floz',
    'imperial fl oz',
    'imperial floz',
  ]);
  add(volume, 'UK pt', 0.56826125, [
    'uk pint',
    'uk pints',
    'imperial pt',
    'imperial pint',
    'imperial pints',
  ]);
  add(volume, 'UK qt', 1.1365225, [
    'uk quart',
    'uk quarts',
    'imperial qt',
    'imperial quart',
    'imperial quarts',
  ]);
  add(volume, 'UK gal', 4.54609, [
    'uk gallon',
    'uk gallons',
    'imperial gal',
    'imperial gallon',
    'imperial gallons',
  ]);
  add(volume, 'm³', 1000, ['m3', 'cubic meters', 'cubic metres']);

  const time = _Measure.time;
  add(time, 'ms', 0.001, ['millisecond', 'milliseconds']);
  add(time, 's', 1, ['sec', 'secs', 'second', 'seconds']);
  add(time, 'min', 60, ['mins', 'minute', 'minutes']);
  add(time, 'h', 3600, ['hr', 'hrs', 'hour', 'hours']);
  add(time, 'days', 86400, ['d', 'day']);
  add(time, 'weeks', 604800, ['wk', 'week']);

  // Powers of 1024, which is what Windows means by these.
  const data = _Measure.data;
  add(data, 'B', 1, ['byte', 'bytes']);
  add(data, 'KB', 1024, ['kilobyte', 'kilobytes']);
  add(data, 'MB', 1048576, ['megabyte', 'megabytes']);
  add(data, 'GB', 1073741824, ['gigabyte', 'gigabytes']);
  add(data, 'TB', 1099511627776, ['terabyte', 'terabytes']);

  const speed = _Measure.speed;
  add(speed, 'm/s', 1, ['mps']);
  add(speed, 'km/h', 1 / 3.6, ['kmh', 'kph']);
  add(speed, 'mph', 0.44704, ['mi/h']);
  add(speed, 'kn', 0.514444444444, ['knot', 'knots']);
  return units;
}
