import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:floating/floating.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:video_player/video_player.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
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

  // Ad states
  VideoPlayerController? _adController;
  WebViewController? _adWebController;
  bool _useWebViewAd = false;
  bool _adWebReady = false;
  bool _adNeedsTap = false;
  AdData? _currentAd;
  bool _isAdPlaying = false;
  int _adSkipCountdown = 5;
  Timer? _adSkipTimer;
  bool _adChecked = false;
  VoidCallback? _pendingAdProceed;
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

  bool _wakelockOn = false;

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
      _pendingAdProceed = null;
      _init();
    }
    if (oldWidget.isPip != widget.isPip) {
      _applyWebViewPipLayout(widget.isPip);
    }
  }

  void _update(VoidCallback fn) {
    if (!mounted) return;
    setState(fn);
    _fsOverlay?.markNeedsBuild();
  }

  Future<void> _setWakelock(bool enable) async {
    if (_wakelockOn == enable) return;
    _wakelockOn = enable;
    try {
      if (enable) {
        await WakelockPlus.enable();
      } else {
        await WakelockPlus.disable();
      }
    } catch (e) {
      debugPrint('Wakelock error: $e');
    }
  }

  // ---------------- AD LOGIC ----------------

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
    _pendingAdProceed = onProceed;
    _setWakelock(true);

    _update(() {
      _loading = true;
      _loadSub = 'Loading ad…';
    });

    final ad = await _adManager.fetchPreRollAd();
    if (!mounted) return;

    if (ad == null || ad.mediaUrls.isEmpty) {
      debugPrint('No ad available, proceeding to main video');
      final cb = _pendingAdProceed;
      _pendingAdProceed = null;
      cb?.call();
      return;
    }

    // 1) Try native ExoPlayer first
    VideoPlayerController? adCtrl;
    for (final url in ad.mediaUrls) {
      if (!mounted) return;
      try {
        debugPrint('Trying native ad url: $url');
        final ctrl = VideoPlayerController.networkUrl(
          Uri.parse(url),
          videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
          httpHeaders: {'User-Agent': _ua},
        );
        await ctrl.initialize().timeout(const Duration(seconds: 6));
        if (!mounted) {
          try {
            ctrl.dispose();
          } catch (_) {}
          return;
        }
        if (ctrl.value.isInitialized && !ctrl.value.hasError) {
          adCtrl = ctrl;
          break;
        }
        try {
          ctrl.dispose();
        } catch (_) {}
      } catch (e) {
        debugPrint('Native ad candidate failed: $url -> $e');
      }
    }

    if (adCtrl != null) {
      try {
        _currentAd = ad;
        _adController = adCtrl;
        _useWebViewAd = false;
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

        _startAdSkipTimer();

        Future.delayed(Duration(seconds: ad.durationSeconds + 10), () {
          if (mounted && _isAdPlaying && _adController == adCtrl) {
            _finishAdAndProceed();
          }
        });
        return;
      } catch (e) {
        debugPrint('Native ad play error: $e');
        try {
          adCtrl.removeListener(_onAdTick);
          adCtrl.dispose();
        } catch (_) {}
        _adController = null;
      }
    }

    // 2) Fallback to WebView ad
    debugPrint('Native ad failed, falling back to WebView ad');
    final ok = await _startWebViewAd(ad);
    if (!ok) {
      final cb = _pendingAdProceed;
      _pendingAdProceed = null;
      cb?.call();
    }
  }

  void _startAdSkipTimer() {
    _adSkipTimer?.cancel();
    if (_adSkipCountdown >= 9999) return;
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
  }

  String _wrapAdHtml(List<String> urls, int durationSec) {
    final urlsJson = jsonEncode(urls);
    return '''
<!DOCTYPE html>
<html>
<head>
<meta name="viewport" content="width=device-width, initial-scale=1.0, maximum-scale=1.0, user-scalable=no">
<style>
html,body{margin:0;padding:0;background:#000;width:100%;height:100%;overflow:hidden;}
video{position:absolute;top:0;left:0;width:100%;height:100%;object-fit:contain;background:#000;}
</style>
</head>
<body>
<video id="ahv" playsinline webkit-playsinline autoplay preload="auto"></video>
<script>
(function(){
  var urls = $urlsJson;
  var idx = 0;
  var lastT = 0;
  var v = document.getElementById('ahv');
  function send(msg){ try { AdBridge.postMessage(msg); } catch(e){} }
  function tryPlay(){
    v.muted = false;
    var p = v.play();
    if (p && p.catch) {
      p.catch(function(){
        v.muted = true;
        send('muted_fallback');
        var p2 = v.play();
        if (p2 && p2.catch) p2.catch(function(){ send('need_tap'); });
      });
    }
  }
  function loadNext(){
    if (idx >= urls.length) { send('all_failed'); return; }
    var url = urls[idx++];
    try { v.src = url; v.load(); tryPlay(); } catch(e) { send('all_failed'); }
  }
  v.addEventListener('loadedmetadata', function(){
    send('meta|' + (v.videoWidth||16) + '|' + (v.videoHeight||9) + '|' + (isFinite(v.duration)? v.duration : $durationSec));
  });
  v.addEventListener('canplay', function(){ send('canplay'); });
  v.addEventListener('play', function(){ send('play'); });
  v.addEventListener('playing', function(){ send('play'); });
  v.addEventListener('pause', function(){ send('pause'); });
  v.addEventListener('waiting', function(){ send('waiting'); });
  v.addEventListener('ended', function(){ send('ended'); });
  v.addEventListener('error', function(){
    send('error|' + (v.error ? v.error.code : 0));
    loadNext();
  });
  v.addEventListener('timeupdate', function(){
    var now = Date.now();
    if (now - lastT < 250) return;
    lastT = now;
    send('time|' + (v.currentTime||0) + '|' + (isFinite(v.duration)? v.duration : 0));
  });
  loadNext();
})();
</script>
</body>
</html>
''';
  }

  Future<bool> _startWebViewAd(AdData ad) async {
    try {
      _update(() {
        _loading = false;
        _isAdPlaying = true;
        _useWebViewAd = true;
        _adWebReady = false;
        _adNeedsTap = false;
        _mutedFallback = false;
        _showUnmuteChip = false;
        _muted = false;
      });

      final controller = WebViewController()
        ..setJavaScriptMode(JavaScriptMode.unrestricted)
        ..setBackgroundColor(Colors.black)
        ..setUserAgent(_ua)
        ..addJavaScriptChannel(
          'AdBridge',
          onMessageReceived: (JavaScriptMessage message) {
            _onAdWebMessage(message.message);
          },
        )
        ..setNavigationDelegate(
          NavigationDelegate(
            onPageFinished: (_) {},
            onWebResourceError: (err) =>
                debugPrint('Ad WebView resource error: ${err.description}'),
          ),
        );

      if (controller.platform is AndroidWebViewController) {
        final android = controller.platform as AndroidWebViewController;
        try {
          await android.setMediaPlaybackRequiresUserGesture(false);
        } catch (_) {}
      }

      _adWebController = controller;
      _currentAd = ad;
      _adImpressionFired = false;
      _adStartTracked = false;
      _adMidTracked = false;
      _adCompleteTracked = false;
      _adSkipCountdown = ad.skipAfterSeconds;

      await controller.loadHtmlString(_wrapAdHtml(ad.mediaUrls, ad.durationSeconds));
      if (!mounted || !_isAdPlaying || _adWebController != controller) {
        _stopAdWebVideo();
        return false;
      }

      _startAdSkipTimer();

      Future.delayed(Duration(seconds: ad.durationSeconds + 15), () {
        if (mounted &&
            _isAdPlaying &&
            _useWebViewAd &&
            _adWebController == controller) {
          _finishAdAndProceed();
        }
      });

      return true;
    } catch (e) {
      debugPrint('WebView ad init failed: $e');
      _disposeAd();
      return false;
    }
  }

  void _onAdWebMessage(String msg) {
    if (!mounted) return;
    if (msg.startsWith('meta|')) {
      _update(() => _adWebReady = true);
    } else if (msg == 'canplay') {
      _update(() => _adWebReady = true);
    } else if (msg == 'play') {
      _setWakelock(true);
      _fireAdImpressionOnce();
      _fireAdTrackingOnce('start');
      _update(() => _adWebReady = true);
    } else if (msg == 'pause') {
      _setWakelock(false);
    } else if (msg.startsWith('time|')) {
      final parts = msg.split('|');
      if (parts.length >= 3) {
        final pos = double.tryParse(parts[1]) ?? 0;
        final dur = double.tryParse(parts[2]) ?? 0;
        if (dur > 0 && pos >= dur / 2) {
          _fireAdTrackingOnce('midpoint');
        }
      }
    } else if (msg == 'ended') {
      _fireAdTrackingOnce('complete');
      _finishAdAndProceed();
    } else if (msg == 'all_failed') {
      debugPrint('WebView ad all URLs failed');
      _finishAdAndProceed();
    } else if (msg == 'muted_fallback') {
      _update(() {
        _mutedFallback = true;
        _showUnmuteChip = true;
        _muted = true;
      });
    } else if (msg == 'need_tap') {
      _update(() => _adNeedsTap = true);
    } else if (msg.startsWith('error|')) {
      debugPrint('Ad WebView video error: $msg');
    }
  }

  void _stopAdWebVideo() {
    final wc = _adWebController;
    if (wc == null) return;
    try {
      wc.runJavaScript(
        "(function(){try{var v=document.getElementById('ahv'); if(v){v.pause(); v.muted=true; try{v.removeAttribute('src'); v.load();}catch(e){}}}catch(e){}})();",
      );
    } catch (_) {}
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

  void _fireAdTrackingOnce(String event) {
    final ad = _currentAd;
    if (ad == null || ad.trackingEvents.isEmpty) return;
    if (event == 'start' && _adStartTracked) return;
    if (event == 'midpoint' && _adMidTracked) return;
    if (event == 'complete' && _adCompleteTracked) return;

    if (event == 'start') _adStartTracked = true;
    if (event == 'midpoint') _adMidTracked = true;
    if (event == 'complete') _adCompleteTracked = true;

    for (final url in ad.trackingEvents) {
      _adManager.fireBeacon(url);
    }
  }

  void _onAdTick() {
    final c = _adController;
    if (c == null || !mounted) return;
    final val = c.value;

    if (val.hasError) {
      // Native ad failed mid-way -> switch to WebView ad if possible
      final ad = _currentAd;
      _finishAd(() {
        if (ad != null && mounted) {
          _startWebViewAd(ad).then((ok) {
            if (!ok) _finishAdAndProceed();
          });
        } else {
          _finishAdAndProceed();
        }
      });
      return;
    }

    if (val.isInitialized && val.isPlaying) {
      _fireAdImpressionOnce();
      _fireAdTrackingOnce('start');
    }

    if (val.isInitialized &&
        val.duration > Duration.zero &&
        val.position.inMilliseconds >= val.duration.inMilliseconds ~/ 2) {
      _fireAdTrackingOnce('midpoint');
    }

    if (val.isInitialized &&
        val.duration > Duration.zero &&
        val.position >= val.duration) {
      _fireAdTrackingOnce('complete');
      _finishAdAndProceed();
    }
  }

  void _skipAd() {
    _finishAdAndProceed();
  }

  void _finishAdAndProceed() {
    final cb = _pendingAdProceed;
    _pendingAdProceed = null;
    _finishAd(() {
      if (cb != null) {
        cb();
      } else if (mounted) {
        _init();
      }
    });
  }

  void _finishAd(VoidCallback onDone) {
    _adSkipTimer?.cancel();
    _adSkipTimer = null;
    final c = _adController;
    _adController = null;
    _isAdPlaying = false;
    if (_useWebViewAd) {
      _stopAdWebVideo();
    }
    _adWebController = null;
    _useWebViewAd = false;
    _adWebReady = false;
    _adNeedsTap = false;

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
    if (_useWebViewAd) {
      _stopAdWebVideo();
    }
    _adWebController = null;
    _useWebViewAd = false;
    _adWebReady = false;
    _adNeedsTap = false;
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

  // ---------------- MAIN PLAYER ----------------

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
    _setWakelock(true);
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

  String _wrapDirectVideoHtml(String url, int startAt) {
    final escUrl = _escapeHtmlAttr(url);
    return '''
<!DOCTYPE html>
<html>
<head>
<meta name="viewport" content="width=device-width, initial-scale=1.0, maximum-scale=1.0, user-scalable=no">
<style>
html,body{margin:0;padding:0;background:#000;width:100%;height:100%;overflow:hidden;}
video{position:absolute;top:0;left:0;width:100%;height:100%;object-fit:contain;background:#000;}
</style>
</head>
<body>
<video id="ahv" src="$escUrl" playsinline webkit-playsinline autoplay preload="auto"></video>
<script>
(function(){
  var v = document.getElementById('ahv');
  var startAt = $startAt;
  var lastT = 0;
  function send(msg){ try { PipBridge.postMessage(msg); } catch(e){} }
  function meta(){
    if (startAt > 5 && isFinite(v.duration) && v.duration > startAt + 10) {
      try { v.currentTime = startAt; } catch(e){}
      startAt = 0;
    }
    send('meta|' + (v.videoWidth||16) + '|' + (v.videoHeight||9) + '|' + (isFinite(v.duration)? v.duration : 0));
  }
  v.addEventListener('loadedmetadata', meta);
  v.addEventListener('durationchange', meta);
  v.addEventListener('resize', function(){ send('meta|' + (v.videoWidth||16) + '|' + (v.videoHeight||9) + '|' + (isFinite(v.duration)? v.duration : 0)); });
  v.addEventListener('play', function(){ send('play'); });
  v.addEventListener('playing', function(){ send('play'); });
  v.addEventListener('pause', function(){ send('pause'); });
  v.addEventListener('ended', function(){ send('ended'); });
  v.addEventListener('waiting', function(){ send('waiting'); });
  v.addEventListener('canplay', function(){ send('canplay'); });
  v.addEventListener('error', function(){ send('error|' + (v.error ? v.error.code : 0)); });
  v.addEventListener('timeupdate', function(){
    var now = Date.now();
    if (now - lastT < 200) return;
    lastT = now;
    var buf = 0;
    try { if (v.buffered && v.buffered.length > 0) buf = v.buffered.end(v.buffered.length - 1); } catch(e){}
    send('time|' + v.currentTime + '|' + buf);
  });
  v.muted = false;
  var p = v.play();
  if (p && p.catch) {
    p.catch(function(){
      v.muted = true;
      send('muted_fallback');
      var p2 = v.play();
      if (p2 && p2.catch) p2.catch(function(){ send('need_tap'); });
    });
  }
})();
</script>
</body>
</html>
''';
  }

  Future<WebViewController> _createWebController() async {
    final controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.black)
      ..setUserAgent(_ua)
      ..addJavaScriptChannel(
        'PipBridge',
        onMessageReceived: (JavaScriptMessage message) {
          final msg = message.message;
          if (msg.startsWith('meta|')) {
            final parts = msg.split('|');
            if (parts.length >= 4) {
              final w = double.tryParse(parts[1]) ?? 16;
              final h = double.tryParse(parts[2]) ?? 9;
              final durSec = double.tryParse(parts[3]) ?? 0;
              if (w > 0 && h > 0) {
                _webAspectRatio = w / h;
                widget.onAspectRatio?.call(_webAspectRatio);
              }
              _update(() {
                if (durSec > 0) {
                  _duration = Duration(milliseconds: (durSec * 1000).round());
                }
                _loading = false;
                _progress = 1.0;
                _loadSub = 'Ready';
              });
            }
          } else if (msg.startsWith('time|')) {
            final parts = msg.split('|');
            if (parts.length >= 3) {
              final posSec = double.tryParse(parts[1]) ?? 0;
              final bufSec = double.tryParse(parts[2]) ?? 0;
              _update(() {
                if (!_dragging) {
                  _position = Duration(milliseconds: (posSec * 1000).round());
                }
                _buffered = Duration(milliseconds: (bufSec * 1000).round());
              });
            }
          } else if (msg == 'play') {
            _setWakelock(true);
            _update(() {
              _isPlaying = true;
              _showBigPlay = false;
              _loading = false;
            });
            _scheduleHide();
            _setAutoPip(true);
          } else if (msg == 'pause') {
            _setWakelock(false);
            _update(() {
              _isPlaying = false;
              if (!_loading) _showBigPlay = true;
            });
            _hideTimer?.cancel();
            _setAutoPip(false);
          } else if (msg == 'ended') {
            _setWakelock(false);
            _update(() {
              _isPlaying = false;
              _showBigPlay = true;
            });
            _clearPosition();
            _setAutoPip(false);
            widget.onEnded?.call();
          } else if (msg == 'waiting') {
            _update(() => _loadSub = 'Buffering…');
          } else if (msg == 'canplay') {
            _update(() {
              _loading = false;
              _loadSub = 'Ready';
            });
          } else if (msg == 'muted_fallback') {
            _update(() {
              _mutedFallback = true;
              _showUnmuteChip = true;
              _muted = true;
            });
          } else if (msg == 'need_tap') {
            _update(() {
              _loading = false;
              _showBigPlay = true;
            });
          } else if (msg.startsWith('error|')) {
            final code = msg.split('|')[1];
            _showPlaybackError('WebView playback error (code $code)');
          }
        },
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageFinished: (_) {
            _update(() => _loading = false);
            _applyWebViewPipLayout(widget.isPip);
          },
          onWebResourceError: (err) =>
              debugPrint('WebView error: ${err.description}'),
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

  void _applyWebViewPipLayout(bool isPip) {
    if (_webController == null || !_useWebView) return;
    final String js;
    if (isPip) {
      js = '''
(function() {
  var style = document.getElementById('pip-focus-style');
  if (!style) {
    style = document.createElement('style');
    style.id = 'pip-focus-style';
    document.head.appendChild(style);
  }
  style.textContent = `
    html, body { margin: 0 !important; padding: 0 !important; width: 100vw !important; height: 100vh !important; overflow: hidden !important; background: #000 !important; }
    body > *:not(.video-js):not(video):not(iframe) { visibility: hidden !important; }
    video, .video-js, iframe { position: fixed !important; top: 0 !important; left: 0 !important; width: 100vw !important; height: 100vh !important; max-width: 100vw !important; max-height: 100vh !important; object-fit: contain !important; z-index: 2147483647 !important; visibility: visible !important; background: #000 !important; }
  `;
  var v = document.querySelector('video');
  if (v && v.paused) { v.play().catch(function(){}); }
})();
''';
    } else {
      js = '''
(function() {
  var style = document.getElementById('pip-focus-style');
  if (style) style.remove();
})();
''';
    }
    _webController!.runJavaScript(js);
  }

  Future<void> _startWebViewHtml(String html, int gen) async {
    final controller = await _createWebController();
    if (!mounted || gen != _gen) {
      try {
        controller.loadHtmlString('about:blank');
      } catch (_) {}
      return;
    }
    _webController = controller;
    await controller.loadHtmlString(html);
    if (!mounted || gen != _gen) {
      _stopWebVideo();
      return;
    }
    _update(() {
      _useWebView = true;
      _loading = false;
    });
    _startWebPolling();
  }

  Future<void> _startWebViewUrl(String url, int gen) async {
    final controller = await _createWebController();
    if (!mounted || gen != _gen) return;
    _webController = controller;
    final content =
        '<iframe src="$url" allow="autoplay; fullscreen; encrypted-media; picture-in-picture" allowfullscreen></iframe>';
    await controller.loadHtmlString(_wrapHtml(content));
    if (!mounted || gen != _gen) {
      _stopWebVideo();
      return;
    }
    _update(() {
      _useWebView = true;
      _loading = false;
    });
    _startWebPolling();
  }

  Future<void> _startWebViewVideo(String url, int gen) async {
    int savedPos = 0;
    try {
      final prefs = await SharedPreferences.getInstance();
      savedPos = prefs.getInt('ah_pos_${widget.videoId}') ?? 0;
    } catch (_) {}
    if (!mounted || gen != _gen) return;
    final controller = await _createWebController();
    if (!mounted || gen != _gen) return;
    _webController = controller;
    final html = _wrapDirectVideoHtml(url, savedPos);
    await controller.loadHtmlString(html);
    if (!mounted || gen != _gen) {
      _stopWebVideo();
      return;
    }
    _update(() {
      _useWebView = true;
      _loading = true;
      _error = null;
      _progress = 0.35;
      _loadSub = 'Buffering…';
    });
    _startWebPolling();
    _saveTimer?.cancel();
    _saveTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      _savePosition();
    });
    _initTimeout?.cancel();
    _initTimeout = Timer(const Duration(seconds: 10), () {
      if (!mounted || gen != _gen) return;
      if (_loading) {
        _update(() {
          _loading = false;
          _showBigPlay = true;
        });
      }
    });
  }

  Future<void> _fallbackToWebView(String reason, int gen) async {
    if (gen != _gen) return;
    if (_triedWebViewFallback) {
      _showPlaybackError(
        'Video native aur WebView dono me load nahi ho paya.\n$reason',
      );
      return;
    }
    _triedWebViewFallback = true;
    debugPrint('Auto fallback to WebView: $reason');
    _setAutoPip(false);
    _controller?.removeListener(_onVideoTick);
    try {
      _controller?.dispose();
    } catch (_) {}
    _controller = null;

    if (_normalizedUrl.isEmpty && _iframeHtml.isEmpty) {
      _showPlaybackError('Video link missing');
      return;
    }

    _update(() {
      _loading = true;
      _error = null;
      _useWebView = false;
      _loadSub = 'Switching to WebView player…';
      _progress = 0.6;
    });

    final int fallbackGen = ++_gen;
    try {
      if (_iframeHtml.isNotEmpty) {
        await _startWebViewHtml(_wrapHtml(_iframeHtml), fallbackGen);
      } else if (_isEmbedUrl(_normalizedUrl)) {
        await _startWebViewUrl(_normalizedUrl, fallbackGen);
      } else {
        await _startWebViewVideo(_normalizedUrl, fallbackGen);
      }
    } catch (e) {
      _showPlaybackError('WebView fallback failed: $e');
    }
  }

  Future<void> _startNativePlayer(String url, int gen) async {
    try {
      _update(() => _loadSub = 'Resolving link…');
      final finalUrl = await _resolveFinalUrl(url);
      if (!mounted || gen != _gen) return;
      debugPrint('Resolved URL: $finalUrl');

      _update(() => _loadSub = 'Loading stream…');
      final c = VideoPlayerController.networkUrl(
        Uri.parse(finalUrl),
        videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
        httpHeaders: {
          'User-Agent': _ua,
          'Accept': '*/*',
          'Referer': 'https://archive.org/',
        },
      );
      _controller = c;
      c.addListener(_onVideoTick);

      _initTimeout?.cancel();
      _initTimeout = Timer(const Duration(seconds: 12), () {
        if (!mounted || gen != _gen) return;
        final ctrl = _controller;
        if (ctrl != null && ctrl == c && !c.value.isInitialized) {
          _fallbackToWebView('Native player timeout', gen);
        }
      });

      await c.initialize();
      _initTimeout?.cancel();

      if (!mounted || gen != _gen || _controller != c) {
        try {
          c.removeListener(_onVideoTick);
          c.dispose();
        } catch (_) {}
        return;
      }

      if (c.value.hasError) {
        _fallbackToWebView(c.value.errorDescription ?? 'Native player error', gen);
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

      if (!mounted || gen != _gen || _controller != c) return;

      _update(() {
        _loading = false;
        _useWebView = false;
        _progress = 1.0;
        _loadSub = 'Ready';
      });

      try {
        await c.setVolume(1);
        await c.play();
        if (!mounted || gen != _gen || _controller != c) return;
        _update(() => _muted = false);
        _setWakelock(true);
        await _setAutoPip(true);
      } catch (_) {
        if (!mounted || gen != _gen || _controller != c) return;
        try {
          await c.setVolume(0);
          await c.play();
          if (!mounted || gen != _gen || _controller != c) return;
          _update(() {
            _mutedFallback = true;
            _showUnmuteChip = true;
            _muted = true;
          });
          _setWakelock(true);
          await _setAutoPip(true);
        } catch (_) {
          _update(() => _showBigPlay = true);
        }
      }

      Timer(const Duration(milliseconds: 2200), () {
        if (!mounted || gen != _gen) return;
        final ctrl = _controller;
        if (ctrl != null &&
            ctrl == c &&
            ctrl.value.isInitialized &&
            ctrl.value.size.width == 0 &&
            !ctrl.value.hasError) {
          _fallbackToWebView('Unsupported codec/format', gen);
        }
      });

      _saveTimer = Timer.periodic(const Duration(seconds: 5), (_) {
        if (gen == _gen) _savePosition();
      });
    } catch (e) {
      if (!mounted || gen != _gen) return;
      debugPrint('Native video init failed: $e');
      _fallbackToWebView('Native init error', gen);
    }
  }

  void _showPlaybackError(String msg) {
    _initTimeout?.cancel();
    _setAutoPip(false);
    _setWakelock(false);
    _update(() {
      _loading = false;
      _error = msg;
      _errorLink = _normalizedUrl;
    });
  }

  void _onVideoTick() {
    final c = _controller;
    if (c == null || !mounted) return;

    if (c.value.hasError) {
      _fallbackToWebView(c.value.errorDescription ?? 'Playback error', _gen);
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
        _setWakelock(true);
        _update(() {
          _isPlaying = true;
          _showBigPlay = false;
        });
        _scheduleHide();
        _setAutoPip(true);
      } else if (_isPlaying && !val.isPlaying) {
        _update(() {
          _isPlaying = false;
          if (!val.isCompleted && val.isInitialized) _showBigPlay = true;
        });
        _hideTimer?.cancel();
        _setAutoPip(false);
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
      _setWakelock(false);
      widget.onEnded?.call();
    }
  }

  Future<void> _savePosition() async {
    if (_useWebView) {
      if (_position.inSeconds > 5) {
        try {
          final prefs = await SharedPreferences.getInstance();
          await prefs.setInt('ah_pos_${widget.videoId}', _position.inSeconds);
        } catch (_) {}
      }
      return;
    }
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
    if (!_isPlaying) return;
    if (_controller == null && !_useWebView) return;
    _hideTimer = Timer(const Duration(milliseconds: 2800), () {
      if (mounted && _isPlaying) _update(() => _controlsVisible = false);
    });
  }

  void _showControlsTemporarily() {
    _update(() => _controlsVisible = true);
    _scheduleHide();
  }

  void _togglePlay() {
    if (_useWebView) {
      if (_mutedFallback) _unmute();
      _webController?.runJavaScript(
          '(function(){var v=document.getElementById("ahv")||document.querySelector("video"); if(!v)return; if(v.paused){v.play().catch(function(){});}else{v.pause();}})();');
      _showControlsTemporarily();
      return;
    }
    final c = _controller;
    if (c == null) return;
    if (c.value.isPlaying) {
      c.pause();
      _setAutoPip(false);
      _setWakelock(false);
    } else {
      if (_mutedFallback) _unmute();
      c.play();
      _setAutoPip(true);
      _setWakelock(true);
    }
    _showControlsTemporarily();
  }

  void _unmute() {
    if (_isAdPlaying && _useWebViewAd && _adWebController != null) {
      _adWebController?.runJavaScript(
          "(function(){var v=document.getElementById('ahv'); if(v){v.muted=false; v.volume=1; v.play().catch(function(){});}})();");
      _update(() {
        _mutedFallback = false;
        _showUnmuteChip = false;
        _muted = false;
      });
      return;
    }
    if (_isAdPlaying && _adController != null) {
      _adController?.setVolume(1);
      _update(() {
        _mutedFallback = false;
        _showUnmuteChip = false;
        _muted = false;
      });
      return;
    }
    if (_useWebView) {
      _webController?.runJavaScript(
          '(function(){var v=document.getElementById("ahv")||document.querySelector("video"); if(v){v.muted=false; v.volume=1; var p=v.play(); if(p&&p.catch)p.catch(function(){});}})();');
      _update(() {
        _mutedFallback = false;
        _showUnmuteChip = false;
        _muted = false;
      });
      return;
    }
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
    if (_useWebView) {
      _webController?.runJavaScript(
          '(function(){var v=document.getElementById("ahv")||document.querySelector("video"); if(v && isFinite(v.duration)){ var t=v.currentTime + ($seconds); if(t<0)t=0; if(t>v.duration)t=v.duration; v.currentTime=t; }})();');
      _showControlsTemporarily();
      return;
    }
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
    if (_useWebView) {
      _webController?.runJavaScript(
          '(function(){var v=document.getElementById("ahv")||document.querySelector("video"); if(v){v.playbackRate=$s;}})();');
    } else {
      _controller?.setPlaybackSpeed(s);
    }
    _update(() {});
    _showToast('Speed ${s}x');
  }

  void _toggleMute() {
    final newMuted = !(_muted || _mutedFallback);
    if (_useWebView) {
      _webController?.runJavaScript(
          '(function(){var v=document.getElementById("ahv")||document.querySelector("video"); if(v){v.muted=${newMuted ? 'true' : 'false'}; v.volume=${newMuted ? '0' : '1'};}})();');
      _update(() {
        _muted = newMuted;
        if (!newMuted) {
          _mutedFallback = false;
          _showUnmuteChip = false;
        }
      });
      return;
    }
    final c = _controller;
    if (c == null) return;
    c.setVolume(newMuted ? 0 : 1);
    _update(() {
      _muted = newMuted;
      if (!newMuted) {
        _mutedFallback = false;
        _showUnmuteChip = false;
      }
    });
  }

  Future<void> _enterPip() async {
    if (!_useWebView) {
      final c = _controller;
      if (c == null || !c.value.isInitialized) {
        _showToast('Play video first to use PiP');
        return;
      }
    }
    if (_isFullscreen) _exitFullscreen();
    try {
      final available = await _floating.isPipAvailable;
      if (!available) {
        _showToast('PiP not supported on this device');
        return;
      }
      _autoPipEnabled = false;
      await _floating.enable(ImmediatePiP(aspectRatio: _playerRational()));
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
    final bottomLeft =
        box.localToGlobal(Offset(0, box.size.height), ancestor: overlay);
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
                  color: active
                      ? const Color(0xFFf5b041)
                      : const Color(0xFFcfd4e0),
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
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_isFullscreen || _fsOverlay != null) return;
      _fsOverlay = OverlayEntry(
        builder: (_) => Material(
          color: Colors.black,
          child: SafeArea(
            child: Center(child: _buildPlayerCore(isFullscreen: true)),
          ),
        ),
      );
      Overlay.of(context, rootOverlay: true).insert(_fsOverlay!);
    });
  }

  void _exitFullscreen() {
    _fsOverlay?.remove();
    _fsOverlay = null;
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _update(() => _isFullscreen = false);
    });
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
    _gen++;
    _initTimeout?.cancel();
    _setAutoPip(false);
    _setWakelock(false);
    _stopWebPolling();
    _disposeAd();
    _pendingAdProceed = null;
    if (!_detachedForMiniPip) {
      _stopWebVideo();
    }
    _hideTimer?.cancel();
    _saveTimer?.cancel();
    if (_fsOverlay != null) {
      _fsOverlay?.remove();
      _fsOverlay = null;
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
    }
    _controller?.removeListener(_onVideoTick);
    try {
      _controller?.pause();
    } catch (_) {}
    try {
      _controller?.dispose();
    } catch (_) {}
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

    // Ad screen UI (Native ExoPlayer OR WebView fallback)
    if (_isAdPlaying &&
        ((_adController != null && _adController!.value.isInitialized) ||
            (_useWebViewAd && _adWebController != null))) {
      final skipEnabled = (_currentAd?.skipAfterSeconds ?? 5) < 9999;

      Widget adVideoWidget;
      if (_useWebViewAd && _adWebController != null) {
        adVideoWidget = WebViewWidget(controller: _adWebController!);
      } else {
        adVideoWidget = Center(
          child: AspectRatio(
            aspectRatio: _adController!.value.aspectRatio,
            child: VideoPlayer(_adController!),
          ),
        );
      }

      return Container(
        color: Colors.black,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (_useWebViewAd && _adWebController != null)
              Positioned.fill(child: adVideoWidget)
            else
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    final ct = _currentAd?.clickThrough;
                    if (ct != null && ct.isNotEmpty) {
                      launchUrl(Uri.parse(ct),
                          mode: LaunchMode.externalApplication);
                    }
                  },
                  child: adVideoWidget,
                ),
              ),
            if (_useWebViewAd && !_adWebReady)
              const Positioned.fill(
                child: IgnorePointer(
                  child: Center(
                    child: CircularProgressIndicator(color: Color(0xFFf5b041)),
                  ),
                ),
              ),
            if (_adNeedsTap)
              Positioned.fill(
                child: GestureDetector(
                  onTap: () {
                    _update(() => _adNeedsTap = false);
                    if (_useWebViewAd && _adWebController != null) {
                      _adWebController!.runJavaScript(
                          "(function(){var v=document.getElementById('ahv'); if(v){v.muted=false; v.volume=1; v.play().catch(function(){});}})();");
                    } else {
                      _adController?.play();
                    }
                    _setWakelock(true);
                  },
                  child: Container(
                    color: Colors.black54,
                    child: const Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.play_circle_fill,
                              color: Color(0xFFf5b041), size: 64),
                          SizedBox(height: 10),
                          Text(
                            'TAP TO PLAY AD',
                            style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w800,
                                fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            if (_showUnmuteChip)
              Positioned(
                top: 12,
                left: 0,
                right: 0,
                child: Center(
                  child: GestureDetector(
                    onTap: _unmute,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 6),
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
            Positioned(
              top: 12,
              left: 12,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.black.withOpacity(0.75),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: const Color(0xFFf5b041)),
                ),
                child: const Text(
                  'AD',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w900,
                    color: Color(0xFFf5b041),
                  ),
                ),
              ),
            ),
            if (_currentAd?.clickThrough != null)
              Positioned(
                bottom: 14,
                left: 14,
                child: GestureDetector(
                  onTap: () => launchUrl(
                    Uri.parse(_currentAd!.clickThrough!),
                    mode: LaunchMode.externalApplication,
                  ),
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: Colors.black.withOpacity(0.75),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: const Text(
                      'Learn More',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              ),
            if (skipEnabled)
              Positioned(
                top: 12,
                right: 12,
                child: GestureDetector(
                  onTap: _adSkipCountdown <= 0 ? _skipAd : null,
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                    decoration: BoxDecoration(
                      color: _adSkipCountdown <= 0
                          ? const Color(0xFFf5b041)
                          : Colors.black.withOpacity(0.75),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: _adSkipCountdown <= 0
                            ? const Color(0xFFf5b041)
                            : Colors.white30,
                      ),
                    ),
                    child: Text(
                      _adSkipCountdown <= 0
                          ? 'Skip Ad ›'
                          : 'Skip in ${_adSkipCountdown}s',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: _adSkipCountdown <= 0
                            ? Colors.black
                            : Colors.white,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      );
    }

    return Container(
      color: Colors.black,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (_error != null)
            Positioned.fill(child: _buildError())
          else if (_useWebView && _webController != null)
            Positioned.fill(child: WebViewWidget(controller: _webController!))
          else if (_controller != null && _controller!.value.isInitialized)
            Positioned.fill(child: _buildVideoLayer()),
          if ((_controller != null && !_useWebView) || _useWebView)
            Positioned.fill(
              bottom: 70,
              child: LayoutBuilder(
                builder: (ctx, constraints) => GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onTapDown: (d) =>
                      _handleVideoTapDown(d, constraints.maxWidth),
                ),
              ),
            ),
          if (_showUnmuteChip)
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
          if (_showBigPlay && !_loading && _error == null)
            Positioned.fill(
              child: GestureDetector(
                onTap: () {
                  _update(() => _showBigPlay = false);
                  if (_mutedFallback) _unmute();
                  if (_useWebView) {
                    _webController?.runJavaScript(
                        '(function(){var v=document.getElementById("ahv")||document.querySelector("video"); if(v){v.play().catch(function(){});}})();');
                  } else {
                    _controller?.play();
                  }
                  _setAutoPip(true);
                  _setWakelock(true);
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
          if (_loading && _error == null)
            Positioned.fill(child: _buildLoader()),
          if (!_loading &&
              _error == null &&
              ((!_useWebView &&
                      _controller != null &&
                      _controller!.value.isInitialized) ||
                  _useWebView))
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
                _muted || _mutedFallback
                    ? Icons.volume_off
                    : Icons.volume_up,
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
        final posMs =
            _dragging ? (_dragFraction * durMs).round() : _position.inMilliseconds;
        final fraction = durMs > 0 ? (posMs / durMs).clamp(0.0, 1.0) : 0.0;
        final bufFraction =
            durMs > 0 ? (_buffered.inMilliseconds / durMs).clamp(0.0, 1.0) : 0.0;

        double fracFromDx(double dx) => width <= 0 ? 0 : (dx / width).clamp(0.0, 1.0);

        void seekToFraction(double f) {
          if (_useWebView) {
            _webController?.runJavaScript(
                '(function(){var v=document.getElementById("ahv")||document.querySelector("video"); if(v && isFinite(v.duration)){ v.currentTime = $f * v.duration; }})();');
            return;
          }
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
                fontSize: 14.5,
                fontWeight: FontWeight.w800,
                color: Colors.white,
              ),
            ),
            const SizedBox(height: 6),
            const Text(
              'Tap retry or open in external player.',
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
                    onPressed: () => launchUrl(
                      Uri.parse(_normalizedUrl),
                      mode: LaunchMode.externalApplication,
                    ),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: const BorderSide(color: Colors.white24),
                    ),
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
