import 'package:bloc_test/bloc_test.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:freeplix/data/models/browse_feed.dart';
import 'package:freeplix/data/models/media_filter.dart';
import 'package:freeplix/data/models/media_item.dart';
import 'package:freeplix/data/models/media_type.dart';
import 'package:freeplix/data/repositories/tmdb_repository.dart';
import 'package:freeplix/features/browse/bloc/browse_cubit.dart';
import 'package:mocktail/mocktail.dart';

class _MockTmdbRepository extends Mock implements TmdbRepository {}

void main() {
  late TmdbRepository repository;

  setUpAll(() {
    registerFallbackValue(MediaType.movie);
    registerFallbackValue(BrowseFeed.trending);
    registerFallbackValue(const MediaFilter());
  });

  setUp(() {
    repository = _MockTmdbRepository();
    when(() => repository.genres(any())).thenAnswer((_) async => const []);
  });

  MediaPage pageOf(int id, {int page = 1}) => MediaPage(
    items: [MediaItem(id: id, type: MediaType.movie, title: 'T$id')],
    page: page,
    totalPages: 2,
    totalResults: 2,
  );

  blocTest<BrowseCubit, BrowseState>(
    'a feed page reads the ready-made list, not discover, and pages it',
    build: () {
      when(
        () => repository.feed(
          BrowseFeed.upcoming,
          MediaType.movie,
          page: any(named: 'page'),
          seedId: any(named: 'seedId'),
        ),
      ).thenAnswer((inv) async {
        final page = inv.namedArguments[#page] as int;
        return pageOf(page, page: page);
      });
      return BrowseCubit(
        repository: repository,
        type: MediaType.movie,
        feed: BrowseFeed.upcoming,
      );
    },
    act: (cubit) async {
      await cubit.start();
      await cubit.loadMore();
    },
    verify: (cubit) {
      expect(cubit.state.items.map((e) => e.id), [1, 2]);
      expect(cubit.state.hasMore, isFalse);
      verifyNever(
        () => repository.discover(
          any(),
          page: any(named: 'page'),
          filter: any(named: 'filter'),
        ),
      );
    },
  );

  blocTest<BrowseCubit, BrowseState>(
    'without a feed it still discovers by filter',
    build: () {
      when(
        () => repository.discover(
          any(),
          page: any(named: 'page'),
          filter: any(named: 'filter'),
        ),
      ).thenAnswer((_) async => pageOf(7));
      return BrowseCubit(repository: repository, type: MediaType.movie);
    },
    act: (cubit) => cubit.start(),
    verify: (cubit) => expect(cubit.state.items.single.id, 7),
  );
}
