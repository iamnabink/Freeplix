import 'package:bloc/bloc.dart';
import 'package:equatable/equatable.dart';
import 'package:freeplix/core/network/api_exception.dart';
import 'package:freeplix/data/models/browse_feed.dart';
import 'package:freeplix/data/models/media_filter.dart';
import 'package:freeplix/data/models/media_item.dart';
import 'package:freeplix/data/models/media_type.dart';
import 'package:freeplix/data/repositories/tmdb_repository.dart';

part 'home_event.dart';
part 'home_state.dart';

class HomeBloc extends Bloc<HomeEvent, HomeState> {
  HomeBloc({required this._repository}) : super(const HomeState()) {
    on<HomeRequested>(_onRequested);
    on<HomeSpotlightAdvanced>(_onSpotlightAdvanced);
  }

  final TmdbRepository _repository;

  Future<void> _onRequested(
    HomeRequested event,
    Emitter<HomeState> emit,
  ) async {
    emit(state.copyWith(status: HomeStatus.loading));

    // Everything made in India this year, every language — Bollywood plus
    // Tamil, Telugu, Malayalam and the rest. "See all" opens this filter.
    final now = DateTime.now();
    final latestIndian = MediaFilter(
      country: 'IN',
      // Early in the year the current year alone is too thin to fill a row.
      yearFrom: now.month <= 3 ? now.year - 1 : now.year,
      yearTo: now.year,
    );
    // Series by what's airing, not when it premiered: a new season of
    // Panchayat belongs here as much as this year's debuts, and premieres
    // alone left the row with a handful of titles.
    const latestIndianSeries = MediaFilter(
      country: 'IN',
      airedWithinDays: 180,
    );

    try {
      // One round trip per rail, all in flight together.
      final results = await Future.wait([
        _repository.trending(),
        _repository.movies(MovieFeed.nowPlaying),
        _repository.series(SeriesFeed.popular),
        _repository.movies(MovieFeed.topRated),
        _repository.series(SeriesFeed.onTheAir),
        _repository.movies(MovieFeed.upcoming),
        _repository.discover(MediaType.movie, filter: latestIndian),
        _repository.discover(MediaType.tv, filter: latestIndianSeries),
      ]);

      final trending = results[0].items;

      emit(
        state.copyWith(
          status: HomeStatus.ready,
          spotlight: trending
              .where((e) => e.backdropPath != null && e.overview.isNotEmpty)
              .take(6)
              .toList(),
          rails: [
            HomeRail(
              title: 'Trending this week',
              items: trending,
              seeAll: BrowseFeed.trending.location(MediaType.movie),
            ),
            ..._railIfAny(
              'Latest Bollywood & Indian films',
              results[6].items,
              seeAll: latestIndian.browseLocation(MediaType.movie),
            ),
            ..._railIfAny(
              'Latest Indian series',
              results[7].items,
              seeAll: latestIndianSeries.browseLocation(MediaType.tv),
            ),
            HomeRail(
              title: 'In theatres now',
              items: results[1].items,
              seeAll: BrowseFeed.nowPlaying.location(MediaType.movie),
            ),
            HomeRail(
              title: 'Popular series',
              items: results[2].items,
              seeAll: '/series',
            ),
            HomeRail(
              title: 'Top rated films',
              items: results[3].items,
              seeAll: const MediaFilter(
                sort: SortOption.rated,
              ).browseLocation(MediaType.movie),
            ),
            HomeRail(
              title: 'On the air',
              items: results[4].items,
              seeAll: BrowseFeed.onTheAir.location(MediaType.tv),
            ),
            HomeRail(
              title: 'Coming soon',
              items: results[5].items,
              seeAll: BrowseFeed.upcoming.location(MediaType.movie),
            ),
          ],
        ),
      );
    } on ApiException catch (error) {
      emit(state.copyWith(status: HomeStatus.failure, error: error.message));
    }
  }

  void _onSpotlightAdvanced(
    HomeSpotlightAdvanced event,
    Emitter<HomeState> emit,
  ) {
    if (state.spotlight.isEmpty) return;
    emit(state.copyWith(spotlightIndex: state.spotlightIndex + 1));
  }

  // Fresh regional releases often have no artwork yet; a row of blank cards
  // reads as broken.
  static List<HomeRail> _railIfAny(
    String title,
    List<MediaItem> items, {
    String? seeAll,
  }) {
    final withPosters = items.where((e) => e.posterPath != null).toList();
    return withPosters.isEmpty
        ? const []
        : [HomeRail(title: title, items: withPosters, seeAll: seeAll)];
  }
}
