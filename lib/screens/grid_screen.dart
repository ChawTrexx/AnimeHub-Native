import 'package:flutter/material.dart';
import '../models/series.dart';
import '../widgets/series_card.dart';
import 'watch_screen.dart';

class GridScreen extends StatelessWidget {
  final String title;
  final List<Series> series;

  const GridScreen({super.key, required this.title, required this.series});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0c0f16),
      appBar: AppBar(
        backgroundColor: const Color(0xF209090b),
        title: Text(title,
            style: const TextStyle(
                fontWeight: FontWeight.w900, fontSize: 16, color: Colors.white)),
      ),
      body: GridView.builder(
        padding: const EdgeInsets.all(16),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
          crossAxisSpacing: 14,
          mainAxisSpacing: 16,
          childAspectRatio: 0.55,
        ),
        itemCount: series.length,
        itemBuilder: (context, i) => SeriesCard(
          series: series[i],
          onTap: () => Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => WatchScreen(videoId: series[i].firstEpisode.id),
          )),
        ),
      ),
    );
  }
}
