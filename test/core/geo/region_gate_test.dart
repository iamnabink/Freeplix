import 'package:flutter_test/flutter_test.dart';
import 'package:freeplix/core/geo/region_gate.dart';
import 'package:shared_preferences/shared_preferences.dart';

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
    late SharedPreferences prefs;
    var now = DateTime(2026, 12, 5, 12);

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      prefs = await SharedPreferences.getInstance();
      now = DateTime(2026, 12, 5, 12);
    });

    CountryLookup lookup(Map<String, Object> answers, List<String> asked) =>
        CountryLookup(
          preferences: prefs,
          now: () => now,
          fetch: (url) async {
            asked.add(url);
            final answer = answers[url];
            if (answer is Map<String, dynamic>) return answer;
            throw Exception('unreachable');
          },
        );

    test('reads the country from the first service', () async {
      final asked = <String>[];
      final result = await lookup({
        'https://ipwho.is/': <String, dynamic>{
          'success': true,
          'country_code': 'NP',
        },
      }, asked).country();
      expect(result, 'NP');
      expect(asked, ['https://ipwho.is/']);
    });

    test('falls back to the second service when the first fails', () async {
      final asked = <String>[];
      final result = await lookup({
        'https://api.country.is/': <String, dynamic>{'country': 'in'},
      }, asked).country();
      expect(result, 'IN');
      expect(asked, hasLength(2));
    });

    test('treats an unsuccessful answer as a failure', () async {
      final result = await lookup({
        'https://ipwho.is/': <String, dynamic>{'success': false},
        'https://api.country.is/': <String, dynamic>{'country': 'JP'},
      }, []).country();
      expect(result, 'JP');
    });

    test('returns null when every service fails', () async {
      expect(await lookup({}, []).country(), isNull);
    });

    test('caches the country until it goes stale', () async {
      final answers = <String, Object>{
        'https://ipwho.is/': <String, dynamic>{
          'success': true,
          'country_code': 'NP',
        },
      };
      final asked = <String>[];
      final subject = lookup(answers, asked);

      await subject.country();
      now = now.add(const Duration(hours: 11));
      expect(await subject.country(), 'NP');
      expect(asked, hasLength(1));

      now = now.add(const Duration(hours: 2));
      await subject.country();
      expect(asked, hasLength(2));
    });
  });

  group('RegionGate', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    Future<bool> allows(String regions, Map<String, dynamic>? answer) async {
      final prefs = await SharedPreferences.getInstance();
      return RegionGate(
        policy: RegionPolicy.parse(regions),
        lookup: CountryLookup(
          preferences: prefs,
          fetch: (url) async =>
              answer ?? (throw Exception('blocked by an ad blocker')),
        ),
      ).allows();
    }

    test('lets everyone in when no regions are set', () async {
      expect(await allows('', null), isTrue);
    });

    test('lets an allowed country in', () async {
      expect(
        await allows('NP', {'success': true, 'country_code': 'NP'}),
        isTrue,
      );
    });

    test('blocks a country outside the list', () async {
      expect(
        await allows('ASIA', {'success': true, 'country_code': 'US'}),
        isFalse,
      );
    });

    test('lets the visitor in when the country is unknown', () async {
      expect(await allows('NP', null), isTrue);
    });
  });
}
