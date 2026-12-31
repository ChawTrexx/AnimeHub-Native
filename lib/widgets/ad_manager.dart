import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

class AdData {
  final List<String> mediaUrls;
  final String? clickThrough;
  final List<String> impressions;
  final List<String> trackingEvents;
  final int skipAfterSeconds;
  final int durationSeconds;

  AdData({
    required this.mediaUrls,
    this.clickThrough,
    this.impressions = const [],
    this.trackingEvents = const [],
    this.skipAfterSeconds = 5,
    this.durationSeconds = 15,
  });

  String get mediaUrl => mediaUrls.isNotEmpty ? mediaUrls.first : '';
}

class AdManager {
  static const String vastUrl =
      'https://s.magsrv.com/v1/vast.php?idz=6144234';

  static const String _ua =
      'Mozilla/5.0 (Linux; Android 13; Redmi 12) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36';

  Future<AdData?> fetchPreRollAd({int depth = 0}) async {
    if (depth > 3) return null;
    try {
      final res = await http.get(
        Uri.parse(vastUrl),
        headers: {
          'User-Agent': _ua,
          'Accept': 'application/xml, text/xml, */*',
          'Accept-Language': 'en-US,en;q=0.9',
        },
      ).timeout(const Duration(seconds: 10));

      debugPrint('VAST status=${res.statusCode} len=${res.body.length}');

      if (res.statusCode != 200 || res.body.trim().isEmpty) return null;
      return _parseVast(res.body, depth: depth);
    } catch (e) {
      debugPrint('VAST fetch error: $e');
      return null;
    }
  }

