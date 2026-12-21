import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';
import '../screens/watch_screen.dart';
import '../services/mini_player_manager.dart';

class GlobalMiniPipOverlay extends StatefulWidget {
  final GlobalKey<NavigatorState> navigatorKey;

  const GlobalMiniPipOverlay({super.key, required this.navigatorKey});

  @override
  State<GlobalMiniPipOverlay> createState() => _GlobalMiniPipOverlayState();
}

class _GlobalMiniPipOverlayState extends State<GlobalMiniPipOverlay> {
  final MiniPlayerManager _manager = MiniPlayerManager.instance;

  @override
  void initState() {
    super.initState();
    _manager.addListener(_onChange);
  }

  @override
  void dispose() {
    _manager.removeListener(_onChange);
    super.dispose();
  }

  void _onChange() {
    if (mounted) setState(() {});
  }

  void _expand() {
    final c = _manager.detachController();
    final v = _manager.video;
    if (c == null || v == null) return;

    widget.navigatorKey.currentState?.push(
      MaterialPageRoute(
        builder: (_) => WatchScreen(
          videoId: v.id,
          presetController: c,
          presetVideo: v,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_manager.isActive) return const SizedBox.shrink();

    final media = MediaQuery.of(context).size;
    final width = 190.0;
    final ar = _manager.aspectRatio;
    final height = (width / ar).clamp(95.0, 220.0);

    final x = _manager.position.dx.clamp(8.0, media.width - width - 8);
    final y = _manager.position.dy.clamp(70.0, media.height - height - 24);

    return Positioned(
      left: x,
      top: y,
      child: Material(
        color: Colors.transparent,
        child: GestureDetector(
          onPanUpdate: (details) {
            _manager.updatePosition(
              Offset(
                (_manager.position.dx + details.delta.dx)
                    .clamp(8.0, media.width - width - 8),
                (_manager.position.dy + details.delta.dy)
                    .clamp(70.0, media.height - height - 24),
              ),
            );
          },
          child: Container(
            width: width,
            height: height,
            decoration: BoxDecoration(
              color: Colors.black,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: const Color(0xFFf4b41a).withOpacity(0.85),
                width: 1.5,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.75),
                  blurRadius: 20,
                  offset: const Offset(0, 8),
                )
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10.5),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (_manager.controller != null &&
                      _manager.controller!.value.isInitialized)
                    FittedBox(
                      fit: BoxFit.contain,
                      child: SizedBox(
                        width: _manager.controller!.value.size.width,
                        height: _manager.controller!.value.size.height,
                        child: VideoPlayer(_manager.controller!),
                      ),
                    ),

                  // Tap to expand
                  Positioned.fill(
                    child: GestureDetector(
                      behavior: HitTestBehavior.translucent,
                      onTap: _expand,
                    ),
                  ),

                  // Close button
                  Positioned(
                    top: 4,
                    right: 4,
                    child: GestureDetector(
                      onTap: _manager.close,
                      child: Container(
                        width: 24,
                        height: 24,
                        decoration: BoxDecoration(
                          color: Colors.black.withOpacity(0.7),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(Icons.close,
                            size: 14, color: Colors.white),
                      ),
                    ),
                  ),

                  // Play/Pause button
                  Positioned(
                    bottom: 6,
                    left: 6,
                    child: GestureDetector(
                      onTap: _manager.togglePlay,
                      child: Container(
                        width: 30,
                        height: 30,
                        decoration: BoxDecoration(
                          color: const Color(0xFFf4b41a),
                          shape: BoxShape.circle,
                          boxShadow: const [
                            BoxShadow(color: Colors.black54, blurRadius: 6)
                          ],
                        ),
                        child: Icon(
                          _manager.isPlaying
                              ? Icons.pause
                              : Icons.play_arrow,
                          size: 18,
                          color: const Color(0xFF0a0a0a),
                        ),
                      ),
                    ),
                  ),

                  // Expand icon hint
                  Positioned(
                    bottom: 10,
                    right: 8,
                    child: GestureDetector(
                      onTap: _expand,
                      child: Container(
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(
                          color: Colors.black.withOpacity(0.6),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: const Icon(
                          Icons.open_in_full,
                          size: 13,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
