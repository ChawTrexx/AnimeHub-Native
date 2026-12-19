import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

class DrawerMenu extends StatelessWidget {
  final void Function(String) onNavigate;

  const DrawerMenu({super.key, required this.onNavigate});

  @override
  Widget build(BuildContext context) {
    return Drawer(
      backgroundColor: const Color(0xF20e0e12),
      child: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Row(
              children: [
                const Text.rich(
                  TextSpan(
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w900,
                      letterSpacing: -0.5,
                    ),
                    children: [
                      TextSpan(text: 'Anime', style: TextStyle(color: Colors.white)),
                      TextSpan(
                          text: 'Hub',
                          style: TextStyle(color: Color(0xFFf4b41a))),
                    ],
                  ),
                ),
                const Spacer(),
                IconButton(
                  icon: const Icon(Icons.close, color: Colors.white70),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
            const SizedBox(height: 12),
            const Divider(color: Colors.white12),
            const SizedBox(height: 12),
            _nav(context, 'Home', 'home'),
            _nav(context, 'Top 10 & Trending', 'trending'),
            _section('Dubs'),
            _nav(context, 'Eng Dub', 'engdub'),
            _nav(context, 'Hindi Dub', 'hindidub'),
            _section('Drama'),
            _nav(context, 'All Drama', 'drama'),
            _nav(context, 'K-Drama (Korean)', 'kdrama'),
            _nav(context, 'C-Drama (Chinese)', 'cdrama'),
            _section('Library'),
            _nav(context, 'All Anime (A–Z)', 'anime'),
            _nav(context, 'Recently Added', 'recent'),
            _nav(context, 'My Watchlist', 'mylist'),
            _section('Get App'),
            GestureDetector(
              onTap: () => launchUrl(Uri.parse(
                  'https://github.com/ChawTrexx/animehub-android/releases/download/v1.0.0/Animehub.apk')),
              child: Container(
                margin: const EdgeInsets.symmetric(vertical: 6),
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(colors: [
                    Color(0xFFf4b41a),
                    Color(0xFFfbbf24),
                  ]),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Row(
                  children: [
                    Icon(Icons.android, color: Colors.black),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Download APK (Android)',
                        style: TextStyle(
                          fontWeight: FontWeight.w900,
                          color: Color(0xFF0c0f16),
                          fontSize: 13,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _section(String label) => Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
        child: Text(
          label.toUpperCase(),
          style: const TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w800,
            color: Color(0xFF71717a),
            letterSpacing: 1,
          ),
        ),
      );

  Widget _nav(BuildContext context, String label, String key) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: InkWell(
        onTap: () {
          Navigator.of(context).pop();
          onNavigate(key);
        },
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Text(
            label,
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: Colors.white,
            ),
          ),
        ),
      ),
    );
  }
}
