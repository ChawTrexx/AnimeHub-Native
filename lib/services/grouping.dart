import '../models/video.dart';
import '../models/series.dart';

class Grouping {
  static final RegExp _engPatterns = RegExp(
    r'\beng(lish)?\s*dub(bed)?\b|\beng\.?\s*dub\b|\bdual\s*audio\b|\bmulti\s*audio\b|\[eng\s*dub\]|\[english\s*dub\]|\[eng\s*dubbed\]',
    caseSensitive: false,
  );

  static final RegExp _hindiPatterns = RegExp(
    r'\bhindi\s*dub(bed)?\b|\bhindi\s*audio\b|\bmulti\s*audio\b|\[hindi\s*dub\]|\[hindi\s*dubbed\]',
    caseSensitive: false,
  );

  static final RegExp _dramaPatterns = RegExp(
    r'\bdrama\b|\bromance\b|\bromantic\b|\bslice\s*of\s*life\b|\bemotional\b|\btragedy\b|\bheartbreak\b|\blove\s*story\b|\bshoujo\b|\bteen\s*drama\b|\bsad\s*story\b',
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
    final raw = v.seriesTitle.trim();
    return stripLanguageTags(raw);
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
    if (RegExp(r'(?:\s+[-–—]\s*|\s+)(?:hindi|hin)(?:\s*(?:dub|sub|subbed|dubbed))?\s*$').hasMatch(src)) {
      return 'hindi';
    }
    if (RegExp(r'(?:\s+[-–—]\s*|\s+)(?:english|eng)(?:\s*(?:dub|sub|subbed|dubbed))?\s*$').hasMatch(src)) {
      return 'english';
    }
    if (RegExp(r'(?:\s+[-–—]\s*|\s+)(?:subbed|sub)\s*$').hasMatch(src)) return 'sub';
    return 'default';
  }

  static String languageLabel(String lang) {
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
        return lang.isEmpty ? '' : '${lang[0].toUpperCase()}${lang.substring(1)}';
    }
  }

  static String languageShort(String lang) {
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

  static String dubLabelText(String? lang) {
    if (lang == 'both') return '[Multi Audio]';
    if (lang == 'eng') return '[Eng Dub]';
    if (lang == 'hindi') return '[Hindi Dub]';
    return '';
  }

  static String dramaLabelText(String? origin) {
    if (origin == 'korean') return '[K-Drama]';
    if (origin == 'chinese') return '[C-Drama]';
    return '';
  }

  static String? detectDramaOrigin(String hay) {
    int korean = 0, chinese = 0;
    if (RegExp(r'\bkdrama\b|\bk[\s-]?drama\b', caseSensitive: false).hasMatch(hay)) korean += 3;
    if (RegExp(r'\bcdrama\b|\bc[\s-]?drama\b', caseSensitive: false).hasMatch(hay)) chinese += 3;
    if (RegExp(r'\bkorean\b', caseSensitive: false).hasMatch(hay) &&
        RegExp(r'\bdrama\b', caseSensitive: false).hasMatch(hay)) korean += 2;
    if (RegExp(r'\bchinese\b', caseSensitive: false).hasMatch(hay) &&
        RegExp(r'\bdrama\b', caseSensitive: false).hasMatch(hay)) chinese += 2;
    if (RegExp(r'\b(kbs|sbs|mbc|tvn|jtbc|ocn|ena|mbn|chosun)\b', caseSensitive: false).hasMatch(hay)) korean += 2;
    if (RegExp(r'\b(cctv|iqiyi|youku|tencent|wetv|mango\s*tv|bilibili|hunan\s*tv|zhejiang\s*tv)\b', caseSensitive: false).hasMatch(hay)) chinese += 2;
    if (RegExp(r'\b(wuxia|xianxia|xuanhuan|cultivation|hanfu|daoism)\b', caseSensitive: false).hasMatch(hay)) chinese += 2;

    if (korean == 0 && chinese == 0) return null;
    if (korean > chinese) return 'korean';
    if (chinese > korean) return 'chinese';
    return null;
  }

  static List<Series> groupVideos(List<Video> videos) {
    final Map<String, List<Video>> groups = {};

    for (final v in videos) {
      final raw = v.seriesTitle.trim().isEmpty ? 'Untitled' : v.seriesTitle.trim();
      final key = makeGroupKey(raw);
      groups.putIfAbsent(key.isEmpty ? raw.toLowerCase() : key, () => []).add(v);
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

      final Map<int, List<Video>> uniqueByEp = {};
      for (final ep in sortedEps) {
        final num = ep.episodeNumber ?? 0;
        uniqueByEp.putIfAbsent(num, () => []).add(ep);
      }

      final uniqueEpNumbers = uniqueByEp.keys.toList()..sort();
      final epCount = uniqueEpNumbers.isNotEmpty
          ? uniqueEpNumbers.length
          : sortedEps.length;

      final firstEpList = uniqueByEp[1] ??
          (uniqueEpNumbers.isNotEmpty ? uniqueByEp[uniqueEpNumbers.first] : null) ??
          sortedEps;
      final secondEpList = uniqueByEp[2] ??
          (uniqueEpNumbers.length > 1 ? uniqueByEp[uniqueEpNumbers[1]] : null) ??
          firstEpList;
      final latestEpList = uniqueEpNumbers.isNotEmpty
          ? (uniqueByEp[uniqueEpNumbers.last] ?? sortedEps)
          : sortedEps;

      final firstEpisode = firstEpList.isNotEmpty ? firstEpList.first : sortedEps.first;
      final secondEpisode = secondEpList.isNotEmpty ? secondEpList.first : firstEpisode;
      final latestEpisode = latestEpList.isNotEmpty ? latestEpList.first : sortedEps.last;

      final hay = [
        rawTitles.join(' '),
        sortedEps
            .map((e) => '${e.title} ${e.description ?? ''} ${e.language ?? ''}')
            .join(' '),
      ].join(' ').toLowerCase();

      final isEng = _engPatterns.hasMatch(hay);
      final isHindi = _hindiPatterns.hasMatch(hay);

      String? dubLang;
      if (isEng && isHindi) {
        dubLang = 'both';
      } else if (isEng) {
        dubLang = 'eng';
      } else if (isHindi) {
        dubLang = 'hindi';
      }

      final dramaOrigin = detectDramaOrigin(hay);
      final genres = <String>[];
      if (dramaOrigin != null || _dramaPatterns.hasMatch(hay)) {
        genres.add('drama');
      }

      result.add(Series(
        groupKey: key,
        seriesTitle: base.isEmpty ? rawTitles.first : base,
        baseTitle: base.isEmpty ? rawTitles.first : base,
        rawTitles: rawTitles,
        episodes: sortedEps,
        totalViews: totalViews,
        latestDate: latest,
        oldestDate: oldest,
        firstEpisode: firstEpisode,
        secondEpisode: secondEpisode,
        latestEpisode: latestEpisode,
        epCount: epCount,
        dubLang: dubLang,
        dubLabel: dubLabelText(dubLang),
        dramaOrigin: dramaOrigin,
        dramaLabel: dramaLabelText(dramaOrigin),
        genres: genres,
      ));
    });

    return result;
  }
}
