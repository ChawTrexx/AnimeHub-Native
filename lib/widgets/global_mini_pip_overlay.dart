import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';
import 'package:webview_flutter/webview_flutter.dart';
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
    final v = _manager.video;
    if (v == null) return;

    if (_manager.isWebMode) {
      final wc = _manager.detachWebController();
      if (wc == null) return;
      widget.navigatorKey.currentState?.push(
        MaterialPageRoute(
          builder: (_) => WatchScreen(
            videoId: v.id,
            presetWebController: wc,
            presetVideo: v,
          ),
        ),
      );
      return;
    }

    final c = _manager.detachController();
    if (c == null) return;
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

    final media = MediaQuery.of(context);
    final size = media.size;
    final padding = media.padding;

    const width = 200.0;
    final ar = _manager.aspectRatio;
    final height = (width / ar).clamp(112.0, 230.0);

    final minX = 8.0;
    final maxX = (size.width - width - 8).clamp(8.0, double.infinity);
    final minY = padding.top + 12.0;
    final maxY = (size.height - height - padding.bottom - 24)
        .clamp(minY, double.infinity);

    double x;
    double y;
    if (_manager.hasCustomPosition) {
      x = _manager.position.dx.clamp(minX, maxX);
      y = _manager.position.dy.clamp(minY, maxY);
    } else {
      // ✅ Right-Bottom corner default
      x = maxX;
      y = maxY;
    }

    return Positioned(
      left: x,
      top: y,
      child: Material(
        color: Colors.transparent,
        child: GestureDetector(
          onPanUpdate: (details) {
            final nx = (x + details.delta.dx).clamp(minX, maxX);
            final ny = (y + details.delta.dy).clamp(minY, maxY);
            _manager.updatePosition(Offset(nx, ny));
          },
          child: Container(
            width: width,
            height: height,
            decoration: BoxDecoration(
              color: Colors.black,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: const Color(0xFFf4b41a).withOpacity(0.9),
                width: 1.6,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.8),
                  blurRadius: 22,
                  offset: const Offset(0, 8),
                )
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12.4),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (_manager.isWebMode && _manager.webController != null)
                    WebViewWidget(controller: _manager.webController!)
                  else if (_manager.controller != null &&
                      _manager.controller!.value.isInitialized)
                    FittedBox(
                      fit: BoxFit.contain,
                      child: SizedBox(
                        width: _manager.controller!.value.size.width,
                        height: _manager.controller!.value.size.height,
                        child: VideoPlayer(_manager.controller!),
                      ),
                    ),

                  Positioned.fill(
                    child: GestureDetector(
                      behavior: HitTestBehavior.translucent,
                      onTap: _expand,
                    ),
                  ),

                  Positioned(
                    top: 6,
                    right: 6,
                    child: GestureDetector(
                      onTap: _manager.close,
                      child: Container(
                        width: 26,
                        height: 26,
                        decoration: BoxDecoration(
                          color: Colors.black.withOpacity(0.72),
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white24),
                        ),
                        child: const Icon(Icons.close,
                            size: 15, color: Colors.white),
                      ),
                    ),
                  ),

                  Positioned(
                    bottom: 8,
                    left: 8,
                    child: GestureDetector(
                      onTap: _manager.togglePlay,
                      child: Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          color: const Color(0xFFf4b41a),
                          shape: BoxShape.circle,
                          boxShadow: const [
                            BoxShadow(color: Colors.black54, blurRadius: 8)
                          ],
                        ),
                        child: Icon(
                          _manager.isPlaying
                              ? Icons.pause
                              : Icons.play_arrow,
                          size: 20,
                          color: const Color(0xFF0a0a0a),
                        ),
                      ),
                    ),
                  ),

                  Positioned(
                    bottom: 10,
                    right: 8,
                    child: GestureDetector(
                      onTap: _expand,
                      child: Container(
                        padding: const EdgeInsets.all(5),
                        decoration: BoxDecoration(
                          color: Colors.black.withOpacity(0.65),
                          borderRadius: BorderRadius.circular(7),
                          border: Border.all(color: Colors.white24),
                        ),
                        child: const Icon(
                          Icons.open_in_full,
                          size: 14,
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
