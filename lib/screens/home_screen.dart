import 'package:flutter/material.dart';
import '../models/series.dart';
import '../services/api.dart';
import '../services/grouping.dart';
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
  List<Series> _series = [];
  List<Series> _filtered = [];
  List<Series> _hero = [];
  List<Series> _top10 = [];
  String _chip = 'all';
  int _page = 1;
  static const int _pageSize = 10;
  bool _loading = true;
  bool _showSearch = false;
  final _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final videos = await Api.fetchAllVideos();
      final series = Grouping.groupVideos(videos);
      series.sort((a, b) => b.totalViews.compareTo(a.totalViews));
      if (!mounted) return;
      setState(() {
        _series = series;
        _hero = series.take(6).toList();
        _top10 = series.take(10).toList();
        _loading = false;
        _applyChip('all');
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Load failed: $e')),
      );
    }
  }

  void _applyChip(String key) {
    _chip = key;
    _page = 1;
    List<Series> base;
    switch (key) {
      case 'engdub':
        base = _series
            .where((s) => s.dubLang == 'eng' || s.dubLang == 'both')
            .toList();
        break;
      case 'hindidub':
        base = _series
            .where((s) => s.dubLang == 'hindi' || s.dubLang == 'both')
            .toList();
        break;
      case 'drama':
        base = _series.where((s) => s.genres.contains('drama')).toList();
        break;
      case 'mylist':
        base = _getMyList();
        break;
      default:
        base = List.of(_series);
        base.sort((a, b) => a.seriesTitle.compareTo(b.seriesTitle));
    }
    setState(() => _filtered = base);
  }

  List<Series> _getMyList() {
    // Placeholder for local watchlist
    return [];
  }

  void _openSeries(Series s) {
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => WatchScreen(videoId: s.firstEpisode.id),
    ));
  }

  void _navigate(String key) {
    switch (key) {
      case 'home':
        setState(() => _applyChip('all'));
        break;
      case 'trending':
        _pushGrid('Trending & Top 10',
            [..._series]..sort((a, b) => b.totalViews.compareTo(a.totalViews)));
        break;
      case 'engdub':
        _pushGrid('[Eng Dub] Anime',
            _series.where((s) => s.dubLang == 'eng' || s.dubLang == 'both').toList());
        break;
      case 'hindidub':
        _pushGrid('[Hindi Dub] Anime',
            _series.where((s) => s.dubLang == 'hindi' || s.dubLang == 'both').toList());
        break;
      case 'drama':
        _pushGrid('All Drama',
            _series.where((s) => s.genres.contains('drama')).toList());
        break;
      case 'kdrama':
        _pushGrid('K-Drama',
            _series.where((s) => s.dramaOrigin == 'korean').toList());
        break;
      case 'cdrama':
        _pushGrid('C-Drama',
            _series.where((s) => s.dramaOrigin == 'chinese').toList());
        break;
      case 'anime':
        _pushGrid('All Anime',
            [..._series]..sort((a, b) => a.seriesTitle.compareTo(b.seriesTitle)));
        break;
      case 'recent':
        _pushGrid('Recently Added',
            [..._series]..sort((a, b) => (b.latestDate ?? DateTime(2000))
                .compareTo(a.latestDate ?? DateTime(2000))));
        break;
      case 'mylist':
        _pushGrid('My Watchlist', _getMyList());
        break;
    }
  }

  void _pushGrid(String title, List<Series> data) {
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => GridScreen(title: title, series: data),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final totalPages = (_filtered.length / _pageSize).ceil();
    final pageData = _filtered
        .skip((_page - 1) * _pageSize)
        .take(_pageSize)
        .toList();

    return Scaffold(
      backgroundColor: const Color(0xFF0c0f16),
      drawer: DrawerMenu(onNavigate: _navigate),
      appBar: AppBar(
        backgroundColor: const Color(0xF209090b),
        elevation: 0,
        title: const Text.rich(
          TextSpan(
            style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900, letterSpacing: -0.5),
            children: [
              TextSpan(text: 'Anime', style: TextStyle(color: Colors.white)),
              TextSpan(text: 'Hub', style: TextStyle(color: Color(0xFFf4b41a))),
            ],
          ),
        ),
        actions: [
          IconButton(
            icon: Icon(_showSearch ? Icons.close : Icons.search, color: Colors.white),
            onPressed: () => setState(() {
              _showSearch = !_showSearch;
              if (!_showSearch) _searchController.clear();
              if (_searchController.text.isEmpty) _applyChip('all');
            }),
          ),
        ],
      ),
      body: _loading
          ? const Center(
              child: CircularProgressIndicator(color: Color(0xFFf4b41a)))
          : RefreshIndicator(
              color: const Color(0xFFf4b41a),
              backgroundColor: const Color(0xFF141923),
              onRefresh: _load,
              child: ListView(
                children: [
                  HeroCarousel(
                    series: _hero,
                    onWatch: _openSeries,
                  ),
                  const SizedBox(height: 12),
                  if (_showSearch)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: TextField(
                        controller: _searchController,
                        style: const TextStyle(color: Colors.white),
                        decoration: InputDecoration(
                          hintText: 'Search anime, dub, drama, kdrama...',
                          hintStyle: const TextStyle(color: Color(0xFF71717a)),
                          prefixIcon: const Icon(Icons.search, color: Color(0xFFf4b41a)),
                          filled: true,
                          fillColor: const Color(0xFF141923),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: const BorderSide(color: Colors.white12),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: const BorderSide(color: Color(0xFFf4b41a)),
                          ),
                        ),
                        onChanged: (q) {
                          final lower = q.toLowerCase().trim();
                          if (lower.isEmpty) {
                            _applyChip('all');
                            return;
                          }
                          setState(() {
                            _filtered = _series.where((s) {
                              final hay =
                                  '${s.seriesTitle} ${s.baseTitle} ${s.rawTitles.join(" ")} ${s.dubLabel ?? ""} ${s.dramaLabel ?? ""}'.toLowerCase();
                              return hay.contains(lower);
                            }).toList();
                          });
                        },
                      ),
                    ),
                  const SizedBox(height: 8),
                  _chipsRow(),
                  const SizedBox(height: 4),
                  _telegramCard(),
                  const SizedBox(height: 16),
                  _top10Section(),
                  const SizedBox(height: 20),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Row(
                      children: [
                        Text(
                          _chip == 'all'
                              ? 'ALL / ANIME'
                              : _chip == 'engdub'
                                  ? 'ENG DUB / TRENDING'
                                  : _chip == 'hindidub'
                                      ? 'HINDI DUB / LATEST'
                                      : _chip == 'drama'
                                          ? 'DRAMA / ALL'
                                          : 'MY / WATCHLIST',
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w900,
                            color: Colors.white,
                            letterSpacing: -0.3,
                          ),
                        ),
                        const Spacer(),
                        TextButton(
                          onPressed: () => _navigate('anime'),
                          child: const Text('View all ›',
                              style: TextStyle(
                                  color: Color(0xFFf4b41a),
                                  fontWeight: FontWeight.w700,
                                  fontSize: 12)),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: GridView.builder(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 2,
                        crossAxisSpacing: 14,
                        mainAxisSpacing: 14,
                        childAspectRatio: 0.55,
                      ),
                      itemCount: pageData.length,
                      itemBuilder: (context, i) => SeriesCard(
                        series: pageData[i],
                        onTap: () => _openSeries(pageData[i]),
                      ),
                    ),
                  ),
                  if (totalPages > 1) _pagination(totalPages),
                  const SizedBox(height: 24),
                ],
              ),
            ),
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
      height: 44,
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
                    color:
                        active ? const Color(0x8Cf4b41a) : Colors.white12,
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
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF141923), Color(0xFF13141a)],
        ),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white10),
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
                    style: TextStyle(fontSize: 12, color: Color(0xFFa1a1aa))),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: const Color(0xFF0284c7),
              borderRadius: BorderRadius.circular(8),
            ),
            child: const Text('Join Now',
                style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                    fontSize: 12)),
          ),
        ],
      ),
    );
  }

  Widget _top10Section() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              const Text.rich(
                TextSpan(
                  style: TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w900,
                      fontStyle: FontStyle.italic,
                      letterSpacing: 1),
                  children: [
                    TextSpan(
                      text: 'TOP ',
                      style: TextStyle(
                        color: Colors.transparent,
                        shadows: [Shadow(color: Color(0xFFf4b41a), blurRadius: 0)],
                      ),
                    ),
                    TextSpan(
                      text: '10',
                      style: TextStyle(color: Color(0xFFf4b41a)),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              const Text('MOST VIEWED',
                  style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFFa1a1aa),
                      letterSpacing: 1)),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Top10Carousel(series: _top10, onTap: _openSeries),
      ],
    );
  }

  Widget _pagination(int total) {
    final pages = total <= 5
        ? List.generate(total, (i) => i + 1)
        : [1, 2, 3, -1, total];

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        alignment: WrapAlignment.center,
        children: pages.map((p) {
          if (p == -1) {
            return const Padding(
              padding: EdgeInsets.symmetric(horizontal: 4),
              child: Text('...', style: TextStyle(color: Color(0xFFa1a1aa))),
            );
          }
          final active = p == _page;
          return GestureDetector(
            onTap: () => setState(() => _page = p),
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
                    color: active ? const Color(0xFFf4b41a) : Colors.white12),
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
        }).toList(),
      ),
    );
  }
}
