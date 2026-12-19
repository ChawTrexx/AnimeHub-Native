import 'package:flutter/material.dart';
import '../models/video.dart';
import '../services/api.dart';
import '../services/grouping.dart';
import '../widgets/video_player_view.dart';

class WatchScreen extends StatefulWidget {
  final int videoId;
  const WatchScreen({super.key, required this.videoId});

  @override
  State<WatchScreen> createState() => _WatchScreenState();
}

class _WatchScreenState extends State<WatchScreen> {
  Video? _current;
  List<Video> _allLanguageEpisodes = [];
  List<Video> _visibleEpisodes = [];
  String? _selectedLang;
  List<String> _availableLangs = [];
  bool _loading = true;
  bool _showEpisodeNames = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final current = await Api.fetchVideoById(widget.videoId);
      if (current == null) {
        setState(() => _loading = false);
        return;
      }

      final all = await Api.fetchAllVideos();
      final baseKey = Grouping.makeGroupKey(current.seriesTitle);
      final matching = all
          .where((v) => Grouping.makeGroupKey(v.seriesTitle) == baseKey)
          .toList();

      // Group by language
      final Map<String, List<Video>> byLang = {};
      for (final v in matching) {
        final lang = _detectLang(v);
        byLang.putIfAbsent(lang, () => []).add(v);
      }

      final langs = byLang.keys.toList()..sort();

      // Find which lang current belongs to
      String? currentLang;
      for (final entry in byLang.entries) {
        if (entry.value.any((v) => v.id == current.id)) {
          currentLang = entry.key;
          break;
        }
      }

