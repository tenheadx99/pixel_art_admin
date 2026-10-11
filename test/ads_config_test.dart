import 'package:flutter_test/flutter_test.dart';
import 'package:pixel_art_admin/core/schema/ads_config.dart';

void main() {
  group('AdsConfig Schema Keys', () {
    test('toMap keys match admin display key names exactly', () {
      const config = AdsConfig(
        showAds: true,
        bannerAdUnitId: 'ca-app-pub-3940256099942544/6300978111',
        interstitialAdUnitId: 'ca-app-pub-3940256099942544/1033173712',
        rewardedAdUnitId: 'ca-app-pub-3940256099942544/5224354917',
        rewardedInterstitialAdUnitId: 'ca-app-pub-3940256099942544/5354046379',
        nativeAdUnitId: 'ca-app-pub-3940256099942544/2247696110',
        appOpenAdUnitId: 'ca-app-pub-3940256099942544/9257395921',
        interstitialCooldownS: 90,
        interstitialMinSessionS: 120,
        appOpenCooldownS: 14400,
      );

      final map = config.toMap();

      // Verify each key name displayed in the Ads Config section
      expect(map.containsKey('showAds'), isTrue);
      expect(map.containsKey('bannerAdUnitId'), isTrue);
      expect(map.containsKey('interstitialAdUnitId'), isTrue);
      expect(map.containsKey('rewardedAdUnitId'), isTrue);
      expect(map.containsKey('rewardedInterstitialAdUnitId'), isTrue);
      expect(map.containsKey('nativeAdUnitId'), isTrue);
      expect(map.containsKey('appOpenAdUnitId'), isTrue);
      expect(map.containsKey('interstitialCooldownS'), isTrue);
      expect(map.containsKey('interstitialMinSessionS'), isTrue);
      expect(map.containsKey('appOpenCooldownS'), isTrue);

      expect(map['showAds'], true);
      expect(map['bannerAdUnitId'], 'ca-app-pub-3940256099942544/6300978111');
      expect(map['interstitialAdUnitId'], 'ca-app-pub-3940256099942544/1033173712');
      expect(map['rewardedAdUnitId'], 'ca-app-pub-3940256099942544/5224354917');
      expect(map['rewardedInterstitialAdUnitId'], 'ca-app-pub-3940256099942544/5354046379');
      expect(map['nativeAdUnitId'], 'ca-app-pub-3940256099942544/2247696110');
      expect(map['appOpenAdUnitId'], 'ca-app-pub-3940256099942544/9257395921');
      expect(map['interstitialCooldownS'], 90);
      expect(map['interstitialMinSessionS'], 120);
      expect(map['appOpenCooldownS'], 14400);
    });

    test('fromMap restores all fields correctly from key-value pairs', () {
      final input = {
        'showAds': false,
        'bannerAdUnitId': 'banner-123',
        'interstitialAdUnitId': 'interstitial-456',
        'rewardedAdUnitId': 'rewarded-789',
        'rewardedInterstitialAdUnitId': 'rewarded-inter-012',
        'nativeAdUnitId': 'native-345',
        'appOpenAdUnitId': 'app-open-678',
        'interstitialCooldownS': 60,
        'interstitialMinSessionS': 30,
        'appOpenCooldownS': 300,
      };

      final parsed = AdsConfig.fromMap(input);
      expect(parsed.showAds, false);
      expect(parsed.bannerAdUnitId, 'banner-123');
      expect(parsed.interstitialAdUnitId, 'interstitial-456');
      expect(parsed.rewardedAdUnitId, 'rewarded-789');
      expect(parsed.rewardedInterstitialAdUnitId, 'rewarded-inter-012');
      expect(parsed.nativeAdUnitId, 'native-345');
      expect(parsed.appOpenAdUnitId, 'app-open-678');
      expect(parsed.interstitialCooldownS, 60);
      expect(parsed.interstitialMinSessionS, 30);
      expect(parsed.appOpenCooldownS, 300);
    });
  });
}
