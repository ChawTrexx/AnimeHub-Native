import 'dart:math' as math;
import 'video.dart';

class Series {
  final String groupKey;
  final String seriesTitle;
  final String baseTitle;
  final List<String> rawTitles;
  final List<Video> episodes;
  final int totalViews;
  final DateTime? latestDate;
  final DateTime? oldestDate;

  final Video firstEpisode;
  final Video secondEpisode;
  final Video latestEpisode;
  final int epCount;

  String? dubLang;     // 'eng', 'hindi', 'both'
  String? dubLabel;    // '[Eng Dub]', '[Hindi Dub]', '[Multi Audio]'
  String? dramaOrigin; // 'korean', 'chinese'
  String? dramaLabel;  // '[K-Drama]', '[C-Drama]'
  List<String> genres;

  Series({
    required this.groupKey,
    required this.seriesTitle,
    required this.baseTitle,
    required this.rawTitles,
    required this.episodes,
    required this.totalViews,
    required this.latestDate,
    required this.oldestDate,
    required this.firstEpisode,
    required this.secondEpisode,
    required this.latestEpisode,
    required this.epCount,
    this.dubLang,
    this.dubLabel,
    this.dramaOrigin,
    this.dramaLabel,
    this.genres = const [],
  });

  String get rating {
    final v = totalViews;
    if (v <= 0) return '8.5';
    final score = (6.5 + (math.log(v + 1) / math.ln10) * 0.65).clamp(6.5, 9.7);
    return score.toStringAsFixed(1);
  }

  int get year => latestDate?.year ?? 2026;

  String get displayTitle {
    final prefix = [dubLabel, dramaLabel]
        .where((s) => s != null && s.isNotEmpty)
        .join(' ');
    if (prefix.isEmpty) return baseTitle;
    var clean = baseTitle;
    clean = clean.replaceAll(
      RegExp(
        r'\[(eng(lish)?\s*dub(bed)?|hindi\s*dub(bed)?|k[\s-]?drama|c[\s-]?drama|multi\s*audio|dual\s*audio)\]',
        caseSensitive: false,
      ),
      '',
    );
    clean = clean.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (clean.isEmpty) clean = seriesTitle;
    return '$prefix $clean';
  }
}
