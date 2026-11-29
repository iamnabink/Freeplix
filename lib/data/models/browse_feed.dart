import 'package:freeplix/data/models/media_type.dart';

/// A ready-made TMDB list that Browse can page through in place of a filter —
/// what "See all" opens for home rows no filter can reproduce, like
/// "Trending this week" or "Coming soon".
enum BrowseFeed {
  trending('trending', 'Trending this week'),
  today('today', 'Trending today'),
  nowPlaying('now-playing', 'In theatres now'),
  upcoming('upcoming', 'Coming soon'),
  onTheAir('on-the-air', 'On the air'),
  recommended('recommended', 'Recommended');

  const BrowseFeed(this.wire, this.title);

  /// How the feed appears in a browse URL: `/movies?feed=upcoming`.
  final String wire;
  final String title;

  static BrowseFeed? fromWire(String? wire) =>
      values.where((f) => f.wire == wire).firstOrNull;

  /// TMDB only has some of these for one kind of title — there is no
  /// "in theatres" for series, nor an "on the air" for films.
  bool supports(MediaType type) => switch (this) {
    trending || today => true,
    nowPlaying || upcoming => type == MediaType.movie,
    onTheAir => type == MediaType.tv,
    // Follows its seed title's type; the link always picks the right one.
    recommended => true,
  };

  /// Whether the Films/Series switch can keep this feed.
  bool get spansBothTypes => this == trending || this == today;

  /// The browse page for this feed. [seedId] and [seedName] are for
  /// [recommended]: the title the recommendations come from.
  String location(MediaType type, {int? seedId, String? seedName}) => Uri(
    path: type == MediaType.tv ? '/series' : '/movies',
    queryParameters: {
      'feed': wire,
      if (seedId != null) 'seed': '$seedId',
      'seedName': ?seedName,
    },
  ).toString();
}
