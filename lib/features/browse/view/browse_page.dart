import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:freeplix/core/theme/app_colors.dart';
import 'package:freeplix/core/theme/app_spacing.dart';
import 'package:freeplix/core/theme/app_typography.dart';
import 'package:freeplix/core/widgets/media_grid.dart';
import 'package:freeplix/core/widgets/meta_bar.dart';
import 'package:freeplix/core/widgets/state_views.dart';
import 'package:freeplix/data/models/browse_feed.dart';
import 'package:freeplix/data/models/discovery_refs.dart';
import 'package:freeplix/data/models/media_filter.dart';
import 'package:freeplix/data/models/media_type.dart';
import 'package:freeplix/data/repositories/tmdb_repository.dart';
import 'package:freeplix/features/browse/bloc/browse_cubit.dart';
import 'package:freeplix/features/browse/widgets/filter_chip_tile.dart';
import 'package:freeplix/features/browse/widgets/filter_sheet.dart';
import 'package:freeplix/shell/view/app_footer.dart';
import 'package:freeplix/shell/view/app_shell.dart';
import 'package:freeplix/shell/view/page_padding.dart';
import 'package:go_router/go_router.dart';

class BrowsePage extends StatelessWidget {
  const BrowsePage({
    required this.type,
    this.filter = const MediaFilter(),
    this.castId,
    this.castName,
    this.feed,
    this.seedId,
    this.seedName,
    super.key,
  });

  final MediaType type;

  /// Where the page starts — from the URL, so "See all" links and shared
  /// addresses open on the same narrowing.
  final MediaFilter filter;

  /// Set when a cast member or film-maker was tapped on a details page.
  final int? castId;

  /// The name that was tapped, shown as the filter chip straight away instead
  /// of waiting on a lookup (and instead of the nearest keyword).
  final String? castName;

  /// A ready-made list instead of a filter — see [BrowseFeed]. A feed this
  /// type doesn't have (series "in theatres") falls back to plain browsing.
  final BrowseFeed? feed;
  final int? seedId;
  final String? seedName;

  BrowseFeed? get _feed => feed != null && feed!.supports(type) ? feed : null;

  String? get _feedTitle => switch (_feed) {
    null => null,
    BrowseFeed.recommended when seedName != null =>
      'Because you added $seedName',
    final f => f.title,
  };

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      key: ValueKey(
        'browse-${type.wire}-${filter.toParams()}-$castId-${feed?.wire}-$seedId',
      ),
      create: (context) {
        final cubit = BrowseCubit(
          repository: context.read<TmdbRepository>(),
          type: type,
          initialFilter: filter,
          initialCastId: castId,
          initialCastName: castName,
          feed: _feed,
          seedId: seedId,
        );
        unawaited(cubit.start());
        return cubit;
      },
      child: BrowseView(type: type, feedTitle: _feedTitle),
    );
  }
}

class BrowseView extends StatelessWidget {
  const BrowseView({required this.type, this.feedTitle, super.key});

  final MediaType type;

