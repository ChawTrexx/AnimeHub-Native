import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:floating/floating.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:video_player/video_player.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';
import '../services/grouping.dart';
import 'ad_manager.dart';

class VideoPlayerView extends StatefulWidget {
  final String rawUrl;
  final int videoId;
  final bool isPip;
  final VideoPlayerController? presetController;
  final WebViewController? presetWebController;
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
    this.presetController,
    this.presetWebController,
    this.availableLangs = const [],
    this.selectedLang,
    this.onSelectLang,
    this.onNext,
    this.onEnded,
    this.onAspectRatio,
  });

  @override
  State<VideoPlayerView> createState() => VideoPlayerViewState();
}

class VideoPlayerViewState extends State<VideoPlayerView> {
  final Floating _floating = Floating();
  final AdManager _adManager = AdManager();

  VideoPlayerController? _controller;
  WebViewController? _webController;
  bool _useWebView = false;
  bool _loading = true;
  String? _error;
  String? _errorLink;
  String _normalizedUrl = '';
  String _iframeHtml = '';
  bool _triedWebViewFallback = false;
  bool _presetConsumed = false;
  bool _webPresetConsumed = false;
  bool _detachedForMiniPip = false;
  int _gen = 0;

  // ---- Ad states ----
  VideoPlayerController? _adController;
  AdData? _currentAd;
  bool _isAdPlaying = false;
  int _adSkipCountdown = 5;
  Timer? _adSkipTimer;
  bool _adChecked = false;
  bool _adImpressionFired = false;
  bool _adStartTracked = false;
  bool _adMidTracked = false;
  bool _adCompleteTracked = false;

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
  bool _autoPipEnabled = false;
  double _webAspectRatio = 16 / 9;

  bool _dragging = false;
  double _dragFraction = 0;

  Timer? _hideTimer;
  Timer? _saveTimer;
  Timer? _initTimeout;
  Timer? _webPollTimer;
  DateTime _lastSetState = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime? _lastTapTime;
  int _lastTapRegion = -1;

  static const String _ua =
      'Mozilla/5.0 (Linux; Android 13; Redmi 12) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36';

  double get _currentSpeed => _speedList[_speedIdx];

  @override
  void initState() {
    super.initState();
    _init();
  }

