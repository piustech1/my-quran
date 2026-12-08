import 'dart:async';
import 'dart:io' show Platform;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'firebase_sync_service.dart';

/// Production-ready Google AdMob manager with:
/// - UMP Consent gathering
/// - Google official Test Ad Unit IDs (overridable via `--dart-define`)
/// - Strict cooldown & navigation-transition caps for Interstitials & App Open Ads
/// - Zero rewarded ads and strict non-intrusive Quran/Prayer/Auth/Zakat protections
class AdMobService with WidgetsBindingObserver {
  AdMobService._internal();
  static final AdMobService _instance = AdMobService._internal();
  factory AdMobService() => _instance;

  static const String _envBannerId =
      String.fromEnvironment('ADMOB_BANNER_AD_UNIT_ID');
  static const String _envInterstitialId =
      String.fromEnvironment('ADMOB_INTERSTITIAL_AD_UNIT_ID');
  static const String _envAppOpenId =
      String.fromEnvironment('ADMOB_APP_OPEN_AD_UNIT_ID');

  static const String _testBannerId =
      'ca-app-pub-3940256099942544/9214589741';
  static const String _testInterstitialId =
      'ca-app-pub-3940256099942544/1033173712';
  static const String _testAppOpenId =
      'ca-app-pub-3940256099942544/9257395921';

  static String get bannerAdUnitId =>
      _envBannerId.isNotEmpty ? _envBannerId : _testBannerId;
  static String get interstitialAdUnitId =>
      _envInterstitialId.isNotEmpty ? _envInterstitialId : _testInterstitialId;
  static String get appOpenAdUnitId =>
      _envAppOpenId.isNotEmpty ? _envAppOpenId : _testAppOpenId;

  static bool get usingTestAdUnits =>
      _envBannerId.isEmpty ||
      _envInterstitialId.isEmpty ||
      _envAppOpenId.isEmpty;

  bool _initialized = false;
  bool _consentReady = false;
  bool _observerAttached = false;
  bool _isPausedForInternalFlow = false;

  InterstitialAd? _interstitialAd;
  bool _isLoadingInterstitial = false;
  DateTime? _lastInterstitialShownAt;
  int _nonProtectedTransitions = 0;

  AppOpenAd? _appOpenAd;
  bool _isLoadingAppOpen = false;
  bool _isShowingAppOpen = false;
  DateTime? _lastAppOpenShownAt;

  static const int _minTransitionsBetweenInterstitials = 4;
  static const Duration _interstitialCooldown = Duration(minutes: 3);
  static const Duration _appOpenCooldown = Duration(hours: 4);

  bool get isSupportedPlatform {
    if (kIsWeb) return false;
    if (Platform.environment.containsKey('FLUTTER_TEST')) return false;
    return defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS;
  }

  /// Temporarily suppress App Open Ads (e.g., while picking a profile photo or signing in with Google).
  void setInternalFlowSuppression(bool suppressed) {
    _isPausedForInternalFlow = suppressed;
  }

  Future<void> init() async {
    if (_initialized || !isSupportedPlatform) return;
    _initialized = true;

    try {
      await _requestUmpConsent();
      await MobileAds.instance.initialize();
      _consentReady = true;

      if (!_observerAttached) {
        WidgetsBinding.instance.addObserver(this);
        _observerAttached = true;
      }

      _preloadInterstitial();
      _preloadAppOpenAd();
    } catch (e) {
      debugPrint('AdMobService init skipped: $e');
    }
  }

  Future<void> _requestUmpConsent() async {
    final completer = Completer<void>();
    try {
      final params = ConsentRequestParameters();
      ConsentInformation.instance.requestConsentInfoUpdate(
        params,
        () async {
          try {
            ConsentForm.loadAndShowConsentFormIfRequired((formError) {
              if (formError != null) {
                debugPrint('UMP form notice: ${formError.message}');
              }
              if (!completer.isCompleted) completer.complete();
            });
          } catch (_) {
            if (!completer.isCompleted) completer.complete();
          }
        },
        (error) {
          debugPrint('UMP info update notice: ${error.message}');
          if (!completer.isCompleted) completer.complete();
        },
      );
      await completer.future.timeout(
        const Duration(seconds: 4),
        onTimeout: () {},
      );
    } catch (_) {
      if (!completer.isCompleted) completer.complete();
    }
  }