  /// Set when showing a ready-made list; filters don't apply to those.
  final String? feedTitle;

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<BrowseCubit, BrowseState>(
      builder: (context, state) {
        final cubit = context.read<BrowseCubit>();

        if (state.status == BrowseStatus.failure && state.items.isEmpty) {
          return ErrorView(
            message: state.error ?? 'Freeplix could not reach TMDB.',
            onRetry: cubit.start,
          );
        }

        final gutter = PagePadding.gutterFor(MediaQuery.sizeOf(context).width);

        return CustomScrollView(
          slivers: [
            SliverToBoxAdapter(
              child: PagePadding(
                child: feedTitle == null
                    ? _Header(type: type, state: state)
                    : _FeedHeader(
                        type: type,
                        title: feedTitle!,
                        state: state,
                      ),
              ),
            ),
            SliverPadding(
              padding: EdgeInsets.symmetric(horizontal: gutter),
              sliver: state.isBusy
                  ? const MediaGridSkeletonSliver()
                  : MediaGridSliver(
                      items: state.items,
                      onSelect: (item) =>
                          context.push('/title/${item.type.wire}/${item.id}'),
                    ),
            ),
            if (!state.isBusy && state.items.isEmpty && feedTitle != null)
              const SliverToBoxAdapter(
                child: EmptyView(
                  eyebrow: 'Nothing here',
                  message: 'TMDB has nothing in this list right now.',
                ),
              )
            else if (!state.isBusy && state.items.isEmpty)
              SliverToBoxAdapter(
                child: EmptyView(
                  eyebrow: 'No matches',
                  message:
                      'Nothing in TMDB matches every filter at once. Try '
                      'removing one — genre plus language plus decade '
                      'narrows things quickly.',
                  action: OutlinedButton(
                    onPressed: cubit.clearFilter,
                    child: const Text('Clear filters'),
                  ),
                ),
              ),
            SliverToBoxAdapter(
              child: PagePadding(
                vertical: Insets.xl,
                child: _LoadMore(state: state),
              ),
            ),
            const SliverAppFooter(),
          ],
        );
      },
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.type, required this.state});

  final MediaType type;
  final BrowseState state;

  @override
  Widget build(BuildContext context) {
    final isCompact = MediaQuery.sizeOf(context).width < Breakpoints.compact;
    final heading = type == MediaType.movie ? 'Films' : 'Series';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(height: ShellChrome.of(context) + Insets.lg),
        const Eyebrow('Browse the catalogue'),
        const SizedBox(height: Insets.xs),
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: Text(
                switch (state.filter.matchingIndustry ??
                    state.filter.provider?.name) {
                  null => heading,
                  final prefix => '$prefix $heading',
                },
                style: AppTypography.displayStyle(size: isCompact ? 34 : 46),
              ),
            ),
            const SizedBox(width: Insets.md),
            _FilterButton(state: state, type: type),
          ],
        ),
        const SizedBox(height: Insets.sm),
        _TypeSwitch(type: type, filter: state.filter),
        const SizedBox(height: Insets.md),
        _DiscoveryPresets(state: state),
        _ActiveFilters(state: state),
        _ResultCount(state: state),
        const SizedBox(height: Insets.xl),
      ],
    );
  }
}

String _yearLabel(int from, int? to) {
  if (to == null || to == from) return '$from';
  if (from % 10 == 0 && to == from + 9) return '${from}s';
  return '$from–$to';
}

/// Films ⇄ Series without losing the filter — a Netflix "See all" can show
/// its series too.
class _TypeSwitch extends StatelessWidget {
  const _TypeSwitch({required this.type, required this.filter});

  final MediaType type;
  final MediaFilter filter;

  @override
  Widget build(BuildContext context) {
    // Cast filtering only works for films (see MediaFilter.cast), so it
    // doesn't carry across.
    return Wrap(
      spacing: Insets.xs,
      children: [
        for (final (option, label) in [
          (MediaType.movie, 'Films'),
          (MediaType.tv, 'Series'),
        ])
          ChoiceChip(
            label: Text(label),
            selected: type == option,
            onSelected: type == option
                ? null
                : (_) => context.replace(filter.browseLocation(option)),
          ),
      ],
    );
  }
}

/// The header for a ready-made list: its name, Films/Series where TMDB has
/// the list for both, and the count. No filters — they don't apply.
class _FeedHeader extends StatelessWidget {
  const _FeedHeader({
    required this.type,
    required this.title,
    required this.state,
  });

  final MediaType type;
  final String title;
  final BrowseState state;

