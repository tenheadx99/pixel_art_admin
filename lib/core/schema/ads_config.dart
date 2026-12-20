/// Per-flavor ads configuration stored at `pixel_art/{flavor}/config/ads`.
///
/// All fields are nullable: an absent field means "no admin override" and the
/// app falls back to Remote Config, then to its hardcoded default. Plain map
/// serialization — no Firestore dependency.
class AdsConfig {
  final bool? showAds;
  final String? bannerAdUnitId;
  final String? interstitialAdUnitId;
  final String? rewardedAdUnitId;
  final String? rewardedInterstitialAdUnitId;
  final String? nativeAdUnitId;
  final String? appOpenAdUnitId;
  final int? interstitialCooldownS;
  final int? interstitialMinSessionS;
  final int? appOpenCooldownS;

  const AdsConfig({
    this.showAds,
    this.bannerAdUnitId,
    this.interstitialAdUnitId,
    this.rewardedAdUnitId,
    this.rewardedInterstitialAdUnitId,
    this.nativeAdUnitId,
    this.appOpenAdUnitId,
    this.interstitialCooldownS,
    this.interstitialMinSessionS,
    this.appOpenCooldownS,
  });

  /// The app's current production values (Pixely fallback) — shown as placeholders in the form.
  static const defaults = AdsConfig(
    showAds: true,
    bannerAdUnitId: 'ca-app-pub-7469053965996793/5927812118',
    interstitialAdUnitId: 'ca-app-pub-7469053965996793/1102860845',
    rewardedAdUnitId: 'ca-app-pub-7469053965996793/4133093722',
    rewardedInterstitialAdUnitId: 'ca-app-pub-7469053965996793/6759257064',
    nativeAdUnitId: 'ca-app-pub-7469053965996793/4614730448',
    appOpenAdUnitId: 'ca-app-pub-7469053965996793/7585253572',
    interstitialCooldownS: 90,
    interstitialMinSessionS: 120,
    appOpenCooldownS: 14400,
  );

