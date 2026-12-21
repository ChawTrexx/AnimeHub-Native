import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:floating/floating.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:video_player/video_player.dart';
import 'package:webview_flutter/webview_flutter.dart';
import '../models/video.dart';
import '../services/api.dart';
import '../services/grouping.dart';
import '../services/mini_player_manager.dart';
import '../services/watchlist_service.dart';
import '../widgets/fast_thumb.dart';
import '../widgets/video_player_view.dart';

class WatchScreen extends StatefulWidget {
  final int videoId;
  final VideoPlayerController? presetController;
  final WebViewController? presetWebController;
  final Video? presetVideo;

  const WatchScreen({
    super.key,
    required this.videoId,
    this.presetController,
    this.presetWebController,
    this.presetVideo,
  });

  @override
  State<WatchScreen> createState() => _WatchScreenState();
}

class _RecSeries {
  final String name;
  final List<Video> episodes;
  final int totalViews;

  _RecSeries(this.name, this.episodes, this.totalViews);

  Video get firstEpisode {
    for (final e in episodes) {
      if ((e.episodeNumber ?? 0) == 1) return e;
    }
    return episodes.first;
  }

  Video get secondEpisode {
    for (final e in episodes) {
      if ((e.episodeNumber ?? 0) == 2) return e;
    }
    return episodes.length > 1 ? episodes[1] : episodes.first;
  }
}

class _WatchScreenState extends State<WatchScreen> {
  final GlobalKey<VideoPlayerViewState> _playerKey =
      GlobalKey<VideoPlayerViewState>();

  late int _currentVideoId = widget.videoId;
  Video? _current;
  VideoPlayerController? _pendingPresetController;
  WebViewController? _pendingPresetWebController;

  List<Video> _allSeriesEpisodes = [];
  Map<String, List<Video>> _languageGroups = {};
  List<String> _availableLangs = [];
  String? _selectedLang;
  List<Video> _visibleEpisodes = [];
  int _viewsCount = 0;

  bool _loading = true;
  bool _showEpisodeNames = false;
  bool _mobileMenuOpen = false;
  bool _commentsOpen = false;
  bool _commentsLoaded = false;
  bool _commentsLoading = false;
  List<Map<String, dynamic>> _comments = [];
  final TextEditingController _commentController = TextEditingController();
  String _userName = 'Guest';

  List<_RecSeries> _recommended = [];
  bool _recommendedLoading = true;

  double _playerAR = 16 / 9;

  bool _isPip = false;
  StreamSubscription<PiPStatus>? _pipSub;

