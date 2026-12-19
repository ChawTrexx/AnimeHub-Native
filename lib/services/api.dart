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

  static Future<List<Video>> fetchAllVideos() async {
    final res = await http.get(
      Uri.parse('$_url/rest/v1/videos?select=*&order=created_at.desc&limit=1000'),
      headers: _headers,
    );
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
    );
    if (res.statusCode != 200) return null;
    final List<dynamic> data = jsonDecode(res.body);
    if (data.isEmpty) return null;
    return Video.fromJson(data.first);
  }

  /// Web watch.js jaise ilike query se episode list laata hai
  static Future<List<Video>> fetchEpisodesByBaseTitle(String baseTitle) async {
    if (baseTitle.trim().isEmpty) return [];
    final escaped =
        baseTitle.replaceAllMapped(RegExp(r'[\\*%_]'), (m) => '\\${m.group(0)}');
    final pattern = Uri.encodeComponent('*$escaped*');

    final selectVariants = [
      'id,title,series_title,episode_number,views,thumbnail,created_at,language,video_link',
      'id,title,series_title,episode_number,views,thumbnail,created_at,video_link',
      'id,title,series_title,episode_number,views,thumbnail,created_at',
    ];

    for (final cols in selectVariants) {
      try {
        final uri = Uri.parse(
          '$_url/rest/v1/videos?select=$cols&series_title=ilike.$pattern'
          '&order=episode_number.asc.nullslast,created_at.asc',
        );
        final res = await http.get(uri, headers: _headers);
        if (res.statusCode == 200) {
          final List<dynamic> data = jsonDecode(res.body);
          if (data.isNotEmpty) {
            return data.map((e) => Video.fromJson(e)).toList();
          }
        }
      } catch (_) {}
    }
    return [];
  }

  static Future<void> incrementViews(int videoId) async {
    try {
      await http.post(
        Uri.parse('$_url/rest/v1/rpc/increment_video_views'),
        headers: _headers,
        body: jsonEncode({'video_id': videoId}),
      );
    } catch (_) {}
  }
}
