import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

class DrawerMenu extends StatelessWidget {
  final void Function(String) onNavigate;
  final int watchlistCount;

  const DrawerMenu({
    super.key,
    required this.onNavigate,
    required this.watchlistCount,
  });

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
                      fontSize: 20,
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
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: const Color(0xFF1c2230),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: Colors.white10),
                  ),
                  child: IconButton(
                    padding: EdgeInsets.zero,
                    icon: const Icon(Icons.close, color: Colors.white70, size: 16),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            const Divider(color: Colors.white10),
            const SizedBox(height: 10),
            _nav(context, 'Home', 'home', active: true),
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
            _nav(context, 'My Watchlist', 'mylist', badge: watchlistCount),
            _section('Get App'),
            GestureDetector(
              onTap: () => launchUrl(
                Uri.parse(
                  'https://github.com/ChawTrexx/animehub-android/releases/download/v1.0.0/Animehub.apk',
                ),
                mode: LaunchMode.externalApplication,
              ),
              child: Container(
                margin: const EdgeInsets.symmetric(vertical: 6),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(colors: [
                    Color(0xFFf4b41a),
                    Color(0xFFfbbf24),
                  ]),
                  borderRadius: BorderRadius.circular(12),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFFf4b41a).withOpacity(0.25),
                      blurRadius: 16,
                      offset: const Offset(0, 6),
                    )
                  ],
                ),
                child: const Row(
                  children: [
                    Icon(Icons.android, color: Color(0xFF0c0f16), size: 18),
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
                    Text(
                      'FREE',
                      style: TextStyle(
                        fontSize: 9,
                        fontWeight: FontWeight.w900,
                        color: Color(0x660c0f16),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 4),
              child: Text(
                'Install the AnimeHub Android app for faster streaming & episode updates.',
                style: TextStyle(fontSize: 11, color: Color(0xFF71717a), height: 1.3),
              ),
            ),
            const SizedBox(height: 18),
            const Divider(color: Colors.white10),
            const Padding(
              padding: EdgeInsets.only(top: 10),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('© 2026 Anime Hub',
                      style: TextStyle(fontSize: 11, color: Color(0xFF9ca3af))),
                  Text('HD Stream',
                      style: TextStyle(fontSize: 10, color: Color(0xFF71717a))),
                ],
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
            letterSpacing: 0.9,
          ),
        ),
      );

  Widget _nav(BuildContext context, String label, String key,
      {bool active = false, int? badge}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: InkWell(
        onTap: () {
          Navigator.of(context).pop();
          onNavigate(key);
        },
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          decoration: BoxDecoration(
            color: active ? const Color(0x26f4b41a) : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
            border: active ? Border.all(color: const Color(0x33f4b41a)) : null,
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                    color: active ? const Color(0xFFf4b41a) : const Color(0xFFe4e4e7),
                  ),
                ),
              ),
              if (badge != null)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: Colors.white.withOpacity(0.08),
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(
                    '$badge',
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFFf4b41a),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