      if (!mounted) return;
      setState(() {
        _current = current;
        _allLanguageEpisodes = matching;
        _availableLangs = langs;
        _selectedLang = currentLang ?? (langs.isNotEmpty ? langs.first : null);
        _visibleEpisodes = _sortEpisodes(byLang[_selectedLang] ?? matching);
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  String _detectLang(Video v) {
    final explicit = (v.language ?? '').toLowerCase();
    if (explicit.contains('hindi')) return 'hindi';
    if (explicit.contains('english') || explicit.contains('eng')) return 'english';
    if (explicit.contains('sub')) return 'sub';

    final s = (v.seriesTitle).toLowerCase();
    if (RegExp(r'[\[\(]\s*(hindi|hin)').hasMatch(s)) return 'hindi';
    if (RegExp(r'[\[\(]\s*(english|eng)').hasMatch(s)) return 'english';
    if (RegExp(r'[\[\(]\s*sub').hasMatch(s)) return 'sub';
    return 'default';
  }

  List<Video> _sortEpisodes(List<Video> list) {
    final sorted = [...list]..sort((a, b) {
        final da = a.episodeNumber ?? 999999;
        final db = b.episodeNumber ?? 999999;
        return da.compareTo(db);
      });
    return sorted;
  }

  String _langLabel(String lang) {
    switch (lang) {
      case 'hindi':
        return 'Hindi Dub';
      case 'english':
        return 'English Dub';
      case 'sub':
        return 'Subbed';
      case 'default':
        return 'Default';
      default:
        return lang;
    }
  }

  String _langShort(String lang) {
    switch (lang) {
      case 'hindi':
        return 'Hindi';
      case 'english':
        return 'Eng';
      case 'sub':
        return 'Sub';
      default:
        return lang.toUpperCase();
    }
  }

  void _changeLang(String lang) {
    final matching = _allLanguageEpisodes
        .where((v) => _detectLang(v) == lang)
        .toList();
    final sorted = _sortEpisodes(matching);
    if (sorted.isEmpty) return;

    // Try to keep same episode number
    final currentEp = _current?.episodeNumber;
    Video? target;
    if (currentEp != null) {
      target = sorted.cast<Video?>().firstWhere(
            (v) => v?.episodeNumber == currentEp,
            orElse: () => null,
          );
    }
    target ??= sorted.first;

    setState(() {
      _selectedLang = lang;
      _current = target;
      _visibleEpisodes = sorted;
    });
  }

  void _playEpisode(Video v) {
    setState(() => _current = v);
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

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(
        backgroundColor: Color(0xFF0c0f16),
        body: Center(
            child: CircularProgressIndicator(color: Color(0xFFf4b41a))),
      );
    }

    if (_current == null) {
      return Scaffold(
        backgroundColor: const Color(0xFF0c0f16),
        appBar: AppBar(backgroundColor: const Color(0xF209090b)),
        body: const Center(
          child: Text('Episode not found',
              style: TextStyle(color: Colors.white)),
        ),
      );
    }

    return Scaffold(
      backgroundColor: const Color(0xFF0c0f16),
      appBar: AppBar(
        backgroundColor: const Color(0xF209090b),
        elevation: 0,
        title: const Text.rich(
          TextSpan(
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900),
            children: [
              TextSpan(text: 'Anime', style: TextStyle(color: Colors.white)),
              TextSpan(text: 'Hub', style: TextStyle(color: Color(0xFFf4b41a))),
            ],
          ),
        ),
      ),
      body: ListView(
        children: [
          // Player
          AspectRatio(
            aspectRatio: 16 / 9,
            child: Container(
              color: Colors.black,
              child: _current!.videoUrl != null &&
                      _current!.videoUrl!.isNotEmpty
                  ? VideoPlayerView(
                      key: ValueKey(_current!.id),
                      url: _current!.videoUrl!,
                      onEnded: _nextEpisode,
                    )
                  : const Center(
                      child: Text('No video URL available',
                          style: TextStyle(color: Colors.white70)),
                    ),
            ),
          ),

          // Header
          Container(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            decoration: const BoxDecoration(
              color: Color(0xFF141923),
              border: Border(bottom: BorderSide(color: Colors.white10)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 6,
                      height: 6,
                      decoration: const BoxDecoration(
                        color: Color(0xFFf4b41a),
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                    const Text('NOW STREAMING',
                        style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFFf4b41a),
                            letterSpacing: 1.5)),
                    const Spacer(),
                    if (_current!.episodeNumber != null)
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: const Color(0x26f4b41a),
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(color: const Color(0x59f4b41a)),
                        ),
                        child: Text(
                          'EP ${_current!.episodeNumber}',
                          style: const TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFFf4b41a),
                              letterSpacing: 1),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  _current!.seriesTitle,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFFe4e4e7),
                  ),
                ),
              ],
            ),
          ),

          // Prev/Next
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: Row(
              children: [
                Expanded(
                  child: _navBtn(
                    label: '‹ Previous',
                    onTap: _currentIndex > 0 ? _prevEpisode : null,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _navBtn(
                    label: 'Next ›',
                    onTap: _currentIndex >= 0 &&
                            _currentIndex < _visibleEpisodes.length - 1
                        ? _nextEpisode
                        : null,
                  ),
                ),
              ],
            ),
          ),

          // Episodes Section
          Container(
            margin: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF141923), Color(0xFF10131a)],
              ),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Colors.white10),
            ),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.all(14),
                  child: Row(
                    children: [
                      Container(
                        width: 4,
                        height: 16,
                        decoration: BoxDecoration(
                          color: const Color(0xFFf4b41a),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                      const SizedBox(width: 8),
                      const Text('Episodes',
                          style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              color: Colors.white)),
                      const SizedBox(width: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: Colors.white10,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          '${_visibleEpisodes.length} aired',
                          style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: Colors.white70),
                        ),
                      ),
                      const Spacer(),
                      GestureDetector(
                        onTap: () => setState(
                            () => _showEpisodeNames = !_showEpisodeNames),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(
                            color: const Color(0xFF1c2230),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: Colors.white12),
                          ),
                          child: Text(
                            _showEpisodeNames ? 'Grid' : 'Names',
                            style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: Colors.white),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1, color: Colors.white10),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: _showEpisodeNames
                      ? Column(
                          children: _visibleEpisodes
                              .map((ep) => _episodeNameRow(ep))
                              .toList(),
                        )
                      : Wrap(
                          spacing: 10,
                          runSpacing: 10,
                          children: _visibleEpisodes
                              .map((ep) => _episodeGridButton(ep))
                              .toList(),
                        ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _navBtn({required String label, VoidCallback? onTap}) {
    final disabled = onTap == null;
    return Opacity(
      opacity: disabled ? 0.35 : 1,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFF1c2230), Color(0xFF141923)],
            ),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.white12),
          ),
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: Colors.white,
            ),
          ),
        ),
      ),
    );
  }

  Widget _episodeGridButton(Video ep) {
    final active = ep.id == _current?.id;
    return GestureDetector(
      onTap: () => _playEpisode(ep),
      child: Container(
        constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: active ? const Color(0xFFf4b41a) : const Color(0xFF1c2230),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: active ? const Color(0xFFf4b41a) : Colors.white12,
          ),
        ),
        child: Text(
          '${ep.episodeNumber ?? "-"}',
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w800,
            color: active ? const Color(0xFF0c0f16) : Colors.white,
          ),
        ),
      ),
    );
  }

  Widget _episodeNameRow(Video ep) {
    final active = ep.id == _current?.id;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: GestureDetector(
        onTap: () => _playEpisode(ep),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: active
                ? const Color(0x26f4b41a)
                : const Color(0xFF1c2230),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: active ? const Color(0x8Cf4b41a) : Colors.white12,
            ),
          ),
          child: Row(
            children: [
              Text(
                'EP ${ep.episodeNumber ?? "-"}',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color:
                      active ? const Color(0xFFf4b41a) : Colors.white70,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  ep.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: active ? Colors.white : Colors.white70,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
