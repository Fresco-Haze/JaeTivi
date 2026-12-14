import 'dart:ui' show PointerDeviceKind;
import 'package:cached_network_image/cached_network_image.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../data/models/show.dart';
import 'shows_providers.dart';

const _panel = Color(0xFF1A1A2E);
const _accent = Color(0xFF6C5CE7);
const _here = Color(0xFFD63DF0);

// ------------------------------------------------------------------ data

class CastMember {
  final String name;
  final String? character;
  final String? photoUrl;
  const CastMember({required this.name, this.character, this.photoUrl});
}

class TmdbExtras {
  final String? trailerKey;
  final List<CastMember> cast;
  final List<Show> recommendations;
  final List<Show> collection;

  const TmdbExtras({
    this.trailerKey,
    this.cast = const [],
    this.recommendations = const [],
    this.collection = const [],
  });
}

class _ExtrasKey {
  final int tmdbId;
  final bool isMovie;
  const _ExtrasKey(this.tmdbId, this.isMovie);

  @override
  bool operator ==(Object other) =>
      other is _ExtrasKey && other.tmdbId == tmdbId && other.isMovie == isMovie;

  @override
  int get hashCode => Object.hash(tmdbId, isMovie);
}

_ExtrasKey? _keyFor(Show show) {
  final id = show.tmdbId;
  if (id == null) return null;
  return _ExtrasKey(id, show.type == ShowType.movie);
}

String? _img(String? path, String size) {
  if (path == null || path.isEmpty) return null;
  return 'https://image.tmdb.org/t/p/$size$path';
}

Show? _toShow(Map<String, dynamic> m, ShowType type) {
  final id = m['id'];
  if (id is! int) return null;
  final poster = _img(m['poster_path'] as String?, 'w500');
  if (poster == null) return null;
  final date = ((m['release_date'] ?? m['first_air_date'] ?? '') as String);
  return Show(
    traktId: id,
    tmdbId: id,
    title: (m['title'] ?? m['name'] ?? '') as String,
    year: date.length >= 4 ? int.tryParse(date.substring(0, 4)) : null,
    overview: m['overview'] as String?,
    rating: (m['vote_average'] as num?)?.toDouble(),
    posterUrl: poster,
    backdropUrl: _img(m['backdrop_path'] as String?, 'w1280'),
    type: type,
  );
}

String _dateOf(Map<String, dynamic> m) {
  final d = (m['release_date'] as String?) ?? '';
  return d.isEmpty ? '9999' : d;
}

final _extrasProvider =
    FutureProvider.autoDispose.family<TmdbExtras?, _ExtrasKey>((ref, key) async {
  final apiKey = ref.read(showsApiKeysProvider).tmdbApiKey;
  if (apiKey.isEmpty) return null;

  final bearer = apiKey.length > 40 || apiKey.startsWith('eyJ');
  final dio = Dio(BaseOptions(
    baseUrl: 'https://api.themoviedb.org/3',
    connectTimeout: const Duration(seconds: 10),
    receiveTimeout: const Duration(seconds: 15),
    headers: bearer ? {'Authorization': 'Bearer $apiKey'} : null,
  ));
  Map<String, dynamic> params(Map<String, dynamic> p) =>
      bearer ? p : {...p, 'api_key': apiKey};

  try {
    final kind = key.isMovie ? 'movie' : 'tv';
    final type = key.isMovie ? ShowType.movie : ShowType.show;
    final res = await dio.get<Map<String, dynamic>>(
      '/$kind/${key.tmdbId}',
      queryParameters:
          params({'append_to_response': 'credits,videos,recommendations'}),
    );
    final json = res.data ?? const <String, dynamic>{};

    // Trailer (prefer the official one)
    String? trailer;
    final videos = ((json['videos'] as Map?)?['results'] as List?) ?? const [];
    for (final v in videos) {
      if (v is Map && v['site'] == 'YouTube' && v['type'] == 'Trailer') {
        if (v['official'] == true) {
          trailer = v['key'] as String?;
          break;
        }
        trailer ??= v['key'] as String?;
      }
    }

    // Cast
    final cast = <CastMember>[];
    final castJson = ((json['credits'] as Map?)?['cast'] as List?) ?? const [];
    for (final c in castJson.take(24)) {
      if (c is Map) {
        cast.add(CastMember(
          name: (c['name'] ?? '') as String,
          character: c['character'] as String?,
          photoUrl: _img(c['profile_path'] as String?, 'w185'),
        ));
      }
    }

    // More like this
    final recs = <Show>[];
    final recJson =
        ((json['recommendations'] as Map?)?['results'] as List?) ?? const [];
    for (final r in recJson) {
      if (r is Map<String, dynamic>) {
        final s = _toShow(r, type);
        if (s != null) recs.add(s);
        if (recs.length >= 12) break;
      }
    }

    // Collection (movies only)
    final collection = <Show>[];
    final col = json['belongs_to_collection'];
    if (key.isMovie && col is Map && col['id'] is int) {
      try {
        final cr = await dio.get<Map<String, dynamic>>(
          '/collection/${col['id']}',
          queryParameters: params(const {}),
        );
        final parts = (cr.data?['parts'] as List?) ?? const [];
        final maps = parts.whereType<Map<String, dynamic>>().toList()
          ..sort((a, b) => _dateOf(a).compareTo(_dateOf(b)));
        for (final m in maps) {
          final s = _toShow(m, ShowType.movie);
          if (s != null) collection.add(s);
        }
      } catch (_) {}
    }

    return TmdbExtras(
      trailerKey: trailer,
      cast: cast,
      recommendations: recs,
      collection: collection,
    );
  } catch (_) {
    return null;
  }
});