  Future<bool> canRequestAds() async {
    if (!isSupportedPlatform) return false;
    if (!_initialized) {
      await init();
    }
    try {
      final status = await ConsentInformation.instance.canRequestAds();
      return status || _consentReady;
    } catch (_) {
      return _consentReady;
    }
  }

  Future<void> _preloadInterstitial() async {
    if (_isLoadingInterstitial || _interstitialAd != null || !isSupportedPlatform) {
      return;
    }
    _isLoadingInterstitial = true;
    try {
      await InterstitialAd.load(
        adUnitId: interstitialAdUnitId,
        request: const AdRequest(),
        adLoadCallback: InterstitialAdLoadCallback(
          onAdLoaded: (ad) {
            _interstitialAd = ad;
            _isLoadingInterstitial = false;
          },
          onAdFailedToLoad: (error) {
            _interstitialAd = null;
            _isLoadingInterstitial = false;
            debugPrint('Interstitial load skipped: ${error.message}');
          },
        ),
      );
    } catch (_) {
      _isLoadingInterstitial = false;
    }
  }

  /// Record a non-protected screen transition and show an interstitial only when frequency & cooldown allow.
  /// Never call this inside the Quran reader, during audio recitation, Prayer tab, Auth, or Zakat flows.
  Future<void> recordTransitionAndMaybeShowInterstitial({
    required bool isProtectedContext,
  }) async {
    if (isProtectedContext || !isSupportedPlatform || !_consentReady) return;
    _nonProtectedTransitions++;
    if (_nonProtectedTransitions < _minTransitionsBetweenInterstitials) return;

    final now = DateTime.now();
    if (_lastInterstitialShownAt != null &&
        now.difference(_lastInterstitialShownAt!) < _interstitialCooldown) {
      return;
    }

    final ad = _interstitialAd;
    if (ad == null) {
      _preloadInterstitial();
      return;
    }

    _nonProtectedTransitions = 0;
    _lastInterstitialShownAt = now;
    _interstitialAd = null;

    ad.fullScreenContentCallback = FullScreenContentCallback(
      onAdDismissedFullScreenContent: (ad) {
        ad.dispose();
        _preloadInterstitial();
      },
      onAdFailedToShowFullScreenContent: (ad, error) {
        ad.dispose();
        _preloadInterstitial();
      },
    );

    FirebaseSyncService().logEvent('ad_interstitial_shown');
    await ad.show();
  }

  Future<void> _preloadAppOpenAd() async {
    if (_isLoadingAppOpen || _appOpenAd != null || !isSupportedPlatform) {
      return;
    }
    _isLoadingAppOpen = true;
    try {
      await AppOpenAd.load(
        adUnitId: appOpenAdUnitId,
        request: const AdRequest(),
        adLoadCallback: AppOpenAdLoadCallback(
          onAdLoaded: (ad) {
            _appOpenAd = ad;
            _isLoadingAppOpen = false;
          },
          onAdFailedToLoad: (error) {
            _appOpenAd = null;
            _isLoadingAppOpen = false;
            debugPrint('AppOpenAd load skipped: ${error.message}');
          },
        ),
      );
    } catch (_) {
      _isLoadingAppOpen = false;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _maybeShowAppOpenAd();
    }
  }

  void _maybeShowAppOpenAd() {
    if (!isSupportedPlatform ||
        !_consentReady ||
        _isPausedForInternalFlow ||
        _isShowingAppOpen) {
      return;
    }
    final now = DateTime.now();
    if (_lastAppOpenShownAt != null &&
        now.difference(_lastAppOpenShownAt!) < _appOpenCooldown) {
      return;
    }
    final ad = _appOpenAd;
    if (ad == null) {
      _preloadAppOpenAd();
      return;
    }

    _isShowingAppOpen = true;
    _lastAppOpenShownAt = now;
    _appOpenAd = null;

    ad.fullScreenContentCallback = FullScreenContentCallback(
      onAdDismissedFullScreenContent: (ad) {
        _isShowingAppOpen = false;
        ad.dispose();
        _preloadAppOpenAd();
      },
      onAdFailedToShowFullScreenContent: (ad, error) {
        _isShowingAppOpen = false;
        ad.dispose();
        _preloadAppOpenAd();
      },
    );

    FirebaseSyncService().logEvent('ad_app_open_shown');
    ad.show();
  }

  void dispose() {
    _interstitialAd?.dispose();
    _appOpenAd?.dispose();
    if (_observerAttached) {
      WidgetsBinding.instance.removeObserver(this);
      _observerAttached = false;
    }
  }
}
