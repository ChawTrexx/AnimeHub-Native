import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

class AdData {
  final String mediaUrl;
  final String? clickThrough;
  final List<String> impressions;
  final List<String> trackingEvents;
  final int skipAfterSeconds;
  final int durationSeconds;

  AdData({
    required this.mediaUrl,
    this.clickThrough,
    this.impressions = const [],
    this.trackingEvents = const [],
    this.skipAfterSeconds = 5,
    this.durationSeconds = 15,
  });
}

class AdManager {
  static const String vastUrl =
      'https://s.magsrv.com/v1/vast.php?idz=6144234';

  static const String _ua =
      'Mozilla/5.0 (Linux; Android 13) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36';

  /// Fetches a pre-roll ad from the VAST tag.
  /// Supports VAST Wrapper resolution up to 3 levels deep.
  Future<AdData?> fetchPreRollAd({int depth = 0}) async {
    if (depth > 3) return null;

    try {
      final res = await http
          .get(Uri.parse(vastUrl), headers: {'User-Agent': _ua})
          .timeout(const Duration(seconds: 6));

      if (res.statusCode != 200 || res.body.trim().isEmpty) return null;

      return _parseVast(res.body, depth: depth);
    } catch (e) {
      debugPrint('VAST fetch error (depth $depth): $e');
      return null;
    }
  }

  Future<AdData?> _parseVast(String xml, {int depth = 0}) async {
    // ---- 1. MediaFile extraction (prefer MP4) ----
    final mediaMatches = RegExp(
      r'<MediaFile[^>]*>([^<]+)</MediaFile>',
      caseSensitive: false,
    ).allMatches(xml);

    String? selectedMedia;
    for (final m in mediaMatches) {
      final url = m.group(1)?.trim() ?? '';
      final fullTag = m.group(0) ?? '';
      if (url.startsWith('http') &&
          (fullTag.toLowerCase().contains('video/mp4') ||
              url.toLowerCase().contains('.mp4'))) {
        selectedMedia = url;
        break;
      }
    }
    selectedMedia ??=
        mediaMatches.isNotEmpty ? mediaMatches.first.group(1)?.trim() : null;

    // ---- 2. Wrapper fallback: follow VASTAdTagURI ----
    if (selectedMedia == null || !selectedMedia.startsWith('http')) {
      final wrapperUri = RegExp(
        r'<VASTAdTagURI[^>]*>(?:<!\[CDATA\[)?([^\]<]+)(?:\]\]>)?</VASTAdTagURI>',
        caseSensitive: false,
      ).firstMatch(xml)?.group(1)?.trim();

      if (wrapperUri != null && wrapperUri.startsWith('http')) {
        if (depth >= 3) return null;
        try {
          final res = await http
              .get(Uri.parse(wrapperUri), headers: {'User-Agent': _ua})
              .timeout(const Duration(seconds: 6));
          if (res.statusCode == 200 && res.body.trim().isNotEmpty) {
            return _parseVast(res.body, depth: depth + 1);
          }
        } catch (e) {
          debugPrint('Wrapper fetch error: $e');
        }
      }
      return null;
    }

    // ---- 3. Skip offset ----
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

    // ---- 4. Duration ----
    int durSec = 15;
    final durMatch = RegExp(
      r'<Duration>([^<]+)</Duration>',
      caseSensitive: false,
    ).firstMatch(xml);
    if (durMatch != null) {
      final parts = durMatch.group(1)!.trim().split(':');
      if (parts.length == 3) {
        durSec = (int.tryParse(parts[0]) ?? 0) * 3600 +
            (int.tryParse(parts[1]) ?? 0) * 60 +
            (int.tryParse(parts[2].split('.').first) ?? 0);
      }
    }

    // ---- 5. Impressions ----
    final impMatches = RegExp(
      r'<Impression[^>]*>(?:<!\[CDATA\[)?([^\]<]+)(?:\]\]>)?</Impression>',
      caseSensitive: false,
    ).allMatches(xml);
    final impressions = impMatches
        .map((m) => m.group(1)?.trim() ?? '')
        .where((e) => e.startsWith('http'))
        .toList();

    // ---- 6. Tracking events (start, complete) ----
    final trackingEvents = <String>[];
    final trackRegex = RegExp(
      r'''<Tracking\s+[^>]*event\s*=\s*["'](start|firstQuartile|midpoint|thirdQuartile|complete)["'][^>]*>(?:<!\[CDATA\[)?([^\]<]+)(?:\]\]>)?</Tracking>''',
      caseSensitive: false,
    );
    for (final m in trackRegex.allMatches(xml)) {
      final url = m.group(2)?.trim() ?? '';
      if (url.startsWith('http')) trackingEvents.add(url);
    }

    // ---- 7. ClickThrough ----
    String? clickThrough;
    final clickMatch = RegExp(
      r'<ClickThrough[^>]*>(?:<!\[CDATA\[)?([^\]<]+)(?:\]\]>)?</ClickThrough>',
      caseSensitive: false,
    ).firstMatch(xml);
    if (clickMatch != null) {
      final c = clickMatch.group(1)?.trim();
      if (c != null && c.startsWith('http')) clickThrough = c;
    }

    return AdData(
      mediaUrl: selectedMedia,
      clickThrough: clickThrough,
      impressions: impressions,
      trackingEvents: trackingEvents,
      skipAfterSeconds: skipSec,
      durationSeconds: durSec,
    );
  }

  /// Fires a tracking beacon silently in the background.
  void fireBeacon(String url) {
    if (!url.startsWith('http')) return;
    http.get(Uri.parse(url), headers: {'User-Agent': _ua}).catchError(
          (_) => http.Response('', 200),
        );
  }
}
