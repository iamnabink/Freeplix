import 'package:flutter_test/flutter_test.dart';
import 'package:freeplix/data/models/browse_feed.dart';
import 'package:freeplix/data/models/media_type.dart';

void main() {
  group('BrowseFeed', () {
    test('round-trips through a browse link', () {
      for (final feed in BrowseFeed.values) {
        final uri = Uri.parse(feed.location(MediaType.movie));
        expect(uri.path, '/movies');
        expect(BrowseFeed.fromWire(uri.queryParameters['feed']), feed);
      }
    });

    test('carries the seed for recommendations', () {
      final uri = Uri.parse(
        BrowseFeed.recommended.location(
          MediaType.tv,
          seedId: 1399,
          seedName: 'Game of Thrones',
        ),
      );
      expect(uri.path, '/series');
      expect(uri.queryParameters['seed'], '1399');
      expect(uri.queryParameters['seedName'], 'Game of Thrones');
    });

    test('only claims lists TMDB actually has for a type', () {
      expect(BrowseFeed.upcoming.supports(MediaType.tv), isFalse);
      expect(BrowseFeed.onTheAir.supports(MediaType.movie), isFalse);
      expect(BrowseFeed.trending.spansBothTypes, isTrue);
      expect(BrowseFeed.upcoming.spansBothTypes, isFalse);
    });

    test('ignores an unknown feed in the URL', () {
      expect(BrowseFeed.fromWire('nope'), isNull);
      expect(BrowseFeed.fromWire(null), isNull);
    });
  });
}
