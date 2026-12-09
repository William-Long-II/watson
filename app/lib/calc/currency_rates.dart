import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'currency.dart';

/// Where the day's exchange rates come from.
abstract interface class RatesFeed {
  /// The European Central Bank's daily rates file, as text.
  Future<String> latest();
}

/// The European Central Bank's daily rates, over HTTPS.
class EcbRatesFeed implements RatesFeed {
  const EcbRatesFeed({required this.version});

  /// This build's version, to say who is asking.
  final String version;

  static const _url =
      'https://www.ecb.europa.eu/stats/eurofxref/eurofxref-daily.xml';
  static const _patience = Duration(seconds: 10);

  @override
  Future<String> latest() async {
    final client = HttpClient()..connectionTimeout = _patience;
    try {
      final request = await client.getUrl(Uri.parse(_url)).timeout(_patience);
      request.headers.set(HttpHeaders.userAgentHeader, 'Watson/$version');
      final response = await request.close().timeout(_patience);
      if (response.statusCode != HttpStatus.ok) {
        await response.drain<void>();
        throw HttpException('answered ${response.statusCode}');
      }
      // The file is a few kilobytes; much more is not it.
      final text = StringBuffer();
      await for (final chunk
          in response.transform(utf8.decoder).timeout(_patience)) {
        text.write(chunk);
        if (text.length > 64 * 1024) throw const HttpException('too long');
      }
      return text.toString();
    } finally {
      client.close(force: true);
    }
  }
}

/// The last exchange rates fetched, kept in memory and in a file so a
/// search answers from them; fetched again at most once a day, and only
/// once a conversion has been asked for.
class CurrencyRates {
  CurrencyRates({required this.feed, this.file, DateTime Function()? now})
    : _now = now ?? DateTime.now {
    final file = this.file;
    if (file != null && file.existsSync()) {
      try {
        _rates = Rates.fromJson(file.readAsStringSync());
      } on FileSystemException {
        _rates = null;
      }
    }
  }

  /// How long rates are used before they are fetched again.
  static const fresh = Duration(days: 1);

  /// How long to wait after a fetch that failed, as when offline.
  static const retry = Duration(hours: 1);

  final RatesFeed feed;

  /// Where rates are kept; null keeps them in memory only.
  final File? file;
  final DateTime Function() _now;
  Rates? _rates;
  DateTime? _tried;
  bool _wanted = false;
  Future<bool>? _fetching;

  /// The last rates fetched, however old; null when there are none.
  Rates? get rates => _rates;

  /// Notes that a conversion was asked for, so [fetchIfWanted] fetches
  /// if the rates are due.
  void want() => _wanted = true;

  bool get _due {
    final now = _now();
    final tried = _tried;
    // A clock set back counts as time gone by, not as time still to wait.
    bool since(DateTime then, Duration wait) {
      final gone = now.difference(then);
      return gone.isNegative || gone >= wait;
    }

    if (tried != null && !since(tried, retry)) return false;
    final rates = _rates;
    return rates == null || since(rates.fetched, fresh);
  }

  /// Fetches the day's rates if a conversion wants them and they are
  /// due; true when there are new ones to answer from.
  Future<bool> fetchIfWanted() {
    if (!_wanted) return Future.value(false);
    _wanted = false;
    // A fetch under way is not due again; its answer is this one's.
    if (!_due) return _fetching ?? Future.value(false);
    return _fetching = _fetch().whenComplete(() => _fetching = null);
  }

  Future<bool> _fetch() async {
    _tried = _now();
    final Rates? fetched;
    try {
      fetched = Rates.fromEcb(await feed.latest(), _now());
    } on Object {
      return false;
    }
    if (fetched == null) return false;
    _rates = fetched;
    _tried = null;
    try {
      await file?.writeAsString(fetched.toJson());
    } on FileSystemException {
      // Kept in memory; fetched again next time Watson starts.
    }
    return true;
  }
}
