import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:floating/floating.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:video_player/video_player.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';
import '../services/grouping.dart';

class VideoPlayerView extends StatefulWidget {
  final String rawUrl;
  final int videoId;
  final bool isPip;
  final List<String> availableLangs;
  final String? selectedLang;
  final void Function(String lang)? onSelectLang;
  final VoidCallback? onNext;
  final VoidCallback? onEnded;
  final void Function(double aspectRatio)? onAspectRatio;

  const VideoPlayerView({
    super.key,
    required this.rawUrl,
    required this.videoId,
    this.isPip = false,
    this.availableLangs = const [],
    this.selectedLang,
    this.onSelectLang,
    this.onNext,
    this.onEnded,
    this.onAspectRatio,
  });

  @override
  State<VideoPlayerView> createState() => _VideoPlayerViewState();
}

class _VideoPlayerViewState extends State<VideoPlayerView> {
  final Floating _floating = Floating();

  VideoPlayerController? _controller;
  WebViewController? _webController;
  bool _useWebView = false;
  bool _loading = true;
  String? _error;
  String? _errorLink;
  String _normalizedUrl = '';
  String _iframeHtml = '';

  bool _controlsVisible = true;
  bool _showBigPlay = false;
  bool _mutedFallback = false;
  bool _showUnmuteChip = false;
  bool _isFullscreen = false;
  OverlayEntry? _fsOverlay;

  double _progress = 0.30;
  String _loadSub = 'Connecting…';

  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  Duration _buffered = Duration.zero;

  bool _isPlaying = false;
  int _speedIdx = 0;
  static const List<double> _speedList = [1, 1.25, 1.5, 1.75, 2, 0.75];
  bool _muted = false;
  bool _autoPipEnabled = false; // ✅ auto PiP state

  bool _dragging = false;
  double _dragFraction = 0;

  Timer? _hideTimer;
  Timer? _saveTimer;
  DateTime _lastSetState = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime? _lastTapTime;
  int _lastTapRegion = -1;

  double get _currentSpeed => _speedList[_speedIdx];

  @override
  void initState() {
    super.initState();
    _init();
  }

