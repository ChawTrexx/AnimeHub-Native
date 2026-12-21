import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../models/series.dart';
import '../models/video.dart';
import '../services/api.dart';
import '../services/grouping.dart';
import '../services/mini_player_manager.dart';
import '../services/watchlist_service.dart';
import '../widgets/drawer_menu.dart';
import '../widgets/hero_carousel.dart';
import '../widgets/series_card.dart';
import '../widgets/top10_carousel.dart';
import 'grid_screen.dart';
import 'watch_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  final ScrollController _top10Controller = ScrollController();
  final TextEditingController _searchController = TextEditingController();
  final GlobalKey _catalogHeadingKey = GlobalKey();

  List<Video> _videos = [];
  List<Series> _series = [];
  List<Series> _filtered = [];
  List<Series> _hero = [];
  List<Series> _top10 = [];

  String _chip = 'all';
  int _page = 1;
  static const int _pageSize = 10;

  bool _loading = true;
  bool _showSearch = false;
  String _searchQuery = '';
  int _watchlistCount = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _top10Controller.dispose();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final videos = await Api.fetchHomeVideos();
      final series = Grouping.groupVideos(videos);

      if (!mounted) return;
      setState(() {
        _videos = videos;
        _series = series;
        final byTrending = [...series]
          ..sort((a, b) => b.totalViews.compareTo(a.totalViews));
        _hero = byTrending.take(6).toList();
        _top10 = byTrending.take(10).toList();
        _loading = false;
        _applyChipSync('all');
      });
      _refreshWatchlistCount();
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Load failed: $e')),
      );
    }
  }

  Future<void> _refreshWatchlistCount() async {
    final names = await WatchlistService.getAllWatchlistSeriesNames(_videos);
    final keySet = names.map((t) => Grouping.makeGroupKey(t)).toSet();
    final matched = _series.where((s) {
      final k = Grouping.makeGroupKey(s.baseTitle);
      return keySet.contains(k) ||
          s.rawTitles.any((rt) => keySet.contains(Grouping.makeGroupKey(rt)));
    }).length;
    if (mounted) {
      setState(
          () => _watchlistCount = _series.isEmpty ? names.length : matched);
    }
  }

  Future<List<Series>> _getWatchlistSeries() async {
    final names = await WatchlistService.getAllWatchlistSeriesNames(_videos);
    final keySet = names.map((t) => Grouping.makeGroupKey(t)).toSet();
    return _series.where((s) {
      final k = Grouping.makeGroupKey(s.baseTitle);
      if (keySet.contains(k)) return true;
      return s.rawTitles.any((rt) => keySet.contains(Grouping.makeGroupKey(rt)));
    }).toList();
  }

  void _applyChipSync(String key) {
    _chip = key;
    _page = 1;
    List<Series> base;

    switch (key) {
      case 'engdub':
        base = _series
            .where((s) => s.dubLang == 'eng' || s.dubLang == 'both')
            .toList()
          ..sort((a, b) => b.totalViews.compareTo(a.totalViews));
        break;
      case 'hindidub':
        base = _series
            .where((s) => s.dubLang == 'hindi' || s.dubLang == 'both')
            .toList()
          ..sort((a, b) => (b.latestDate?.millisecondsSinceEpoch ?? 0)
              .compareTo(a.latestDate?.millisecondsSinceEpoch ?? 0));
        break;
      case 'drama':
        base = _series.where((s) => s.genres.contains('drama')).toList()
          ..sort((a, b) => b.totalViews.compareTo(a.totalViews));
        break;
      default:
        base = List.of(_series)
          ..sort((a, b) => a.seriesTitle
              .toLowerCase()
              .compareTo(b.seriesTitle.toLowerCase()));
    }
    _filtered = base;
  }

  Future<void> _applyChip(String key) async {
    if (key == 'mylist') {
      final list = await _getWatchlistSeries();
      list.sort((a, b) => (b.latestDate?.millisecondsSinceEpoch ?? 0)
          .compareTo(a.latestDate?.millisecondsSinceEpoch ?? 0));
      if (mounted) {
        setState(() {
          _chip = key;
          _page = 1;
          _filtered = list;
        });
      }
      return;
    }
    setState(() => _applyChipSync(key));
  }

  // ✅ Updated: naya video kholte hi purana PiP band + dispose
  void _openSeries(Series s) {
    MiniPlayerManager.instance.close();

    final targetId = s.firstEpisode.id;
    Navigator.of(context)
        .push(MaterialPageRoute(
          builder: (_) => WatchScreen(videoId: targetId),
        ))
        .then((_) async {
      await _refreshWatchlistCount();
      if (_chip == 'mylist') {
        _applyChip('mylist');
      }
    });
  }

  void _navigate(String key) {
    if (key == 'home') {
      setState(() {
        _showSearch = false;
        _searchQuery = '';
        _searchController.clear();
      });
      _applyChip('all');
      return;
    }
    if (key == 'mylist') {
      _pushGridAsync('My Watchlist', _getWatchlistSeries(), sortByRecent: true);
      return;
    }
    if (key == 'trending') {
      _pushGrid('Trending & Top 10',
          [..._series]..sort((a, b) => b.totalViews.compareTo(a.totalViews)));
      return;
    }
    if (key == 'engdub') {
      _pushGrid(
          '[Eng Dub] Anime',
          _series
              .where((s) => s.dubLang == 'eng' || s.dubLang == 'both')
              .toList()
            ..sort((a, b) => b.totalViews.compareTo(a.totalViews)));
      return;
    }
    if (key == 'hindidub') {
      _pushGrid(
          '[Hindi Dub] Anime',
          _series
              .where((s) => s.dubLang == 'hindi' || s.dubLang == 'both')
              .toList()
            ..sort((a, b) => (b.latestDate?.millisecondsSinceEpoch ?? 0)
                .compareTo(a.latestDate?.millisecondsSinceEpoch ?? 0)));
      return;
    }
    if (key == 'drama') {
      _pushGrid(
          'All Drama',
          _series.where((s) => s.genres.contains('drama')).toList()
            ..sort((a, b) => b.totalViews.compareTo(a.totalViews)));
      return;
    }
    if (key == 'kdrama') {
      _pushGrid(
          'K-Drama (Korean)',
          _series.where((s) => s.dramaOrigin == 'korean').toList()
            ..sort((a, b) => b.totalViews.compareTo(a.totalViews)));
      return;
    }
    if (key == 'cdrama') {
      _pushGrid(
          'C-Drama (Chinese)',
          _series.where((s) => s.dramaOrigin == 'chinese').toList()
            ..sort((a, b) => b.totalViews.compareTo(a.totalViews)));
      return;
    }
    if (key == 'anime') {
      _pushGrid(
          'All Anime',
          [..._series]
            ..sort((a, b) => a.seriesTitle
                .toLowerCase()
                .compareTo(b.seriesTitle.toLowerCase())));
      return;
    }
    if (key == 'recent') {
      _pushGrid(
          'Recently Added',
          [..._series]
            ..sort((a, b) => (b.latestDate?.millisecondsSinceEpoch ?? 0)
                .compareTo(a.latestDate?.millisecondsSinceEpoch ?? 0)));
      return;
    }
  }

  Future<void> _pushGridAsync(String title, Future<List<Series>> future,
      {bool sortByRecent = false}) async {
    final list = await future;
    if (sortByRecent) {
      list.sort((a, b) => (b.latestDate?.millisecondsSinceEpoch ?? 0)
          .compareTo(a.latestDate?.millisecondsSinceEpoch ?? 0));
    }
    if (!mounted) return;
    _pushGrid(title, list);
  }

  void _pushGrid(String title, List<Series> data) {
    Navigator.of(context)
        .push(MaterialPageRoute(
          builder: (_) => GridScreen(title: title, series: data),
        ))
        .then((_) => _refreshWatchlistCount());
  }

  List<Series> _searchSeries(String q) {
    final lower = q.trim().toLowerCase();
    if (lower.isEmpty) return [];
    return _series.where((s) {
      var hay = [
        s.seriesTitle,
        s.baseTitle,
        ...s.rawTitles,
        s.dubLabel ?? '',
        s.dramaLabel ?? '',
        ...s.genres,
      ].join(' ').toLowerCase();
      if (s.dramaOrigin == 'korean') hay += ' kdrama k-drama korean';
      if (s.dramaOrigin == 'chinese') hay += ' cdrama c-drama chinese';
      return hay.contains(lower);
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.of(context).size.width;
    final cardWidth = (screenWidth - 32 - 14) / 2;
    final gridExtent = cardWidth * 1.5 + 68;

    final totalPages = (_filtered.length / _pageSize).ceil();
    final pageData = _filtered
        .skip((_page - 1) * _pageSize)
        .take(_pageSize)
        .toList();

    return Scaffold(
      key: _scaffoldKey,
      backgroundColor: const Color(0xFF0c0f16),
      endDrawer: DrawerMenu(
        onNavigate: _navigate,
        watchlistCount: _watchlistCount,
      ),
      appBar: AppBar(
        backgroundColor: const Color(0xF209090b),
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        automaticallyImplyLeading: false,
        titleSpacing: 16,
        title: GestureDetector(
          onTap: () {
            setState(() {
              _showSearch = false;
              _searchQuery = '';
              _searchController.clear();
            });
            _applyChip('all');
          },
          child: const Text.rich(
            TextSpan(
              style: TextStyle(
                  fontSize: 22, fontWeight: FontWeight.w900, letterSpacing: -0.5),
              children: [
                TextSpan(text: 'Anime', style: TextStyle(color: Colors.white)),
                TextSpan(text: 'Hub', style: TextStyle(color: Color(0xFFf4b41a))),
              ],
            ),
          ),
        ),
        actions: [
          IconButton(
            icon: Icon(_showSearch ? Icons.close : Icons.search,
                color: Colors.white),
            onPressed: () {
              setState(() {
                _showSearch = !_showSearch;
                if (!_showSearch) {
                  _searchController.clear();
                  _searchQuery = '';
                }
              });
            },
          ),
          IconButton(
            icon: const Icon(Icons.menu, color: Colors.white),
            onPressed: () => _scaffoldKey.currentState?.openEndDrawer(),
          ),
          const SizedBox(width: 4),
        ],
        bottom: _showSearch
            ? PreferredSize(
                preferredSize: const Size.fromHeight(58),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 2, 16, 10),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    decoration: BoxDecoration(
                      color: const Color(0xFF141923),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.white12),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.search,
                            color: Color(0xFF9ca3af), size: 18),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: _searchController,
                            autofocus: true,
                            style: const TextStyle(
                                color: Colors.white, fontSize: 14),
                            decoration: const InputDecoration(
                              hintText: 'Search anime, dub, drama, kdrama...',
                              hintStyle: TextStyle(
                                  color: Color(0xFF71717a), fontSize: 13),
                              border: InputBorder.none,
                              isDense: true,
                            ),
                            onChanged: (v) =>
                                setState(() => _searchQuery = v.trim()),
                          ),
                        ),
                        if (_searchController.text.isNotEmpty)
                          GestureDetector(
                            onTap: () {
                              _searchController.clear();
                              setState(() => _searchQuery = '');
                            },
                            child: const Icon(Icons.cancel,
                                color: Color(0xFF9ca3af), size: 18),
                          ),
                      ],
                    ),
                  ),
                ),
              )
            : null,
      ),
      body: _loading
          ? const Center(
              child: CircularProgressIndicator(color: Color(0xFFf4b41a)))
          : (_showSearch && _searchQuery.isNotEmpty)
              ? _buildSearchView(gridExtent)
              : RefreshIndicator(
                  color: const Color(0xFFf4b41a),
                  backgroundColor: const Color(0xFF141923),
                  onRefresh: _load,
                  child: ListView(
                    padding: EdgeInsets.zero,
                    cacheExtent: 300,
                    children: [
                      HeroCarousel(series: _hero, onWatch: _openSeries),
                      const SizedBox(height: 10),
                      _chipsRow(),
                      _telegramCard(),
                      _top10Section(),
                      const SizedBox(height: 18),
                      _catalogHeader(),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: GridView.builder(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          padding: EdgeInsets.zero,
                          gridDelegate:
                              SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 2,
                            crossAxisSpacing: 14,
                            mainAxisSpacing: 14,
                            mainAxisExtent: gridExtent,
                          ),
                          itemCount: pageData.length,
                          itemBuilder: (context, i) => SeriesCard(
                            series: pageData[i],
                            onTap: () => _openSeries(pageData[i]),
                          ),
                        ),
                      ),
                      if (totalPages > 1) _pagination(totalPages),
                      _footer(),
                      const SizedBox(height: 24),
                    ],
                  ),
                ),
    );
  }

  Widget _buildSearchView(double gridExtent) {
    final results = _searchSeries(_searchQuery);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
          child: Text(
            'Search: "$_searchQuery"',
            style: const TextStyle(
                fontSize: 16, fontWeight: FontWeight.w900, color: Colors.white),
          ),
        ),
        Expanded(
          child: results.isEmpty
              ? const Center(
                  child: Text('No anime found',
                      style: TextStyle(color: Color(0xFF9ca3af))),
                )
              : GridView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    crossAxisSpacing: 14,
                    mainAxisSpacing: 16,
                    mainAxisExtent: gridExtent,
                  ),
                  itemCount: results.length,
                  itemBuilder: (context, i) => SeriesCard(
                    series: results[i],
                    onTap: () => _openSeries(results[i]),
                  ),
                ),
        ),
      ],
    );
  }

  Widget _chipsRow() {
    final chips = [
      {'key': 'all', 'label': 'All Anime'},
      {'key': 'engdub', 'label': 'Eng Dub'},
      {'key': 'hindidub', 'label': 'Hindi Dub'},
      {'key': 'drama', 'label': 'Drama'},
      {'key': 'mylist', 'label': 'My List'},
    ];
    return SizedBox(
      height: 46,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        children: chips.map((c) {
          final active = _chip == c['key'];
          return Padding(
            padding: const EdgeInsets.only(right: 10),
            child: GestureDetector(
              onTap: () => _applyChip(c['key']!),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                decoration: BoxDecoration(
                  color: active
                      ? const Color(0x26f4b41a)
                      : const Color(0xFF1c2230),
                  borderRadius: BorderRadius.circular(99),
                  border: Border.all(
                    color: active ? const Color(0x8Cf4b41a) : Colors.white12,
                  ),
                ),
                child: Text(
                  c['label']!,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: active ? const Color(0xFFf4b41a) : Colors.white,
                  ),
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _telegramCard() {
    return GestureDetector(
      onTap: () => launchUrl(
        Uri.parse('https://t.me/animehub_next'),
        mode: LaunchMode.externalApplication,
      ),
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [Color(0xFF141923), Color(0xFF13141a)],
          ),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Colors.white10),
          boxShadow: const [
            BoxShadow(color: Colors.black45, blurRadius: 20, offset: Offset(0, 6))
          ],
        ),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: const Color(0xFF0284c7),
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white24),
              ),
              child: const Icon(Icons.send, color: Colors.white, size: 16),
            ),
            const SizedBox(width: 12),
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Telegram Group',
                      style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: Colors.white)),
                  Text('Get latest anime episode updates',
                      style:
                          TextStyle(fontSize: 12, color: Color(0xFF9ca3af))),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: const Color(0xFF0284c7),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Row(
                children: [
                  Icon(Icons.send, color: Colors.white, size: 12),
                  SizedBox(width: 4),
                  Text('Join Now',
                      style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                          fontSize: 11)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _top10Section() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
          child: Row(
            children: [
              // Hollow italic TOP + solid gold 10
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Stack(
                    children: [
                      Text(
                        'TOP',
                        style: TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.w900,
                          fontStyle: FontStyle.italic,
                          letterSpacing: 0.8,
                          foreground: Paint()
                            ..style = PaintingStyle.stroke
                            ..strokeWidth = 1.4
                            ..color = const Color(0xFFf4b41a),
                        ),
                      ),
                      const Text(
                        'TOP',
                        style: TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.w900,
                          fontStyle: FontStyle.italic,
                          letterSpacing: 0.8,
                          color: Colors.transparent,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(width: 6),
                  const Text(
                    '10',
                    style: TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w900,
                      fontStyle: FontStyle.italic,
                      color: Color(0xFFf4b41a),
                    ),
                  ),
                ],
              ),
              const SizedBox(width: 10),
              const Text(
                'MOST VIEWED',
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF9ca3af),
                  letterSpacing: 1,
                ),
              ),
              const Spacer(),
              _top10Arrow(Icons.chevron_left, () {
                if (_top10Controller.hasClients) {
                  final target = (_top10Controller.offset - 280)
                      .clamp(0.0, _top10Controller.position.maxScrollExtent);
                  _top10Controller.animateTo(target,
                      duration: const Duration(milliseconds: 300),
                      curve: Curves.easeOut);
                }
              }),
              const SizedBox(width: 8),
              _top10Arrow(Icons.chevron_right, () {
                if (_top10Controller.hasClients) {
                  final target = (_top10Controller.offset + 280)
                      .clamp(0.0, _top10Controller.position.maxScrollExtent);
                  _top10Controller.animateTo(target,
                      duration: const Duration(milliseconds: 300),
                      curve: Curves.easeOut);
                }
              }, filled: true),
            ],
          ),
        ),
        Top10Carousel(
          series: _top10,
          onTap: _openSeries,
          controller: _top10Controller,
        ),
      ],
    );
  }

  Widget _top10Arrow(IconData icon, VoidCallback onTap, {bool filled = false}) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 32,
        height: 32,
        decoration: BoxDecoration(
          color: filled ? const Color(0xFFf4b41a) : const Color(0xFF1c2230),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: filled ? const Color(0xFFf4b41a) : Colors.white12,
          ),
        ),
        child: Icon(
          icon,
          size: 18,
          color: filled ? const Color(0xFF0c0f16) : Colors.white,
        ),
      ),
    );
  }

  Widget _catalogHeader() {
    String left = 'ALL ';
    String right = 'ANIME';
    switch (_chip) {
      case 'engdub':
        left = 'ENG DUB ';
        right = 'TRENDING';
        break;
      case 'hindidub':
        left = 'HINDI DUB ';
        right = 'LATEST';
        break;
      case 'drama':
        left = 'DRAMA ';
        right = 'ALL';
        break;
      case 'mylist':
        left = 'MY ';
        right = 'WATCHLIST';
        break;
    }

    return Padding(
      key: _catalogHeadingKey,
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
      child: Row(
        children: [
          Expanded(
            child: Text.rich(
              TextSpan(
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w900,
                  color: Colors.white,
                  letterSpacing: -0.3,
                ),
                children: [
                  TextSpan(text: left),
                  const TextSpan(
                    text: '/ ',
                    style: TextStyle(
                        color: Color(0xFF9ca3af), fontWeight: FontWeight.w700),
                  ),
                  TextSpan(text: right),
                ],
              ),
            ),
          ),
          GestureDetector(
            onTap: () {
              final map = {
                'all': 'anime',
                'engdub': 'engdub',
                'hindidub': 'hindidub',
                'drama': 'drama',
                'mylist': 'mylist',
              };
              _navigate(map[_chip] ?? 'recent');
            },
            child: const Text(
              'View all ›',
              style: TextStyle(
                color: Color(0xFFf4b41a),
                fontWeight: FontWeight.w700,
                fontSize: 12,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _pagination(int total) {
    final pages = total <= 5
        ? List.generate(total, (i) => i + 1)
        : [1, 2, 3, -1, total];

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        alignment: WrapAlignment.center,
        children: [
          ...pages.map((p) {
            if (p == -1) {
              return const Padding(
                padding: EdgeInsets.symmetric(horizontal: 4),
                child: Text('...', style: TextStyle(color: Color(0xFF9ca3af))),
              );
            }
            final active = p == _page;
            return GestureDetector(
              onTap: () {
                setState(() => _page = p);
                final ctx = _catalogHeadingKey.currentContext;
                if (ctx != null) {
                  Scrollable.ensureVisible(ctx,
                      duration: const Duration(milliseconds: 300));
                }
              },
              child: Container(
                constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(
                  color: active
                      ? const Color(0xFFf4b41a)
                      : const Color(0xFF141923),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: active ? const Color(0xFFf4b41a) : Colors.white12,
                  ),
                ),
                child: Text(
                  '$p',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: active ? const Color(0xFF0c0f16) : Colors.white,
                  ),
                ),
              ),
            );
          }),
          if (_page < total)
            GestureDetector(
              onTap: () {
                setState(() => _page++);
                final ctx = _catalogHeadingKey.currentContext;
                if (ctx != null) {
                  Scrollable.ensureVisible(ctx,
                      duration: const Duration(milliseconds: 300));
                }
              },
              child: Container(
                constraints: const BoxConstraints(minWidth: 60, minHeight: 36),
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  color: const Color(0xFF141923),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Colors.white12),
                ),
                child: const Text(
                  'Next »',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _footer() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Divider(color: Colors.white10),
          const SizedBox(height: 8),
          const Text.rich(
            TextSpan(
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900),
              children: [
                TextSpan(text: 'Anime', style: TextStyle(color: Colors.white)),
                TextSpan(
                    text: 'Hub', style: TextStyle(color: Color(0xFFf4b41a))),
              ],
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            'Watch and track your favorite anime series, discover trending releases, and catch new episodes anytime.',
            style: TextStyle(
                fontSize: 12, color: Color(0xFF9ca3af), height: 1.5),
          ),
          const SizedBox(height: 16),
          const Text(
            'Follow Us',
            style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: Color(0xFFe4e4e7)),
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF141923), Color(0xFF13141b)],
              ),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.white10),
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: const Color(0xFF0284c7),
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white24),
                      ),
                      child:
                          const Icon(Icons.send, color: Colors.white, size: 16),
                    ),
                    const SizedBox(width: 12),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Join Telegram Channel',
                              style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: Colors.white)),
                          Text('Get Latest Update On Telegram',
                              style: TextStyle(
                                  fontSize: 11, color: Color(0xFF9ca3af))),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: () => launchUrl(
                      Uri.parse('https://t.me/animehub_next'),
                      mode: LaunchMode.externalApplication,
                    ),
                    icon: const Icon(Icons.send, size: 14),
                    label: const Text('Join Now',
                        style: TextStyle(
                            fontSize: 12, fontWeight: FontWeight.w700)),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF0284c7),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8)),
                      elevation: 0,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          const Center(
            child: Text(
              '© 2026 Anime Hub · All rights reserved',
              style: TextStyle(fontSize: 11, color: Color(0xFF9ca3af)),
            ),
          ),
        ],
      ),
    );
  }
}
