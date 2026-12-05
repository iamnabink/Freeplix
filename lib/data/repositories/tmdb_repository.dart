import 'dart:math';

import 'package:freeplix/core/network/tmdb_client.dart';
import 'package:freeplix/data/models/browse_feed.dart';
import 'package:freeplix/data/models/discovery_refs.dart';
import 'package:freeplix/data/models/genre.dart';
import 'package:freeplix/data/models/media_detail.dart';
import 'package:freeplix/data/models/media_filter.dart';
import 'package:freeplix/data/models/media_item.dart';
import 'package:freeplix/data/models/media_type.dart';
import 'package:freeplix/data/models/person_ref.dart';
import 'package:freeplix/data/models/season.dart';

/// One page of results plus enough context to ask for the next one.
class MediaPage {
  const MediaPage({
    required this.items,
    required this.page,
    required this.totalPages,
    this.totalResults = 0,
  });

  const MediaPage.empty()
    : items = const [],
      page = 0,
      totalPages = 0,
      totalResults = 0;

  final List<MediaItem> items;
  final int page;
  final int totalPages;
  final int totalResults;

  bool get hasMore => page < totalPages;
}

/// Everything Freeplix asks of TMDB.
class TmdbRepository {
  TmdbRepository({TmdbClient? client}) : _client = client ?? TmdbClient();

  final TmdbClient _client;
  final _detailCache = <String, MediaDetail>{};
  final _genreCache = <MediaType, List<Genre>>{};
  final _providerCache = <String, List<WatchProviderRef>>{};
  final _personCache = <int, PersonRef>{};
  final _collectionCache = <int, List<MediaItem>>{};

  Future<MediaPage> trending({String window = 'week', int page = 1}) =>
      _page('/trending/all/$window', page: page);

  final _random = Random();

  /// A random title worth watching, for the "Surprise me" pick. When the
  /// viewer has favourite [genreIds], it discovers a random popular film in
  /// one of them; otherwise it pulls from what's trending. Null only if TMDB
  /// returns nothing at all.
  Future<MediaItem?> surprise({List<int> genreIds = const []}) async {
    if (genreIds.isNotEmpty) {
      final genre = genreIds[_random.nextInt(genreIds.length)];
      final result = await _page(
        '/discover/movie',
        page: 1 + _random.nextInt(5),
        fallbackType: MediaType.movie,
        query: {
          'with_genres': '$genre',
          'sort_by': 'popularity.desc',
          'vote_count.gte': 100,
        },
      );
      final pool = result.items.where((e) => e.posterPath != null).toList();
      if (pool.isNotEmpty) return pool[_random.nextInt(pool.length)];
      // Fall through to trending if the genre came back empty.
    }

    final result = await trending(page: 1 + _random.nextInt(5));
    final pool = result.items.where((e) => e.posterPath != null).toList();
    if (pool.isEmpty) return null;
    return pool[_random.nextInt(pool.length)];
  }

  Future<MediaPage> movies(MovieFeed feed, {int page = 1}) =>
      _page('/movie/${feed.path}', page: page, fallbackType: MediaType.movie);

  Future<MediaPage> series(SeriesFeed feed, {int page = 1}) =>
      _page('/tv/${feed.path}', page: page, fallbackType: MediaType.tv);

  /// The ten most popular titles matching [filter] — films and series
  /// together, ranked by TMDB's live popularity. Used for the per-service
  /// Top 10s: TMDB has no official Netflix or Prime chart, so this ranks what
  /// the service carries instead. Same query as the browse page's "See all".
  Future<List<MediaItem>> topTen(MediaFilter filter) async {
    Future<List<(double, MediaItem)>> fetch(MediaType type) async {
      final json = await _client.get(
        '/discover/${type.wire}',
        query: {'page': 1, ...filter.toQuery(type)},
      );
      return (json['results'] as List<dynamic>?)
              ?.whereType<Map<String, dynamic>>()
              .map(
                (e) => (
                  (e['popularity'] as num?)?.toDouble() ?? 0,
                  MediaItem.fromJson(e, fallbackType: type),
                ),
              )
              .toList() ??
          const [];
    }

    final results = await Future.wait([
      fetch(MediaType.movie),
      fetch(MediaType.tv),
    ]);
    final ranked = [...results[0], ...results[1]]
      ..sort((a, b) => b.$1.compareTo(a.$1));
    return ranked
        .map((e) => e.$2)
        .where((e) => e.posterPath != null)
        .take(10)
        .toList();
  }

