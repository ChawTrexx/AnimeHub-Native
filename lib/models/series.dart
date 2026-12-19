import 'video.dart';

class Series {
  final String groupKey;
  String seriesTitle;
  final String baseTitle;
  final List<String> rawTitles;
  final List<Video> episodes;
  int totalViews;
  DateTime? latestDate;
  DateTime? oldestDate;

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
    this.dubLang,
    this.dubLabel,
    this.dramaOrigin,
    this.dramaLabel,
    this.genres = const [],
  });

  int get epCount {
    final nums = episodes
        .map((e) => e.episodeNumber ?? 0)
        .where((n) => n > 0)
        .toSet()
        .length;
    return nums > 0 ? nums : episodes.length;
  }

  Video get firstEpisode => _findEp(1) ?? episodes.first;
  Video get secondEpisode => _findEp(2) ?? firstEpisode;

  Video get latestEpisode {
    final byNum = [...episodes]
      ..sort((a, b) => (b.episodeNumber ?? 0).compareTo(a.episodeNumber ?? 0));
    return byNum.first;
  }

  Video? _findEp(int n) {
    try {
      return episodes.firstWhere((e) => (e.episodeNumber ?? 0) == n);
    } catch (_) {
      return null;
    }
  }

  String get rating {
    final v = totalViews;
    if (v <= 0) return '8.5';
    final score = (6.5 + (v + 1).toString().length * 0.2).clamp(6.5, 9.7);
    return score.toStringAsFixed(1);
  }

  int get year => latestDate?.year ?? 2026;

  String get displayTitle {
    final prefix = [dubLabel, dramaLabel]
        .where((s) => s != null && s.isNotEmpty)
        .join(' ');
    if (prefix.isEmpty) return baseTitle;
    return '$prefix $baseTitle';
  }
}
