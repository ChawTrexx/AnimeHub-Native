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

  /// Lightweight list for Home — video_link/description EXCLUDED for speed
  static Future<List<Video>> fetchHomeVideos() async {
    final res = await http.get(
      Uri.parse(
        '$_url/rest/v1/videos?select=id,title,series_title,episode_number,views,thumbnail,created_at,language'
        '&order=created_at.desc&limit=1000',
      ),
      headers: _headers,
    ).timeout(const Duration(seconds: 20));

    if (res.statusCode != 200) {
      throw Exception('Failed to load videos: ${res.statusCode}');
    }
    final List<dynamic> data = jsonDecode(res.body);
    return data.map((e) => Video.fromJson(e)).toList();
  }

  static Future<Video?> fetchVideoById(int id) async {
    final res = await http.get(
      Uri.parse('$_url/rest/v1/videos?id=eq.$id&select=*&limit=1'),
      headers: _headers,
    ).timeout(const Duration(seconds: 15));

    if (res.statusCode != 200) return null;
    final List<dynamic> data = jsonDecode(res.body);
    if (data.isEmpty) return null;
    return Video.fromJson(data.first);
  }

  /// ilike query — full columns including video_link
  static Future<List<Video>> fetchEpisodesByBaseTitle(String baseTitle) async {
    if (baseTitle.trim().isEmpty) return [];
    final escaped =
        baseTitle.replaceAllMapped(RegExp(r'[\\*%_]'), (m) => '\\${m[0]}');
    final pattern = '*$escaped*';

    final uri = Uri.parse(
      '$_url/rest/v1/videos?select=id,title,series_title,episode_number,views,thumbnail,created_at,language,video_link'
      '&series_title=ilike.${Uri.encodeComponent(pattern)}'
      '&order=episode_number.asc.nullslast,created_at.asc',
    );

    try {
      final res = await http.get(uri, headers: _headers)
          .timeout(const Duration(seconds: 15));
      if (res.statusCode != 200) return [];
      final List<dynamic> data = jsonDecode(res.body);
      return data.map((e) => Video.fromJson(e)).toList();
    } catch (_) {
      return [];
    }
  }

  /// Lightweight recommended list ordered by views
  static Future<List<Video>> fetchRecommendedVideos() async {
    try {
      final res = await http.get(
        Uri.parse(
          '$_url/rest/v1/videos?select=id,title,series_title,episode_number,thumbnail,views,created_at,language'
          '&order=views.desc&limit=300',
        ),
        headers: _headers,
      ).timeout(const Duration(seconds: 15));
      if (res.statusCode != 200) return [];
      final List<dynamic> data = jsonDecode(res.body);
      return data.map((e) => Video.fromJson(e)).toList();
    } catch (_) {
      return [];
    }
  }

  static Future<void> incrementViews(int videoId) async {
    try {
      await http.post(
        Uri.parse('$_url/rest/v1/rpc/increment_video_views'),
        headers: _headers,
        body: jsonEncode({'video_id': videoId}),
      ).timeout(const Duration(seconds: 8));
    } catch (_) {}
  }

  static Future<List<Map<String, dynamic>>> fetchComments(int videoId) async {
    try {
      final res = await http.get(
        Uri.parse(
          '$_url/rest/v1/comments?video_id=eq.$videoId&select=*'
          '&order=created_at.desc&limit=200',
        ),
        headers: _headers,
      ).timeout(const Duration(seconds: 12));
      if (res.statusCode != 200) return [];
      final List<dynamic> data = jsonDecode(res.body);
      return data.cast<Map<String, dynamic>>();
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
      final res = await http.post(
        Uri.parse('$_url/rest/v1/comments'),
        headers: {..._headers, 'Prefer': 'return=minimal'},
        body: jsonEncode({
          'video_id': videoId,
          'user_name': userName,
          'content': content,
        }),
      ).timeout(const Duration(seconds: 12));
      return res.statusCode >= 200 && res.statusCode < 300;
    } catch (_) {
      return false;
    }
  }
}
