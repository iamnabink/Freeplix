import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Which visitors a build lets in.
///
/// Parsed from `FREEPLIX_ALLOWED_REGIONS`: a comma-separated list of ISO
/// 3166 country codes (`NP`, `IN`), plus the word `ASIA` for every country in
/// [asianCountries]. An empty list lets everyone in.
class RegionPolicy {
  const RegionPolicy._(this._countries);

  factory RegionPolicy.parse(String raw) {
    final countries = <String>{};
    for (final entry in raw.split(',')) {
      final code = entry.trim().toUpperCase();
      if (code.isEmpty) continue;
      if (code == 'ASIA') {
        countries.addAll(asianCountries);
      } else {
        countries.add(code);
      }
    }
    return RegionPolicy._(countries);
  }

  final Set<String> _countries;

  /// No restriction configured: the gate never runs a lookup.
  bool get isOpen => _countries.isEmpty;

  bool allows(String country) =>
      isOpen || _countries.contains(country.toUpperCase());
}

/// Asia as the UN geoscheme draws it (M49 region 142). Russia sits in Europe
/// there, so add `RU` explicitly if it should be let in.
const asianCountries = <String>{
  'AE', 'AF', 'AM', 'AZ', 'BD', 'BH', 'BN', 'BT', 'CN', 'CY', 'GE', //
  'HK', 'ID', 'IL', 'IN', 'IQ', 'IR', 'JO', 'JP', 'KG', 'KH', 'KP', //
  'KR', 'KW', 'KZ', 'LA', 'LB', 'LK', 'MM', 'MN', 'MO', 'MV', 'MY', //
  'NP', 'OM', 'PH', 'PK', 'PS', 'QA', 'SA', 'SG', 'SY', 'TH', 'TJ', //
  'TL', 'TM', 'TR', 'TW', 'UZ', 'VN', 'YE', //
};

/// Fetches a URL and returns its JSON body.
typedef JsonFetcher = Future<Map<String, dynamic>> Function(String url);

/// A lookup service, and how to read the country code out of its answer.
typedef _Provider = ({String url, String? Function(Map<String, dynamic>) read});

/// Finds the visitor's country from their public IP.
///
/// Both services answer over HTTPS with `Access-Control-Allow-Origin: *`, so
/// they work from the web build. The second is only asked if the first fails.
/// A found country is cached for [cacheFor] so a reload doesn't spend a
/// lookup.
class CountryLookup {
  CountryLookup({
    required this._preferences,
    JsonFetcher? fetch,
    DateTime Function()? now,
    this.cacheFor = const Duration(hours: 12),
  }) : _fetch = fetch ?? _dioFetch,
       _now = now ?? DateTime.now;

  final SharedPreferences _preferences;
  final JsonFetcher _fetch;
  final DateTime Function() _now;
  final Duration cacheFor;

  static const _countryKey = 'geo.country';
  static const _checkedAtKey = 'geo.checkedAt';
  static const _timeout = Duration(seconds: 5);

  static final List<_Provider> _providers = [
    (
      url: 'https://ipwho.is/',
      read: (json) =>
          json['success'] == true ? json['country_code'] as String? : null,
    ),
    (
      url: 'https://api.country.is/',
      read: (json) => json['country'] as String?,
    ),
  ];

  /// The two-letter country code, or `null` if no service could say.
  Future<String?> country() async {
    final cached = _cached();
    if (cached != null) return cached;

    for (final provider in _providers) {
      try {
        final json = await _fetch(provider.url).timeout(_timeout);
        final code = provider.read(json)?.trim().toUpperCase();
        if (code != null && code.length == 2) {
          await _remember(code);
          return code;
        }
      } on Object {
        // Blocked by an ad blocker, rate limited, offline: try the next one.
      }
    }
    return null;
  }

  String? _cached() {
    final code = _preferences.getString(_countryKey);
    final checkedAt = _preferences.getInt(_checkedAtKey);
    if (code == null || checkedAt == null) return null;
    final age = _now().difference(
      DateTime.fromMillisecondsSinceEpoch(checkedAt),
    );
    return age.isNegative || age > cacheFor ? null : code;
  }

  Future<void> _remember(String code) async {
    await _preferences.setString(_countryKey, code);
    await _preferences.setInt(_checkedAtKey, _now().millisecondsSinceEpoch);
  }

  static Future<Map<String, dynamic>> _dioFetch(String url) async {
    final response = await Dio().get<Object?>(url);
    final data = response.data;
    if (data is Map<String, dynamic>) return data;
    if (data is String) return jsonDecode(data) as Map<String, dynamic>;
    throw const FormatException('Unexpected geo lookup response');
  }
}

/// Decides whether this visitor gets the app.
///
/// This runs in the visitor's browser, so it is a courtesy gate, not
/// security: anyone can strip it from the bundle, and a VPN walks past it.
/// When no service can name the country the visitor is let in, so a Nepali
/// visitor with an ad blocker isn't locked out.
class RegionGate {
  const RegionGate({required this.policy, required this.lookup});

  final RegionPolicy policy;
  final CountryLookup lookup;

  Future<bool> allows() async {
    if (policy.isOpen) return true;
    final country = await lookup.country();
    return country == null || policy.allows(country);
  }
}
