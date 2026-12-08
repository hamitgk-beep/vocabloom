import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

/// Banner ads (AdMob) on Android and iOS. Desktop builds show nothing and
/// never call the ad SDK. Without internet the slots stay closed and the
/// app works as before.
///
/// The ids below are Google's public TEST ids: they show "Test Ad" banners
/// and earn nothing. Before a store release put the real ids from the
/// AdMob console here, and the app ids in AndroidManifest.xml
/// (com.google.android.gms.ads.APPLICATION_ID) and ios/Runner/Info.plist
/// (GADApplicationIdentifier).
class Ads {
  static const androidBannerId = 'ca-app-pub-3940256099942544/9214589741';
  static const iosBannerId = 'ca-app-pub-3940256099942544/2435281174';

  /// Phones and tablets only, never in widget tests.
  static final bool enabled = !kIsWeb && (Platform.isAndroid || Platform.isIOS) && !Platform.environment.containsKey('FLUTTER_TEST');

  static String get bannerId => Platform.isIOS ? iosBannerId : androidBannerId;

  /// True once consent allows ads and the SDK has started.
  static final ready = ValueNotifier(false);

  /// The learner must be able to change their ad consent (EEA / UK): a row
  /// in Settings > Privacy shows while this is true.
  static final privacyOptionsRequired = ValueNotifier(false);

  static bool _started = false;
  static bool _sdkStarted = false;

  /// Asks for consent where the law requires it (Google's UMP form, set up
  /// under Privacy & messaging in AdMob), then starts the SDK.
  static void start() {
    if (!enabled || _started) return;
    _started = true;
    try {
      ConsentInformation.instance.requestConsentInfoUpdate(
        ConsentRequestParameters(),
        () => ConsentForm.loadAndShowConsentFormIfRequired((_) => _startSdkIfAllowed()),
        (_) => _startSdkIfAllowed(),
      );
    } catch (e) {
      debugPrint('ads consent: $e');
    }
    // Consent given in an earlier session lets ads start right away.
    _startSdkIfAllowed();
  }

  static Future<void> _startSdkIfAllowed() async {
    try {
      privacyOptionsRequired.value =
          await ConsentInformation.instance.getPrivacyOptionsRequirementStatus() == PrivacyOptionsRequirementStatus.required;
      if (_sdkStarted || !await ConsentInformation.instance.canRequestAds()) return;
      _sdkStarted = true;
      await MobileAds.instance.initialize();
      ready.value = true;
    } catch (e) {
      debugPrint('ads start: $e');
    }
  }

  /// Opens Google's form to change ad consent.
  static Future<void> showPrivacyOptions() async {
    if (!enabled) return;
    await ConsentForm.showPrivacyOptionsForm((_) => _startSdkIfAllowed());
  }
}

/// A standard banner between two parts of a page (anchored adaptive size:
/// the width of the slot, about 50–60 dp high on phones). Closed when ads
/// are off, not allowed or could not load (no internet). It loads only
/// while its page is on screen, so pages in the background request nothing.
/// The margin keeps the ad away from the buttons above and below it.
class AdSlot extends StatefulWidget {
  final EdgeInsetsGeometry margin;
  const AdSlot({super.key, this.margin = const EdgeInsets.symmetric(vertical: 12)});

  @override
  State<AdSlot> createState() => _AdSlotState();
}

class _AdSlotState extends State<AdSlot> {
  BannerAd? _ad;
  AdSize? _size;
  bool _loaded = false;
  bool _failed = false;
  int _width = 0;
  bool _visible = false;

  @override
  void initState() {
    super.initState();
    Ads.ready.addListener(_update);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Hidden tabs (IndexedStack) and pages under another route have their
    // tickers off: no ad there.
    final visible = TickerMode.valuesOf(context).enabled;
    if (visible == _visible) return;
    _visible = visible;
    if (visible) {
      _failed = false;
      _update();
    } else {
      _dispose();
    }
  }

  @override
  void dispose() {
    Ads.ready.removeListener(_update);
    _dispose();
    super.dispose();
  }

  void _dispose() {
    _ad?.dispose();
    _ad = null;
    _loaded = false;
  }

  Future<void> _update() async {
    if (!mounted || !_visible || !Ads.ready.value || _ad != null || _failed || _width <= 0) return;
    final width = _width;
    final size = await AdSize.getLargeAnchoredAdaptiveBannerAdSize(width);
    if (!mounted || !_visible || _ad != null || width != _width) return;
    if (size == null) {
      setState(() => _failed = true);
      return;
    }
    final ad = BannerAd(
      adUnitId: Ads.bannerId,
      size: size,
      request: const AdRequest(),
      listener: BannerAdListener(
        onAdLoaded: (ad) {
          if (!mounted || _ad != ad) return;
          setState(() => _loaded = true);
        },
        onAdFailedToLoad: (ad, error) {
          ad.dispose();
          if (!mounted || _ad != ad) return;
          debugPrint('banner: ${error.message}');
          setState(() {
            _ad = null;
            _loaded = false;
            _failed = true;
          });
        },
      ),
    );
    setState(() {
      _ad = ad;
      _size = size;
    });
    unawaited(ad.load());
  }

  @override
  Widget build(BuildContext context) {
    if (!Ads.enabled) return const SizedBox.shrink();
    return ValueListenableBuilder(
      valueListenable: Ads.ready,
      builder: (context, ready, _) => LayoutBuilder(builder: (context, c) {
        final w = c.maxWidth.isFinite ? c.maxWidth.truncate() : MediaQuery.sizeOf(context).width.truncate();
        if (w != _width) {
          final hadWidth = _width > 0;
          _width = w;
          // A new width (rotation, window size) needs a banner of that width.
          if (hadWidth) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted) return;
              setState(_dispose);
              _update();
            });
          } else {
            WidgetsBinding.instance.addPostFrameCallback((_) => _update());
          }
        }
        final size = _size;
        if (!ready || _failed || size == null) return const SizedBox.shrink();
        final ad = _ad;
        // The height is kept while the banner loads, so nothing jumps under
        // a finger when it appears.
        return Padding(
          padding: widget.margin,
          child: SizedBox(
            key: const ValueKey('ad-slot'),
            height: size.height.toDouble(),
            child: Center(
              child: ad != null && _loaded
                  ? SizedBox(width: size.width.toDouble(), height: size.height.toDouble(), child: AdWidget(ad: ad))
                  : const SizedBox.shrink(),
            ),
          ),
        );
      }),
    );
  }
}