  /// Dedicated production AdMob unit IDs per flavor.
  static const Map<String, AdsConfig> flavorDefaults = {
    'original': AdsConfig(
      showAds: true,
      bannerAdUnitId: 'ca-app-pub-7469053965996793/5927812118',
      interstitialAdUnitId: 'ca-app-pub-7469053965996793/1102860845',
      rewardedAdUnitId: 'ca-app-pub-7469053965996793/4133093722',
      rewardedInterstitialAdUnitId: 'ca-app-pub-7469053965996793/6759257064',
      nativeAdUnitId: 'ca-app-pub-7469053965996793/4614730448',
      appOpenAdUnitId: 'ca-app-pub-7469053965996793/7585253572',
      interstitialCooldownS: 90,
      interstitialMinSessionS: 120,
      appOpenCooldownS: 14400,
    ),
    'stitch': AdsConfig(
      showAds: true,
      bannerAdUnitId: 'ca-app-pub-7469053965996793/7432465476',
      interstitialAdUnitId: 'ca-app-pub-7469053965996793/5561725467',
      rewardedAdUnitId: 'ca-app-pub-7469053965996793/1211416910',
      rewardedInterstitialAdUnitId: 'ca-app-pub-7469053965996793/6119383808',
      nativeAdUnitId: 'ca-app-pub-7469053965996793/7668269198',
      appOpenAdUnitId: 'ca-app-pub-7469053965996793/6337866499',
      interstitialCooldownS: 90,
      interstitialMinSessionS: 120,
      appOpenCooldownS: 14400,
    ),
    'bead': AdsConfig(
      showAds: true,
      bannerAdUnitId: 'ca-app-pub-7469053965996793/7511066180',
      interstitialAdUnitId: 'ca-app-pub-7469053965996793/1102860845',
      rewardedAdUnitId: 'ca-app-pub-7469053965996793/4133093722',
      rewardedInterstitialAdUnitId: 'ca-app-pub-7469053965996793/6759257064',
      nativeAdUnitId: 'ca-app-pub-7469053965996793/4614730448',
      appOpenAdUnitId: 'ca-app-pub-7469053965996793/7585253572',
      interstitialCooldownS: 90,
      interstitialMinSessionS: 120,
      appOpenCooldownS: 14400,
    ),
    'brick': AdsConfig(
      showAds: true,
      bannerAdUnitId: 'ca-app-pub-7469053965996793/5927812118',
      interstitialAdUnitId: 'ca-app-pub-7469053965996793/1102860845',
      rewardedAdUnitId: 'ca-app-pub-7469053965996793/4133093722',
      rewardedInterstitialAdUnitId: 'ca-app-pub-7469053965996793/6759257064',
      nativeAdUnitId: 'ca-app-pub-7469053965996793/4614730448',
      appOpenAdUnitId: 'ca-app-pub-7469053965996793/7585253572',
      interstitialCooldownS: 90,
      interstitialMinSessionS: 120,
      appOpenCooldownS: 14400,
    ),
    'knit': AdsConfig(
      showAds: true,
      bannerAdUnitId: 'ca-app-pub-7469053965996793/5927812118',
      interstitialAdUnitId: 'ca-app-pub-7469053965996793/1102860845',
      rewardedAdUnitId: 'ca-app-pub-7469053965996793/4133093722',
      rewardedInterstitialAdUnitId: 'ca-app-pub-7469053965996793/6759257064',
      nativeAdUnitId: 'ca-app-pub-7469053965996793/4614730448',
      appOpenAdUnitId: 'ca-app-pub-7469053965996793/7585253572',
      interstitialCooldownS: 90,
      interstitialMinSessionS: 120,
      appOpenCooldownS: 14400,
    ),
    'mosaic': AdsConfig(
      showAds: true,
      bannerAdUnitId: 'ca-app-pub-7469053965996793/5927812118',
      interstitialAdUnitId: 'ca-app-pub-7469053965996793/1102860845',
      rewardedAdUnitId: 'ca-app-pub-7469053965996793/4133093722',
      rewardedInterstitialAdUnitId: 'ca-app-pub-7469053965996793/6759257064',
      nativeAdUnitId: 'ca-app-pub-7469053965996793/4614730448',
      appOpenAdUnitId: 'ca-app-pub-7469053965996793/7585253572',
      interstitialCooldownS: 90,
      interstitialMinSessionS: 120,
      appOpenCooldownS: 14400,
    ),
    'glow': AdsConfig(
      showAds: true,
      bannerAdUnitId: 'ca-app-pub-7469053965996793/5927812118',
      interstitialAdUnitId: 'ca-app-pub-7469053965996793/1102860845',
      rewardedAdUnitId: 'ca-app-pub-7469053965996793/4133093722',
      rewardedInterstitialAdUnitId: 'ca-app-pub-7469053965996793/6759257064',
      nativeAdUnitId: 'ca-app-pub-7469053965996793/4614730448',
      appOpenAdUnitId: 'ca-app-pub-7469053965996793/7585253572',
      interstitialCooldownS: 90,
      interstitialMinSessionS: 120,
      appOpenCooldownS: 14400,
    ),
    'sticker': AdsConfig(
      showAds: true,
      bannerAdUnitId: 'ca-app-pub-7469053965996793/5927812118',
      interstitialAdUnitId: 'ca-app-pub-7469053965996793/1102860845',
      rewardedAdUnitId: 'ca-app-pub-7469053965996793/4133093722',
      rewardedInterstitialAdUnitId: 'ca-app-pub-7469053965996793/6759257064',
      nativeAdUnitId: 'ca-app-pub-7469053965996793/4614730448',
      appOpenAdUnitId: 'ca-app-pub-7469053965996793/7585253572',
      interstitialCooldownS: 90,
      interstitialMinSessionS: 120,
      appOpenCooldownS: 14400,
    ),
    'quilt': AdsConfig(
      showAds: true,
      bannerAdUnitId: 'ca-app-pub-7469053965996793/5927812118',
      interstitialAdUnitId: 'ca-app-pub-7469053965996793/1102860845',
      rewardedAdUnitId: 'ca-app-pub-7469053965996793/4133093722',
      rewardedInterstitialAdUnitId: 'ca-app-pub-7469053965996793/6759257064',
      nativeAdUnitId: 'ca-app-pub-7469053965996793/4614730448',
      appOpenAdUnitId: 'ca-app-pub-7469053965996793/7585253572',
      interstitialCooldownS: 90,
      interstitialMinSessionS: 120,
      appOpenCooldownS: 14400,
    ),
    'voxel': AdsConfig(
      showAds: true,
      bannerAdUnitId: 'ca-app-pub-7469053965996793/5927812118',
      interstitialAdUnitId: 'ca-app-pub-7469053965996793/1102860845',
      rewardedAdUnitId: 'ca-app-pub-7469053965996793/4133093722',
      rewardedInterstitialAdUnitId: 'ca-app-pub-7469053965996793/6759257064',
      nativeAdUnitId: 'ca-app-pub-7469053965996793/4614730448',
      appOpenAdUnitId: 'ca-app-pub-7469053965996793/7585253572',
      interstitialCooldownS: 90,
      interstitialMinSessionS: 120,
      appOpenCooldownS: 14400,
    ),
    'diamond': AdsConfig(
      showAds: true,
      bannerAdUnitId: 'ca-app-pub-7469053965996793/7042328094',
      interstitialAdUnitId: 'ca-app-pub-7469053965996793/1622480459',
      rewardedAdUnitId: 'ca-app-pub-7469053965996793/9309398789',
      rewardedInterstitialAdUnitId: 'ca-app-pub-7469053965996793/5763151427',
      nativeAdUnitId: 'ca-app-pub-7469053965996793/2398621486',
      appOpenAdUnitId: 'ca-app-pub-7469053965996793/1254814799',
      interstitialCooldownS: 90,
      interstitialMinSessionS: 120,
      appOpenCooldownS: 14400,
    ),
    'anime': AdsConfig(
      showAds: true,
      bannerAdUnitId: 'ca-app-pub-7469053965996793/9827528678',
      interstitialAdUnitId: 'ca-app-pub-7469053965996793/1862153607',
      rewardedAdUnitId: 'ca-app-pub-7469053965996793/2184753081',
      rewardedInterstitialAdUnitId: 'ca-app-pub-7469053965996793/9292342051',
      nativeAdUnitId: 'ca-app-pub-7469053965996793/5324167726',
      appOpenAdUnitId: 'ca-app-pub-7469053965996793/5888283667',
      interstitialCooldownS: 90,
      interstitialMinSessionS: 120,
      appOpenCooldownS: 14400,
    ),
    'bible': AdsConfig(
      showAds: true,
      bannerAdUnitId: 'ca-app-pub-7469053965996793/3502538332',
      interstitialAdUnitId: 'ca-app-pub-7469053965996793/1649655754',
      rewardedAdUnitId: 'ca-app-pub-7469053965996793/9636701846',
      rewardedInterstitialAdUnitId: 'ca-app-pub-7469053965996793/3484472449',
      nativeAdUnitId: 'ca-app-pub-7469053965996793/2792091897',
      appOpenAdUnitId: 'ca-app-pub-7469053965996793/1757466962',
      interstitialCooldownS: 90,
      interstitialMinSessionS: 120,
      appOpenCooldownS: 14400,
    ),
    'chroma_number': AdsConfig(
      showAds: true,
      interstitialAdUnitId: 'ca-app-pub-3940256099942544/1033173712',
      rewardedAdUnitId: 'ca-app-pub-3940256099942544/5224354917',
      interstitialCooldownS: 240,
      interstitialMinSessionS: 120,
      appOpenCooldownS: 14400,
    ),
  };

