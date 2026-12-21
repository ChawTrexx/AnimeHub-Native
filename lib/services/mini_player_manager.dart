import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';
import '../models/video.dart';

class MiniPlayerManager extends ChangeNotifier {
  static final MiniPlayerManager instance = MiniPlayerManager._();
  MiniPlayerManager._();

  VideoPlayerController? _controller;
  Video? _video;
  double _aspectRatio = 16 / 9;
  Offset _position = const Offset(16, 90);
  bool _isPlaying = false;

  VideoPlayerController? get controller => _controller;
  Video? get video => _video;
  double get aspectRatio => _aspectRatio;
  Offset get position => _position;
  bool get isPlaying => _isPlaying;
  bool get isActive => _controller != null && _video != null;

  void attach({
    required VideoPlayerController controller,
    required Video video,
    double aspectRatio = 16 / 9,
  }) {
    if (_controller != null && _controller != controller) {
      try {
        _controller!.removeListener(_onTick);
        _controller!.dispose();
      } catch (_) {}
    }
    _controller = controller;
    _video = video;
    _aspectRatio = (aspectRatio.isFinite && aspectRatio > 0.3)
        ? aspectRatio
        : 16 / 9;
    _isPlaying = controller.value.isPlaying;
    controller.addListener(_onTick);
    notifyListeners();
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
    c.removeListener(_onTick);
    _controller = null;
    _video = null;
    notifyListeners();
    return c;
  }

  void updatePosition(Offset newPos) {
    _position = newPos;
    notifyListeners();
  }

  void togglePlay() {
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
    final c = _controller;
    if (c != null) {
      c.removeListener(_onTick);
      try {
        c.dispose();
      } catch (_) {}
    }
    _controller = null;
    _video = null;
    _isPlaying = false;
    notifyListeners();
  }
}
