import 'package:flutter/material.dart';
import '../models/series.dart';
import 'fast_thumb.dart';

class Top10Carousel extends StatelessWidget {
  final List<Series> series;
  final void Function(Series s) onTap;
  final ScrollController? controller;

  const Top10Carousel({
    super.key,
    required this.series,
    required this.onTap,
    this.controller,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 256,
      child: ListView.separated(
        controller: controller,
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: series.length,
        separatorBuilder: (_, __) => const SizedBox(width: 14),
        itemBuilder: (context, i) => _card(series[i], i + 1),
      ),
    );
  }

  Widget _card(Series s, int rank) {
    final thumb = s.secondEpisode.thumbnail ?? s.firstEpisode.thumbnail ?? '';
    final epCount = s.epCount;

    return GestureDetector(
      onTap: () => onTap(s),
      behavior: HitTestBehavior.opaque,
      child: SizedBox(
        width: 132,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                AspectRatio(
                  aspectRatio: 2 / 3,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        FastThumb(
                          url: thumb,
                          memCacheWidth: 240,
                          freezeGif: true,
                        ),
                        DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.bottomCenter,
                              end: Alignment.topCenter,
                              colors: [
                                Colors.black.withOpacity(0.85),
                                Colors.black.withOpacity(0.15),
                                Colors.black.withOpacity(0.28),
                              ],
                            ),
                          ),
                        ),
                        if (_hasBadges(s))
                          Positioned(
                            top: 6,
                            left: 6,
                            child: _badgeStack(s),
                          ),
                        Positioned(
                          top: 6,
                          right: 6,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 6, vertical: 2.5),
                            decoration: BoxDecoration(
                              color: Colors.black.withOpacity(0.78),
                              borderRadius: BorderRadius.circular(99),
                              border: Border.all(color: Colors.white24),
                            ),
                            child: Text(
                              '★ ${s.rating}',
                              style: const TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                        Positioned(
                          bottom: 6,
                          right: 6,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: const Color(0xFFf4b41a),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              '$epCount ${epCount == 1 ? 'EP' : 'EPS'}',
                              style: const TextStyle(
                                fontSize: 9.5,
                                fontWeight: FontWeight.w900,
                                color: Color(0xFF0c0f16),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                // Title + Views shifted right so rank sits left
                Padding(
                  padding: const EdgeInsets.only(left: 38, right: 2),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        s.seriesTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Row(
                        children: [
                          const Icon(
                            Icons.visibility,
                            size: 11,
                            color: Color(0xFF9ca3af),
                          ),
                          const SizedBox(width: 3),
                          Flexible(
                            child: Text(
                              _fmtViews(s.totalViews),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w500,
                                color: Color(0xFF9ca3af),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
            // Rank number bottom-left overlapping poster edge like 2nd image
            Positioned(
              left: -1,
              bottom: -2,
              child: _rankNumber(rank),
            ),
          ],
        ),
      ),
    );
  }

  Widget _rankNumber(int rank) {
    final size = rank >= 10 ? 48.0 : 56.0;
    final baseStyle = TextStyle(
      fontSize: size,
      fontWeight: FontWeight.w900,
      height: 0.88,
      fontFamily: 'Inter',
    );

    return Stack(
      children: [
        Text(
          '$rank',
          style: baseStyle.copyWith(
            foreground: Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2.2
              ..strokeJoin = StrokeJoin.round
              ..color = Colors.white,
            shadows: const [
              Shadow(color: Colors.black87, blurRadius: 14, offset: Offset(0, 4)),
            ],
          ),
        ),
        Text(
          '$rank',
          style: baseStyle.copyWith(color: const Color(0xFF0c0f16)),
        ),
      ],
    );
  }

  bool _hasBadges(Series s) => s.dubLang != null || s.dramaOrigin != null;

  Widget _badgeStack(Series s) {
    final badges = <Widget>[];
    if (s.dubLang == 'both') {
      badges.add(_badge('Eng Dub', const Color(0xFF0284c7), Colors.white));
      badges.add(_badge('Hindi Dub', const Color(0xFFf4b41a), const Color(0xFF0c0f16)));
    } else if (s.dubLang == 'eng') {
      badges.add(_badge('Eng Dub', const Color(0xFF0284c7), Colors.white));
    } else if (s.dubLang == 'hindi') {
      badges.add(_badge('Hindi Dub', const Color(0xFFf4b41a), const Color(0xFF0c0f16)));
    }
    if (s.dramaOrigin == 'korean') {
      badges.add(_badge('K-Drama', const Color(0xFF8b5cf6), Colors.white));
    } else if (s.dramaOrigin == 'chinese') {
      badges.add(_badge('C-Drama', const Color(0xFFef4444), Colors.white));
    }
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
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: Colors.white24),
        boxShadow: const [
          BoxShadow(color: Colors.black45, blurRadius: 6, offset: Offset(0, 2))
        ],
      ),
      child: Text(
        label.toUpperCase(),
        style: TextStyle(
          fontSize: 8.5,
          fontWeight: FontWeight.w900,
          color: fg,
          letterSpacing: 0.3,
        ),
      ),
    );
  }

  String _fmtViews(int v) {
    if (v >= 1000000) return '${(v / 1000000).toStringAsFixed(1)}M';
    if (v >= 1000) return '${(v / 1000).toStringAsFixed(1)}K';
    return '$v';
  }
}
