import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:freeplix/core/geo/region_gate.dart';

const _ipwho = 'https://ipwho.is/';
const _countryIs = 'https://api.country.is/';
const _geojs = 'https://get.geojs.io/v1/ip/country.json';

/// A lookup whose services answer from [answers]; a missing URL fails.
CountryLookup _lookup(
  Map<String, Map<String, dynamic>> answers, [
  List<String>? asked,
]) => CountryLookup(
  fetch: (url) async {
    asked?.add(url);
    final answer = answers[url];
    if (answer == null) throw Exception('blocked by an ad blocker');
    return answer;
  },
);

void main() {
  group('RegionPolicy', () {
    test('an empty list is open to everyone', () {
      final policy = RegionPolicy.parse('');
      expect(policy.isOpen, isTrue);
      expect(policy.allows('US'), isTrue);
    });

    test('country codes are matched case-insensitively', () {
      final policy = RegionPolicy.parse(' np , in ');
      expect(policy.allows('NP'), isTrue);
      expect(policy.allows('in'), isTrue);
      expect(policy.allows('US'), isFalse);
    });

    test('ASIA expands to every Asian country and no others', () {
      final policy = RegionPolicy.parse('ASIA');
      expect(policy.allows('NP'), isTrue);
      expect(policy.allows('JP'), isTrue);
      expect(policy.allows('GB'), isFalse);
      expect(policy.allows('US'), isFalse);
    });

    test('ASIA combines with extra countries', () {
      expect(RegionPolicy.parse('ASIA,RU').allows('RU'), isTrue);
    });
  });

  group('CountryLookup', () {
    test('asks every service at once', () async {
      final asked = <String>[];
      final result = await _lookup({
        _ipwho: {'success': true, 'country_code': 'NP'},
      }, asked).country();
      expect(result, 'NP');
      expect(asked, unorderedEquals([_ipwho, _countryIs, _geojs]));
    });

    test('any one service answering is enough', () async {
      expect(
        await _lookup({
          _geojs: {'country': 'us'},
        }).country(),
        'US',
      );
    });

    test('an unsuccessful answer does not count', () async {
      expect(
        await _lookup({
          _ipwho: {'success': false},
          _countryIs: {'country': 'JP'},
        }).country(),
        'JP',
      );
    });

    test('a slow service does not hold up a fast one', () async {
      final slow = Completer<Map<String, dynamic>>();
      final lookup = CountryLookup(
        fetch: (url) =>
            url == _countryIs ? Future.value({'country': 'NP'}) : slow.future,
      );
      expect(await lookup.country(), 'NP');
    });

    test('returns null when every service fails', () async {
      expect(await _lookup({}).country(), isNull);
    });

    test('looks the country up again each time', () async {
      var country = 'NP';
      final lookup = CountryLookup(
        fetch: (url) async =>
            url == _countryIs ? {'country': country} : throw Exception('down'),
      );
      expect(await lookup.country(), 'NP');
      country = 'US'; // The visitor switched VPN.
      expect(await lookup.country(), 'US');
    });
  });

  group('RegionGate', () {
    Future<RegionVerdict> check(String regions, String? country) => RegionGate(
      policy: RegionPolicy.parse(regions),
      lookup: _lookup({
        if (country != null) _countryIs: {'country': country},
      }),
    ).check();

    test('lets everyone in when no regions are set', () async {
      expect(await check('', null), RegionVerdict.allowed);
    });

    test('lets an allowed country in', () async {
      expect(await check('ASIA', 'NP'), RegionVerdict.allowed);
    });

    test('blocks a country outside the list', () async {
      expect(await check('ASIA', 'US'), RegionVerdict.blocked);
    });

    test('keeps the visitor out when the country is unknown', () async {
      expect(await check('NP', null), RegionVerdict.unknown);
    });
  });
}
