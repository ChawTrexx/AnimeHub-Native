import 'package:flutter/material.dart';
import 'package:interactive_media_ads/interactive_media_ads.dart';
import 'package:video_player/video_player.dart';

class AdManager {
  static const String adTagUrl =
      'https://s.magsrv.com/v1/vast.php?idz=6144234';

  AdsLoader? _adsLoader;
  AdsManager? _adsManager;
  AdDisplayContainer? _adDisplayContainer;

  bool isAdPlaying = false;
  bool isAdSkipped = false;

  Future<void> loadAndShowAd({
    required BuildContext context,
    required VideoPlayerController controller,
    required VoidCallback onAdFinished,
  }) async {
    try {
      // AdDisplayContainer के लिए एक dummy view (IMA को जरूरी है)
      final adContainer = AdDisplayContainer(
        container: null,
        videoAdPlayer: VideoAdPlayer(
          play: () => controller.play(),
          pause: () => controller.pause(),
          getVolume: () async => controller.value.volume,
          setVolume: (v) async => controller.setVolume(v),
          getAdProgress: () async {
            final pos = await controller.position;
            final dur = controller.value.duration;
            return VideoAdPlayerCallback(
              currentTime: (pos ?? Duration.zero).inMilliseconds.toDouble(),
              duration: dur.inMilliseconds.toDouble(),
            );
          },
        ),
      );

      _adDisplayContainer = adContainer;
      _adsLoader = AdsLoader(container: adContainer);

      _adsLoader!.addEventListener(AdsManagerLoadedEvent.type, (event) {
        _adsManager = (event as AdsManagerLoadedEvent).adsManager;

        _adsManager!.addEventListener(AdEvent.type, (e) {
          final adEvent = e as AdEvent;
          if (adEvent.type == AdEventType.skipped ||
              adEvent.type == AdEventType.complete) {
            isAdPlaying = false;
            isAdSkipped = true;
            onAdFinished();
          }
        });

        _adsManager!.init();
        _adsManager!.start();
        isAdPlaying = true;
      });

      await _adsLoader!.requestAds(AdsRequest(adTagUrl: adTagUrl));
    } catch (e) {
      debugPrint('Ad load error: $e');
      onAdFinished(); // ऐड फेल हो तो सीधे वीडियो चलाएं
    }
  }

  void dispose() {
    _adsManager?.destroy();
    _adsLoader?.contentComplete();
    _adsLoader = null;
    _adsManager = null;
    _adDisplayContainer = null;
  }
}
