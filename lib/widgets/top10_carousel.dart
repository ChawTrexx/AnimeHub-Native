import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';
import '../models/series.dart';

class Top10Carousel extends StatelessWidget {
  final List<Series> series;
  final void Function(Series s) onTap;

  const Top10Carousel({super.key, required this.series, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 260,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        itemCount: series.length,
        separatorBuilder: (_, __) => const SizedBox(width: 12),
        itemBuilder: (context, i) {
          final s = series[i];
          final rank = i + 1;
          final thumb = s.secondEpisode.thumbnail ?? s.firstEpisode.thumbnail ?? '';

          return GestureDetector(
            onTap: () => onTap(s),
            child: SizedBox(
              width: 132,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SizedBox(height: 24),
                      AspectRatio(
                        aspectRatio: 2 / 3,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              Container(color: const Color(0xFF1c2230)),
                              if (thumb.isNotEmpty)
                                CachedNetworkImage(
                                  imageUrl: thumb,
                                  fit: BoxFit.cover,
                                ),
                              Positioned(
                                top: 6,
                                right: 6,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: Colors.black87,
                                    borderRadius: BorderRadius.circular(99),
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
                                    '${s.epCount} ${s.epCount == 1 ? 'EP' : 'EPS'}',
                                    style: const TextStyle(
                                      fontSize: 9,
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
                      Text(
                        s.seriesTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFFe4e4e7),
                        ),
                      ),
                      Text(
                        '👁 ${_fmtViews(s.totalViews)}',
                        style: const TextStyle(
                          fontSize: 10,
                          color: Color(0xFFa1a1aa),
                        ),
                      ),
                    ],
                  ),
                  Positioned(
                    bottom: 40,
                    left: -4,
                    child: Text(
                      '$rank',
                      style: TextStyle(
                        fontSize: rank >= 10 ? 48 : 58,
                        fontWeight: FontWeight.w900,
                        height: 0.85,
                        color: Colors.transparent,
                        shadows: const [
                          Shadow(color: Colors.white, blurRadius: 0)
                        ],
                        foreground: Paint()
                          ..style = PaintingStyle.stroke
                          ..strokeWidth = 2
                          ..color = Colors.white,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  String _fmtViews(int v) {
    if (v >= 1000000) return '${(v / 1000000).toStringAsFixed(1)}M';
    if (v >= 1000) return '${(v / 1000).toStringAsFixed(1)}K';
    return '$v';
  }
}
