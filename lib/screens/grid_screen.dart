import 'package:flutter/material.dart';
import '../models/series.dart';
import '../services/watchlist_service.dart';
import '../widgets/series_card.dart';
import 'watch_screen.dart';

class GridScreen extends StatelessWidget {
  final String title;
  final List<Series> series;

  const GridScreen({super.key, required this.title, required this.series});

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.of(context).size.width;
    final cardWidth = (screenWidth - 32 - 14) / 2;
    final gridExtent = cardWidth * 1.5 + 68;

    return Scaffold(
      backgroundColor: const Color(0xFF0c0f16),
      appBar: AppBar(
        backgroundColor: const Color(0xF209090b),
        title: Text(
          title,
          style: const TextStyle(
            fontWeight: FontWeight.w900,
            fontSize: 16,
            color: Colors.white,
          ),
        ),
      ),
      body: series.isEmpty
          ? const Center(
              child: Text(
                'No anime found in this category.',
                style: TextStyle(color: Color(0xFF9ca3af)),
              ),
            )
          : GridView.builder(
              padding: const EdgeInsets.all(16),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                crossAxisSpacing: 14,
                mainAxisSpacing: 16,
                mainAxisExtent: gridExtent,
              ),
              itemCount: series.length,
              itemBuilder: (context, i) => SeriesCard(
                series: series[i],
                onTap: () {
                  Navigator.of(context)
                      .push(MaterialPageRoute(
                        builder: (_) =>
                            WatchScreen(videoId: series[i].firstEpisode.id),
                      ))
                      .then((_) => WatchlistService.loadMyList());
                },
              ),
            ),
    );
  }
}
