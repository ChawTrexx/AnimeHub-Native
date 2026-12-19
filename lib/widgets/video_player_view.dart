import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';
import 'package:webview_flutter/webview_flutter.dart';

class VideoPlayerView extends StatefulWidget {
  final String url;
  final VoidCallback? onEnded;

  const VideoPlayerView({super.key, required this.url, this.onEnded});

  @override
  State<VideoPlayerView> createState() => _VideoPlayerViewState();
}

class _VideoPlayerViewState extends State<VideoPlayerView> {
  VideoPlayerController? _controller;
  WebViewController? _webController;
  bool _isIframe = false;
  bool _ready = false;
  bool _showControls = true;

  @override
  void initState() {
    super.initState();
    _init();
  }

  bool _looksLikeIframe(String url) {
    final s = url.trim().toLowerCase();
    return s.startsWith('<iframe') ||
        s.contains('/embed') ||
        s.contains('player.') ||
        s.contains('streamtape') ||
        s.contains('dood') ||
        s.contains('voe') ||
        s.contains('mixdrop');
  }

  Future<void> _init() async {
    _isIframe = _looksLikeIframe(widget.url);

    if (_isIframe) {
      String html;
      if (widget.url.trimLeft().toLowerCase().startsWith('<iframe')) {
        html = '<!DOCTYPE html><html><body style="margin:0;background:#000;">'
            '${widget.url}</body></html>';
      } else {
        html = '<!DOCTYPE html><html><body style="margin:0;background:#000;">'
            '<iframe src="${widget.url}" style="position:absolute;inset:0;'
            'width:100%;height:100%;border:0;" allowfullscreen '
            'allow="autoplay; fullscreen; encrypted-media"></iframe>'
            '</body></html>';
      }
      _webController = WebViewController()
        ..setJavaScriptMode(JavaScriptMode.unrestricted)
        ..setBackgroundColor(Colors.black)
        ..loadHtmlString(html);
      if (mounted) setState(() => _ready = true);
    } else {
      _controller = VideoPlayerController.networkUrl(Uri.parse(widget.url));
      try {
        await _controller!.initialize();
        _controller!.addListener(_onVideoUpdate);
        _controller!.play();
        if (mounted) setState(() => _ready = true);
      } catch (e) {
        debugPrint('Video init failed: $e');
      }
    }
  }

  void _onVideoUpdate() {
    if (!mounted) return;
    final c = _controller;
    if (c == null) return;
    if (c.value.isInitialized && c.value.position >= c.value.duration &&
        c.value.duration.inMilliseconds > 0) {
      widget.onEnded?.call();
    }
    setState(() {});
  }

  @override
  void dispose() {
    _controller?.removeListener(_onVideoUpdate);
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_ready) {
      return const ColoredBox(
        color: Colors.black,
        child: Center(
          child: CircularProgressIndicator(color: Color(0xFFf4b41a)),
        ),
      );
    }

    if (_isIframe) {
      return WebViewWidget(controller: _webController!);
    }

    final c = _controller!;
    return GestureDetector(
      onTap: () => setState(() => _showControls = !_showControls),
      child: Container(
        color: Colors.black,
        child: Stack(
          alignment: Alignment.center,
          children: [
            Center(
              child: AspectRatio(
                aspectRatio: c.value.aspectRatio,
                child: VideoPlayer(c),
              ),
            ),
            if (_showControls)
              Positioned(
                bottom: 0,
                left: 0,
                right: 0,
                child: Container(
                  padding: const EdgeInsets.fromLTRB(12, 24, 12, 10),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.transparent,
                        Colors.black.withOpacity(0.9),
                      ],
                    ),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          IconButton(
                            icon: Icon(
                              c.value.isPlaying
                                  ? Icons.pause
                                  : Icons.play_arrow,
                              color: Colors.white,
                            ),
                            onPressed: () {
                              c.value.isPlaying ? c.pause() : c.play();
                              setState(() {});
                            },
                          ),
                          Text(
                            '${_fmt(c.value.position)} / ${_fmt(c.value.duration)}',
                            style: const TextStyle(
                                color: Colors.white, fontSize: 12),
                          ),
                          const Spacer(),
                          const Icon(Icons.volume_up,
                              color: Colors.white, size: 18),
                          const SizedBox(width: 6),
                          const Icon(Icons.fullscreen,
                              color: Colors.white, size: 18),
                        ],
                      ),
                      const SizedBox(height: 4),
                      VideoProgressIndicator(
                        c,
                        allowScrubbing: true,
                        colors: const VideoProgressColors(
                          playedColor: Color(0xFFf4b41a),
                          bufferedColor: Colors.white30,
                          backgroundColor: Colors.white12,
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

  String _fmt(Duration d) {
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$m:$s';
  }
}
