import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';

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
/// Every service answers over HTTPS with `Access-Control-Allow-Origin: *`, so
/// they work from the web build. All are asked at once and the first usable
/// answer wins, so one slow or ad-blocked service costs nothing.
///
/// Nothing is cached: a visitor who switches VPN is looked up again, rather
/// than let in on the country they had an hour ago.
class CountryLookup {
  CountryLookup({JsonFetcher? fetch}) : _fetch = fetch ?? _dioFetch;

  final JsonFetcher _fetch;

  static const _timeout = Duration(seconds: 6);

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
    (
      url: 'https://get.geojs.io/v1/ip/country.json',
      read: (json) => json['country'] as String?,
    ),
  ];

  /// The two-letter country code, or `null` if no service could say.
  Future<String?> country() {
    // Future.any settles on the first service to *finish*, even if it failed,
    // so collect answers by hand: the first success wins, and only when every
    // service has failed is the answer null.
    final result = Completer<String?>();
    var failures = 0;
    for (final provider in _providers) {
      _ask(provider)
          .then(
            (code) {
              if (!result.isCompleted) result.complete(code);
            },
            onError: (Object _) {
              failures++;
              if (failures == _providers.length && !result.isCompleted) {
                result.complete(null);
              }
            },
          )
          .ignore();
    }
    return result.future;
  }

  Future<String> _ask(_Provider provider) async {
    final json = await _fetch(provider.url).timeout(_timeout);
    final code = provider.read(json)?.trim().toUpperCase();
    if (code == null || code.length != 2) {
      throw FormatException('No country from ${provider.url}');
    }
    return code;
  }

  static Future<Map<String, dynamic>> _dioFetch(String url) async {
    final response = await Dio().get<Object?>(url);
    final data = response.data;
    if (data is Map<String, dynamic>) return data;
    if (data is String) return jsonDecode(data) as Map<String, dynamic>;
    throw const FormatException('Unexpected geo lookup response');
  }
}

enum RegionVerdict {
  allowed,
  blocked,

  /// No service could name the country: treated as blocked, with a retry.
  unknown,
}

/// Decides whether this visitor gets the app.
///
/// This runs in the visitor's browser, so it stops casual access, not a
/// determined one: anyone can strip it from the bundle, and a VPN into an
/// allowed country walks past it. A visitor whose country can't be found is
/// kept out, since an ad blocker would otherwise be a way in.
class RegionGate {
  const RegionGate({required this.policy, required this.lookup});

  final RegionPolicy policy;
  final CountryLookup lookup;

  bool get isOpen => policy.isOpen;

  Future<RegionVerdict> check() async {
    if (policy.isOpen) return RegionVerdict.allowed;
    final country = await lookup.country();
    if (country == null) return RegionVerdict.unknown;
    return policy.allows(country)
        ? RegionVerdict.allowed
        : RegionVerdict.blocked;
  }
}
