import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';
import '../models/series.dart';

class SeriesCard extends StatelessWidget {
  final Series series;
  final VoidCallback onTap;

  const SeriesCard({super.key, required this.series, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final thumb = series.secondEpisode.thumbnail ??
        series.firstEpisode.thumbnail ??
        '';

    final latestEp = series.latestEpisode;
    final epNum = latestEp.episodeNumber != null
        ? latestEp.episodeNumber!.toString().padLeft(2, '0')
        : series.epCount.toString().padLeft(2, '0');

    final subtitle = '${series.displayTitle} (Season 1) [Ep$epNum Added]';

    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AspectRatio(
            aspectRatio: 2 / 3,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Container(color: const Color(0xFF141923)),
                  if (thumb.isNotEmpty)
                    CachedNetworkImage(
                      imageUrl: thumb,
                      fit: BoxFit.cover,
                      placeholder: (_, __) =>
                          Container(color: const Color(0xFF141923)),
                      errorWidget: (_, __, ___) =>
                          Container(color: const Color(0xFF141923)),
                    ),
                  Positioned(
                    top: 6,
                    left: 6,
                    child: _badgeStack(),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 6),
          Flexible(
            child: Text(
              subtitle,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: Color(0xFFe4e4e7),
                height: 1.3,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _badgeStack() {
    final badges = <Widget>[];
    if (series.dubLang == 'both') {
      badges.add(_badge('Eng Dub', const Color(0xFF0284c7), Colors.white));
      badges.add(_badge('Hindi Dub', const Color(0xFFf4b41a), const Color(0xFF0c0f16)));
    } else if (series.dubLang == 'eng') {
      badges.add(_badge('Eng Dub', const Color(0xFF0284c7), Colors.white));
    } else if (series.dubLang == 'hindi') {
      badges.add(_badge('Hindi Dub', const Color(0xFFf4b41a), const Color(0xFF0c0f16)));
    }

    if (series.dramaOrigin == 'korean') {
      badges.add(_badge('K-Drama', const Color(0xFF8b5cf6), Colors.white));
    } else if (series.dramaOrigin == 'chinese') {
      badges.add(_badge('C-Drama', const Color(0xFFef4444), Colors.white));
    }

    if (badges.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final b in badges)
          Padding(padding: const EdgeInsets.only(bottom: 4), child: b),
      ],
    );
  }

  Widget _badge(String label, Color bg, Color fg) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: bg.withOpacity(0.95),
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: Colors.white24),
        boxShadow: const [
          BoxShadow(color: Colors.black54, blurRadius: 6, offset: Offset(0, 2))
        ],
      ),
      child: Text(
        label.toUpperCase(),
        style: TextStyle(
          fontSize: 9,
          fontWeight: FontWeight.w900,
          color: fg,
          letterSpacing: 0.4,
        ),
      ),
    );
  }
}