// --------------------------------------------------------------- buttons

class DetailTrailerButton extends ConsumerWidget {
  final Show show;
  const DetailTrailerButton({super.key, required this.show});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final key = _keyFor(show);
    final trailer =
        key == null ? null : ref.watch(_extrasProvider(key)).value?.trailerKey;
    return ElevatedButton.icon(
      onPressed: trailer == null
          ? null
          : () => launchUrl(
                Uri.parse('https://www.youtube.com/watch?v=$trailer'),
                mode: LaunchMode.externalApplication,
              ),
      icon: const Icon(Icons.play_arrow_outlined),
      label: const Text('Trailer'),
      style: ElevatedButton.styleFrom(
        backgroundColor: const Color(0xFF2A2A40),
        foregroundColor: Colors.white,
        disabledBackgroundColor: const Color(0xFF1F1F32),
        disabledForegroundColor: Colors.white30,
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
        textStyle: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
      ),
    );
  }
}

class DetailFavoriteButton extends ConsumerWidget {
  final Show show;
  const DetailFavoriteButton({super.key, required this.show});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final favs = ref.watch(favoritesProvider);
    final isFav = favs.any((s) => s.traktId == show.traktId);
    return Tooltip(
      message: isFav ? 'Remove from favorites' : 'Add to favorites',
      child: ElevatedButton(
        onPressed: () => ref.read(favoritesProvider.notifier).toggle(show),
        style: ElevatedButton.styleFrom(
          backgroundColor: const Color(0xFF2A2A40),
          foregroundColor: isFav ? _accent : Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
        ),
        child: Icon(isFav ? Icons.check : Icons.add, size: 26),
      ),
    );
  }
}

// ---------------------------------------------------------------- extras

/// Collection row, cast list and "More Like This" grid for a title.
class DetailExtras extends ConsumerStatefulWidget {
  final Show show;
  final ValueChanged<Show> onOpen;

  const DetailExtras({super.key, required this.show, required this.onOpen});

  @override
  ConsumerState<DetailExtras> createState() => _DetailExtrasState();
}

class _DetailExtrasState extends ConsumerState<DetailExtras> {
  bool _showCast = false;