  static AdsConfig defaultsForFlavor(String flavorId) =>
      flavorDefaults[flavorId] ?? defaults;

  factory AdsConfig.fromMap(Map<String, dynamic> map) {
    return AdsConfig(
      showAds: map['showAds'] as bool?,
      bannerAdUnitId: _nonEmpty(map['bannerAdUnitId']),
      interstitialAdUnitId: _nonEmpty(map['interstitialAdUnitId']),
      rewardedAdUnitId: _nonEmpty(map['rewardedAdUnitId']),
      rewardedInterstitialAdUnitId:
          _nonEmpty(map['rewardedInterstitialAdUnitId']),
      nativeAdUnitId: _nonEmpty(map['nativeAdUnitId']),
      appOpenAdUnitId: _nonEmpty(map['appOpenAdUnitId']),
      interstitialCooldownS: _positive(map['interstitialCooldownS']),
      interstitialMinSessionS: _positive(map['interstitialMinSessionS']),
      appOpenCooldownS: _positive(map['appOpenCooldownS']),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      if (showAds != null) 'showAds': showAds,
      if (bannerAdUnitId != null) 'bannerAdUnitId': bannerAdUnitId,
      if (interstitialAdUnitId != null)
        'interstitialAdUnitId': interstitialAdUnitId,
      if (rewardedAdUnitId != null) 'rewardedAdUnitId': rewardedAdUnitId,
      if (rewardedInterstitialAdUnitId != null)
        'rewardedInterstitialAdUnitId': rewardedInterstitialAdUnitId,
      if (nativeAdUnitId != null) 'nativeAdUnitId': nativeAdUnitId,
      if (appOpenAdUnitId != null) 'appOpenAdUnitId': appOpenAdUnitId,
      if (interstitialCooldownS != null)
        'interstitialCooldownS': interstitialCooldownS,
      if (interstitialMinSessionS != null)
        'interstitialMinSessionS': interstitialMinSessionS,
      if (appOpenCooldownS != null) 'appOpenCooldownS': appOpenCooldownS,
    };
  }

  static String? _nonEmpty(Object? v) {
    final s = v as String?;
    return (s == null || s.isEmpty) ? null : s;
  }

  static int? _positive(Object? v) {
    final n = (v as num?)?.toInt();
    return (n == null || n <= 0) ? null : n;
  }
}