  /// One page of a ready-made list, for Browse's "See all" views.
  /// [seedId] is required for [BrowseFeed.recommended].
  Future<MediaPage> feed(
    BrowseFeed feed,
    MediaType type, {
    int page = 1,
    int? seedId,
  }) => switch (feed) {
    BrowseFeed.trending => _page(
      '/trending/${type.wire}/week',
      page: page,
      fallbackType: type,
    ),
    BrowseFeed.today => _page(
      '/trending/${type.wire}/day',
      page: page,
      fallbackType: type,
    ),
    BrowseFeed.nowPlaying => movies(MovieFeed.nowPlaying, page: page),
    BrowseFeed.upcoming => movies(MovieFeed.upcoming, page: page),
    BrowseFeed.onTheAir => series(SeriesFeed.onTheAir, page: page),
    BrowseFeed.recommended =>
      seedId == null
          ? Future.value(const MediaPage.empty())
          : recommendations(type, seedId, page: page),
  };

  Future<MediaPage> search(String query, {int page = 1}) async {
    if (query.trim().isEmpty) return const MediaPage.empty();
    final result = await _page(
      '/search/multi',
      page: page,
      query: {'query': query.trim(), 'include_adult': false},
    );
    return MediaPage(
      items: result.items.where((e) => e.type != MediaType.person).toList(),
      page: result.page,
      totalPages: result.totalPages,
    );
  }

  Future<MediaPage> discover(
    MediaType type, {
    int page = 1,
    MediaFilter filter = const MediaFilter(),
  }) => _page(
    '/discover/${type.wire}',
    page: page,
    fallbackType: type,
    query: filter.toQuery(type),
  );

  /// People, for the cast filter. Ordered by how well known they are, since
  /// a name like "Chris" otherwise returns dozens of unfamiliar matches.
  Future<List<PersonRef>> searchPeople(String query) async {
    if (query.trim().isEmpty) return const [];
    final json = await _client.get(
      '/search/person',
      query: {'query': query.trim(), 'include_adult': false},
    );
    final people =
        (json['results'] as List<dynamic>?)
            ?.whereType<Map<String, dynamic>>()
            .map(PersonRef.fromJson)
            .toList() ??
        const <PersonRef>[];
    return people..sort((a, b) => b.popularity.compareTo(a.popularity));
  }

  Future<PersonRef> person(int id) async {
    final cached = _personCache[id];
    if (cached != null) return cached;
    final json = await _client.get('/person/$id');
    return _personCache[id] = PersonRef.fromJson(json);
  }

  Future<List<KeywordRef>> searchKeywords(String query) async {
    if (query.trim().isEmpty) return const [];
    final json = await _client.get(
      '/search/keyword',
      query: {'query': query.trim()},
    );
    return (json['results'] as List<dynamic>?)
            ?.whereType<Map<String, dynamic>>()
            .map(KeywordRef.fromJson)
            .toList() ??
        const [];
  }

  Future<List<CompanyRef>> searchCompanies(String query) async {
    if (query.trim().isEmpty) return const [];
    final json = await _client.get(
      '/search/company',
      query: {'query': query.trim()},
    );
    return (json['results'] as List<dynamic>?)
            ?.whereType<Map<String, dynamic>>()
            .map(CompanyRef.fromJson)
            .toList() ??
        const [];
  }

  /// Services carrying titles in [region], most prominent first.
  Future<List<WatchProviderRef>> watchProviders(
    MediaType type,
    String region,
  ) async {
    final key = '${type.wire}/$region';
    final cached = _providerCache[key];
    if (cached != null) return cached;

    final json = await _client.get(
      '/watch/providers/${type.wire}',
      query: {'watch_region': region},
    );
    final providers =
        (json['results'] as List<dynamic>?)
                  ?.whereType<Map<String, dynamic>>()
                  .map(WatchProviderRef.fromJson)
                  .toList() ??
              <WatchProviderRef>[]
          ..sort((a, b) => a.priority.compareTo(b.priority));
    return _providerCache[key] = providers.take(24).toList();
  }

