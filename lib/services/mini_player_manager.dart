import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';
import 'package:webview_flutter/webview_flutter.dart';
import '../models/video.dart';

class MiniPlayerManager extends ChangeNotifier {
  static final MiniPlayerManager instance = MiniPlayerManager._();
  MiniPlayerManager._();

  VideoPlayerController? _controller;
  WebViewController? _webController;
  bool _isWebMode = false;

  Video? _video;
  double _aspectRatio = 16 / 9;
  Offset _position = Offset.zero;
  bool _hasCustomPosition = false;
  bool _isPlaying = false;

  VideoPlayerController? get controller => _controller;
  WebViewController? get webController => _webController;
  bool get isWebMode => _isWebMode;

  Video? get video => _video;
  double get aspectRatio => _aspectRatio;
  Offset get position => _position;
  bool get hasCustomPosition => _hasCustomPosition;
  bool get isPlaying => _isPlaying;
  bool get isActive =>
      (_isWebMode && _webController != null) ||
      (_controller != null && _video != null);

  void attach({
    required VideoPlayerController controller,
    required Video video,
    double aspectRatio = 16 / 9,
  }) {
    if (_isWebMode) _killWebView();
    if (_controller != null && _controller != controller) {
      _hardStopNative(_controller!);
    }
    if (_controller == controller && !_isWebMode) {
      _video = video;
      _aspectRatio = (aspectRatio.isFinite && aspectRatio > 0.3)
          ? aspectRatio
          : 16 / 9;
      _isPlaying = controller.value.isPlaying;
      notifyListeners();
      return;
    }

    _isWebMode = false;
    _controller = controller;
    _video = video;
    _aspectRatio = (aspectRatio.isFinite && aspectRatio > 0.3)
        ? aspectRatio
        : 16 / 9;
    _position = Offset.zero;
    _hasCustomPosition = false;
    _isPlaying = controller.value.isPlaying;
    controller.addListener(_onTick);
    notifyListeners();
  }

  /// ✅ WebView controller attach (WebView me chal rahe video ke liye)
  void attachWeb({
    required WebViewController controller,
    required Video video,
    double aspectRatio = 16 / 9,
  }) {
    if (_controller != null) {
      _hardStopNative(_controller!);
      _controller = null;
    }
    if (_webController != null && _webController != controller) {
      _killWebView();
    }

    _isWebMode = true;
    _webController = controller;
    _video = video;
    _aspectRatio = (aspectRatio.isFinite && aspectRatio > 0.3)
        ? aspectRatio
        : 16 / 9;
    _position = Offset.zero;
    _hasCustomPosition = false;
    _isPlaying = true;
    notifyListeners();
  }

  void _hardStopNative(VideoPlayerController c) {
    try {
      c.removeListener(_onTick);
    } catch (_) {}
    try {
      c.pause();
    } catch (_) {}
    try {
      c.setVolume(0);
    } catch (_) {}
    try {
      c.dispose();
    } catch (_) {}
  }

  void _killWebView() {
    final wc = _webController;
    _webController = null;
    _isWebMode = false;
    if (wc != null) {
      try {
        wc.runJavaScript(
          '(function(){try{document.querySelectorAll("video").forEach(function(v){try{v.pause();v.muted=true;v.removeAttribute("src");v.load();}catch(e){}});}catch(e){}})();',
        );
      } catch (_) {}
      try {
        wc.loadRequest(Uri.parse('about:blank'));
      } catch (_) {}
    }
  }

  void _onTick() {
    final c = _controller;
    if (c == null) return;
    final playing = c.value.isPlaying;
    if (playing != _isPlaying) {
      _isPlaying = playing;
      notifyListeners();
    }
  }

  VideoPlayerController? detachController() {
    final c = _controller;
    if (c == null) return null;
    try {
      c.removeListener(_onTick);
    } catch (_) {}
    _controller = null;
    _isWebMode = false;
    _video = null;
    _isPlaying = false;
    _hasCustomPosition = false;
    _position = Offset.zero;
    notifyListeners();
    return c;
  }

  WebViewController? detachWebController() {
    final wc = _webController;
    if (wc == null) return null;
    _webController = null;
    _isWebMode = false;
    _video = null;
    _isPlaying = false;
    _hasCustomPosition = false;
    _position = Offset.zero;
    notifyListeners();
    return wc;
  }

  void updatePosition(Offset newPos) {
    _position = newPos;
    _hasCustomPosition = true;
    notifyListeners();
  }

  void togglePlay() {
    if (_isWebMode && _webController != null) {
      final newPlaying = !_isPlaying;
      _webController!.runJavaScript(
        '(function(){var v=document.getElementById("ahv")||document.querySelector("video"); if(!v)return; if(v.paused){v.muted=false;v.volume=1;v.play().catch(function(){});}else{v.pause();}})();',
      );
      _isPlaying = newPlaying;
      notifyListeners();
      return;
    }

    final c = _controller;
    if (c == null) return;
    if (c.value.isPlaying) {
      c.pause();
    } else {
      if (c.value.volume == 0) c.setVolume(1);
      c.play();
    }
    _isPlaying = c.value.isPlaying;
    notifyListeners();
  }

  void close() {
    if (_isWebMode) _killWebView();

    final c = _controller;
    _controller = null;
    _video = null;
    _isPlaying = false;
    _hasCustomPosition = false;
    _position = Offset.zero;
    if (c != null) _hardStopNative(c);
    notifyListeners();
  }
}