  @override
  void initState() {
    super.initState();
    _pendingPresetController = widget.presetController;
    _pendingPresetWebController = widget.presetWebController;

    if (widget.presetVideo != null) {
      _current = widget.presetVideo;
      _currentVideoId = widget.presetVideo!.id;
      _viewsCount = widget.presetVideo!.views;
      _loading = false;
    } else if (MiniPlayerManager.instance.isActive) {
      // ✅ अलग वीडियो चालू -> पुराना PiP बंद
      MiniPlayerManager.instance.close();
    }

    _initUserName();
    _load();

    _pipSub = Floating().pipStatusStream.listen((status) {
      final pip = status == PiPStatus.enabled;
      if (mounted && pip != _isPip) {
        setState(() => _isPip = pip);
      }
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _pendingPresetController != null) {
        _pendingPresetController = null;
      }
      if (mounted && _pendingPresetWebController != null) {
        _pendingPresetWebController = null;
      }
    });
  }

  @override
  void dispose() {
    _pipSub?.cancel();
    _commentController.dispose();
    if (_pendingPresetController != null) {
      try {
        _pendingPresetController!.pause();
        _pendingPresetController!.dispose();
      } catch (_) {}
      _pendingPresetController = null;
    }
    if (_pendingPresetWebController != null) {
      try {
        _pendingPresetWebController!.loadRequest(Uri.parse('about:blank'));
      } catch (_) {}
      _pendingPresetWebController = null;
    }
    super.dispose();
  }

  Future<void> _initUserName() async {
    final prefs = await SharedPreferences.getInstance();
    var name = prefs.getString('userName');
    if (name == null || name.trim().isEmpty) {
      name = 'User${1000 + Random().nextInt(9000)}';
      await prefs.setString('userName', name);
    }
    if (mounted) setState(() => _userName = name!);
  }

  int _sortEpisodes(Video a, Video b) {
    final da = a.episodeNumber ?? 999999;
    final db = b.episodeNumber ?? 999999;
    if (da != db) return da.compareTo(db);
    return (a.createdAt?.millisecondsSinceEpoch ?? 0)
        .compareTo(b.createdAt?.millisecondsSinceEpoch ?? 0);
  }

  List<Video> _sorted(List<Video> list) => [...list]..sort(_sortEpisodes);

  List<Video> _buildVisibleEpisodes(String? lang) {
    final selected = lang ?? _selectedLang ?? 'default';
    final Map<int, Video> byEp = {};

    for (final v in _languageGroups[selected] ?? const <Video>[]) {
      final ep = v.episodeNumber ?? 0;
      if (ep > 0) byEp[ep] = v;
    }

    if (selected != 'default') {
      for (final v in _languageGroups['default'] ?? const <Video>[]) {
        final ep = v.episodeNumber ?? 0;
        if (ep > 0 && !byEp.containsKey(ep)) {
          byEp[ep] = v;
        }
      }
    }

    for (final v in _allSeriesEpisodes) {
      final ep = v.episodeNumber ?? 0;
      if (ep > 0 && !byEp.containsKey(ep)) {
        byEp[ep] = v;
      }
    }

    final cur = _current;
    if (cur != null && (cur.episodeNumber == null || cur.episodeNumber! <= 0)) {
      byEp[0] = cur;
    }

    if (byEp.isEmpty) {
      final Map<int, Video> byId = {};
      for (final v in _allSeriesEpisodes) {
        byId[v.id] = v;
      }
      return _sorted(byId.values.toList());
    }

    final entries = byEp.entries.toList()
      ..sort((a, b) => a.key.compareTo(b.key));
    final result = entries.map((e) => e.value).toList();

    if (cur != null) {
      final idx = result.indexWhere((e) => e.id == cur.id);
      if (idx == -1) {
        final epIdx =
            result.indexWhere((e) => e.episodeNumber == cur.episodeNumber);
        if (epIdx != -1) {
          result[epIdx] = cur;
        } else {
          result.add(cur);
          result.sort(_sortEpisodes);
        }
      }
    }

    return result;
  }

  Future<void> _load() async {
    try {
      final results = await Future.wait([
        if (_current == null)
          Api.fetchVideoById(_currentVideoId)
        else
          Future<Video?>.value(_current),
        Api.fetchAllEpisodesPool(),
      ]);

      final current = results[0] as Video?;
      final pool = results[1] as List<Video>;

      if (current == null) {
        if (mounted) setState(() => _loading = false);
        return;
      }

      await WatchlistService.saveWatchedToLocal(current);
      if (widget.presetVideo == null) {
        Api.incrementViews(current.id);
      }

      final currentKey = Grouping.makeGroupKey(current.seriesTitle);

      List<Video> episodes = pool
          .where((v) => Grouping.makeGroupKey(v.seriesTitle) == currentKey)
          .toList();

      if (episodes.isEmpty) {
        final baseTitle = Grouping.getBaseTitle(current);
        episodes = await Api.fetchEpisodesByBaseTitle(baseTitle);
      }

      if (episodes.isEmpty) episodes = [current];

      if (!episodes.any((e) => e.id == current.id)) {
        episodes.add(current);
      }

      episodes.sort(_sortEpisodes);

      final groups = <String, List<Video>>{};
      for (final v in episodes) {
        final lang = Grouping.detectLanguage(v);
        groups.putIfAbsent(lang, () => []).add(v);
      }
      groups.forEach((k, list) => list.sort(_sortEpisodes));

      final explicitLangs = groups.keys
          .where((k) => k != 'default' && (groups[k]?.isNotEmpty ?? false))
          .toList()
        ..sort();

      final currentLang = Grouping.detectLanguage(current);
      String selected;
      if (groups.containsKey(currentLang) && currentLang != 'default') {
        selected = currentLang;
      } else if (groups.containsKey('default')) {
        selected = 'default';
      } else {
        selected = groups.keys.isNotEmpty ? groups.keys.first : 'default';
      }

      _allSeriesEpisodes = episodes;
      _languageGroups = groups;
      _selectedLang = selected;

      if (!mounted) return;
      setState(() {
        _current = current;
        _viewsCount = current.views + (widget.presetVideo == null ? 1 : 0);
        _availableLangs = explicitLangs;
        _visibleEpisodes = _buildVisibleEpisodes(selected);
        _loading = false;
      });

      _loadCommentsBackground();
      Future.delayed(const Duration(milliseconds: 400), _loadRecommended);
    } catch (e) {
      debugPrint('Watch load error: $e');
      if (mounted) setState(() => _loading = false);
    }
  }

  void _changeLang(String lang) {
    if (lang == _selectedLang) return;
    final group = _sorted(_languageGroups[lang] ?? []);
    if (group.isEmpty) return;

    final curEpNum = _current?.episodeNumber ?? 1;
    Video? target;
    for (final e in group) {
      if ((e.episodeNumber ?? 0) == curEpNum) {
        target = e;
        break;
      }
    }
    target ??= group.first;

    _playEpisode(target, newLang: lang, keepLangSelection: true);
  }

  void _playEpisode(
    Video v, {
    String? newLang,
    bool keepLangSelection = false,
  }) {
    WatchlistService.saveWatchedToLocal(v);
    Api.incrementViews(v.id);

    final langToUse =
        keepLangSelection ? (newLang ?? _selectedLang) : (newLang ?? _selectedLang);

    setState(() {
      _current = v;
      _currentVideoId = v.id;
      _viewsCount = v.views + 1;
      if (newLang != null) _selectedLang = newLang;
      if (langToUse != null) _selectedLang = langToUse;
      _visibleEpisodes = _buildVisibleEpisodes(_selectedLang);
      _comments = [];
      _commentsLoaded = false;
      _commentsOpen = false;
    });
    _loadCommentsBackground();
  }

  int get _currentIndex {
    if (_current == null) return -1;
    return _visibleEpisodes.indexWhere((e) => e.id == _current!.id);
  }

  void _prevEpisode() {
    final i = _currentIndex;
    if (i > 0) _playEpisode(_visibleEpisodes[i - 1]);
  }

  void _nextEpisode() {
    final i = _currentIndex;
    if (i >= 0 && i < _visibleEpisodes.length - 1) {
      _playEpisode(_visibleEpisodes[i + 1]);
    }
  }

  Future<void> _loadCommentsBackground() async {
    if (_commentsLoaded || _commentsLoading) return;
    _commentsLoading = true;
    final id = _current?.id;
    if (id == null) {
      _commentsLoading = false;
      return;
    }
    final list = await Api.fetchComments(id);
    if (!mounted) return;
    if (_current?.id == id) {
      setState(() {
        _comments = list;
        _commentsLoaded = true;
        _commentsLoading = false;
      });
    } else {
      _commentsLoading = false;
    }
  }

  Future<void> _reloadComments() async {
    final id = _current?.id;
    if (id == null) return;
    setState(() => _commentsLoading = true);
    final list = await Api.fetchComments(id);
    if (!mounted) return;
    setState(() {
      _comments = list;
      _commentsLoading = false;
      _commentsLoaded = true;
    });
  }

  Future<void> _postComment() async {
    final text = _commentController.text.trim();
    final id = _current?.id;
    if (text.isEmpty || id == null) return;
    final ok = await Api.postComment(id, _userName, text);
    if (!mounted) return;
    if (ok) {
      _commentController.clear();
      await _reloadComments();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Error posting comment!')),
      );
    }
  }

  Future<void> _loadRecommended() async {
    if (!mounted) return;
    final data = await Api.fetchRecommendedVideos();
    final currentBase = _current != null
        ? Grouping.getBaseTitle(_current!).toLowerCase()
        : '';

    final groups = <String, List<Video>>{};
    for (final v in data) {
      final base = Grouping.getBaseTitle(v);
      if (base.isEmpty) continue;
      if (currentBase.isNotEmpty && base.toLowerCase() == currentBase) continue;
      groups.putIfAbsent(base, () => []).add(v);
    }

    final list = groups.entries.map((e) {
      final eps = _sorted(e.value);
      final views = eps.fold<int>(0, (s, v) => s + v.views);
      return _RecSeries(e.key, eps, views);
    }).toList()
      ..sort((a, b) => b.totalViews.compareTo(a.totalViews));

    if (!mounted) return;
    setState(() {
      _recommended = list.take(10).toList();
      _recommendedLoading = false;
    });
  }

  Future<void> _editName() async {
    final ctrl = TextEditingController(text: _userName);
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF141923),
        title: const Text('Display Name', style: TextStyle(fontSize: 16)),
        content: TextField(
          controller: ctrl,
          maxLength: 24,
          style: const TextStyle(color: Colors.white),
          decoration: const InputDecoration(
            hintText: 'Enter your name',
            hintStyle: TextStyle(color: Color(0xFF71717a)),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (result != null && result.isNotEmpty) {
      final clean = result.length > 24 ? result.substring(0, 24) : result;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('userName', clean);
      if (mounted) setState(() => _userName = clean);
    }
  }

  Future<void> _shareLink() async {
    final title = _current?.seriesTitle ?? 'AnimeHub';
    final ep = _current?.episodeNumber ?? 1;
    try {
      await Share.share('Watch $title — Episode $ep on AnimeHub');
    } catch (_) {}
  }

  /// ✅ Back -> Mini PiP (Native + WebView dono)
  void _handleBackToHome() {
    final state = _playerKey.currentState;
    if (state != null && _current != null) {
      // 1. Native controller detach
      final c = state.detachControllerForMiniPip();
      if (c != null && c.value.isInitialized) {
        if (c.value.isPlaying) {
          MiniPlayerManager.instance.attach(
            controller: c,
            video: _current!,
            aspectRatio: _playerAR,
          );
        } else {
          try {
            c.dispose();
          } catch (_) {}
        }
        _pendingPresetController = null;
        _pendingPresetWebController = null;
        Navigator.of(context).pop();
        return;
      }

      // 2. WebView controller detach
      final wc = state.detachWebControllerForMiniPip();
      if (wc != null) {
        MiniPlayerManager.instance.attachWeb(
          controller: wc,
          video: _current!,
          aspectRatio: _playerAR,
        );
        _pendingPresetController = null;
        _pendingPresetWebController = null;
        Navigator.of(context).pop();
        return;
      }
    }

    // 3. Pending presets (agar player build se pehle back ho)
    final pc = _pendingPresetController;
    if (pc != null && pc.value.isInitialized && _current != null) {
      _pendingPresetController = null;
      if (pc.value.isPlaying) {
        MiniPlayerManager.instance.attach(
          controller: pc,
          video: _current!,
          aspectRatio: _playerAR,
        );
      } else {
        try {
          pc.dispose();
        } catch (_) {}
      }
    }

    final pwc = _pendingPresetWebController;
    if (pwc != null && _current != null) {
      _pendingPresetWebController = null;
      MiniPlayerManager.instance.attachWeb(
        controller: pwc,
        video: _current!,
        aspectRatio: _playerAR,
      );
    }

    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(
        backgroundColor: Color(0xFF0b0c10),
        body: Center(
          child: CircularProgressIndicator(color: Color(0xFFf5b041)),
        ),
      );
    }

    if (_current == null) {
      return Scaffold(
        backgroundColor: const Color(0xFF0b0c10),
        appBar: AppBar(backgroundColor: const Color(0xE60b0c10)),
        body: const Center(
          child: Text('Episode not found', style: TextStyle(color: Colors.white)),
        ),
      );
    }

    final epNum = _current!.episodeNumber ?? 1;
    final seriesName = _current!.seriesTitle.isNotEmpty
        ? _current!.seriesTitle
        : _current!.title;

    if (_isPip) {
      return Scaffold(
        backgroundColor: Colors.black,
        body: Center(
          child: VideoPlayerView(
            key: _playerKey,
            isPip: true,
            rawUrl: _current!.videoUrl ?? '',
            videoId: _current!.id,
            availableLangs: _availableLangs,
            selectedLang: _selectedLang,
            onSelectLang: _changeLang,
            onNext: _nextEpisode,
            onEnded: _nextEpisode,
            onAspectRatio: (ar) {
              if (mounted &&
                  ar.isFinite &&
                  ar >= 0.4 &&
                  ar <= 3.2 &&
                  (ar - _playerAR).abs() > 0.02) {
                setState(() => _playerAR = ar);
              }
            },
          ),
        ),
      );
    }

    return PopScope(
      canPop: false,
      onPopInvoked: (didPop) {
        if (didPop) return;
        _handleBackToHome();
      },
      child: Scaffold(
        backgroundColor: const Color(0xFF0b0c10),
        appBar: AppBar(
          backgroundColor: const Color(0xE60b0c10),
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          automaticallyImplyLeading: false,
          titleSpacing: 16,
          title: GestureDetector(
            onTap: _handleBackToHome,
            child: const Text.rich(
              TextSpan(
                style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w900,
                    letterSpacing: -0.4),
                children: [
                  TextSpan(text: 'Anime', style: TextStyle(color: Colors.white)),
                  TextSpan(
                      text: 'Hub', style: TextStyle(color: Color(0xFFf5b041))),
                ],
              ),
            ),
          ),
          actions: [
            IconButton(
              icon: const Icon(Icons.menu, color: Color(0xFFe4e4e7)),
              onPressed: () => setState(() => _mobileMenuOpen = !_mobileMenuOpen),
            ),
            const SizedBox(width: 6),
          ],
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(1),
            child: Container(height: 1, color: Colors.white.withOpacity(0.08)),
          ),
        ),
        body: Column(
          children: [
            if (_mobileMenuOpen) _buildMobileMenuBar(),
            Expanded(
              child: ListView(
                padding: EdgeInsets.zero,
                children: [
                  Container(
                    width: double.infinity,
                    decoration: const BoxDecoration(
                      color: Colors.black,
                      border: Border(
                        top: BorderSide(color: Color(0xFF3c3c3c), width: 2),
                        bottom: BorderSide(color: Color(0xFF3c3c3c), width: 2),
                      ),
                    ),
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final maxW = constraints.maxWidth;
                        final maxH = MediaQuery.of(context).size.height * 0.79;
                        final safeAR = (_playerAR.isFinite && _playerAR > 0.3)
                            ? _playerAR
                            : (16 / 9);

                        double targetH = maxW / safeAR;
                        if (targetH > maxH) targetH = maxH;

                        return SizedBox(
                          width: maxW,
                          height: targetH,
                          child: VideoPlayerView(
                            key: _playerKey,
                            isPip: false,
                            rawUrl: _current!.videoUrl ?? '',
                            videoId: _current!.id,
                            presetController:
                                (_current?.id == widget.presetVideo?.id)
                                    ? _pendingPresetController
                                    : null,
                            presetWebController:
                                (_current?.id == widget.presetVideo?.id)
                                    ? _pendingPresetWebController
                                    : null,
                            availableLangs: _availableLangs,
                            selectedLang: _selectedLang,
                            onSelectLang: _changeLang,
                            onNext: _nextEpisode,
                            onEnded: _nextEpisode,
                            onAspectRatio: (ar) {
                              if (mounted &&
                                  ar.isFinite &&
                                  ar >= 0.4 &&
                                  ar <= 3.2 &&
                                  (ar - _playerAR).abs() > 0.02) {
                                setState(() => _playerAR = ar);
                              }
                            },
                          ),
                        );
                      },
                    ),
                  ),

                  // Series Header
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
                    decoration: BoxDecoration(
                      color: const Color(0xFF13151b),
                      border: Border(
                        bottom:
                            BorderSide(color: Colors.white.withOpacity(0.08)),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 6,
                              height: 6,
                              decoration: BoxDecoration(
                                color: const Color(0xFFf5b041),
                                shape: BoxShape.circle,
                                boxShadow: [
                                  BoxShadow(
                                    color:
                                        const Color(0xFFf5b041).withOpacity(0.8),
                                    blurRadius: 8,
                                  )
                                ],
                              ),
                            ),
                            const SizedBox(width: 6),
                            const Expanded(
                              child: Text(
                                'NOW STREAMING',
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xE6f5b041),
                                  letterSpacing: 1.5,
                                ),
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: const Color(0x26f5b041),
                                borderRadius: BorderRadius.circular(4),
                                border:
                                    Border.all(color: const Color(0x59f5b041)),
                              ),
                              child: Text(
                                'EP $epNum',
                                style: const TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFFf5b041),
                                  letterSpacing: 1,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          seriesName,
                          style: const TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFFe4e4e7),
                            height: 1.25,
                          ),
                        ),
                      ],
                    ),
                  ),

                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
                    child: Row(
                      children: [
                        Expanded(
                          child: _prevNextBtn(
                            label: 'Previous',
                            icon: '‹',
                            iconLeft: true,
                            enabled: _currentIndex > 0,
                            onTap: _prevEpisode,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: _prevNextBtn(
                            label: 'Next',
                            icon: '›',
                            iconLeft: false,
                            enabled: _currentIndex >= 0 &&
                                _currentIndex < _visibleEpisodes.length - 1,
                            onTap: _nextEpisode,
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 8),
                  _buildEpisodesSection(),
                  const SizedBox(height: 12),
                  _buildCommentsSection(),
                  const SizedBox(height: 12),
                  _buildRecommendedSection(),
                  const SizedBox(height: 24),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMobileMenuBar() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF13151b), Color(0xF20b0c10)],
        ),
        border: Border(
          top: BorderSide(color: Colors.white.withOpacity(0.08)),
        ),
      ),
      child: Wrap(
        spacing: 10,
        runSpacing: 10,
        children: [
          _menuChip(
            icon: Icons.home_outlined,
            label: 'Home',
            onTap: _handleBackToHome,
          ),
          _menuChip(
            icon: Icons.group_outlined,
            label: 'Community',
            onTap: () => launchUrl(
              Uri.parse('https://t.me/animehub_next'),
              mode: LaunchMode.externalApplication,
            ),
          ),
          _menuChip(
            icon: Icons.share_outlined,
            label: 'Share Link',
            accent: true,
            onTap: _shareLink,
          ),
        ],
      ),
    );
  }

  Widget _menuChip({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    bool accent = false,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: accent ? const Color(0x26f5b041) : const Color(0xE61a1d26),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: accent
                ? const Color(0x59f5b041)
                : Colors.white.withOpacity(0.08),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: const Color(0xFFf5b041)),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color:
                    accent ? const Color(0xFFf5b041) : const Color(0xFFe4e4e7),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _prevNextBtn({
    required String label,
    required String icon,
    required bool iconLeft,
    required bool enabled,
    required VoidCallback onTap,
  }) {
    final content = [
      if (iconLeft)
        Container(
          width: 20,
          height: 20,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: const Color(0x26f5b041),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Text(icon,
              style: const TextStyle(
                  color: Color(0xFFf5b041),
                  fontWeight: FontWeight.w900,
                  fontSize: 14,
                  height: 1)),
        ),
      if (iconLeft) const SizedBox(width: 10),
      Text(
        label,
        style: const TextStyle(
          fontSize: 13.5,
          fontWeight: FontWeight.w700,
          color: Color(0xFFe4e4e7),
          letterSpacing: 0.3,
        ),
      ),
      if (!iconLeft) const SizedBox(width: 10),
      if (!iconLeft)
        Container(
          width: 20,
          height: 20,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: const Color(0x26f5b041),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Text(icon,
              style: const TextStyle(
                  color: Color(0xFFf5b041),
                  fontWeight: FontWeight.w900,
                  fontSize: 14,
                  height: 1)),
        ),
    ];

    return Opacity(
      opacity: enabled ? 1 : 0.35,
      child: GestureDetector(
        onTap: enabled ? onTap : null,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            gradient: const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xFF1a1d26), Color(0xFF13151b)],
            ),
            border: Border.all(color: Colors.white.withOpacity(0.09)),
            boxShadow: const [
              BoxShadow(
                  color: Colors.black38, blurRadius: 12, offset: Offset(0, 4))
            ],
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: content,
          ),
        ),
      ),
    );
  }

  Widget _buildEpisodesSection() {
    return Container(
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF13151b), Color(0xF213151b), Color(0xE60b0c10)],
        ),
        border: Border.all(color: Colors.white.withOpacity(0.08)),
        borderRadius: BorderRadius.circular(16),
        boxShadow: const [
          BoxShadow(
              color: Colors.black54, blurRadius: 24, offset: Offset(0, 8))
        ],
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.015),
              border: Border(
                bottom: BorderSide(color: Colors.white.withOpacity(0.07)),
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 6,
                  height: 16,
                  decoration: BoxDecoration(
                    color: const Color(0xFFf5b041),
                    borderRadius: BorderRadius.circular(99),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFFf5b041).withOpacity(0.5),
                        blurRadius: 8,
                      )
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                const Text(
                  'Episodes',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  height: 28,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(8),
                    gradient: const LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0xFF1a1d26), Color(0xFF13151b)],
                    ),
                    border: Border.all(color: Colors.white.withOpacity(0.08)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.visibility_outlined,
                          size: 14, color: Color(0xFFf5b041)),
                      const SizedBox(width: 5),
                      Text(
                        _fmtViews(_viewsCount),
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFFe5e7eb),
                        ),
                      ),
                    ],
                  ),
                ),
                const Spacer(),
                GestureDetector(
                  onTap: () =>
                      setState(() => _showEpisodeNames = !_showEpisodeNames),
                  child: Container(
                    height: 32,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(8),
                      gradient: const LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0xFF1a1d26), Color(0xFF13151b)],
                      ),
                      border: Border.all(color: Colors.white.withOpacity(0.09)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.grid_view_rounded,
                            size: 14, color: Color(0xFFf5b041)),
                        const SizedBox(width: 6),
                        Text(
                          _showEpisodeNames ? 'Numbers' : 'Names',
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFFe4e4e7),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: _showEpisodeNames
                ? Column(
                    children: _visibleEpisodes
                        .asMap()
                        .entries
                        .map((entry) => _episodeNameRow(entry.value, entry.key))
                        .toList(),
                  )
                : GridView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    padding: EdgeInsets.zero,
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 6,
                      crossAxisSpacing: 10,
                      mainAxisSpacing: 10,
                      childAspectRatio: 1,
                    ),
                    itemCount: _visibleEpisodes.length,
                    itemBuilder: (ctx, i) =>
                        _episodeGridButton(_visibleEpisodes[i], i),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _episodeGridButton(Video ep, int index) {
    final active = ep.id == _current?.id;
    final num = ep.episodeNumber ?? (index + 1);
    return GestureDetector(
      onTap: () {
        if (!active) _playEpisode(ep);
      },
      child: Container(
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: active ? const Color(0xFFf5b041) : const Color(0xFF1a1d26),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: active
                ? const Color(0xFFf5b041)
                : Colors.white.withOpacity(0.05),
          ),
          boxShadow: active
              ? [
                  BoxShadow(
                    color: const Color(0xFFf5b041).withOpacity(0.4),
                    blurRadius: 14,
                  )
                ]
              : null,
        ),
        child: Text(
          '$num',
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w800,
            color: active ? const Color(0xFF0a0a0a) : const Color(0xFFe4e4e7),
          ),
        ),
      ),
    );
  }

  Widget _episodeNameRow(Video ep, int index) {
    final active = ep.id == _current?.id;
    final num = ep.episodeNumber ?? (index + 1);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: GestureDetector(
        onTap: () {
          if (!active) _playEpisode(ep);
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: active ? const Color(0x26f5b041) : const Color(0xFF1a1d26),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: active
                  ? const Color(0x80f5b041)
                  : Colors.white.withOpacity(0.05),
            ),
          ),
          child: Row(
            children: [
              Text(
                '$num.',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w900,
                  color: active ? const Color(0xFFf5b041) : Colors.white70,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  ep.title.isNotEmpty ? ep.title : 'Episode $num',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                    color: active ? Colors.white : const Color(0xFFe4e4e7),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCommentsSection() {
    final epNum = _current?.episodeNumber ?? 1;
    return Container(
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF13151b), Color(0xF213151b), Color(0xE60b0c10)],
        ),
        border: Border.all(color: Colors.white.withOpacity(0.08)),
        borderRadius: BorderRadius.circular(16),
        boxShadow: const [
          BoxShadow(
              color: Colors.black54, blurRadius: 24, offset: Offset(0, 8))
        ],
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 6,
                height: 16,
                decoration: BoxDecoration(
                  color: const Color(0xFFf5b041),
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
              const SizedBox(width: 8),
              const Icon(Icons.chat_bubble_outline,
                  size: 16, color: Color(0xFFf5b041)),
              const SizedBox(width: 6),
              const Text(
                'Discussion',
                style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: Colors.white),
              ),
            ],
          ),
          const SizedBox(height: 12),
          GestureDetector(
            onTap: () {
              setState(() => _commentsOpen = !_commentsOpen);
              if (_commentsOpen && !_commentsLoaded) {
                _reloadComments();
              }
            },
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                gradient: const LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0xFF1a1d26), Color(0xFF13151b)],
                ),
                border: Border.all(color: Colors.white.withOpacity(0.08)),
                boxShadow: const [
                  BoxShadow(
                      color: Colors.black38,
                      blurRadius: 14,
                      offset: Offset(0, 4))
                ],
              ),
              child: Row(
                children: [
                  Container(
                    width: 24,
                    height: 24,
                    decoration: BoxDecoration(
                      color: const Color(0x1Af5b041),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0x40f5b041)),
                    ),
                    child: const Icon(Icons.chat_bubble_outline,
                        size: 13, color: Color(0xFFf5b041)),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Episode $epNum Comments',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFFf3f4f6),
                      ),
                    ),
                  ),
                  Container(
                    constraints:
                        const BoxConstraints(minWidth: 28, minHeight: 28),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: const Color(0x26f5b041),
                      borderRadius: BorderRadius.circular(99),
                      border: Border.all(color: const Color(0x59f5b041)),
                    ),
                    child: Text(
                      '${_comments.length}',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFFf5b041),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  AnimatedRotation(
                    turns: _commentsOpen ? 0.5 : 0,
                    duration: const Duration(milliseconds: 200),
                    child: const Icon(Icons.keyboard_arrow_down,
                        size: 18, color: Color(0xFF9ca3af)),
                  ),
                ],
              ),
            ),
          ),
          if (_commentsOpen) ...[
            const SizedBox(height: 12),
            Container(
              decoration: BoxDecoration(
                color: const Color(0xF213151b),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: Colors.white.withOpacity(0.08)),
              ),
              child: Column(
                children: [
                  TextField(
                    controller: _commentController,
                    maxLength: 500,
                    minLines: 3,
                    maxLines: 5,
                    style: const TextStyle(color: Colors.white, fontSize: 13.5),
                    decoration: const InputDecoration(
                      hintText: 'Share your thoughts on this episode...',
                      hintStyle: TextStyle(color: Color(0xFF6b7280)),
                      border: InputBorder.none,
                      counterText: '',
                      contentPadding: EdgeInsets.all(14),
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(
                      color: const Color(0xCC1a1d26),
                      border: Border(
                        top: BorderSide(color: Colors.white.withOpacity(0.07)),
                      ),
                    ),
                    child: Row(
                      children: [
                        const Text('Posting as',
                            style: TextStyle(
                                fontSize: 11, color: Color(0xFF9ca3af))),
                        const SizedBox(width: 6),
                        GestureDetector(
                          onTap: _editName,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: const Color(0x1Af5b041),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(color: const Color(0x40f5b041)),
                            ),
                            child: Text(
                              _userName,
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: Color(0xFFf5b041),
                              ),
                            ),
                          ),
                        ),
                        const Spacer(),
                        Text(
                          '${_commentController.text.length}/500',
                          style: const TextStyle(
                              fontSize: 11, color: Color(0xFF9ca3af)),
                        ),
                        const SizedBox(width: 12),
                        GestureDetector(
                          onTap: _postComment,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 16, vertical: 7),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(12),
                              gradient: const LinearGradient(colors: [
                                Color(0xFFf5b041),
                                Color(0xFFfbbf24),
                              ]),
                            ),
                            child: const Text(
                              'Post',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w900,
                                color: Colors.black,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Container(
              height: 260,
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0x661a1d26),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.white.withOpacity(0.06)),
              ),
              child: _commentsLoading
                  ? const Center(
                      child: CircularProgressIndicator(
                          color: Color(0xFFf5b041), strokeWidth: 2))
                  : _comments.isEmpty
                      ? const Center(
                          child: Text(
                            'No comments yet. Be the first to comment!',
                            style: TextStyle(
                                fontSize: 12, color: Color(0xFF6b7280)),
                          ),
                        )
                      : ListView.separated(
                          itemCount: _comments.length,
                          separatorBuilder: (_, __) => const SizedBox(height: 10),
                          itemBuilder: (ctx, i) {
                            final c = _comments[i];
                            return Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: const Color(0xE613151b),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                    color: Colors.white.withOpacity(0.08)),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${c['user_name'] ?? 'Guest'}',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: Color(0xFFf5b041),
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    '${c['content'] ?? ''}',
                                    style: const TextStyle(
                                      fontSize: 13,
                                      color: Color(0xFFe4e4e7),
                                      height: 1.45,
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildRecommendedSection() {
    return Container(
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xD913151b), Color(0xF20b0c10)],
        ),
        border: Border.all(color: Colors.white.withOpacity(0.08)),
        borderRadius: BorderRadius.circular(16),
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 6,
                height: 16,
                decoration: BoxDecoration(
                  color: const Color(0xFFf5b041),
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'More Like This',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: const Color(0x1Af5b041),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0x40f5b041)),
                ),
                child: const Text(
                  'Top 10 Most Watched →',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFFf5b041),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 280,
            child: _recommendedLoading
                ? ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: 4,
                    separatorBuilder: (_, __) => const SizedBox(width: 12),
                    itemBuilder: (_, __) => Container(
                      width: 155,
                      decoration: BoxDecoration(
                        color: const Color(0xFF1a1d26),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: Colors.white10),
                      ),
                    ),
                  )
                : _recommended.isEmpty
                    ? const Center(
                        child: Text('No recommendations yet.',
                            style: TextStyle(
                                fontSize: 12, color: Color(0xFF9ca3af))),
                      )
                    : ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: _recommended.length,
                        separatorBuilder: (_, __) => const SizedBox(width: 12),
                        itemBuilder: (ctx, i) =>
                            _recommendedCard(_recommended[i], i + 1),
                      ),
          ),
        ],
      ),
    );
  }

  Widget _recommendedCard(_RecSeries s, int rank) {
    final thumb = s.secondEpisode.thumbnail ?? s.firstEpisode.thumbnail ?? '';
    return GestureDetector(
      onTap: () {
        MiniPlayerManager.instance.close();
        Navigator.of(context).pushReplacement(MaterialPageRoute(
          builder: (_) => WatchScreen(videoId: s.firstEpisode.id),
        ));
      },
      child: SizedBox(
        width: 155,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AspectRatio(
              aspectRatio: 2 / 3,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    FastThumb(
                      url: thumb,
                      memCacheWidth: 280,
                      freezeGif: true,
                    ),
                    Positioned(
                      top: 8,
                      left: 8,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(
                          color: Colors.black.withOpacity(0.8),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: const Color(0x66f5b041)),
                        ),
                        child: Text(
                          '#$rank',
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFFf5b041),
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      top: 8,
                      right: 8,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(
                          color: Colors.black.withOpacity(0.8),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: const Text(
                          'TV',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      bottom: 8,
                      right: 8,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(
                          color: const Color(0xE6022c22),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: const Color(0x666ee7b7)),
                        ),
                        child: Text(
                          'EP ${s.episodes.length}',
                          style: const TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF6ee7b7),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              s.name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: Colors.white,
                height: 1.25,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '${s.episodes.length} ep · ${_fmtViews(s.totalViews)} views',
              style: const TextStyle(fontSize: 11, color: Color(0xFF9ca3af)),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                _tag('Popular'),
                const SizedBox(width: 6),
                _tag('Series'),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _tag(String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: const Color(0xFF13151b),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: Colors.white.withOpacity(0.1)),
      ),
      child: Text(
        text,
        style: const TextStyle(fontSize: 10, color: Color(0xFF9ca3af)),
      ),
    );
  }

  String _fmtViews(int v) {
    if (v >= 1000000) return '${(v / 1000000).toStringAsFixed(1)}M';
    if (v >= 1000) return '${(v / 1000).toStringAsFixed(1)}K';
    return '$v';
  }
}