  @override
  void didUpdateWidget(covariant VideoPlayerView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.rawUrl != widget.rawUrl ||
        oldWidget.videoId != widget.videoId) {
      _disposeMedia();
      _disposeAd();
      _adChecked = false;
      _init();
    }
    if (oldWidget.isPip != widget.isPip) {
      _applyWebViewPipLayout(widget.isPip);
    }
  }

  @override
  void dispose() {
    _disposeMedia();
    _disposeAd();
    _fsOverlay?.remove();
    _fsOverlay = null;
    super.dispose();
  }

  void _update(VoidCallback fn) {
    if (!mounted) return;
    setState(fn);
    _fsOverlay?.markNeedsBuild();
  }

  // ============================================================
  // AD LOGIC
  // ============================================================

  Future<void> _startPreRollIfNeeded(VoidCallback onProceed) async {
    if (widget.isPip ||
        _adChecked ||
        widget.presetController != null ||
        widget.presetWebController != null) {
      _adChecked = true;
      onProceed();
      return;
    }

    _adChecked = true;
    _update(() {
      _loading = true;
      _loadSub = 'Loading ad…';
    });

    final ad = await _adManager.fetchPreRollAd();
    if (!mounted) return;

    if (ad == null || ad.mediaUrl.isEmpty) {
      onProceed();
      return;
    }

    try {
      final adCtrl = VideoPlayerController.networkUrl(
        Uri.parse(ad.mediaUrl),
        videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
        httpHeaders: {'User-Agent': _ua},
      );

      await adCtrl.initialize();
      if (!mounted) {
        adCtrl.dispose();
        onProceed();
        return;
      }

      _currentAd = ad;
      _adController = adCtrl;
      _isAdPlaying = true;
      _adImpressionFired = false;
      _adStartTracked = false;
      _adMidTracked = false;
      _adCompleteTracked = false;
      _adSkipCountdown = ad.skipAfterSeconds;
      _update(() {
        _loading = false;
      });

      adCtrl.addListener(_onAdTick);
      await adCtrl.setVolume(1);
      await adCtrl.play();

      _adSkipTimer?.cancel();
      _adSkipTimer = Timer.periodic(const Duration(seconds: 1), (t) {
        if (!mounted || !_isAdPlaying) {
          t.cancel();
          return;
        }
        if (_adSkipCountdown > 0) {
          _update(() => _adSkipCountdown--);
        } else {
          t.cancel();
        }
      });

      // Safety timeout
      Future.delayed(Duration(seconds: ad.durationSeconds + 10), () {
        if (mounted && _isAdPlaying && _adController == adCtrl) {
          _finishAd(() => _init());
        }
      });
    } catch (e) {
      debugPrint('Ad playback init error: $e');
      onProceed();
    }
  }

  void _fireAdImpressionOnce() {
    if (_adImpressionFired) return;
    _adImpressionFired = true;
    final ad = _currentAd;
    if (ad == null) return;
    for (final url in ad.impressions) {
      _adManager.fireBeacon(url);
    }
  }

  void _fireAdTrackOnce(String event, {required bool start, bool mid = false, bool complete = false}) {
    final ad = _currentAd;
    if (ad == null || ad.trackingEvents.isEmpty) return;
    if (start && _adStartTracked) return;
    if (mid && _adMidTracked) return;
    if (complete && _adCompleteTracked) return;

    if (start) _adStartTracked = true;
    if (mid) _adMidTracked = true;
    if (complete) _adCompleteTracked = true;

    // Fire all tracking URLs (simple — could match by event attr, but we've
    // already filtered to a small set)
    for (final url in ad.trackingEvents) {
      _adManager.fireBeacon(url);
    }
  }

  void _onAdTick() {
    final c = _adController;
    if (c == null || !mounted) return;
    final val = c.value;

    if (val.hasError) {
      _finishAd(() => _init());
      return;
    }

    // Fire impression once when playback actually starts
    if (val.isInitialized && val.isPlaying) {
      _fireAdImpressionOnce();
      _fireAdTrackOnce('start', start: true);
    }

    // Midpoint tracking
    if (val.isInitialized &&
        val.duration > Duration.zero &&
        val.position.inMilliseconds >= val.duration.inMilliseconds ~/ 2) {
      _fireAdTrackOnce('midpoint', mid: true);
    }

    // Completed
    if (val.isInitialized &&
        val.duration > Duration.zero &&
        val.position >= val.duration) {
      _fireAdTrackOnce('complete', complete: true);
      _finishAd(() => _init());
    }
  }

  void _skipAd() {
    _finishAd(() => _init());
  }

  /// Called when user taps the ad video (click-through).
  Future<void> _onAdTap() async {
    final url = _currentAd?.clickThrough;
    if (url == null || url.isEmpty) return;
    try {
      await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    } catch (e) {
      debugPrint('Ad click-through error: $e');
    }
  }

  void _finishAd(VoidCallback onDone) {
    _adSkipTimer?.cancel();
    _adSkipTimer = null;
    final c = _adController;
    _adController = null;
    _isAdPlaying = false;
    if (c != null) {
      try {
        c.removeListener(_onAdTick);
        c.pause();
        c.dispose();
      } catch (_) {}
    }
    if (mounted) {
      _update(() {
        _currentAd = null;
      });
      onDone();
    }
  }

  void _disposeAd() {
    _adSkipTimer?.cancel();
    _adSkipTimer = null;
    final c = _adController;
    _adController = null;
    _isAdPlaying = false;
    _currentAd = null;
    _adImpressionFired = false;
    _adStartTracked = false;
    _adMidTracked = false;
    _adCompleteTracked = false;
    if (c != null) {
      try {
        c.removeListener(_onAdTick);
        c.pause();
        c.dispose();
      } catch (_) {}
    }
  }

  // ============================================================
  // MAIN PLAYER
  // ============================================================

  void _stopWebVideo() {
    final wc = _webController;
    if (wc == null) return;
    try {
      wc.runJavaScript(
        '(function(){try{var v=document.getElementById("ahv"); if(v){v.pause(); v.muted=true; try{v.removeAttribute("src"); v.load();}catch(e){}}}catch(e){} try{document.querySelectorAll("video").forEach(function(x){try{x.pause();x.muted=true;}catch(e){}});}catch(e){}})();',
      );
    } catch (_) {}
  }

  void _stopWebPolling() {
    _webPollTimer?.cancel();
    _webPollTimer = null;
  }

  void _disposeMedia() {
    _gen++;
    _initTimeout?.cancel();
    _setAutoPip(false);
    _stopWebPolling();
    if (!_detachedForMiniPip) {
      _stopWebVideo();
    }
    _controller?.removeListener(_onVideoTick);
    try {
      _controller?.pause();
    } catch (_) {}
    try {
      _controller?.dispose();
    } catch (_) {}
    _controller = null;
    _webController = null;
    _hideTimer?.cancel();
    _saveTimer?.cancel();
  }

  VideoPlayerController? detachControllerForMiniPip() {
    if (_isAdPlaying) _disposeAd();
    final c = _controller;
    if (c == null || !c.value.isInitialized) return null;
    _gen++;
    _initTimeout?.cancel();
    _stopWebPolling();
    _setAutoPip(false);
    _controller = null;
    try {
      c.removeListener(_onVideoTick);
    } catch (_) {}
    _hideTimer?.cancel();
    _saveTimer?.cancel();
    if (_fsOverlay != null) {
      _fsOverlay?.remove();
      _fsOverlay = null;
    }
    return c;
  }

  WebViewController? detachWebControllerForMiniPip() {
    if (_isAdPlaying) _disposeAd();
    if (!_useWebView || _webController == null) return null;
    _gen++;
    _detachedForMiniPip = true;
    _initTimeout?.cancel();
    _stopWebPolling();
    _setAutoPip(false);
    final wc = _webController;
    _webController = null;
    _hideTimer?.cancel();
    _saveTimer?.cancel();
    if (_fsOverlay != null) {
      _fsOverlay?.remove();
      _fsOverlay = null;
    }
    return wc;
  }

  Rational _playerRational() {
    if (_useWebView) {
      final ar = _webAspectRatio;
      if (ar.isFinite && ar > 0.3 && ar < 4.0) {
        return Rational((ar * 100).round(), 100);
      }
      return const Rational(16, 9);
    }
    final c = _controller;
    final ar =
        (c != null && c.value.isInitialized) ? c.value.aspectRatio : 16 / 9;
    if (ar.isFinite && ar > 0.3 && ar < 4.0) {
      return Rational((ar * 100).round(), 100);
    }
    return const Rational(16, 9);
  }

  Future<void> _setAutoPip(bool enable) async {
    try {
      if (enable) {
        if (_autoPipEnabled) return;
        final avail = await _floating.isPipAvailable;
        if (!avail) return;
        final status = await _floating.pipStatus;
        if (status == PiPStatus.enabled) return;
        await _floating.enable(OnLeavePiP(aspectRatio: _playerRational()));
        _autoPipEnabled = true;
      } else {
        if (!_autoPipEnabled) return;
        await _floating.cancelOnLeavePiP();
        _autoPipEnabled = false;
      }
    } catch (e) {
      debugPrint('Auto PiP error: $e');
    }
  }

  String _escapeHtmlAttr(String s) {
    return s
        .replaceAll('&', '&amp;')
        .replaceAll('"', '&quot;')
        .replaceAll("'", '&#39;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;');
  }

  String _normalizeUrl(String input) {
    final s = input.trim();
    if (s.isEmpty) return '';
    if (s.toLowerCase().startsWith('<iframe')) return s;
    try {
      final uri = Uri.parse(s);
      if (uri.scheme != 'http' && uri.scheme != 'https') return '';

      if (uri.host.contains('dropbox.com')) {
        final params = Map<String, String>.from(uri.queryParameters);
        params.remove('st');
        params.remove('dl');
        params['raw'] = '1';
        return uri
            .replace(
              host: 'dl.dropboxusercontent.com',
              queryParameters: params,
            )
            .toString();
      }
      return uri.toString();
    } catch (_) {
      return '';
    }
  }

  Future<String> _resolveFinalUrl(String url) async {
    final client = HttpClient();
    client.connectionTimeout = const Duration(seconds: 10);
    try {
      var current = Uri.parse(url);
      for (int i = 0; i < 5; i++) {
        var req = await client.openUrl('HEAD', current);
        req.followRedirects = false;
        req.headers.set('User-Agent', _ua);
        req.headers.set('Accept', '*/*');

        var res = await req.close();
        await res.drain();

        if (res.statusCode == 405 ||
            res.statusCode == 403 ||
            res.statusCode == 400) {
          req = await client.openUrl('GET', current);
          req.followRedirects = false;
          req.headers.set('User-Agent', _ua);
          req.headers.set('Accept', '*/*');
          req.headers.set('Range', 'bytes=0-0');
          res = await req.close();
          await res.drain();
        }

        if (res.statusCode >= 300 && res.statusCode < 400) {
          final loc = res.headers.value('location');
          if (loc != null && loc.isNotEmpty) {
            current = current.resolve(loc);
            continue;
          }
        }
        break;
      }
      return current.toString();
    } catch (e) {
      debugPrint('Resolve redirect failed: $e');
      return url;
    } finally {
      client.close();
    }
  }

  bool _isEmbedUrl(String url) {
    final lower = url.toLowerCase();
    return lower.contains('/embed') ||
        lower.contains('/e/') ||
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
    final int gen = ++_gen;
    _initTimeout?.cancel();
    _stopWebPolling();
    _detachedForMiniPip = false;
    if (_webController == null) {
      _stopWebVideo();
    }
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
      _triedWebViewFallback = false;
      _webAspectRatio = 16 / 9;
    });

    if (!_presetConsumed &&
        widget.presetController != null &&
        widget.presetController!.value.isInitialized) {
      _presetConsumed = true;
      _adoptPresetController(widget.presetController!);
      return;
    }

    if (!_webPresetConsumed && widget.presetWebController != null) {
      _webPresetConsumed = true;
      _adoptPresetWebController(widget.presetWebController!);
      return;
    }

    await _startPreRollIfNeeded(() {
      if (mounted) _loadMainVideo(gen);
    });
  }

  Future<void> _loadMainVideo(int gen) async {
    if (!mounted || gen != _gen) return;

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
      await _startWebViewHtml(_wrapHtml(iframe), gen);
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

    if (_isEmbedUrl(normalized)) {
      await _startWebViewUrl(normalized, gen);
    } else {
      await _startNativePlayer(normalized, gen);
    }
  }

  void _adoptPresetController(VideoPlayerController c) {
    _controller = c;
    c.addListener(_onVideoTick);

    final val = c.value;
    final ar = val.aspectRatio;
    if (ar.isFinite && ar >= 0.4 && ar <= 3.2) {
      widget.onAspectRatio?.call(ar);
    }

    _update(() {
      _loading = false;
      _useWebView = false;
      _progress = 1.0;
      _loadSub = 'Ready';
      _position = val.position;
      _duration = val.duration;
      _buffered =
          val.buffered.isNotEmpty ? val.buffered.last.end : Duration.zero;
      _isPlaying = val.isPlaying;
      _muted = val.volume == 0;
      _showBigPlay = !val.isPlaying;
    });
    _scheduleHide();
    _setAutoPip(true);

    _saveTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      _savePosition();
    });
  }

  void _adoptPresetWebController(WebViewController wc) {
    _webController = wc;
    _update(() {
      _useWebView = true;
      _loading = false;
      _progress = 1.0;
      _loadSub = 'Ready';
      _isPlaying = true;
    });
    _startWebPolling();
    _scheduleHide();
    _setAutoPip(true);
  }

  void _startWebPolling() {
    _stopWebPolling();
    _webPollTimer = Timer.periodic(const Duration(milliseconds: 350), (_) async {
      if (!mounted || !_useWebView || _webController == null) return;
      try {
        final result = await _webController!.runJavaScriptReturningResult(
          '(function(){var v=document.getElementById("ahv")||document.querySelector("video"); if(!v) return "{}"; return JSON.stringify({t:v.currentTime||0,d:isFinite(v.duration)?v.duration:0,p:v.paused,b:(v.buffered&&v.buffered.length)?v.buffered.end(v.buffered.length-1):0,w:v.videoWidth||16,h:v.videoHeight||9});})()',
        );
        var raw = result.toString();
        if (raw.startsWith('"') && raw.endsWith('"')) {
          raw = jsonDecode(raw) as String;
        }
        final data = jsonDecode(raw) as Map<String, dynamic>;
        final pos = (data['t'] as num?)?.toDouble() ?? 0;
        final dur = (data['d'] as num?)?.toDouble() ?? 0;
        final paused = data['p'] as bool? ?? false;
        final buf = (data['b'] as num?)?.toDouble() ?? 0;
        final w = (data['w'] as num?)?.toDouble() ?? 16;
        final h = (data['h'] as num?)?.toDouble() ?? 9;

        if (w > 0 && h > 0) {
          _webAspectRatio = w / h;
          widget.onAspectRatio?.call(_webAspectRatio);
        }

        if (!mounted) return;
        _update(() {
          if (!_dragging) {
            _position = Duration(milliseconds: (pos * 1000).round());
          }
          if (dur > 0) {
            _duration = Duration(milliseconds: (dur * 1000).round());
          }
          _buffered = Duration(milliseconds: (buf * 1000).round());
          _isPlaying = !paused;
          if (!paused && _loading) _loading = false;
        });
      } catch (_) {}
    });
  }

  String _wrapHtml(String content) {
    return '''
<!DOCTYPE html>
<html>
<head>
<meta name="viewport" content="width=device-width, initial-scale=1.0, maximum-scale=1.0, user-scalable=no">
<style>
html,body{margin:0;padding:0;background:#000;width:100%;height:100%;overflow:hidden;}
iframe,video{position:absolute;top:0;left:0;width:100%;height:100%;border:0;background:#000;object-fit:contain;}
</style>
</head>
<body>
$content
<script>
(function(){
  function attach(){
    var v = document.querySelector('video');
    if (!v) return;
    if (v.dataset.ahBound) return;
    v.dataset.ahBound = '1';
    v.addEventListener('play', function(){ try { PipBridge.postMessage('play|' + (v.videoWidth||16) + '|' + (v.videoHeight||9)); } catch(e){} });
    v.addEventListener('pause', function(){ try { PipBridge.postMessage('pause'); } catch(e){} });
    v.addEventListener('ended', function(){ try { PipBridge.postMessage('ended'); } catch(e){} });
    if (!v.paused) { try { PipBridge.postMessage('play|' + (v.videoWidth||16) + '|' + (v.videoHeight||9)); } catch(e){} }
  }
  attach();
  setInterval(attach, 1000);
})();
</script>
</body>
</html>
''';
  }

  // ============================================================
  // AD UI OVERLAY — injected in build() when _isAdPlaying
  // ============================================================

  Widget _buildAdOverlay(BuildContext context) {
    final ad = _currentAd;
    final ctrl = _adController;
    if (ad == null || ctrl == null || !ctrl.value.isInitialized) {
      return const Center(child: CircularProgressIndicator(color: Colors.white));
    }

    final skipAvailable = ad.skipAfterSeconds < 9999;

    return Stack(
      fit: StackFit.expand,
      children: [
        // Tappable video for click-through
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _onAdTap,
          child: Center(
            child: AspectRatio(
              aspectRatio: ctrl.value.aspectRatio,
              child: VideoPlayer(ctrl),
            ),
          ),
        ),

        // "Ad" badge (top-left)
        Positioned(
          top: 12,
          left: 12,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: Colors.black.withOpacity(0.6),
              borderRadius: BorderRadius.circular(4),
            ),
            child: const Text(
              'Ad',
              style: TextStyle(
                color: Colors.white,
                fontSize: 12,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ),

        // Skip button (bottom-right)
        if (skipAvailable)
          Positioned(
            bottom: 16,
            right: 16,
            child: _adSkipCountdown > 0
                ? Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: Colors.black.withOpacity(0.7),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      'Skip in $_adSkipCountdown',
                      style: const TextStyle(color: Colors.white, fontSize: 13),
                    ),
                  )
                : GestureDetector(
                    onTap: _skipAd,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 8),
                      decoration: BoxDecoration(
                        color: Colors.black.withOpacity(0.85),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: Colors.white54),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'Skip',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          SizedBox(width: 4),
                          Icon(Icons.skip_next, color: Colors.white, size: 18),
                        ],
                      ),
                    ),
                  ),
          ),

        // Click-through hint (bottom-left)
        if (ad.clickThrough != null)
          Positioned(
            bottom: 16,
            left: 16,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              decoration: BoxDecoration(
                color: Colors.black.withOpacity(0.6),
                borderRadius: BorderRadius.circular(6),
              ),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.touch_app, color: Colors.white70, size: 14),
                  SizedBox(width: 4),
                  Text(
                    'Learn more',
                    style: TextStyle(color: Colors.white70, fontSize: 12),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  // ============================================================
  // (All your existing helper methods — _onVideoTick, _scheduleHide,
  //  _savePosition, _applyWebViewPipLayout, _startNativePlayer,
  //  _startWebViewUrl, _startWebViewHtml, build(), etc. remain
  //  EXACTLY as in your original file.)
  // ============================================================
  //
  // ⚠️ IMPORTANT: In your build() method, wrap the player area
  // with this conditional so the ad UI shows during pre-roll:
  //
  //   if (_isAdPlaying)
  //     _buildAdOverlay(context)
  //   else
  //     ... your existing player widget ...
  //
  // ============================================================
}
