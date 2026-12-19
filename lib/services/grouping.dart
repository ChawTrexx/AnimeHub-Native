import '../models/video.dart';
import '../models/series.dart';

class Grouping {
  static final RegExp _engPatterns = RegExp(
    r'\beng(lish)?\s*dub(bed)?\b|\bdual\s*audio\b|\bmulti\s*audio\b|\[eng\s*dub\]|\[english\s*dub\]',
    caseSensitive: false,
  );

  static final RegExp _hindiPatterns = RegExp(
    r'\bhindi\s*dub(bed)?\b|\bhindi\s*audio\b|\bmulti\s*audio\b|\[hindi\s*dub\]',
    caseSensitive: false,
  );

  static final RegExp _dramaPatterns = RegExp(
    r'\bdrama\b|\bromance\b|\bromantic\b|\bslice\s*of\s*life\b|\bemotional\b|\btragedy\b|\bshoujo\b|\bteen\s*drama\b',
    caseSensitive: false,
  );

  static final RegExp _langBracketRe = RegExp(
    r'[\[\(]\s*(?:hindi|english|eng|hin|japanese|jpn|sub|subbed|dub|dubbed|dual\s*audio|multi\s*audio)(?:\s*(?:dub|dubbed|sub|subbed|audio))?\s*[\]\)]',
    caseSensitive: false,
  );

  static final RegExp _langDashRe = RegExp(
    r'\s*[-–—]\s*(?:hindi|english|eng|dual\s*audio|multi\s*audio)(?:\s*(?:dub|dubbed|sub|subbed|audio))?\s*$',
    caseSensitive: false,
  );

  static final RegExp _langTrailRe = RegExp(
    r'\s+(?:hindi|english|eng|dual\s*audio|multi\s*audio)(?:\s*(?:dub|dubbed|sub|subbed|audio))?\s*$',
    caseSensitive: false,
  );