  @override
  Widget build(BuildContext context) {
    final isCompact = MediaQuery.sizeOf(context).width < Breakpoints.compact;
    final feed = context.read<BrowseCubit>().feed!;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(height: ShellChrome.of(context) + Insets.lg),
        Eyebrow(type == MediaType.movie ? 'Films' : 'Series'),
        const SizedBox(height: Insets.xs),
        Text(
          title,
          style: AppTypography.displayStyle(size: isCompact ? 34 : 46),
        ),
        if (feed.spansBothTypes) ...[
          const SizedBox(height: Insets.sm),
          Wrap(
            spacing: Insets.xs,
            children: [
              for (final (option, label) in [
                (MediaType.movie, 'Films'),
                (MediaType.tv, 'Series'),
              ])
                ChoiceChip(
                  label: Text(label),
                  selected: type == option,
                  onSelected: type == option
                      ? null
                      : (_) => context.replace(feed.location(option)),
                ),
            ],
          ),
        ],
        const SizedBox(height: Insets.md),
        if (!state.isBusy && state.items.isNotEmpty)
          MetaBar(
            entries: ['Showing ${state.items.length} of ${state.totalResults}'],
          ),
        const SizedBox(height: Insets.xl),
      ],
    );
  }
}

class _FilterButton extends StatelessWidget {
  const _FilterButton({required this.state, required this.type});

  final BrowseState state;
  final MediaType type;

  @override
  Widget build(BuildContext context) {
    final count = state.filter.activeCount;
    final cubit = context.read<BrowseCubit>();

    return OutlinedButton.icon(
      onPressed: () async {
        final applied = await showFilterSheet(
          context,
          current: state.filter,
          genres: state.genres,
          type: type,
          repository: context.read<TmdbRepository>(),
        );
        if (applied != null) await cubit.applyFilter(applied);
      },
      style: OutlinedButton.styleFrom(
        side: BorderSide(
          color: count > 0 ? AppColors.lamp : AppColors.ash,
        ),
      ),
      icon: Icon(
        Icons.tune_rounded,
        size: 18,
        color: count > 0 ? AppColors.lamp : AppColors.screen,
      ),
      label: Text(count > 0 ? 'Filters · $count' : 'Filters'),
    );
  }
}

/// What is currently narrowing the results, each removable in one tap.
class _ActiveFilters extends StatelessWidget {
  const _ActiveFilters({required this.state});

  final BrowseState state;

  @override
  Widget build(BuildContext context) {
    final filter = state.filter;
    if (filter.isEmpty) return const SizedBox.shrink();

    final cubit = context.read<BrowseCubit>();
    final industry = filter.matchingIndustry;

    String? languageLabel;
    if (filter.language != null && industry == null) {
      languageLabel = FilterOptions.languages
          .where((l) => l.code == filter.language)
          .map((l) => l.label)
          .firstOrNull;
    }
    String? countryLabel;
    if (filter.country != null && industry == null) {
      countryLabel = FilterOptions.countries
          .where((c) => c.code == filter.country)
          .map((c) => c.label)
          .firstOrNull;
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: Insets.sm),
      child: Wrap(
        spacing: Insets.xs,
        runSpacing: Insets.xs,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (industry != null)
            ActiveFilterChip(
              label: industry,
              onRemove: () => cubit.applyFilter(
                filter.copyWith(language: () => null, country: () => null),
              ),
            ),
          for (final genre in state.activeGenres)
            ActiveFilterChip(
              label: genre.name,
              onRemove: () => cubit.removeGenre(genre.id),
            ),
          for (final person in filter.cast)
            ActiveFilterChip(
              label: person.name,
              onRemove: () => cubit.applyFilter(
                filter.copyWith(
                  cast: filter.cast.where((p) => p.id != person.id).toSet(),
                ),
              ),
            ),
          if (languageLabel != null)
            ActiveFilterChip(
              label: languageLabel,
              onRemove: () =>
                  cubit.applyFilter(filter.copyWith(language: () => null)),
            ),
          if (countryLabel != null)
            ActiveFilterChip(
              label: countryLabel,
              onRemove: () =>
                  cubit.applyFilter(filter.copyWith(country: () => null)),
            ),
          if (filter.provider != null)
            ActiveFilterChip(
              label: filter.provider!.name,
              onRemove: () =>
                  cubit.applyFilter(filter.copyWith(provider: () => null)),
            ),
          if (filter.minRating != null)
            ActiveFilterChip(
              label: '${filter.minRating!.toStringAsFixed(0)}+ rating',
              onRemove: () =>
                  cubit.applyFilter(filter.copyWith(minRating: () => null)),
            ),
          if (filter.yearFrom != null)
            ActiveFilterChip(
              label: _yearLabel(filter.yearFrom!, filter.yearTo),
              onRemove: () => cubit.applyFilter(
                filter.copyWith(yearFrom: () => null, yearTo: () => null),
              ),
            ),
          TextButton(
            onPressed: cubit.clearFilter,
            child: const Text('Clear all'),
          ),
        ],
      ),
    );
  }
}