  Future<List<Genre>> genres(MediaType type) async {
    final cached = _genreCache[type];
    if (cached != null) return cached;
    final json = await _client.get('/genre/${type.wire}/list');
    final parsed =
        (json['genres'] as List<dynamic>?)
            ?.whereType<Map<String, dynamic>>()
            .map(Genre.fromJson)
            .toList() ??
        const <Genre>[];
    return _genreCache[type] = parsed;
  }

  Future<MediaDetail> detail(MediaType type, int id) async {
    final key = '${type.wire}/$id';
    final cached = _detailCache[key];
    if (cached != null) return cached;

    final append = type == MediaType.movie
        ? 'credits,videos,recommendations,release_dates'
        : 'credits,videos,recommendations,content_ratings';

    final json = await _client.get(
      '/${type.wire}/$id',
      query: {'append_to_response': append},
    );
    return _detailCache[key] = MediaDetail.fromJson(json, type: type);
  }

  /// Titles TMDB recommends for a given title — used for "Because you added…".
  Future<MediaPage> recommendations(MediaType type, int id, {int page = 1}) =>
      _page(
        '/${type.wire}/$id/recommendations',
        page: page,
        fallbackType: type,
      );

  /// The films in a franchise (TMDB `belongs_to_collection`), oldest first.
  Future<List<MediaItem>> collectionParts(int collectionId) async {
    final cached = _collectionCache[collectionId];
    if (cached != null) return cached;

    final json = await _client.get('/collection/$collectionId');
    final parts =
        (json['parts'] as List<dynamic>?)
            ?.whereType<Map<String, dynamic>>()
            .map((e) => MediaItem.fromJson(e, fallbackType: MediaType.movie))
            .where((e) => e.posterPath != null)
            .toList() ??
        <MediaItem>[];

    return _collectionCache[collectionId] = parts
      ..sort((a, b) {
        final ad = a.releaseDate;
        final bd = b.releaseDate;
        if (ad == null && bd == null) return 0;
        if (ad == null) return 1;
        if (bd == null) return -1;
        return ad.compareTo(bd);
      });
  }

  Future<List<Episode>> episodes(int tvId, int seasonNumber) async {
    final json = await _client.get('/tv/$tvId/season/$seasonNumber');
    return (json['episodes'] as List<dynamic>?)
            ?.whereType<Map<String, dynamic>>()
            .map(Episode.fromJson)
            .toList() ??
        const [];
  }

  Future<MediaPage> _page(
    String path, {
    required int page,
    MediaType? fallbackType,
    Map<String, dynamic>? query,
  }) async {
    final json = await _client.get(
      path,
      query: {'page': page, ...?query},
    );
    final items =
        (json['results'] as List<dynamic>?)
            ?.whereType<Map<String, dynamic>>()
            .map((e) => MediaItem.fromJson(e, fallbackType: fallbackType))
            .toList() ??
        const <MediaItem>[];

    return MediaPage(
      items: items,
      page: json['page'] as int? ?? page,
      totalPages: json['total_pages'] as int? ?? 1,
      totalResults: json['total_results'] as int? ?? items.length,
    );
  }
}

enum MovieFeed {
  popular('popular', 'Popular movies'),
  topRated('top_rated', 'Top rated'),
  nowPlaying('now_playing', 'In theatres now'),
  upcoming('upcoming', 'Coming soon');

  const MovieFeed(this.path, this.label);

  final String path;
  final String label;
}

enum SeriesFeed {
  popular('popular', 'Popular series'),
  topRated('top_rated', 'Top rated series'),
  airingToday('airing_today', 'Airing today'),
  onTheAir('on_the_air', 'On the air');

  const SeriesFeed(this.path, this.label);

  final String path;
  final String label;
}
