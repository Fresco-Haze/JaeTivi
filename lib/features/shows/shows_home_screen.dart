import 'dart:async';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../data/datasources/local/database.dart' as db;
import '../providers/provider_manager.dart' show databaseProvider;
import '../../data/models/show.dart';
import 'shows_providers.dart';

const _bg = Color(0xFF070D1A);
const _panel = Color(0xFF0E1627);
const _line = Color(0xFF1B2740);
const _accent = Color(0xFF12C2E9);
const _muted = Color(0xFF8FA0BC);

enum _HomeTab { home, movies, series }

/// JaeTivi shows home: top bar, hero carousel and ranked "Trending Now" list.
class ShowsHomeScreen extends ConsumerStatefulWidget {
  const ShowsHomeScreen({super.key});

  @override
  ConsumerState<ShowsHomeScreen> createState() => _ShowsHomeScreenState();
}

class _ShowsHomeScreenState extends ConsumerState<ShowsHomeScreen> {
  final _searchController = TextEditingController();
  _HomeTab _tab = _HomeTab.home;

  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      if (mounted) ref.read(showSearchQueryProvider.notifier).state = '';
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _openShow(Show show) {
    context.push('/shows/${show.traktId}', extra: show);
  }

  void _submitSearch() {
    ref.read(showSearchQueryProvider.notifier).state =
        _searchController.text.trim();
  }

  void _clearSearch() {
    _searchController.clear();
    ref.read(showSearchQueryProvider.notifier).state = '';
  }

  void _selectTab(_HomeTab tab) {
    _clearSearch();
    setState(() => _tab = tab);
  }