  static String stripLanguageTags(String raw) {
    return raw
        .replaceAll(_langBracketRe, ' ')
        .replaceAll(_langDashRe, ' ')
        .replaceAll(_langTrailRe, ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  static String getBaseTitle(Video v) {
    return stripLanguageTags(v.seriesTitle);
  }

  static String makeGroupKey(String raw) {
    final base = stripLanguageTags(raw);
    return (base.isEmpty ? raw : base)
        .toLowerCase()
        .replaceAllMapped(
          RegExp(r'\bseason\s*0+(\d+)\b'),
          (m) => 'season ${m.group(1)}',
        )
        .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
        .trim();
  }

  /// Web watch.js jaisa language detection
  static String detectLanguage(Video v) {
    final explicit = (v.language ?? '').toLowerCase().trim();
    if (explicit.isNotEmpty) {
      if (RegExp(r'hindi|hin\b|हिंदी').hasMatch(explicit)) return 'hindi';
      if (RegExp(r'english|eng\b').hasMatch(explicit)) return 'english';
      if (RegExp(r'sub\b|subbed').hasMatch(explicit)) return 'sub';
      return explicit;
    }

    final src = v.seriesTitle.toLowerCase();
    if (RegExp(r'[\[\(]\s*(?:hindi|hin)\b').hasMatch(src)) return 'hindi';
    if (RegExp(r'[\[\(]\s*(?:english|eng)\b').hasMatch(src)) return 'english';
    if (RegExp(r'[\[\(]\s*(?:subbed|sub)\b').hasMatch(src)) return 'sub';

    if (RegExp(r'(?:\s+[-–—]\s*|\s+)(?:hindi|hin)(?:\s*(?:dub|sub|subbed|dubbed))?\s*$')
        .hasMatch(src)) return 'hindi';
    if (RegExp(r'(?:\s+[-–—]\s*|\s+)(?:english|eng)(?:\s*(?:dub|sub|subbed|dubbed))?\s*$')
        .hasMatch(src)) return 'english';
    if (RegExp(r'(?:\s+[-–—]\s*|\s+)(?:subbed|sub)\s*$').hasMatch(src))
      return 'sub';

    return 'default';
  }

  static List<Series> groupVideos(List<Video> videos) {
    final Map<String, List<Video>> groups = {};

    for (final v in videos) {
      final raw = v.seriesTitle;
      final key = makeGroupKey(raw);
      groups.putIfAbsent(key, () => []).add(v);
    }

    final result = <Series>[];

    groups.forEach((key, eps) {
      final sortedEps = [...eps]..sort((a, b) {
          final da = a.episodeNumber ?? 999999;
          final db = b.episodeNumber ?? 999999;
          if (da != db) return da.compareTo(db);
          return (b.createdAt?.millisecondsSinceEpoch ?? 0)
              .compareTo(a.createdAt?.millisecondsSinceEpoch ?? 0);
        });

      final rawTitles = eps.map((e) => e.seriesTitle).toSet().toList();
      final base = stripLanguageTags(rawTitles.first);

      int totalViews = 0;
      DateTime? latest;
      DateTime? oldest;
      for (final e in eps) {
        totalViews += e.views;
        if (e.createdAt != null) {
          if (latest == null || e.createdAt!.isAfter(latest)) latest = e.createdAt;
          if (oldest == null || e.createdAt!.isBefore(oldest)) oldest = e.createdAt;
        }
      }

      final series = Series(
        groupKey: key,
        seriesTitle: base,
        baseTitle: base,
        rawTitles: rawTitles,
        episodes: sortedEps,
        totalViews: totalViews,
        latestDate: latest,
        oldestDate: oldest,
      );

      final hay = _buildHaystack(series).toLowerCase();
      final isEng = _engPatterns.hasMatch(hay);
      final isHindi = _hindiPatterns.hasMatch(hay);

      if (isEng && isHindi) {
        series.dubLang = 'both';
        series.dubLabel = '[Multi Audio]';
      } else if (isEng) {
        series.dubLang = 'eng';
        series.dubLabel = '[Eng Dub]';
      } else if (isHindi) {
        series.dubLang = 'hindi';
        series.dubLabel = '[Hindi Dub]';
      }

      final origin = _detectOrigin(hay);
      if (origin == 'korean') {
        series.dramaOrigin = 'korean';
        series.dramaLabel = '[K-Drama]';
      } else if (origin == 'chinese') {
        series.dramaOrigin = 'chinese';
        series.dramaLabel = '[C-Drama]';
      }

      if (origin != null || _dramaPatterns.hasMatch(hay)) {
        series.genres = ['drama'];
      }

      result.add(series);
    });

    return result;
  }

  static String _buildHaystack(Series s) {
    final titles = s.rawTitles.join(' ');
    final eps = s.episodes
        .map((e) => '${e.title} ${e.description ?? ''} ${e.language ?? ''}')
        .join(' ');
    return '$titles $eps';
  }

  static String? _detectOrigin(String hay) {
    int korean = 0, chinese = 0;

    if (RegExp(r'\bkdrama\b|\bk[\s-]?drama\b').hasMatch(hay)) korean += 3;
    if (RegExp(r'\bcdrama\b|\bc[\s-]?drama\b').hasMatch(hay)) chinese += 3;

    if (RegExp(r'\bkorean\b').hasMatch(hay) &&
        RegExp(r'\bdrama\b').hasMatch(hay)) korean += 2;
    if (RegExp(r'\bchinese\b').hasMatch(hay) &&
        RegExp(r'\bdrama\b').hasMatch(hay)) chinese += 2;

    if (RegExp(r'\b(kbs|sbs|mbc|tvn|jtbc|ocn|ena|mbn|chosun)\b').hasMatch(hay))
      korean += 2;
    if (RegExp(r'\b(cctv|iqiyi|youku|tencent|wetv|mango\s*tv|bilibili)\b')
        .hasMatch(hay)) chinese += 2;

    if (korean == 0 && chinese == 0) return null;
    if (korean > chinese) return 'korean';
    if (chinese > korean) return 'chinese';
    return null;
  }
}
