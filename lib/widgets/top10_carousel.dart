import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';
import '../models/series.dart';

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
      height: 295,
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
            Padding(
              padding: const EdgeInsets.only(left: 12, top: 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AspectRatio(
                    aspectRatio: 2 / 3,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(12),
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
                          DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.bottomCenter,
                                end: Alignment.topCenter,
                                colors: [
                                  Colors.black.withOpacity(0.85),
                                  Colors.black.withOpacity(0.15),
                                  Colors.black.withOpacity(0.3),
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
                                  horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: Colors.black.withOpacity(0.85),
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
                  const SizedBox(height: 8),
                  Padding(
                    padding: const EdgeInsets.only(left: 20),
                    child: Text(
                      s.seriesTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFFf3f4f6),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(left: 20, top: 2),
                    child: Text(
                      '👁 ${_fmtViews(s.totalViews)}',
                      style: const TextStyle(
                        fontSize: 10,
                        color: Color(0xFF9ca3af),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Positioned(
              left: 0,
              bottom: 2,
              child: _rankNumber(rank),
            ),
          ],
        ),
      ),
    );
  }

  Widget _rankNumber(int rank) {
    final size = rank >= 10 ? 48.0 : 58.0;
    final baseStyle = TextStyle(
      fontSize: size,
      fontWeight: FontWeight.w900,
      height: 0.85,
    );

    return Stack(
      children: [
        Text(
          '$rank',
          style: baseStyle.copyWith(
            foreground: Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2.5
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

  bool _hasBadges(Series s) {
    return s.dubLang != null || s.dramaOrigin != null;
  }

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
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: Colors.white24),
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