class _ResultCount extends StatelessWidget {
  const _ResultCount({required this.state});

  final BrowseState state;

  @override
  Widget build(BuildContext context) {
    if (state.isBusy || state.items.isEmpty) return const SizedBox.shrink();

    return MetaBar(
      entries: [
        state.filter.sort.label,
        'Showing ${state.items.length} of ${state.totalResults}',
      ],
    );
  }
}

/// An explicit button rather than loading on scroll: the reader decides when
/// to fetch more, and the footer stays reachable.
class _LoadMore extends StatelessWidget {
  const _LoadMore({required this.state});

  final BrowseState state;

  @override
  Widget build(BuildContext context) {
    if (state.isBusy || state.items.isEmpty) return const SizedBox.shrink();

    if (!state.hasMore) {
      return Center(
        child: Text(
          "That's every match.",
          style: AppTypography.monoStyle(),
        ),
      );
    }

    final isLoading = state.status == BrowseStatus.loadingMore;

    return Center(
      child: OutlinedButton.icon(
        onPressed: isLoading ? null : context.read<BrowseCubit>().loadMore,
        icon: isLoading
            ? const SizedBox(
                width: 15,
                height: 15,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Icon(Icons.expand_more_rounded, size: 20),
        label: Text(isLoading ? 'Loading' : 'Load more'),
      ),
    );
  }
}

/// The filters worth discovering, one tap away.
///
/// Keyword and studio browsing is the most distinctive thing the catalogue
/// can do, and it is buried in a sheet nobody opens on a first visit — so a
/// handful of starting points sit on the page itself.
class _DiscoveryPresets extends StatelessWidget {
  const _DiscoveryPresets({required this.state});

  final BrowseState state;

  @override
  Widget build(BuildContext context) {
    // Once the reader has narrowed things themselves, get out of the way.
    if (!state.filter.isEmpty) return const SizedBox.shrink();

    final cubit = context.read<BrowseCubit>();

    void applyPreset(DiscoveryPreset preset) {
      // Fire-and-forget: the cubit reports progress through its state.
      unawaited(
        cubit.applyFilter(
          state.filter.copyWith(
            keywords: {if (preset.keyword != null) preset.keyword!},
            companies: {if (preset.company != null) preset.company!},
            genreIds: {if (preset.genreId != null) preset.genreId!},
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: Insets.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Eyebrow('Try browsing by'),
          const SizedBox(height: Insets.xs),
          Wrap(
            spacing: Insets.xs,
            runSpacing: Insets.xs,
            children: [
              for (final preset in Presets.moods)
                FilterChipTile(
                  label: preset.label,
                  icon: Icons.local_offer_outlined,
                  selected: false,
                  onTap: () => applyPreset(preset),
                ),
              for (final preset in Presets.studios)
                FilterChipTile(
                  label: preset.label,
                  icon: Icons.apartment_rounded,
                  selected: false,
                  onTap: () => applyPreset(preset),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