  Future<AdData?> _parseVast(String xml, {int depth = 0}) async {
    // 1) MediaFile extraction — supports CDATA, whitespace, newlines
    final mediaMatches = RegExp(
      r'<MediaFile[^>]*>\s*(?:<!\[CDATA\[)?\s*(.*?)\s*(?:\]\]>)?\s*</MediaFile>',
      caseSensitive: false,
      dotAll: true,
    ).allMatches(xml);

    final candidates = <MapEntry<String, int>>[];
    final seen = <String>{};

    for (final m in mediaMatches) {
      final rawUrl = (m.group(1) ?? '').trim();
      final tag = m.group(0) ?? '';
      if (!rawUrl.startsWith('http')) continue;
      if (!seen.add(rawUrl)) continue;

      final lowerTag = tag.toLowerCase();
      final lowerUrl = rawUrl.toLowerCase();

      int priority = 2;
      if (lowerTag.contains('video/mp4') || lowerUrl.contains('.mp4')) {
        priority = 0;
      } else if (lowerUrl.contains('.m3u8') ||
          lowerTag.contains('mpegurl')) {
        priority = 1;
      }
      // Prefer https over http
      if (lowerUrl.startsWith('http://')) priority += 5;

      candidates.add(MapEntry(rawUrl, priority));
    }

    candidates.sort((a, b) => a.value.compareTo(b.value));
    final mediaUrls = candidates.map((e) => e.key).toList();

    // 2) Wrapper fallback
    if (mediaUrls.isEmpty) {
      final wrapperUri = RegExp(
        r'<VASTAdTagURI[^>]*>\s*(?:<!\[CDATA\[)?\s*(.*?)\s*(?:\]\]>)?\s*</VASTAdTagURI>',
        caseSensitive: false,
        dotAll: true,
      ).firstMatch(xml)?.group(1)?.trim();

      if (wrapperUri != null &&
          wrapperUri.startsWith('http') &&
          depth < 3) {
        try {
          final res = await http.get(
            Uri.parse(wrapperUri),
            headers: {
              'User-Agent': _ua,
              'Accept': 'application/xml, text/xml, */*',
            },
          ).timeout(const Duration(seconds: 8));
          if (res.statusCode == 200 && res.body.trim().isNotEmpty) {
            return _parseVast(res.body, depth: depth + 1);
          }
        } catch (e) {
          debugPrint('Wrapper fetch error: $e');
        }
      }

      debugPrint(
        'VAST no media found. Snippet: ${xml.substring(0, xml.length > 600 ? 600 : xml.length)}',
      );
      return null;
    }

    // 3) Skip offset
    int skipSec = 5;
    final skipMatch = RegExp(
      r'''skipoffset\s*=\s*["']([^"']+)["']''',
      caseSensitive: false,
    ).firstMatch(xml);

    if (skipMatch != null) {
      final val = skipMatch.group(1)!.trim();
      if (val.toLowerCase() == 'no') {
        skipSec = 9999;
      } else {
        final parts = val.split(':');
        if (parts.length == 3) {
          skipSec = (int.tryParse(parts[0]) ?? 0) * 3600 +
              (int.tryParse(parts[1]) ?? 0) * 60 +
              (int.tryParse(parts[2].split('.').first) ?? 0);
        } else if (parts.length == 2) {
          skipSec = (int.tryParse(parts[0]) ?? 0) * 60 +
              (int.tryParse(parts[1].split('.').first) ?? 0);
        } else {
          skipSec = int.tryParse(val) ?? 5;
        }
      }
    }

    // 4) Duration (CDATA safe)
    int durSec = 15;
    final durMatch = RegExp(
      r'<Duration[^>]*>\s*(?:<!\[CDATA\[)?\s*([0-9:.]+)\s*(?:\]\]>)?\s*</Duration>',
      caseSensitive: false,
      dotAll: true,
    ).firstMatch(xml);
    if (durMatch != null) {
      final parts = durMatch.group(1)!.trim().split(':');
      if (parts.length == 3) {
        durSec = (int.tryParse(parts[0]) ?? 0) * 3600 +
            (int.tryParse(parts[1]) ?? 0) * 60 +
            (int.tryParse(parts[2].split('.').first) ?? 0);
      }
    }
    if (durSec <= 0) durSec = 15;

    // 5) Impressions (CDATA + whitespace safe)
    final impMatches = RegExp(
      r'<Impression[^>]*>\s*(?:<!\[CDATA\[)?\s*(.*?)\s*(?:\]\]>)?\s*</Impression>',
      caseSensitive: false,
      dotAll: true,
    ).allMatches(xml);
    final impressions = impMatches
        .map((m) => (m.group(1) ?? '').trim())
        .where((e) => e.startsWith('http'))
        .toList();

    // 6) Tracking events
    final trackingEvents = <String>[];
    final trackRegex = RegExp(
      r'''<Tracking\s+[^>]*event\s*=\s*["'](start|firstQuartile|midpoint|thirdQuartile|complete)["'][^>]*>\s*(?:<!\[CDATA\[)?\s*(.*?)\s*(?:\]\]>)?\s*</Tracking>''',
      caseSensitive: false,
      dotAll: true,
    );
    for (final m in trackRegex.allMatches(xml)) {
      final url = (m.group(2) ?? '').trim();
      if (url.startsWith('http')) trackingEvents.add(url);
    }

    // 7) ClickThrough
    String? clickThrough;
    final clickMatch = RegExp(
      r'<ClickThrough[^>]*>\s*(?:<!\[CDATA\[)?\s*(.*?)\s*(?:\]\]>)?\s*</ClickThrough>',
      caseSensitive: false,
      dotAll: true,
    ).firstMatch(xml);
    if (clickMatch != null) {
      final c = (clickMatch.group(1) ?? '').trim();
      if (c.startsWith('http')) clickThrough = c;
    }

    debugPrint(
      'VAST parsed: media=${mediaUrls.first} dur=${durSec}s skip=${skipSec}s',
    );

    return AdData(
      mediaUrls: mediaUrls,
      clickThrough: clickThrough,
      impressions: impressions,
      trackingEvents: trackingEvents,
      skipAfterSeconds: skipSec,
      durationSeconds: durSec,
    );
  }

  void fireBeacon(String url) {
    if (!url.startsWith('http')) return;
    try {
      http.get(Uri.parse(url), headers: {'User-Agent': _ua}).catchError(
            (_) => http.Response('', 200),
          );
    } catch (_) {}
  }
}