  @override
  void didUpdateWidget(covariant VideoPlayerView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.rawUrl != widget.rawUrl || oldWidget.videoId != widget.videoId) {
      _disposeMedia();
      _init();
    }
  }

  void _update(VoidCallback fn) {
    if (!mounted) return;
    setState(fn);
    _fsOverlay?.markNeedsBuild();
  }

  void _disposeMedia() {
    _setAutoPip(false);
    _controller?.removeListener(_onVideoTick);
    _controller?.dispose();
    _controller = null;
    _webController = null;
    _hideTimer?.cancel();
    _saveTimer?.cancel();
  }

  Rational _playerRational() {
    final c = _controller;
    final ar = (c != null && c.value.isInitialized) ? c.value.aspectRatio : 16 / 9;
    if (ar.isFinite && ar > 0.3 && ar < 4.0) {
      return Rational((ar * 100).round(), 100);
    }
    return const Rational(16, 9);
  }

  // ✅ Auto PiP on minimize (Home / switch app)
  Future<void> _setAutoPip(bool enable) async {
    if (_useWebView) return; // WebView / iframe me native PiP support nahi
    try {
      if (enable) {
        if (_autoPipEnabled) return;
        final avail = await _floating.isPipAvailable;
        if (!avail) return;
        await _floating.enable(
          PipOnUserLeaveHint(),
          aspectRatio: _playerRational(),
        );
        _autoPipEnabled = true;
      } else {
        if (!_autoPipEnabled) return;
        await _floating.disable();
        _autoPipEnabled = false;
      }
    } catch (e) {
      debugPrint('Auto PiP config error: $e');
    }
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
    _update(() {
      _loading = true;
      _error = null;
      _errorLink = null;
      _useWebView = false;
      _showBigPlay = false;
      _mutedFallback = false;
      _showUnmuteChip = false;
      _progress = 0.30;
      _loadSub = 'Starting playback…';
      _position = Duration.zero;
      _duration = Duration.zero;
      _buffered = Duration.zero;
      _isPlaying = false;
      _speedIdx = 0;
      _muted = false;
      _controller = null;
      _webController = null;
    });

    final raw = widget.rawUrl.trim();
    if (raw.isEmpty) {
      _update(() {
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
      _update(() {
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
            _update(() {
              _loading = false;
            });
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
      } catch (_) {}
    }
    return controller;
  }

  Future<void> _startWebViewHtml(String html) async {
    _webController = await _createWebController();
    await _webController!.loadHtmlString(html);
    _update(() {
      _useWebView = true;
      _loading = false;
    });
  }

  Future<void> _startWebViewUrl(String url) async {
    _webController = await _createWebController();
    final content = _isDirectMediaUrl(url)
        ? '<video src="$url" controls autoplay playsinline webkit-playsinline></video>'
        : '<iframe src="$url" allow="autoplay; fullscreen; encrypted-media; picture-in-picture" allowfullscreen></iframe>';
    await _webController!.loadHtmlString(_wrapHtml(content));
    _update(() {
      _useWebView = true;
      _loading = false;
    });
  }

  Future<void> _startNativePlayer(String url) async {
    try {
      final c = VideoPlayerController.networkUrl(
        Uri.parse(url),
        videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
      );
      _controller = c;
      c.addListener(_onVideoTick);
      await c.initialize();

      if (!mounted) return;
      if (c.value.hasError) {
        _fallbackToWebView('Native player error: ${c.value.errorDescription}');
        return;
      }

      final ar = c.value.aspectRatio;
      if (ar.isFinite && ar >= 0.4 && ar <= 3.2) {
        widget.onAspectRatio?.call(ar);
      }

      try {
        final prefs = await SharedPreferences.getInstance();
        final saved = prefs.getInt('ah_pos_${widget.videoId}') ?? 0;
        if (saved > 5 && c.value.duration.inSeconds > saved + 10) {
          await c.seekTo(Duration(seconds: saved));
        }
      } catch (_) {}

      _update(() {
        _loading = false;
        _useWebView = false;
        _progress = 1.0;
        _loadSub = 'Ready';
      });
      _hideLoaderDelayed();

      try {
        await c.setVolume(1);
        await c.play();
        _update(() => _muted = false);
        await _setAutoPip(true); // ✅ play hote hi auto-PiP arm
      } catch (_) {
        try {
          await c.setVolume(0);
          await c.play();
          _update(() {
            _mutedFallback = true;
            _showUnmuteChip = true;
            _muted = true;
          });
          await _setAutoPip(true);
        } catch (_) {
          _update(() {
            _showBigPlay = true;
          });
        }
      }

      Timer(const Duration(milliseconds: 2200), () {
        if (!mounted) return;
        final ctrl = _controller;
        if (ctrl != null &&
            ctrl.value.isInitialized &&
            ctrl.value.size.width == 0 &&
            !ctrl.value.hasError) {
          _fallbackToWebView('Format not supported (codec issue)');
        }
      });

      _saveTimer = Timer.periodic(const Duration(seconds: 5), (_) {
        _savePosition();
      });
    } catch (e) {
      debugPrint('Native video init failed: $e');
      _fallbackToWebView('Codec/Network issue');
    }
  }

  void _hideLoaderDelayed() {
    Future.delayed(const Duration(milliseconds: 120), () {
      if (mounted) {
        _update(() {
          _loading = false;
        });
      }
    });
  }

  void _fallbackToWebView(String reason) {
    debugPrint('Fallback to WebView: $reason');
    _setAutoPip(false);
    if (_normalizedUrl.isNotEmpty) {
      _startWebViewUrl(_normalizedUrl);
    } else if (_iframeHtml.isNotEmpty) {
      _startWebViewHtml(_wrapHtml(_iframeHtml));
    } else {
      _update(() {
        _loading = false;
        _error = 'Video play nahi ho paya ($reason)';
        _errorLink = _normalizedUrl;
      });
    }
  }

  void _onVideoTick() {
    final c = _controller;
    if (c == null || !mounted) return;

    if (c.value.hasError) {
      _fallbackToWebView(c.value.errorDescription ?? 'Playback error');
      return;
    }

    final now = DateTime.now();
    if (now.difference(_lastSetState).inMilliseconds < 100 &&
        c.value.isPlaying == _isPlaying) {
      return;
    }
    _lastSetState = now;

    final val = c.value;
    final pos = val.position;
    final dur = val.duration;
    final buf = val.buffered.isNotEmpty ? val.buffered.last.end : Duration.zero;

    if (val.isInitialized && dur.inMilliseconds > 0) {
      if (!_isPlaying && val.isPlaying) {
        _update(() {
          _isPlaying = true;
          _showBigPlay = false;
        });
        _scheduleHide();
        _setAutoPip(true); // ✅ resume/play par auto PiP on
      } else if (_isPlaying && !val.isPlaying) {
        _update(() {
          _isPlaying = false;
          if (!val.isCompleted && val.isInitialized) _showBigPlay = true;
        });
        _hideTimer?.cancel();
        _setAutoPip(false); // ✅ pause par auto PiP off
      }
    }

    _update(() {
      _position = pos;
      _duration = dur;
      _buffered = buf;
      _isPlaying = val.isPlaying;
    });

    if (val.isInitialized &&
        dur.inMilliseconds > 0 &&
        pos >= dur &&
        dur > Duration.zero) {
      _clearPosition();
      _setAutoPip(false);
      widget.onEnded?.call();
    }
  }

  Future<void> _savePosition() async {
    final c = _controller;
    if (c == null || !c.value.isInitialized) return;
    final dur = c.value.duration;
    final pos = c.value.position;
    if (dur.inSeconds > 0 && pos.inSeconds > 5) {
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setInt('ah_pos_${widget.videoId}', pos.inSeconds);
      } catch (_) {}
    }
  }

  Future<void> _clearPosition() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('ah_pos_${widget.videoId}');
    } catch (_) {}
  }

  void _scheduleHide() {
    _hideTimer?.cancel();
    if (_controller == null || !_isPlaying) return;
    _hideTimer = Timer(const Duration(milliseconds: 2800), () {
      if (mounted && _isPlaying) {
        _update(() => _controlsVisible = false);
      }
    });
  }

  void _showControlsTemporarily() {
    _update(() => _controlsVisible = true);
    _scheduleHide();
  }

  void _togglePlay() {
    final c = _controller;
    if (c == null) return;
    if (c.value.isPlaying) {
      c.pause();
      _setAutoPip(false);
    } else {
      if (_mutedFallback) _unmute();
      c.play();
      _setAutoPip(true);
    }
    _showControlsTemporarily();
  }

  void _unmute() {
    final c = _controller;
    if (c == null) return;
    c.setVolume(1);
    _update(() {
      _mutedFallback = false;
      _showUnmuteChip = false;
      _muted = false;
    });
  }

  void _seekRelative(int seconds) {
    final c = _controller;
    if (c == null || !c.value.isInitialized) return;
    final dur = c.value.duration;
    var target = c.value.position + Duration(seconds: seconds);
    if (target < Duration.zero) target = Duration.zero;
    if (target > dur) target = dur;
    c.seekTo(target);
    _showControlsTemporarily();
  }

  void _cycleSpeed() {
    _speedIdx = (_speedIdx + 1) % _speedList.length;
    final s = _speedList[_speedIdx];
    _controller?.setPlaybackSpeed(s);
    _update(() {});
    _showToast('Speed ${s}x');
  }

  void _toggleMute() {
    final c = _controller;
    if (c == null) return;
    final newMuted = !(_muted || _mutedFallback);
    c.setVolume(newMuted ? 0 : 1);
    _update(() {
      _muted = newMuted;
      if (!newMuted) {
        _mutedFallback = false;
        _showUnmuteChip = false;
      }
    });
  }

  // ===================== ✅ MANUAL PIP BUTTON =====================
  Future<void> _enterPip() async {
    final c = _controller;
    if (c == null || !c.value.isInitialized) {
      _showToast('Play video first to use PiP');
      return;
    }

    if (_isFullscreen) _exitFullscreen();

    try {
      final available = await _floating.isPipAvailable;
      if (!available) {
        _showToast('PiP not supported on this device');
        return;
      }

      _autoPipEnabled = false;
      await _floating.enable(
        ImmediatePiP(),
        aspectRatio: _playerRational(),
      );
    } catch (e) {
      debugPrint('PiP enter error: $e');
      _showToast('Could not enter PiP mode');
    }
  }

  void _showToast(String msg) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    messenger.clearSnackBars();
    messenger.showSnackBar(SnackBar(
      content: Text(msg, style: const TextStyle(fontSize: 12)),
      backgroundColor: const Color(0xFF12151d),
      behavior: SnackBarBehavior.floating,
      duration: const Duration(milliseconds: 1400),
      margin: const EdgeInsets.only(left: 40, right: 40, bottom: 20),
    ));
  }

  void _openLangMenu(BuildContext btnContext) {
    final box = btnContext.findRenderObject() as RenderBox?;
    if (box == null) return;
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    final topLeft = box.localToGlobal(Offset.zero, ancestor: overlay);
    final bottomLeft = box.localToGlobal(Offset(0, box.size.height), ancestor: overlay);
    final position = RelativeRect.fromRect(
      Rect.fromPoints(topLeft, bottomLeft),
      Offset.zero & overlay.size,
    );

    showMenu<String>(
      context: context,
      position: position,
      color: const Color(0xFF12151d),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: Colors.white24),
      ),
      items: widget.availableLangs.map((lang) {
        final active = lang == widget.selectedLang;
        return PopupMenuItem<String>(
          value: lang,
          height: 38,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                Grouping.languageLabel(lang),
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: active ? const Color(0xFFf5b041) : const Color(0xFFcfd4e0),
                ),
              ),
              if (active) ...[
                const SizedBox(width: 8),
                Container(
                  width: 6,
                  height: 6,
                  decoration: const BoxDecoration(
                    color: Color(0xFFf5b041),
                    shape: BoxShape.circle,
                  ),
                ),
              ],
            ],
          ),
        );
      }).toList(),
    ).then((selected) {
      if (selected != null && selected != widget.selectedLang) {
        widget.onSelectLang?.call(selected);
      }
    });
  }

  void _toggleFullscreen() {
    if (_isFullscreen) {
      _exitFullscreen();
    } else {
      _enterFullscreen();
    }
  }

  void _enterFullscreen() {
    _update(() => _isFullscreen = true);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    SystemChrome.setPreferredOrientations([
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
    _fsOverlay = OverlayEntry(
      builder: (_) => Material(
        color: Colors.black,
        child: SafeArea(
          child: Center(child: _buildPlayerCore(isFullscreen: true)),
        ),
      ),
    );
    Overlay.of(context, rootOverlay: true).insert(_fsOverlay!);
  }

  void _exitFullscreen() {
    _fsOverlay?.remove();
    _fsOverlay = null;
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
    _update(() => _isFullscreen = false);
  }

  void _handleVideoTapDown(TapDownDetails details, double width) {
    _showControlsTemporarily();
    final now = DateTime.now();
    final relX = width == 0 ? 0.5 : details.localPosition.dx / width;
    final region = relX < 0.4 ? 0 : (relX > 0.6 ? 1 : -1);

    if (_lastTapTime != null &&
        now.difference(_lastTapTime!).inMilliseconds < 350 &&
        region != -1 &&
        region == _lastTapRegion) {
      if (region == 0) {
        _seekRelative(-10);
      } else {
        _seekRelative(5);
      }
      _lastTapTime = null;
      _lastTapRegion = -1;
    } else {
      _lastTapTime = now;
      _lastTapRegion = region;
      if (_mutedFallback) _unmute();
    }
  }

  @override
  void dispose() {
    _setAutoPip(false);
    _hideTimer?.cancel();
    _saveTimer?.cancel();
    if (_fsOverlay != null) {
      _fsOverlay?.remove();
      _fsOverlay = null;
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
    }
    _controller?.removeListener(_onVideoTick);
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_isFullscreen) {
      return const ColoredBox(color: Colors.black);
    }
    return _buildPlayerCore(isFullscreen: false);
  }

  Widget _buildPlayerCore({required bool isFullscreen}) {
    if (widget.isPip) {
      return Container(
        color: Colors.black,
        child: (_useWebView && _webController != null)
            ? WebViewWidget(controller: _webController!)
            : (_controller != null && _controller!.value.isInitialized)
                ? _buildVideoLayer()
                : const ColoredBox(color: Colors.black),
      );
    }

    return Container(
      color: Colors.black,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (_error != null)
            _buildError()
          else if (_useWebView && _webController != null)
            WebViewWidget(controller: _webController!)
          else if (_controller != null && _controller!.value.isInitialized)
            _buildVideoLayer()
          else
            const SizedBox.shrink(),

          if (_controller != null && !_useWebView)
            Positioned.fill(
              bottom: 70,
              child: LayoutBuilder(
                builder: (ctx, constraints) => GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onTapDown: (d) => _handleVideoTapDown(d, constraints.maxWidth),
                ),
              ),
            ),

          if (_showUnmuteChip && !_useWebView)
            Positioned(
              top: 12,
              left: 0,
              right: 0,
              child: Center(
                child: GestureDetector(
                  onTap: _unmute,
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(
                      color: Colors.black.withOpacity(0.8),
                      borderRadius: BorderRadius.circular(99),
                      border: Border.all(color: Colors.white24),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.volume_off, size: 14, color: Colors.white),
                        SizedBox(width: 6),
                        Text('Tap for sound',
                            style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: Colors.white)),
                      ],
                    ),
                  ),
                ),
              ),
            ),

          if (_showBigPlay && !_loading && _error == null && !_useWebView)
            Positioned.fill(
              child: GestureDetector(
                onTap: () {
                  _update(() => _showBigPlay = false);
                  if (_mutedFallback) _unmute();
                  _controller?.play();
                  _setAutoPip(true);
                },
                child: Container(
                  color: Colors.black.withOpacity(0.35),
                  child: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 80,
                          height: 80,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: const LinearGradient(colors: [
                              Color(0xFFffe08a),
                              Color(0xFFf5b301),
                              Color(0xFFc98a06),
                            ]),
                            boxShadow: [
                              BoxShadow(
                                color: const Color(0xFFf5b301).withOpacity(0.8),
                                blurRadius: 30,
                                offset: const Offset(0, 10),
                              )
                            ],
                          ),
                          child: const Icon(Icons.play_arrow_rounded,
                              size: 44, color: Color(0xFF0a0a0a)),
                        ),
                        const SizedBox(height: 14),
                        const Text(
                          'TAP TO PLAY',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFFcfd4e0),
                            letterSpacing: 1.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),

          if (_loading && _error == null) _buildLoader(),

          if (!_loading &&
              _error == null &&
              !_useWebView &&
              _controller != null &&
              _controller!.value.isInitialized)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: IgnorePointer(
                ignoring: !_controlsVisible,
                child: AnimatedOpacity(
                  opacity: _controlsVisible ? 1 : 0,
                  duration: const Duration(milliseconds: 200),
                  child: _buildControls(),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildVideoLayer() {
    final c = _controller!;
    return Center(
      child: AspectRatio(
        aspectRatio: c.value.aspectRatio,
        child: VideoPlayer(c),
      ),
    );
  }

  Widget _buildLoader() {
    return Container(
      decoration: const BoxDecoration(
        gradient: RadialGradient(
          center: Alignment(0, -0.12),
          radius: 0.9,
          colors: [Color(0xFF151821), Color(0xFF0a0b10), Color(0xFF06070a)],
        ),
      ),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 104,
              height: 104,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  const SizedBox(
                    width: 104,
                    height: 104,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.5,
                      valueColor:
                          AlwaysStoppedAnimation<Color>(Color(0xFFf5b301)),
                      backgroundColor: Color(0x12FFFFFF),
                    ),
                  ),
                  Container(
                    width: 56,
                    height: 56,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(16),
                      gradient: const LinearGradient(colors: [
                        Color(0xFFffe08a),
                        Color(0xFFf5b301),
                        Color(0xFFc98a06),
                      ]),
                      boxShadow: [
                        BoxShadow(
                          color: const Color(0xFFf5b301).withOpacity(0.7),
                          blurRadius: 24,
                        )
                      ],
                    ),
                    child: const Icon(Icons.play_arrow_rounded,
                        size: 34, color: Color(0xFF0a0a0a)),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            const Text(
              'Preparing your stream',
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w800,
                color: Colors.white,
                letterSpacing: 0.3,
              ),
            ),
            const SizedBox(height: 5),
            Text(
              _loadSub,
              style: const TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: Color(0xFF6a7180),
              ),
            ),
            const SizedBox(height: 16),
            Container(
              width: 190,
              height: 3,
              decoration: BoxDecoration(
                color: const Color(0x17FFFFFF),
                borderRadius: BorderRadius.circular(99),
              ),
              child: FractionallySizedBox(
                alignment: Alignment.centerLeft,
                widthFactor: _progress.clamp(0.0, 1.0),
                child: Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(99),
                    gradient: const LinearGradient(colors: [
                      Color(0xFFffe08a),
                      Color(0xFFf5b301),
                      Color(0xFFc98a06),
                    ]),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildControls() {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 34, 12, 10),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.bottomCenter,
          end: Alignment.topCenter,
          colors: [
            Colors.black.withOpacity(0.97),
            Colors.black.withOpacity(0.72),
            Colors.transparent,
          ],
          stops: const [0.0, 0.52, 1.0],
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _buildSeekBar(),
          const SizedBox(height: 2),
          Row(
            children: [
              GestureDetector(
                onTap: _togglePlay,
                child: Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    gradient: const LinearGradient(colors: [
                      Color(0xFFffe08a),
                      Color(0xFFf5b301),
                      Color(0xFFc98a06),
                    ]),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFFf5b301).withOpacity(0.55),
                        blurRadius: 14,
                        offset: const Offset(0, 4),
                      )
                    ],
                  ),
                  child: Icon(
                    _isPlaying ? Icons.pause : Icons.play_arrow,
                    color: const Color(0xFF0a0a0a),
                    size: 22,
                  ),
                ),
              ),
              const SizedBox(width: 2),
              _iconBtn(Icons.skip_next, widget.onNext ?? () {}),
              _iconBtn(
                _muted || _mutedFallback ? Icons.volume_off : Icons.volume_up,
                _toggleMute,
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Text(
                  '${_fmt(_position)} / ${_fmt(_duration)}',
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFFcfd4e0),
                  ),
                ),
              ),
              const Spacer(),
              if (widget.availableLangs.length >= 2)
                Builder(
                  builder: (btnCtx) => GestureDetector(
                    onTap: () => _openLangMenu(btnCtx),
                    child: Container(
                      height: 32,
                      padding: const EdgeInsets.symmetric(horizontal: 9),
                      margin: const EdgeInsets.only(right: 4),
                      decoration: BoxDecoration(
                        color: const Color(0x1FF5B041),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0x73F5B041)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            Grouping.languageShort(widget.selectedLang ?? ''),
                            style: const TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFFf5b041),
                            ),
                          ),
                          const SizedBox(width: 4),
                          const Icon(Icons.keyboard_arrow_down,
                              size: 14, color: Color(0xFFf5b041)),
                        ],
                      ),
                    ),
                  ),
                ),
              GestureDetector(
                onTap: _cycleSpeed,
                child: Container(
                  height: 32,
                  constraints: const BoxConstraints(minWidth: 44),
                  padding: const EdgeInsets.symmetric(horizontal: 9),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: _currentSpeed != 1
                          ? const Color(0x80F5B041)
                          : Colors.white24,
                    ),
                  ),
                  child: Text(
                    '${_currentSpeed}x',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                      color: _currentSpeed != 1
                          ? const Color(0xFFf5b041)
                          : const Color(0xFFe8ebf2),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              _iconBtn(Icons.picture_in_picture_alt, _enterPip),
              _iconBtn(
                _isFullscreen ? Icons.fullscreen_exit : Icons.fullscreen,
                _toggleFullscreen,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _iconBtn(IconData icon, VoidCallback onTap) {
    return GestureDetector(
      onTap: () {
        onTap();
        _showControlsTemporarily();
      },
      child: SizedBox(
        width: 36,
        height: 36,
        child: Icon(icon, color: const Color(0xFFe8ebf2), size: 20),
      ),
    );
  }

  Widget _buildSeekBar() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final durMs = _duration.inMilliseconds;
        final posMs = _dragging
            ? (_dragFraction * durMs).round()
            : _position.inMilliseconds;
        final fraction = durMs > 0 ? (posMs / durMs).clamp(0.0, 1.0) : 0.0;
        final bufFraction = durMs > 0
            ? (_buffered.inMilliseconds / durMs).clamp(0.0, 1.0)
            : 0.0;

        double fracFromDx(double dx) =>
            width <= 0 ? 0 : (dx / width).clamp(0.0, 1.0);

        void seekToFraction(double f) {
          final c = _controller;
          if (c == null || !c.value.isInitialized || durMs <= 0) return;
          c.seekTo(Duration(milliseconds: (f * durMs).round()));
        }

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (d) {
            final f = fracFromDx(d.localPosition.dx);
            seekToFraction(f);
            _showControlsTemporarily();
          },
          onHorizontalDragStart: (d) {
            _update(() {
              _dragging = true;
              _dragFraction = fracFromDx(d.localPosition.dx);
            });
          },
          onHorizontalDragUpdate: (d) {
            _update(() {
              _dragFraction = fracFromDx(d.localPosition.dx);
            });
          },
          onHorizontalDragEnd: (_) {
            final f = _dragFraction;
            _update(() => _dragging = false);
            seekToFraction(f);
            _showControlsTemporarily();
          },
          child: SizedBox(
            height: 22,
            width: width,
            child: Stack(
              alignment: Alignment.centerLeft,
              children: [
                Container(
                  height: _dragging ? 7 : 4,
                  width: width,
                  decoration: BoxDecoration(
                    color: const Color(0x33FFFFFF),
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
                FractionallySizedBox(
                  widthFactor: bufFraction,
                  child: Container(
                    height: _dragging ? 7 : 4,
                    decoration: BoxDecoration(
                      color: const Color(0x4DFFFFFF),
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                ),
                FractionallySizedBox(
                  widthFactor: fraction,
                  child: Container(
                    height: _dragging ? 7 : 4,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(99),
                      gradient: const LinearGradient(colors: [
                        Color(0xFFffe08a),
                        Color(0xFFf5b301),
                        Color(0xFFc98a06),
                      ]),
                      boxShadow: [
                        BoxShadow(
                          color: const Color(0xFFf5b301).withOpacity(0.8),
                          blurRadius: 10,
                        )
                      ],
                    ),
                  ),
                ),
                if (_dragging)
                  Positioned(
                    left: (fraction * width - 7).clamp(0.0, width - 14),
                    child: Container(
                      width: 14,
                      height: 14,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color: const Color(0xFFf5b301).withOpacity(0.4),
                            blurRadius: 8,
                          )
                        ],
                      ),
                    ),
                  ),
                if (_dragging)
                  Positioned(
                    left: (fraction * width).clamp(20.0, width - 20),
                    top: -22,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 7, vertical: 3),
                      decoration: BoxDecoration(
                        color: const Color(0xEB08090d),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: Colors.white24),
                      ),
                      child: Text(
                        _fmt(Duration(milliseconds: posMs)),
                        style: const TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildError() {
    return Container(
      decoration: const BoxDecoration(
        gradient: RadialGradient(
          center: Alignment(0, -0.1),
          radius: 0.9,
          colors: [Color(0xFF14161e), Color(0xFF08090d)],
        ),
      ),
      padding: const EdgeInsets.all(22),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(
                color: const Color(0x1AF5B041),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: const Color(0x47F5B041)),
              ),
              child: const Icon(Icons.error_outline, color: Color(0xFFf5b041)),
            ),
            const SizedBox(height: 12),
            Text(
              _error ?? 'Playback failed',
              textAlign: TextAlign.center,
              style: const TextStyle(
                  fontSize: 14.5, fontWeight: FontWeight.w800, color: Colors.white),
            ),
            const SizedBox(height: 6),
            const Text(
              'Tap retry or open in WebView / browser.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12.5, color: Color(0xFF9aa1b1)),
            ),
            const SizedBox(height: 12),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                ElevatedButton(
                  onPressed: _init,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFf5b041),
                    foregroundColor: const Color(0xFF0a0a0a),
                  ),
                  child: const Text('Retry'),
                ),
                if (_normalizedUrl.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  OutlinedButton(
                    onPressed: () => _startWebViewUrl(_normalizedUrl),
                    style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                        side: const BorderSide(color: Colors.white24)),
                    child: const Text('WebView'),
                  ),
                ],
                if ((_errorLink ?? _normalizedUrl).isNotEmpty) ...[
                  const SizedBox(width: 8),
                  OutlinedButton(
                    onPressed: () => launchUrl(
                      Uri.parse(_errorLink ?? _normalizedUrl),
                      mode: LaunchMode.externalApplication,
                    ),
                    style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                        side: const BorderSide(color: Colors.white24)),
                    child: const Text('Open'),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }

  String _fmt(Duration d) {
    final total = d.inSeconds;
    final h = total ~/ 3600;
    final m = (total % 3600) ~/ 60;
    final s = total % 60;
    final mm = (h > 0 && m < 10 ? '0' : '') + m.toString();
    final ss = s.toString().padLeft(2, '0');
    return h > 0 ? '$h:$mm:$ss' : '$mm:$ss';
  }
}