  @override
  Widget build(BuildContext context) {
    final keys = ref.watch(showsApiKeysProvider);
    if (!keys.hasTraktKey && !keys.hasTmdbKey) {
      return _setupPrompt(context);
    }
    final query = ref.watch(showSearchQueryProvider);
    return Scaffold(
      backgroundColor: _bg,
      body: SafeArea(
        child: Column(
          children: [
            _topBar(context),
            const Divider(height: 1, color: _line),
            Expanded(
              child: query.isEmpty ? _homeContent() : _searchContent(query),
            ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------- top bar

  Widget _topBar(BuildContext context) {
    final compact = MediaQuery.of(context).size.width < 900;
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: compact ? 8 : 24, vertical: 12),
      child: Row(
        children: [
          IconButton(
            icon: const Icon(Icons.arrow_back, color: Colors.white),
            tooltip: 'Back to channels',
            onPressed: () => context.go('/'),
          ),
          const SizedBox(width: 4),
          const _Logo(),
          const SizedBox(width: 20),
          if (!compact) ...[
            _navItem('Home', _HomeTab.home),
            _navItem('Movies', _HomeTab.movies),
            _navItem('Series', _HomeTab.series),
            TextButton(
              onPressed: () => context.go('/'),
              child: const Text(
                'Live TV',
                style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w600),
              ),
            ),
            TextButton(
              onPressed: () => context.push('/shows/browse'),
              child: const Text(
                'Browse',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ] else
            PopupMenuButton<String>(
              icon: const Icon(Icons.menu, color: Colors.white),
              color: _panel,
              onSelected: (v) {
                if (v == 'home') _selectTab(_HomeTab.home);
                if (v == 'movies') _selectTab(_HomeTab.movies);
                if (v == 'series') _selectTab(_HomeTab.series);
                if (v == 'browse') context.push('/shows/browse');
                if (v == 'live') context.go('/');
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'home', child: Text('Home')),
                PopupMenuItem(value: 'movies', child: Text('Movies')),
                PopupMenuItem(value: 'series', child: Text('Series')),
                PopupMenuItem(value: 'live', child: Text('Live TV')),
                PopupMenuItem(value: 'browse', child: Text('Browse')),
              ],
            ),
          Expanded(
            child: Align(
              alignment: Alignment.centerRight,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Row(
                  children: [
                    Expanded(child: _searchField()),
                    const SizedBox(width: 8),
                    compact
                        ? IconButton(
                            icon: const Icon(Icons.search, color: _accent),
                            onPressed: _submitSearch,
                          )
                        : ElevatedButton(
                            onPressed: _submitSearch,
                            style: ElevatedButton.styleFrom(
                              backgroundColor: _accent,
                              foregroundColor: Colors.black,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 22,
                                vertical: 16,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(8),
                              ),
                            ),
                            child: const Text(
                              'Search',
                              style: TextStyle(fontWeight: FontWeight.bold),
                            ),
                          ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _navItem(String label, _HomeTab tab) {
    final selected = _tab == tab;
    return TextButton(
      onPressed: () => _selectTab(tab),
      child: Text(
        label,
        style: TextStyle(
          color: selected ? _accent : Colors.white,
          fontSize: 16,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  Widget _searchField() {
    return TextField(
      controller: _searchController,
      onSubmitted: (_) => _submitSearch(),
      style: const TextStyle(color: Colors.white),
      decoration: InputDecoration(
        hintText: 'Search movies & series',
        hintStyle: const TextStyle(color: _muted),
        filled: true,
        fillColor: _panel,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: _line),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: _accent),
        ),
      ),
    );
  }

  // ------------------------------------------------------------ home content

  Widget _homeContent() {
    final movies = ref.watch(trendingMoviesProvider);
    final shows = ref.watch(trendingShowsProvider);

    final AsyncValue<List<Show>> source;
    if (_tab == _HomeTab.movies) {
      source = movies;
    } else if (_tab == _HomeTab.series) {
      source = shows;
    } else {
      source = _combine(movies, shows);
    }

    return source.when(
      loading: () =>
          const Center(child: CircularProgressIndicator(color: _accent)),
      error: (e, _) => _errorState(),
      data: (items) {
        if (items.isEmpty) {
          return const Center(
            child: Text('Nothing to show yet.',
                style: TextStyle(color: _muted, fontSize: 16)),
          );
        }
        return _homeBody(items);
      },
    );
  }

  AsyncValue<List<Show>> _combine(
    AsyncValue<List<Show>> a,
    AsyncValue<List<Show>> b,
  ) {
    if (a.hasValue && b.hasValue) {
      final x = a.value!;
      final y = b.value!;
      final out = <Show>[];
      final n = x.length > y.length ? x.length : y.length;
      for (var i = 0; i < n; i++) {
        if (i < x.length) out.add(x[i]);
        if (i < y.length) out.add(y[i]);
      }
      return AsyncData(out);
    }
    if (a.hasError && b.hasError) {
      return AsyncError(a.error!, a.stackTrace ?? StackTrace.current);
    }
    if (a.hasValue) return a;
    if (b.hasValue) return b;
    return const AsyncLoading();
  }

  Widget _homeBody(List<Show> items) {
    final hero = items
        .where((s) => (s.backdropUrl ?? s.posterUrl ?? '').isNotEmpty)
        .take(8)
        .toList();
    final trending = items.take(9).toList();

    final popularMovies =
        ref.watch(popularMoviesProvider).value ?? const <Show>[];
    final popularSeries =
        ref.watch(popularShowsProvider).value ?? const <Show>[];
    final showMovies = _tab != _HomeTab.series;
    final showSeries = _tab != _HomeTab.movies;

    final List<Show> extra;
    if (_tab == _HomeTab.movies) {
      extra = popularMovies;
    } else if (_tab == _HomeTab.series) {
      extra = popularSeries;
    } else {
      extra = _interleave(popularMovies, popularSeries);
    }
    final latest = _dedupe([...items, ...extra]);

    return LayoutBuilder(
      builder: (context, c) {
        final wide = c.maxWidth >= 1000;
        final heroHeight = wide ? 460.0 : 300.0;
        final heroWidget = _HeroCarousel(
          key: ValueKey('${_tab.name}-${hero.length}'),
          shows: hero,
          height: heroHeight,
          onOpen: _openShow,
        );
        final panel = _TrendingPanel(
          shows: trending,
          onOpen: _openShow,
          height: wide ? heroHeight : null,
        );
        return SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            wide ? 32 : 16,
            24,
            wide ? 32 : 16,
            40,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              wide
                  ? Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(flex: 7, child: heroWidget),
                        const SizedBox(width: 24),
                        Expanded(flex: 3, child: panel),
                      ],
                    )
                  : Column(
                      children: [
                        heroWidget,
                        const SizedBox(height: 16),
                        panel,
                      ],
                    ),
              if (_tab == _HomeTab.home) ...[
                const SizedBox(height: 36),
                const _LiveChannelsSection(),
              ],
              if (showMovies && popularMovies.isNotEmpty) ...[
                const SizedBox(height: 36),
                _PosterRow(
                  title: 'Popular Movies',
                  shows: popularMovies,
                  onOpen: _openShow,
                ),
              ],
              if (showSeries && popularSeries.isNotEmpty) ...[
                const SizedBox(height: 36),
                _PosterRow(
                  title: 'Popular Series',
                  shows: popularSeries,
                  onOpen: _openShow,
                ),
              ],
              const SizedBox(height: 36),
              const _SectionTitle('Latest on JaeTivi'),
              const SizedBox(height: 16),
              _LatestGrid(
                key: ValueKey('grid-${_tab.name}'),
                shows: latest,
                onOpen: _openShow,
              ),
            ],
          ),
        );
      },
    );
  }

  List<Show> _interleave(List<Show> x, List<Show> y) {
    final out = <Show>[];
    final n = x.length > y.length ? x.length : y.length;
    for (var i = 0; i < n; i++) {
      if (i < x.length) out.add(x[i]);
      if (i < y.length) out.add(y[i]);
    }
    return out;
  }

  List<Show> _dedupe(List<Show> input) {
    final seen = <String>{};
    final out = <Show>[];
    for (final s in input) {
      if (seen.add('${s.type.name}-${s.traktId}')) out.add(s);
    }
    return out;
  }

  Widget _errorState() {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.cloud_off, color: _muted, size: 48),
          const SizedBox(height: 12),
          const Text(
            'Could not load titles. Check your TMDB key and connection.',
            style: TextStyle(color: _muted, fontSize: 16),
          ),
          const SizedBox(height: 16),
          ElevatedButton(
            onPressed: () {
              ref.invalidate(trendingMoviesProvider);
              ref.invalidate(trendingShowsProvider);
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: _accent,
              foregroundColor: Colors.black,
            ),
            child: const Text('Retry'),
          ),
        ],
      ),
    );
  }

  // ----------------------------------------------------------------- search

  Widget _searchContent(String query) {
    final results = ref.watch(showSearchResultsProvider);
    return results.when(
      loading: () =>
          const Center(child: CircularProgressIndicator(color: _accent)),
      error: (e, _) => _errorState(),
      data: (items) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(32, 20, 32, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Results for "$query"',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 22,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: _clearSearch,
                    child: const Text('Clear',
                        style: TextStyle(color: _accent)),
                  ),
                ],
              ),
            ),
            Expanded(
              child: items.isEmpty
                  ? const Center(
                      child: Text('No results.',
                          style: TextStyle(color: _muted, fontSize: 16)),
                    )
                  : GridView.builder(
                      padding: const EdgeInsets.all(32),
                      gridDelegate:
                          const SliverGridDelegateWithMaxCrossAxisExtent(
                        maxCrossAxisExtent: 190,
                        childAspectRatio: 0.55,
                        crossAxisSpacing: 16,
                        mainAxisSpacing: 16,
                      ),
                      itemCount: items.length,
                      itemBuilder: (_, i) => _PosterCard(
                        show: items[i],
                        onTap: () => _openShow(items[i]),
                      ),
                    ),
            ),
          ],
        );
      },
    );
  }

  // ------------------------------------------------------------ setup prompt

  Widget _setupPrompt(BuildContext context) {
    return Scaffold(
      backgroundColor: _bg,
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.movie_outlined, size: 64, color: _accent),
              const SizedBox(height: 24),
              const Text(
                'Shows & Movies',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 28,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                'Add a free TMDB API key in Settings to browse trending titles.',
                textAlign: TextAlign.center,
                style: TextStyle(color: _muted, fontSize: 16),
              ),
              const SizedBox(height: 28),
              ElevatedButton.icon(
                autofocus: true,
                onPressed: () => context.go('/settings'),
                icon: const Icon(Icons.settings),
                label: const Text('Go to Settings'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: _accent,
                  foregroundColor: Colors.black,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 28, vertical: 16),
                ),
              ),
              TextButton(
                onPressed: () => context.go('/'),
                child: const Text('Back', style: TextStyle(color: _muted)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// =============================================================== shared bits

class _Logo extends StatelessWidget {
  const _Logo();

  @override
  Widget build(BuildContext context) {
    return const Text.rich(
      TextSpan(
        children: [
          TextSpan(text: 'Jae', style: TextStyle(color: Colors.white)),
          TextSpan(text: 'Tivi', style: TextStyle(color: _accent)),
        ],
      ),
      style: TextStyle(fontSize: 24, fontWeight: FontWeight.w900),
    );
  }
}

Widget _netImage(String? url) {
  if (url == null || url.isEmpty) {
    return Container(
      color: _panel,
      child: const Center(
        child: Icon(Icons.movie, color: Colors.white24, size: 40),
      ),
    );
  }
  return CachedNetworkImage(
    imageUrl: url,
    fit: BoxFit.cover,
    width: double.infinity,
    height: double.infinity,
    placeholder: (_, __) => Container(color: _panel),
    errorWidget: (_, __, ___) => Container(
      color: _panel,
      child: const Center(
        child: Icon(Icons.broken_image, color: Colors.white24, size: 32),
      ),
    ),
  );
}

String _meta(Show s) {
  final parts = <String>[];
  if (s.year != null) parts.add('${s.year}');
  parts.add(s.type == ShowType.movie ? 'Movie' : 'Series');
  if (s.genres.isNotEmpty) parts.add(s.genres.take(2).join(', '));
  return parts.join(' | ');
}

String? _rating(Show s) {
  final r = s.rating;
  if (r == null || r <= 0) return null;
  return r.toStringAsFixed(1);
}

// ============================================================ hero carousel

class _HeroCarousel extends StatefulWidget {
  final List<Show> shows;
  final double height;
  final ValueChanged<Show> onOpen;

  const _HeroCarousel({
    super.key,
    required this.shows,
    required this.height,
    required this.onOpen,
  });

  @override
  State<_HeroCarousel> createState() => _HeroCarouselState();
}

class _HeroCarouselState extends State<_HeroCarousel> {
  final _controller = PageController();
  Timer? _timer;
  int _index = 0;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 7), (_) => _go(_index + 1));
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _go(int i) {
    final n = widget.shows.length;
    if (!mounted || n == 0 || !_controller.hasClients) return;
    final target = ((i % n) + n) % n;
    final wraps = (_index == n - 1 && target == 0) ||
        (_index == 0 && target == n - 1);
    if (wraps) {
      _controller.jumpToPage(target);
    } else {
      _controller.animateToPage(
        target,
        duration: const Duration(milliseconds: 450),
        curve: Curves.easeOut,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final shows = widget.shows;
    if (shows.isEmpty) return SizedBox(height: widget.height);
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: SizedBox(
        height: widget.height,
        child: Stack(
          fit: StackFit.expand,
          children: [
            PageView.builder(
              controller: _controller,
              itemCount: shows.length,
              onPageChanged: (i) => setState(() => _index = i),
              itemBuilder: (_, i) => _slide(shows[i]),
            ),
            Positioned(
              left: 12,
              top: 0,
              bottom: 0,
              child: Center(
                child: _circleButton(Icons.chevron_left, () => _go(_index - 1)),
              ),
            ),
            Positioned(
              right: 12,
              top: 0,
              bottom: 0,
              child: Center(
                child:
                    _circleButton(Icons.chevron_right, () => _go(_index + 1)),
              ),
            ),
            Positioned(
              bottom: 18,
              left: 0,
              right: 0,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: List.generate(shows.length, (i) {
                  final active = i == _index;
                  return AnimatedContainer(
                    duration: const Duration(milliseconds: 250),
                    margin: const EdgeInsets.symmetric(horizontal: 4),
                    width: active ? 26 : 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: active ? _accent : Colors.white38,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  );
                }),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _circleButton(IconData icon, VoidCallback onTap) {
    return Material(
      color: Colors.black54,
      shape: const CircleBorder(side: BorderSide(color: Colors.white24)),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Icon(icon, color: Colors.white, size: 28),
        ),
      ),
    );
  }

  Widget _slide(Show show) {
    final big = widget.height >= 400;
    final rating = _rating(show);
    return GestureDetector(
      onTap: () => widget.onOpen(show),
      child: Stack(
        fit: StackFit.expand,
        children: [
          _netImage(show.backdropUrl ?? show.posterUrl),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
                colors: [
                  _bg.withAlpha(240),
                  _bg.withAlpha(140),
                  Colors.transparent,
                ],
                stops: const [0.0, 0.5, 1.0],
              ),
            ),
          ),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Colors.transparent, _bg.withAlpha(200)],
                stops: const [0.5, 1.0],
              ),
            ),
          ),
          Positioned(
            left: 84,
            right: big ? 120 : 64,
            bottom: big ? 64 : 44,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  show.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: big ? 42 : 24,
                    fontWeight: FontWeight.w800,
                    height: 1.05,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  rating == null
                      ? _meta(show)
                      : '${_meta(show)} | \u2605 $rating',
                  style: TextStyle(
                    color: Colors.white70,
                    fontSize: big ? 16 : 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (big && (show.overview ?? '').isNotEmpty) ...[
                  const SizedBox(height: 10),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 560),
                    child: Text(
                      show.overview!,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: _muted, fontSize: 15),
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                ElevatedButton.icon(
                  onPressed: () => widget.onOpen(show),
                  icon: const Icon(Icons.info_outline, size: 18),
                  label: const Text('View details'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _accent,
                    foregroundColor: Colors.black,
                    textStyle: const TextStyle(fontWeight: FontWeight.bold),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ========================================================== trending panel

class _TrendingPanel extends StatelessWidget {
  final List<Show> shows;
  final ValueChanged<Show> onOpen;
  final double? height;

  const _TrendingPanel({
    required this.shows,
    required this.onOpen,
    this.height,
  });

  @override
  Widget build(BuildContext context) {
    final fixed = height != null;
    final list = ListView.separated(
      shrinkWrap: !fixed,
      physics: fixed ? null : const NeverScrollableScrollPhysics(),
      itemCount: shows.length,
      separatorBuilder: (_, __) => const Divider(height: 1, color: _line),
      itemBuilder: (_, i) => _TrendingItem(
        rank: i + 1,
        show: shows[i],
        onTap: () => onOpen(shows[i]),
      ),
    );
    return Container(
      height: height,
      decoration: BoxDecoration(
        color: _panel,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _line),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 16, 20, 14),
            child: Text(
              'Trending Now',
              style: TextStyle(
                color: Colors.white,
                fontSize: 24,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          const Divider(height: 1, color: _line),
          if (fixed) Expanded(child: list) else list,
        ],
      ),
    );
  }
}

class _TrendingItem extends StatelessWidget {
  final int rank;
  final Show show;
  final VoidCallback onTap;

  const _TrendingItem({
    required this.rank,
    required this.show,
    required this.onTap,
  });

  Color get _rankColor {
    if (rank == 1) return const Color(0xFFE5384F);
    if (rank == 2) return const Color(0xFF7C5CFF);
    if (rank == 3) return _accent;
    return const Color(0xFF263552);
  }

  @override
  Widget build(BuildContext context) {
    final rating = _rating(show);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 64,
              height: 96,
              child: Stack(
                children: [
                  Positioned.fill(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: _netImage(show.posterUrl),
                    ),
                  ),
                  Positioned(
                    top: 4,
                    left: 4,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: _rankColor,
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        '$rank',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                  if (rating != null)
                    Positioned(
                      bottom: 4,
                      left: 4,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black87,
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          '\u2605 $rating',
                          style: const TextStyle(
                            color: Color(0xFFFFC857),
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    show.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _meta(show),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: _muted, fontSize: 13),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    show.overview ?? '',
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: _muted, fontSize: 13),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ============================================================ section bits

class _SectionTitle extends StatelessWidget {
  final String text;
  const _SectionTitle(this.text);

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: const TextStyle(
        color: Colors.white,
        fontSize: 24,
        fontWeight: FontWeight.w800,
      ),
    );
  }
}

class _PosterRow extends StatefulWidget {
  final String title;
  final List<Show> shows;
  final ValueChanged<Show> onOpen;

  const _PosterRow({
    required this.title,
    required this.shows,
    required this.onOpen,
  });

  @override
  State<_PosterRow> createState() => _PosterRowState();
}

class _PosterRowState extends State<_PosterRow> {
  final _controller = ScrollController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _scroll(double dx) {
    if (!_controller.hasClients) return;
    final max = _controller.position.maxScrollExtent;
    final target = (_controller.offset + dx).clamp(0.0, max).toDouble();
    _controller.animateTo(
      target,
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeOut,
    );
  }

  Widget _arrow(IconData icon, VoidCallback onTap) {
    return Material(
      color: _panel,
      shape: const CircleBorder(side: BorderSide(color: _line)),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: Icon(icon, color: Colors.white, size: 22),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(child: _SectionTitle(widget.title)),
            _arrow(Icons.chevron_left, () => _scroll(-640)),
            const SizedBox(width: 8),
            _arrow(Icons.chevron_right, () => _scroll(640)),
          ],
        ),
        const SizedBox(height: 14),
        SizedBox(
          height: 300,
          child: ListView.separated(
            controller: _controller,
            scrollDirection: Axis.horizontal,
            itemCount: widget.shows.length,
            separatorBuilder: (_, __) => const SizedBox(width: 14),
            itemBuilder: (_, i) => SizedBox(
              width: 160,
              child: _PosterCard(
                show: widget.shows[i],
                onTap: () => widget.onOpen(widget.shows[i]),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _LatestGrid extends StatefulWidget {
  final List<Show> shows;
  final ValueChanged<Show> onOpen;

  const _LatestGrid({super.key, required this.shows, required this.onOpen});

  @override
  State<_LatestGrid> createState() => _LatestGridState();
}

class _LatestGridState extends State<_LatestGrid> {
  static const _step = 14;
  int _visible = _step;

  @override
  Widget build(BuildContext context) {
    final total = widget.shows.length;
    final count = _visible < total ? _visible : total;
    return Column(
      children: [
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: 170,
            childAspectRatio: 0.52,
            crossAxisSpacing: 16,
            mainAxisSpacing: 20,
          ),
          itemCount: count,
          itemBuilder: (_, i) => _PosterCard(
            show: widget.shows[i],
            onTap: () => widget.onOpen(widget.shows[i]),
          ),
        ),
        if (count < total)
          Padding(
            padding: const EdgeInsets.only(top: 28),
            child: OutlinedButton(
              onPressed: () => setState(() => _visible += _step),
              style: OutlinedButton.styleFrom(
                foregroundColor: _accent,
                side: const BorderSide(color: _accent, width: 1.5),
                padding:
                    const EdgeInsets.symmetric(horizontal: 36, vertical: 16),
                shape: const StadiumBorder(),
                textStyle: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
              child: const Text('Load More'),
            ),
          ),
      ],
    );
  }
}

// ========================================================== live channels

class _Want {
  final String label;
  final List<String> phrases;
  final List<String> avoid;
  final bool kenya;
  final bool strictKenya;
  final bool preferEnglish;

  const _Want(
    this.label,
    this.phrases, {
    this.avoid = const [],
    this.kenya = false,
    this.strictKenya = false,
    this.preferEnglish = false,
  });
}

const _wants = <_Want>[
  _Want('BBC News', ['bbc news'], avoid: [
    'arabic', 'persian', 'urdu', 'hindi', 'pashto', 'korean', 'russian',
    'mundo', 'afrique', 'uzbek', 'nepali', 'bangla', 'tamil', 'telugu',
    'burmese', 'somali',
  ]),
  _Want('CNN', ['cnn'], avoid: [
    'turk', 'espanol', 'brasil', 'indonesia', 'portugues', 'chile', 'prima',
    'arabic',
  ]),
  _Want('ABC News', ['abc news']),
  _Want('France 24', ['france 24', 'france24'], preferEnglish: true),
  _Want('Al Jazeera', ['al jazeera', 'aljazeera'], preferEnglish: true),
  _Want('Citizen TV', ['citizen tv', 'citizentv'], kenya: true),
  _Want('KTN', ['ktn'], kenya: true),
  _Want('NTV Kenya', ['ntv'], kenya: true, strictKenya: true),
  _Want('Inooro TV', ['inooro'], kenya: true),
  _Want('K24', ['k24'], kenya: true),
  _Want('KBC', ['kbc'], kenya: true, strictKenya: true),
];

class _Pick {
  final String label;
  final db.Channel channel;
  const _Pick(this.label, this.channel);
}

class _LivePicks {
  final List<_Pick> found;
  final List<String> missing;
  const _LivePicks(this.found, this.missing);
}

String _norm(String s) =>
    s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();

db.Channel? _bestMatch(_Want w, List<db.Channel> all) {
  db.Channel? best;
  var bestScore = -1000.0;
  for (final c in all) {
    if (c.hidden || c.streamType != 'live' || c.streamUrl.isEmpty) continue;
    final nameN = ' ${_norm('${c.name} ${c.tvgName ?? ''}')} ';
    if (!w.phrases.any((p) => nameN.contains(' $p '))) continue;
    if (w.avoid.any((a) => nameN.contains(a))) continue;
    final hay = ' ${_norm('${c.name} ${c.tvgName ?? ''} ${c.groupTitle ?? ''}')} ';
    final id = (c.tvgId ?? '').toLowerCase();
    final kenyan = id.contains('.ke') || hay.contains(' kenya ');
    if (w.strictKenya && !kenyan) continue;
    var score = 0.0;
    if (w.kenya && kenyan) score += 3;
    if (w.preferEnglish && nameN.contains(' english ')) score += 2;
    if (nameN.startsWith(' ${w.phrases.first}')) score += 1;
    if ((c.tvgLogo ?? '').isNotEmpty) score += 1;
    score -= c.name.length / 100;
    if (score > bestScore) {
      bestScore = score;
      best = c;
    }
  }
  return best;
}

final _liveChannelPicksProvider =
    FutureProvider.autoDispose<_LivePicks>((ref) async {
  final database = ref.watch(databaseProvider);
  final all = await database.getAllChannels();
  final found = <_Pick>[];
  final missing = <String>[];
  for (final w in _wants) {
    final c = _bestMatch(w, all);
    if (c == null) {
      missing.add(w.label);
    } else {
      found.add(_Pick(w.label, c));
    }
  }
  return _LivePicks(found, missing);
});

Widget _roundArrow(IconData icon, VoidCallback onTap) {
  return Material(
    color: _panel,
    shape: const CircleBorder(side: BorderSide(color: _line)),
    child: InkWell(
      customBorder: const CircleBorder(),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(6),
        child: Icon(icon, color: Colors.white, size: 22),
      ),
    ),
  );
}

class _LiveChannelsSection extends ConsumerStatefulWidget {
  const _LiveChannelsSection();

  @override
  ConsumerState<_LiveChannelsSection> createState() =>
      _LiveChannelsSectionState();
}

class _LiveChannelsSectionState extends ConsumerState<_LiveChannelsSection> {
  final _controller = ScrollController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _scroll(double dx) {
    if (!_controller.hasClients) return;
    final max = _controller.position.maxScrollExtent;
    final target = (_controller.offset + dx).clamp(0.0, max).toDouble();
    _controller.animateTo(
      target,
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeOut,
    );
  }

  void _play(List<_Pick> picks, int index) {
    final pick = picks[index];
    final maps = picks
        .map((p) => <String, dynamic>{
              'id': p.channel.id,
              'providerId': p.channel.providerId,
              'name': p.label,
              'originalName': p.channel.name,
              'streamUrl': p.channel.streamUrl,
              'tvgLogo': p.channel.tvgLogo,
              'tvgId': p.channel.tvgId,
              'tvgName': p.channel.tvgName,
              'groupTitle': p.channel.groupTitle,
              'streamType': p.channel.streamType,
              'alternativeUrls': <String>[],
            })
        .toList();
    context.push('/player', extra: {
      'streamUrl': pick.channel.streamUrl,
      'channelName': pick.label,
      'channelLogo': pick.channel.tvgLogo,
      'alternativeUrls': <String>[],
      'channels': maps,
      'currentIndex': index,
    });
  }

  @override
  Widget build(BuildContext context) {
    final picks = ref.watch(_liveChannelPicksProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Expanded(child: _SectionTitle('Live TV Channels')),
            _roundArrow(Icons.chevron_left, () => _scroll(-640)),
            const SizedBox(width: 8),
            _roundArrow(Icons.chevron_right, () => _scroll(640)),
            const SizedBox(width: 12),
            OutlinedButton(
              onPressed: () => context.go('/'),
              style: OutlinedButton.styleFrom(
                foregroundColor: _accent,
                side: const BorderSide(color: _accent),
                shape: const StadiumBorder(),
                padding:
                    const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              ),
              child: const Text('See All'),
            ),
          ],
        ),
        const SizedBox(height: 16),
        picks.when(
          loading: () => const SizedBox(
            height: 150,
            child: Center(child: CircularProgressIndicator(color: _accent)),
          ),
          error: (e, _) => const Text(
            'Could not read your channels.',
            style: TextStyle(color: _muted, fontSize: 15),
          ),
          data: (p) {
            if (p.found.isEmpty) {
              return Container(
                width: double.infinity,
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: _panel,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: _line),
                ),
                child: Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'None of these channels are in your playlists yet. Add a playlist and they will show up here.',
                        style: TextStyle(color: _muted, fontSize: 15),
                      ),
                    ),
                    const SizedBox(width: 12),
                    ElevatedButton(
                      onPressed: () => context.push('/providers'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: _accent,
                        foregroundColor: Colors.black,
                      ),
                      child: const Text('Add playlist'),
                    ),
                  ],
                ),
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  height: 164,
                  child: ListView.separated(
                    controller: _controller,
                    scrollDirection: Axis.horizontal,
                    itemCount: p.found.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 18),
                    itemBuilder: (_, i) => _ChannelBubble(
                      pick: p.found[i],
                      onTap: () => _play(p.found, i),
                    ),
                  ),
                ),
                if (p.missing.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Row(
                      children: [
                        Flexible(
                          child: Text(
                            'Not in your playlists yet: ${p.missing.join(', ')}',
                            style: const TextStyle(color: _muted, fontSize: 13),
                          ),
                        ),
                        TextButton(
                          onPressed: () => context.push('/providers'),
                          child: const Text(
                            'Add playlist',
                            style: TextStyle(color: _accent),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _ChannelBubble extends StatelessWidget {
  final _Pick pick;
  final VoidCallback onTap;

  const _ChannelBubble({required this.pick, required this.onTap});

  Widget _initials() {
    final letters = pick.label.replaceAll(' ', '');
    final text = letters.length > 3 ? letters.substring(0, 3) : letters;
    return Center(
      child: Text(
        text.toUpperCase(),
        style: const TextStyle(
          color: Colors.white,
          fontSize: 26,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final logo = pick.channel.tvgLogo;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: SizedBox(
        width: 128,
        child: Column(
          children: [
            Container(
              width: 116,
              height: 116,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: const Color(0xFF111B30),
                border: Border.all(color: _accent, width: 2),
                boxShadow: [
                  BoxShadow(
                    color: _accent.withAlpha(60),
                    blurRadius: 14,
                  ),
                ],
              ),
              child: ClipOval(
                child: (logo == null || logo.isEmpty)
                    ? _initials()
                    : Padding(
                        padding: const EdgeInsets.all(16),
                        child: CachedNetworkImage(
                          imageUrl: logo,
                          fit: BoxFit.contain,
                          placeholder: (_, __) => const SizedBox.shrink(),
                          errorWidget: (_, __, ___) => _initials(),
                        ),
                      ),
              ),
            ),
            const SizedBox(height: 10),
            Text(
              pick.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 14,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ============================================================= poster card

class _PosterCard extends StatelessWidget {
  final Show show;
  final VoidCallback onTap;

  const _PosterCard({required this.show, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final rating = _rating(show);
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
                    child: _netImage(show.posterUrl),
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
              ],
            ),
          ),
          const SizedBox(height: 8),
          Text(
            show.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 14,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            _meta(show),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: _muted, fontSize: 12),
          ),
        ],
      ),
    );
  }
}
