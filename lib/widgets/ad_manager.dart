import 'package:http/http.dart' as http;

class AdData {
  final String mediaUrl;
  final String? clickThrough;
  final List<String> impressions;
  final int skipAfterSeconds;
  final int durationSeconds;

  AdData({
    required this.mediaUrl,
    this.clickThrough,
    this.impressions = const [],
    this.skipAfterSeconds = 5,
    this.durationSeconds = 15,
  });
}

class AdManager {
  static const String vastUrl =
      'https://s.magsrv.com/v1/vast.php?idz=6144234';

  Future<AdData?> fetchPreRollAd() async {
    try {
      final res = await http
          .get(Uri.parse(vastUrl), headers: {
            'User-Agent':
                'Mozilla/5.0 (Linux; Android 13) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36',
          })
          .timeout(const Duration(seconds: 6));

      if (res.statusCode != 200 || res.body.trim().isEmpty) return null;

      final xml = res.body;

      // MediaFile निकालें (MP4 को प्राथमिकता दें)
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

      if (selectedMedia == null || !selectedMedia.startsWith('http')) {
        return null;
      }

      // Skip offset (✅ r'''...''' इस्तेमाल किया गया है ताकि single/double quote दोनों काम करें)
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

      // Duration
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

      // Impressions
      final impMatches = RegExp(
        r'<Impression[^>]*>(?:<!\[CDATA\[)?([^\]<]+)(?:\]\]>)?</Impression>',
        caseSensitive: false,
      ).allMatches(xml);
      final impressions = impMatches
          .map((m) => m.group(1)?.trim() ?? '')
          .where((e) => e.startsWith('http'))
          .toList();

      // ClickThrough
      String? clickThrough;
      final clickMatch = RegExp(
        r'<ClickThrough[^>]*>(?:<!\[CDATA\[)?([^\]<]+)(?:\]\]>)?</ClickThrough>',
        caseSensitive: false,
      ).firstMatch(xml);
      if (clickMatch != null) {
        final c = clickMatch.group(1)?.trim();
        if (c != null && c.startsWith('http')) clickThrough = c;
      }

      // Fire impressions in background
      for (final imp in impressions) {
        http.get(Uri.parse(imp)).catchError((_) => http.Response('', 200));
      }

      return AdData(
        mediaUrl: selectedMedia,
        clickThrough: clickThrough,
        impressions: impressions,
        skipAfterSeconds: skipSec,
        durationSeconds: durSec,
      );
    } catch (_) {
      return null;
    }
  }
}