  Widget _title(String text) => Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Text(
          text,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 26,
            fontWeight: FontWeight.w800,
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final key = _keyFor(widget.show);
    if (key == null) return const SizedBox.shrink();
    final async = ref.watch(_extrasProvider(key));

    return async.when(
      loading: () => const Padding(
        padding: EdgeInsets.all(32),
        child: Center(child: CircularProgressIndicator(color: _accent)),
      ),
      error: (_, __) => const SizedBox.shrink(),
      data: (x) {
        if (x == null) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 48),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (x.collection.length > 1) ...[
                _title('Part of a Collection'),
                const Text(
                  'The films may share a continuing storyline',
                  style: TextStyle(color: Colors.white54, fontSize: 15),
                ),
                const SizedBox(height: 16),
                SizedBox(
                  height: 340,
                  child: ScrollConfiguration(
                    behavior: ScrollConfiguration.of(context).copyWith(
                      dragDevices: {
                        PointerDeviceKind.touch,
                        PointerDeviceKind.mouse,
                        PointerDeviceKind.trackpad,
                      },
                    ),
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: x.collection.length,
                      separatorBuilder: (_, __) => const SizedBox(width: 16),
                      itemBuilder: (_, i) {
                        final s = x.collection[i];
                        return SizedBox(
                          width: 180,
                          child: _PosterTile(
                            show: s,
                            here: s.tmdbId == widget.show.tmdbId,
                            onTap: () => widget.onOpen(s),
                          ),
                        );
                      },
                    ),
                  ),
                ),
                const SizedBox(height: 24),
              ],
              if (x.cast.isNotEmpty) ...[
                ElevatedButton(
                  onPressed: () => setState(() => _showCast = !_showCast),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _panel,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 24,
                      vertical: 16,
                    ),
                    shape: const StadiumBorder(),
                  ),
                  child: Text(_showCast ? 'Hide Cast' : 'Display Cast'),
                ),
                if (_showCast) ...[
                  const SizedBox(height: 20),
                  Wrap(
                    spacing: 18,
                    runSpacing: 20,
                    children: [for (final c in x.cast) _CastTile(member: c)],
                  ),
                ],
                const SizedBox(height: 32),
              ],
              if (x.recommendations.isNotEmpty) ...[
                _title('More Like This'),
                const SizedBox(height: 12),
                GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 200,
                    childAspectRatio: 0.55,
                    crossAxisSpacing: 16,
                    mainAxisSpacing: 20,
                  ),
                  itemCount: x.recommendations.length,
                  itemBuilder: (_, i) => _PosterTile(
                    show: x.recommendations[i],
                    onTap: () => widget.onOpen(x.recommendations[i]),
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _PosterTile extends StatelessWidget {
  final Show show;
  final bool here;
  final VoidCallback onTap;

  const _PosterTile({
    required this.show,
    required this.onTap,
    this.here = false,
  });

  @override
  Widget build(BuildContext context) {
    final r = show.rating;
    final rating = (r == null || r <= 0) ? null : r.toStringAsFixed(1);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Stack(
              children: [
                Positioned.fill(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: show.posterUrl == null
                        ? Container(color: _panel)
                        : CachedNetworkImage(
                            imageUrl: show.posterUrl!,
                            fit: BoxFit.cover,
                            placeholder: (_, __) => Container(color: _panel),
                            errorWidget: (_, __, ___) =>
                                Container(color: _panel),
                          ),
                  ),
                ),
                if (rating != null)
                  Positioned(
                    top: 6,
                    left: 6,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black87,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        '\u2605 $rating',
                        style: const TextStyle(
                          color: Color(0xFFFFC857),
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                if (here)
                  Positioned(
                    top: 8,
                    right: 8,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: _here,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Text(
                        'You are here',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Text(
            show.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
          if (show.year != null)
            Text(
              '${show.year}',
              style: const TextStyle(color: Colors.white54, fontSize: 12),
            ),
        ],
      ),
    );
  }
}

class _CastTile extends StatelessWidget {
  final CastMember member;
  const _CastTile({required this.member});

  @override
  Widget build(BuildContext context) {
    final photo = member.photoUrl;
    return SizedBox(
      width: 110,
      child: Column(
        children: [
          CircleAvatar(
            radius: 44,
            backgroundColor: _panel,
            backgroundImage:
                photo == null ? null : CachedNetworkImageProvider(photo),
            child: photo == null
                ? const Icon(Icons.person, color: Colors.white24, size: 36)
                : null,
          ),
          const SizedBox(height: 8),
          Text(
            member.name,
            maxLines: 2,
            textAlign: TextAlign.center,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
          if ((member.character ?? '').isNotEmpty)
            Text(
              member.character!,
              maxLines: 1,
              textAlign: TextAlign.center,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white54, fontSize: 12),
            ),
        ],
      ),
    );
  }
}
