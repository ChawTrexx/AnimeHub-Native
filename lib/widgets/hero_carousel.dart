import 'dart:async';
import 'package:flutter/material.dart';
import '../models/series.dart';
import 'fast_thumb.dart';

class HeroCarousel extends StatefulWidget {
  final List<Series> series;
  final void Function(Series s) onWatch;

  const HeroCarousel({super.key, required this.series, required this.onWatch});

  @override
  State<HeroCarousel> createState() => _HeroCarouselState();
}

class _HeroCarouselState extends State<HeroCarousel> {
  late PageController _controller;
  int _index = 0;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _controller = PageController();
    _startAuto();
  }

  void _startAuto() {
    _timer?.cancel();
    if (widget.series.length > 1) {
      _timer = Timer.periodic(const Duration(seconds: 10), (_) {
        if (!mounted) return;
        final next = (_index + 1) % widget.series.length;
        _controller.animateToPage(
          next,
          duration: const Duration(milliseconds: 500),
          curve: Curves.easeOut,
        );
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.series.isEmpty) {
      return const AspectRatio(
        aspectRatio: 16 / 9.5,
        child: ColoredBox(color: Color(0xFF141923)),
      );
    }

    return AspectRatio(
      aspectRatio: 16 / 9.5,
      child: Stack(
        children: [
          PageView.builder(
            controller: _controller,
            itemCount: widget.series.length,
            onPageChanged: (i) => setState(() => _index = i),
            itemBuilder: (context, i) => _buildSlide(widget.series[i], i),
          ),
          Positioned(
            right: 12,
            bottom: 12,
            child: Row(
              children: [
                _arrow(Icons.chevron_left, () {
                  final prev = (_index - 1 + widget.series.length) %
                      widget.series.length;
                  _controller.animateToPage(prev,
                      duration: const Duration(milliseconds: 400),
                      curve: Curves.easeOut);
                }),
                const SizedBox(width: 8),
                _arrow(Icons.chevron_right, () {
                  final next = (_index + 1) % widget.series.length;
                  _controller.animateToPage(next,
                      duration: const Duration(milliseconds: 400),
                      curve: Curves.easeOut);
                }),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSlide(Series s, int i) {
    final thumb = s.firstEpisode.thumbnail ?? s.latestEpisode.thumbnail ?? '';
    return Stack(
      fit: StackFit.expand,
      children: [
        const ColoredBox(color: Color(0xFF141923)),
        if (thumb.isNotEmpty)
          FastThumb(
            url: thumb,
            memCacheWidth: 800,
            freezeGif: i != _index,
          ),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.centerLeft,
              end: Alignment.centerRight,
              colors: [
                const Color(0xF209090b),
                const Color(0x8009090b),
                Colors.transparent,
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 260),
                child: Text(
                  s.displayTitle.toUpperCase(),
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.w900,
                    height: 1.06,
                    color: Colors.white,
                    letterSpacing: -0.5,
                    shadows: [
                      Shadow(color: Colors.black, blurRadius: 10),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Text('★ ${s.rating}',
                      style: const TextStyle(
                          color: Color(0xFFf4b41a),
                          fontSize: 14,
                          fontWeight: FontWeight.w800)),
                  const SizedBox(width: 14),
                  Text('${s.year}',
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 14,
                          fontWeight: FontWeight.w800)),
                ],
              ),
              const SizedBox(height: 16),
              ElevatedButton.icon(
                onPressed: () => widget.onWatch(s),
                icon: const Icon(Icons.play_arrow, size: 16),
                label: const Text('Watch Now',
                    style: TextStyle(fontWeight: FontWeight.w800)),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFf4b41a),
                  foregroundColor: const Color(0xFF0c0f16),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8)),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _arrow(IconData icon, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(
          color: const Color(0xCC09090b),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: Colors.white24),
        ),
        child: Icon(icon, color: Colors.white, size: 22),
      ),
    );
  }
}
