import 'package:cloud_firestore/cloud_firestore.dart';

import '../core/flavors.dart';
import '../core/schema/achievements_config.dart';
import '../core/schema/ads_config.dart';
import '../core/schema/announcement_config.dart';
import '../core/schema/app_version_config.dart';
import '../core/schema/economy_config.dart';
import '../core/schema/firestore_paths.dart';
import '../core/schema/social_links_config.dart';

/// Typed CRUD for the per-flavor config docs. All writes stamp `updatedAt`.
class ConfigService {
  final FirebaseFirestore _db = FirebaseFirestore.instance;

  Future<AdsConfig> loadAds(String flavorId) async {
    final snap = await _db.doc(FirestorePaths.adsConfigDoc(flavorId)).get();
    return AdsConfig.fromMap(snap.data() ?? const {});
  }

  Future<void> saveAds(String flavorId, AdsConfig config) {
    return _db.doc(FirestorePaths.adsConfigDoc(flavorId)).set({
      ...config.toMap(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  Future<AppVersionConfig> loadApp(String flavorId) async {
    final snap = await _db.doc(FirestorePaths.appConfigDoc(flavorId)).get();
    return AppVersionConfig.fromMap(snap.data() ?? const {});
  }

  Future<void> saveApp(String flavorId, AppVersionConfig config) {
    return _db.doc(FirestorePaths.appConfigDoc(flavorId)).set({
      ...config.toMap(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  Future<EconomyConfig> loadEconomy(String flavorId) async {
    final snap =
        await _db.doc(FirestorePaths.economyConfigDoc(flavorId)).get();
    return EconomyConfig.fromMap(snap.data() ?? const {}, flavorPrefix: flavorId == "original" ? "pixelyart" : flavorId);
  }

  Future<void> saveEconomy(String flavorId, EconomyConfig config) {
    return _db.doc(FirestorePaths.economyConfigDoc(flavorId)).set({
      ...config.toMap(),
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  Future<void> saveDiamondShop(
    String flavorId, {
    required bool isShopEnabled,
    required Map<String, dynamic> economyFields,
    required List<DiamondPackConfig> diamondPacks,
  }) {
    return _db.doc(FirestorePaths.economyConfigDoc(flavorId)).set({
      'isShopEnabled': isShopEnabled,
      ...economyFields,
      'diamondPacks': diamondPacks.map((p) => p.toMap()).toList(),
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  Future<void> savePaywall(String flavorId, PaywallConfig paywall) {
    return _db.doc(FirestorePaths.economyConfigDoc(flavorId)).set({
      'paywall': paywall.toMap(),
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  Future<AnnouncementConfig> loadAnnouncement(String flavorId) async {
    final snap = await _db
        .doc('${FirestorePaths.flavorDoc(flavorId)}/config/announcement')
        .get();
    return AnnouncementConfig.fromMap(snap.data() ?? const {});
  }

  /// Saves the announcement with a fresh stamp so previously dismissed
  /// banners re-appear in the app.
  Future<void> saveAnnouncement(String flavorId, AnnouncementConfig config) {
    return _db
        .doc('${FirestorePaths.flavorDoc(flavorId)}/config/announcement')
        .set({
      ...config.toMap(),
      'stamp': DateTime.now().millisecondsSinceEpoch,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  Future<SocialLinksConfig> loadSocialLinks(String flavorId) async {
    final snap =
        await _db.doc(FirestorePaths.socialLinksDoc(flavorId)).get();
    return SocialLinksConfig.fromMap(snap.data() ?? const {});
  }

  Future<void> saveSocialLinks(String flavorId, SocialLinksConfig config) {
    return _db.doc(FirestorePaths.socialLinksDoc(flavorId)).set({
      ...config.toMap(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  Future<int> copySocialLinksToAllFlavors(
    String sourceFlavorId,
    SocialLinksConfig config,
  ) async {
    final batch = _db.batch();
    int count = 0;
    for (final f in kFlavors) {
      final ref = _db.doc(FirestorePaths.socialLinksDoc(f.id));
      batch.set(ref, {
        ...config.toMap(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
      count++;
    }
    await batch.commit();
    return count;
  }

  Future<AchievementsConfig> loadAchievements(String flavorId) async {
    final snap =
        await _db.doc(FirestorePaths.achievementsConfigDoc(flavorId)).get();
    return AchievementsConfig.fromMap(snap.data() ?? const {});
  }

  Future<void> saveAchievements(String flavorId, AchievementsConfig config) {
    return _db.doc(FirestorePaths.achievementsConfigDoc(flavorId)).set({
      ...config.toMap(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  Future<int> copyAchievementsToAllFlavors(
    String sourceFlavorId,
    AchievementsConfig config,
  ) async {
    final batch = _db.batch();
    int count = 0;
    for (final f in kFlavors) {
      final ref = _db.doc(FirestorePaths.achievementsConfigDoc(f.id));
      batch.set(ref, {
        ...config.toMap(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
      count++;
    }
    await batch.commit();
    return count;
  }

  /// Raw updatedAt timestamps for the dashboard summary.
  Future<Map<String, DateTime?>> lastUpdated(String flavorId) async {
    Future<DateTime?> ts(String path) async {
      final snap = await _db.doc(path).get();
      final v = snap.data()?['updatedAt'];
      return v is Timestamp ? v.toDate() : null;
    }

    final stamps = await Future.wait([
      ts(FirestorePaths.adsConfigDoc(flavorId)),
      ts(FirestorePaths.appConfigDoc(flavorId)),
      ts(FirestorePaths.economyConfigDoc(flavorId)),
    ]);
    return {'ads': stamps[0], 'app': stamps[1], 'economy': stamps[2]};
  }
}
