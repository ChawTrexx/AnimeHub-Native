import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import '../models/video.dart';

class Api {
  static const String _url = 'https://lwrijyzrkrplpnyjoljh.supabase.co';
  static const String _key =
      'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6Imx3cmlqeXpya3JwbHBueWpvbGpoIiwicm9sZSI6ImFub24iLCJpYXQiOjE3OTY4OTk0NTcsImV4cCI6MjExMjQ3NTQ1N30.NQWq1QrPaE99snPB-miIDw3yAnti6XR_NKEzN-jdLdI';

  static const Map<String, String> _headers = {
    'apikey': _key,
    'Authorization': 'Bearer $_key',
    'Content-Type': 'application/json',
  };

  // ✅ 3 min pool cache (saare episodes + video_link)
  static List<Video>? _cachedPool;
  static DateTime? _cachedPoolTime;

  static List<Video> _parseList(String body) {
    final dynamic decoded = jsonDecode(body);
    if (decoded is! List) return [];
    return decoded
        .whereType<Map>()
        .map((e) => Video.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  static Future<List<Video>> fetchHomeVideos() async {
    const variants = [
      'id,title,series_title,episode_number,views,thumbnail,created_at,language',
      'id,title,series_title,episode_number,views,thumbnail,created_at',
      '*',
    ];
    for (final cols in variants) {
      try {
        final res = await http
            .get(
              Uri.parse(
                '$_url/rest/v1/videos?select=$cols&order=created_at.desc&limit=1000',
              ),
              headers: _headers,
            )
            .timeout(const Duration(seconds: 20));
        if (res.statusCode == 200) return _parseList(res.body);
      } catch (_) {}
    }
    throw Exception('Failed to load videos');
  }

  /// ✅ Watch screen ke liye poora pool (video_link ke saath) — Home jaisa local grouping
  static Future<List<Video>> fetchAllEpisodesPool() async {
    if (_cachedPool != null &&
        _cachedPoolTime != null &&
        DateTime.now().difference(_cachedPoolTime!) <
            const Duration(minutes: 3)) {
      return _cachedPool!;
    }

    const variants = [
      'id,title,series_title,episode_number,views,thumbnail,created_at,language,video_link',
      'id,title,series_title,episode_number,views,thumbnail,created_at,video_link',
      '*',
    ];

    for (final cols in variants) {
      try {
        final res = await http
            .get(
              Uri.parse(
                '$_url/rest/v1/videos?select=$cols&order=created_at.desc&limit=1000',
              ),
              headers: _headers,
            )
            .timeout(const Duration(seconds: 20));
        if (res.statusCode == 200) {
          final list = _parseList(res.body);
          _cachedPool = list;
          _cachedPoolTime = DateTime.now();
          return list;
        }
      } catch (_) {}
    }
    return [];
  }

  static void clearPoolCache() {
    _cachedPool = null;
    _cachedPoolTime = null;
  }

  static Future<Video?> fetchVideoById(int id) async {
    try {
      final res = await http
          .get(
            Uri.parse('$_url/rest/v1/videos?id=eq.$id&select=*&limit=1'),
            headers: _headers,
          )
          .timeout(const Duration(seconds: 15));
      if (res.statusCode != 200) return null;
      final list = _parseList(res.body);
      return list.isEmpty ? null : list.first;
    } catch (_) {
      return null;
    }
  }

  static String _coreTitle(String title) {
    return title
        .replaceAll(RegExp(r'\bseason\s*0*\d+\b', caseSensitive: false), '')
        .replaceAll(RegExp(r'[\[\(].*?[\]\)]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  static Future<List<Video>> fetchEpisodesByBaseTitle(String baseTitle) async {
    final clean = baseTitle.trim();
    if (clean.isEmpty) return [];

    final core = _coreTitle(clean);
    final patterns = <String>[
      clean,
      if (core.isNotEmpty && core.toLowerCase() != clean.toLowerCase()) core,
    ];

    final Map<int, Video> found = {};

    for (final p in patterns) {
      final escaped =
          p.replaceAllMapped(RegExp(r'[\\*%_]'), (m) => '\\${m[0]}');
      final pattern = '*$escaped*';

      final endpoints = <String>[
        '$_url/rest/v1/videos?select=id,title,series_title,episode_number,views,thumbnail,created_at,language,video_link'
            '&series_title=ilike.${Uri.encodeComponent(pattern)}'
            '&order=episode_number.asc.nullslast,created_at.asc',
        '$_url/rest/v1/videos?select=id,title,series_title,episode_number,views,thumbnail,created_at,language,video_link'
            '&series_title=ilike.${Uri.encodeComponent(pattern)}'
            '&order=episode_number.asc,created_at.asc',
        '$_url/rest/v1/videos?select=*'
            '&series_title=ilike.${Uri.encodeComponent(pattern)}'
            '&order=episode_number.asc,created_at.asc',
      ];

      for (final endpoint in endpoints) {
        try {
          final res = await http
              .get(Uri.parse(endpoint), headers: _headers)
              .timeout(const Duration(seconds: 15));
          if (res.statusCode == 200) {
            final list = _parseList(res.body);
            for (final v in list) found[v.id] = v;
            if (found.isNotEmpty) break;
          }
        } catch (_) {}
      }
      if (found.isNotEmpty) break;
    }

    if (found.isEmpty) {
      try {
        final res = await http
            .get(
              Uri.parse(
                '$_url/rest/v1/videos?select=*'
                '&series_title=eq.${Uri.encodeComponent(clean)}'
                '&order=episode_number.asc,created_at.asc',
              ),
              headers: _headers,
            )
            .timeout(const Duration(seconds: 15));
        if (res.statusCode == 200) {
          for (final v in _parseList(res.body)) found[v.id] = v;
        }
      } catch (_) {}
    }

    final list = found.values.toList();
    list.sort((a, b) {
      final da = a.episodeNumber ?? 999999;
      final db = b.episodeNumber ?? 999999;
      if (da != db) return da.compareTo(db);
      return (a.createdAt?.millisecondsSinceEpoch ?? 0)
          .compareTo(b.createdAt?.millisecondsSinceEpoch ?? 0);
    });
    return list;
  }

  static Future<List<Video>> fetchRecommendedVideos() async {
    const variants = [
      'id,title,series_title,episode_number,thumbnail,views,created_at,language',
      'id,title,series_title,episode_number,thumbnail,views,created_at',
      '*',
    ];
    for (final cols in variants) {
      try {
        final res = await http
            .get(
              Uri.parse(
                '$_url/rest/v1/videos?select=$cols&order=views.desc&limit=300',
              ),
              headers: _headers,
            )
            .timeout(const Duration(seconds: 15));
        if (res.statusCode == 200) return _parseList(res.body);
      } catch (_) {}
    }
    return [];
  }

  static Future<void> incrementViews(int videoId) async {
    try {
      await http
          .post(
            Uri.parse('$_url/rest/v1/rpc/increment_video_views'),
            headers: _headers,
            body: jsonEncode({'video_id': videoId}),
          )
          .timeout(const Duration(seconds: 8));
    } catch (_) {}
  }

  static Future<List<Map<String, dynamic>>> fetchComments(int videoId) async {
    try {
      final res = await http
          .get(
            Uri.parse(
              '$_url/rest/v1/comments?video_id=eq.$videoId&select=*'
              '&order=created_at.desc&limit=200',
            ),
            headers: _headers,
          )
          .timeout(const Duration(seconds: 12));
      if (res.statusCode != 200) return [];
      final dynamic decoded = jsonDecode(res.body);
      if (decoded is! List) return [];
      return decoded
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    } catch (_) {
      return [];
    }
  }

  static Future<bool> postComment(
    int videoId,
    String userName,
    String content,
  ) async {
    try {
      final res = await http
          .post(
            Uri.parse('$_url/rest/v1/comments'),
            headers: {..._headers, 'Prefer': 'return=minimal'},
            body: jsonEncode({
              'video_id': videoId,
              'user_name': userName,
              'content': content,
            }),
          )
          .timeout(const Duration(seconds: 12));
      return res.statusCode >= 200 && res.statusCode < 300;
    } catch (_) {
      return false;
    }
  }
}
