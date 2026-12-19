import 'dart:async';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';

class FastThumb extends StatefulWidget {
  final String url;
  final int? memCacheWidth;
  final bool freezeGif;
  final BoxFit fit;

  const FastThumb({
    super.key,
    required this.url,
    this.memCacheWidth = 280,
    this.freezeGif = true,
    this.fit = BoxFit.cover,
  });

  @override
  State<FastThumb> createState() => _FastThumbState();
}

class _FastThumbState extends State<FastThumb> {
  static final Map<String, ui.Image> _gifCache = {};
  static final List<String> _gifKeys = [];
  static final Set<String> _gifLoading = {};
  static final Set<String> _gifFailed = {};
  static const int _maxGif = 40;

  bool _isGif(String url) {
    try {
      final uri = Uri.parse(url);
      return uri.path.toLowerCase().endsWith('.gif');
    } catch (_) {
      return url.toLowerCase().contains('.gif');
    }
  }

  @override
  void initState() {
    super.initState();
    _maybeStartGifLoad();
  }

  @override
  void didUpdateWidget(covariant FastThumb oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url) _maybeStartGifLoad();
  }

  void _maybeStartGifLoad() {
    if (!widget.freezeGif) return;
    if (widget.url.isEmpty || !_isGif(widget.url)) return;
    if (_gifCache.containsKey(widget.url)) return;
    if (_gifFailed.contains(widget.url) || _gifLoading.contains(widget.url)) return;
    _loadGif(widget.url);
  }

  Future<void> _loadGif(String url) async {
    _gifLoading.add(url);
    try {
      final file = await DefaultCacheManager().getSingleFile(url);
      final bytes = await file.readAsBytes();
      final targetW = (widget.memCacheWidth ?? 280).clamp(120, 800);
      final codec = await ui.instantiateImageCodec(bytes, targetWidth: targetW);
      final frame = await codec.getNextFrame();
      final img = frame.image;
      codec.dispose();

      if (_gifCache.length >= _maxGif && _gifKeys.isNotEmpty) {
        final old = _gifKeys.removeAt(0);
        _gifCache.remove(old)?.dispose();
      }
      _gifCache[url] = img;
      _gifKeys.add(url);
    } catch (_) {
      _gifFailed.add(url);
    } finally {
      _gifLoading.remove(url);
      if (mounted) setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.url.trim().isEmpty) return _placeholder();

    if (widget.freezeGif && _isGif(widget.url)) {
      final cached = _gifCache[widget.url];
      if (cached != null) {
        return RawImage(
          image: cached,
          fit: widget.fit,
          filterQuality: FilterQuality.low,
        );
      }
      _maybeStartGifLoad();
      return _placeholder();
    }

    return CachedNetworkImage(
      imageUrl: widget.url,
      fit: widget.fit,
      memCacheWidth: widget.memCacheWidth,
      fadeInDuration: const Duration(milliseconds: 100),
      fadeOutDuration: Duration.zero,
      placeholder: (_, __) => _placeholder(),
      errorWidget: (_, __, ___) => _placeholder(),
    );
  }

  Widget _placeholder() => Container(color: const Color(0xFF1a1d26));
}
