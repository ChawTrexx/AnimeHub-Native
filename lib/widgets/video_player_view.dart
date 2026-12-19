import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

class VideoPlayerView extends StatefulWidget {
  final String rawUrl;
  final VoidCallback? onEnded;
  final VoidCallback? onNext;
  final int videoId;

  const VideoPlayerView({
    super.key,
    required this.rawUrl,
    required this.videoId,
    this.onEnded,
    this.onNext,
  });

  @override
  State<VideoPlayerView> createState() => _VideoPlayerViewState();
}

class _VideoPlayerViewState extends State<VideoPlayerView> {
  VideoPlayerController? _controller;
  WebViewController? _webController;
  bool _useWebView = false;
  bool _loading = true;
  bool _showControls = true;
  String? _error;
  String _normalizedUrl = '';
  String _iframeHtml = '';

  @override
  void initState() {
    super.initState();
    _init();
  }

  @override
  void didUpdateWidget(covariant VideoPlayerView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.rawUrl != widget.rawUrl || oldWidget.videoId != widget.videoId) {
      _disposePlayers();
      _init();
    }
  }

  void _disposePlayers() {
    _controller?.removeListener(_onVideoUpdate);
    _controller?.dispose();
    _controller = null;
    _webController = null;
  }

  String _normalizeUrl(String input) {
    final s = input.trim();
    if (s.isEmpty) return '';
    if (s.toLowerCase().startsWith('<iframe')) return s;
    try {
      final uri = Uri.parse(s);
      if (uri.scheme != 'http' && uri.scheme != 'https') return '';
      if (uri.host.endsWith('dropbox.com')) {
        final params = Map<String, String>.from(uri.queryParameters);
        params['raw'] = '1';
        params.remove('dl');
        return uri.replace(queryParameters: params).toString();
      }
      return uri.toString();
    } catch (_) {
      return '';
    }
  }

  bool _isDirectMediaUrl(String url) {
    try {
      final path = Uri.parse(url).path.toLowerCase();
      return RegExp(r'\.(mp4|mkv|webm|m3u8|mov|m4v|ts|flv|avi)$').hasMatch(path) ||
          url.toLowerCase().contains('.m3u8');
    } catch (_) {
      return false;
    }
  }

  bool _isEmbedUrl(String url) {
    final lower = url.toLowerCase();
    return lower.contains('/embed') ||
        lower.contains('player.') ||
        lower.contains('streamtape') ||
        lower.contains('dood') ||
        lower.contains('voe.') ||
        lower.contains('mixdrop') ||
        lower.contains('filemoon') ||
        lower.contains('vidhide') ||
        lower.contains('drive.google.com') ||
        lower.contains('short.icu');
  }

  Future<void> _init() async {
    setState(() {
      _loading = true;
      _error = null;
      _useWebView = false;
      _controller = null;
      _webController = null;
    });

    final raw = widget.rawUrl.trim();
    if (raw.isEmpty) {
      setState(() {
        _loading = false;
        _error = 'Video link empty hai';
      });
      return;
    }

    if (raw.toLowerCase().startsWith('<iframe')) {
      var iframe = raw;
      if (!iframe.toLowerCase().contains('allow=')) {
        iframe = iframe.replaceFirst(
          RegExp(r'<iframe\b', caseSensitive: false),
          '<iframe allow="autoplay; fullscreen; encrypted-media; picture-in-picture"',
        );
      }
      _iframeHtml = iframe;
      await _startWebViewHtml(_wrapHtml(iframe));
      return;
    }

    final normalized = _normalizeUrl(raw);
    if (normalized.isEmpty) {
      setState(() {
        _loading = false;
        _error = 'Invalid video link';
      });
      return;
    }
    _normalizedUrl = normalized;

    if (_isDirectMediaUrl(normalized) && !_isEmbedUrl(normalized)) {
      await _startNativePlayer(normalized);
    } else {
      await _startWebViewUrl(normalized);
    }
  }

  String _wrapHtml(String content) {
    return '''
<!DOCTYPE html>
<html>
<head>
<meta name="viewport" content="width=device-width, initial-scale=1.0, maximum-scale=1.0, user-scalable=no">
<style>
html,body{margin:0;padding:0;background:#000;width:100%;height:100%;overflow:hidden;}
iframe,video{position:absolute;top:0;left:0;width:100%;height:100%;border:0;background:#000;}
</style>
</head>
<body>
$content
</body>
</html>
''';
  }

  Future<WebViewController> _createWebController() async {
    final controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.black)
      ..setUserAgent(
          'Mozilla/5.0 (Linux; Android 13; Redmi 12) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36')
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageFinished: (_) {
            if (mounted) setState(() => _loading = false);
          },
          onWebResourceError: (err) {
            debugPrint('WebView error: ${err.description}');
          },
        ),
      );

    if (controller.platform is AndroidWebViewController) {
      final android = controller.platform as AndroidWebViewController;
      try {
        await android.setMediaPlaybackRequiresUserGesture(false);
        // ❌ setMixedContentMode 3.16.3 me nahi hai, isliye remove kiya
      } catch (_) {}
    }
    return controller;
  }

  Future<void> _startWebViewHtml(String html) async {
    _webController = await _createWebController();
    await _webController!.loadHtmlString(html);
    if (mounted) {
      setState(() {
        _useWebView = true;
        _loading = false;
      });
    }
  }

  Future<void> _startWebViewUrl(String url) async {
    _webController = await _createWebController();
    final content = _isDirectMediaUrl(url)
        ? '<video src="$url" controls autoplay playsinline webkit-playsinline></video>'
        : '<iframe src="$url" allow="autoplay; fullscreen; encrypted-media; picture-in-picture" allowfullscreen></iframe>';
    await _webController!.loadHtmlString(_wrapHtml(content));
    if (mounted) {
      setState(() {
        _useWebView = true;
        _loading = false;
      });
    }
  }

  Future<void> _startNativePlayer(String url) async {
    try {
      final c = VideoPlayerController.networkUrl(Uri.parse(url));
      _controller = c;
      c.addListener(_onVideoUpdate);
      await c.initialize();
      if (!mounted) return;
      if (c.value.hasError) {
        _fallbackToWebView('Native player error: ${c.value.errorDescription}');
        return;
      }
      await c.play();
      setState(() {
        _loading = false;
        _useWebView = false;
      });
    } catch (e) {
      debugPrint('Native video init failed: $e');
      _fallbackToWebView('Codec/Network issue');
    }
  }

  void _fallbackToWebView(String reason) {
    debugPrint('Fallback to WebView: $reason');
    if (_normalizedUrl.isNotEmpty) {
      _startWebViewUrl(_normalizedUrl);
    } else if (_iframeHtml.isNotEmpty) {
      _startWebViewHtml(_wrapHtml(_iframeHtml));
    } else {
      setState(() {
        _loading = false;
        _error = 'Video play nahi ho paya ($reason)';
      });
    }
  }

  void _onVideoUpdate() {
    if (!mounted) return;
    final c = _controller;
    if (c == null) return;
    if (c.value.hasError) {
      _fallbackToWebView(c.value.errorDescription ?? 'Playback error');
      return;
    }
    if (c.value.isInitialized &&
        c.value.duration.inMilliseconds > 0 &&
        c.value.position >= c.value.duration) {
      widget.onEnded?.call();
    }
    setState(() {});
  }

  @override
  void dispose() {
    _disposePlayers();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) {
      return Container(
        color: Colors.black,
        alignment: Alignment.center,
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline, color: Color(0xFFf4b41a), size: 36),
            const SizedBox(height: 8),
            Text(
              _error!,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white70, fontSize: 13),
            ),
            const SizedBox(height: 10),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                ElevatedButton(
                  onPressed: _init,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFf4b41a),
                    foregroundColor: Colors.black,
                  ),
                  child: const Text('Retry'),
                ),
                if (_normalizedUrl.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  OutlinedButton(
                    onPressed: () => _startWebViewUrl(_normalizedUrl),
                    child: const Text('WebView',
                        style: TextStyle(color: Colors.white)),
                  ),
                ],
              ],
            ),
          ],
        ),
      );
    }

    if (_loading) {
      return const ColoredBox(
        color: Colors.black,
        child: Center(
            child: CircularProgressIndicator(color: Color(0xFFf4b41a))),
      );
    }

    if (_useWebView && _webController != null) {
      return WebViewWidget(controller: _webController!);
    }

    final c = _controller;
    if (c == null || !c.value.isInitialized) {
      return const ColoredBox(
        color: Colors.black,
        child: Center(
            child: CircularProgressIndicator(color: Color(0xFFf4b41a))),
      );
    }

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
                      colors: [Colors.transparent, Colors.black.withOpacity(0.92)],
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
                          if (widget.onNext != null)
                            IconButton(
                              icon: const Icon(Icons.skip_next,
                                  color: Colors.white),
                              onPressed: widget.onNext,
                            ),
                          IconButton(
                            icon: const Icon(Icons.language,
                                color: Colors.white70, size: 18),
                            tooltip: 'WebView Player',
                            onPressed: () => _startWebViewUrl(_normalizedUrl),
                          ),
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
