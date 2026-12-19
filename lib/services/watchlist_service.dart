import 'package:shared_preferences/shared_preferences.dart';
import '../models/video.dart';
import 'grouping.dart';

class WatchlistService {
  static const String myListKey = "animehub_mylist";
  static const String watchedKey = "animehub_watched";
  static const String watchedIdsKey = "animehub_watched_ids";

  static Future<List<String>> _readArray(String key) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getStringList(key) ?? [];
    return raw.map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
  }

  static Future<List<String>> loadMyList() async {
    final manual = await _readArray(myListKey);
    final watched = await _readArray(watchedKey);
    return {...manual, ...watched}.toList();
  }

  static Future<void> saveManualList(List<String> list) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(myListKey, [...{...list}]);
  }

  static Future<void> toggleMyList(String title) async {
    final manual = await _readArray(myListKey);
    final targetKey = Grouping.makeGroupKey(title).toLowerCase();
    final exists = manual.any((t) => Grouping.makeGroupKey(t).toLowerCase() == targetKey);
    if (exists) {
      manual.removeWhere((t) => Grouping.makeGroupKey(t).toLowerCase() == targetKey);
    } else {
      manual.insert(0, title);
    }
    await saveManualList(manual);
  }

  static Future<void> saveWatchedToLocal(Video? video) async {
    if (video == null) return;
    final prefs = await SharedPreferences.getInstance();

    final title = video.seriesTitle.trim();
    if (title.isNotEmpty) {
      final watched = await _readArray(watchedKey);
      final updated = [
        title,
        ...watched.where((t) => t.toLowerCase() != title.toLowerCase())
      ];
      await prefs.setStringList(watchedKey, updated);
    }

    final idStr = video.id.toString();
    final ids = await _readArray(watchedIdsKey);
    final updatedIds = [
      idStr,
      ...ids.where((id) => id != idStr)
    ];
    await prefs.setStringList(watchedIdsKey, updatedIds);
  }

  static Future<Set<String>> getWatchedIds() async {
    return (await _readArray(watchedIdsKey)).toSet();
  }

  static Future<List<String>> getAllWatchlistSeriesNames(List<Video> allVideos) async {
    final titles = await loadMyList();
    final watchedIds = await getWatchedIds();

    if (watchedIds.isNotEmpty && allVideos.isNotEmpty) {
      for (final vid in allVideos) {
        if (watchedIds.contains(vid.id.toString())) {
          final name = vid.seriesTitle.trim();
          if (name.isNotEmpty) titles.add(name);
        }
      }
    }
    return titles.toSet().toList();
  }
}
