/// Firestore collection/document paths — the contract between this admin
/// panel and the app. When the app later adds remote-config/catalog reading,
/// it must use these exact paths.
///
/// The Firebase project (om108-5c015) is shared with unrelated apps;
/// everything lives under the namespaced `pixel_art*` collections.
library;

class FirestorePaths {
  FirestorePaths._();

  /// Top-level content collection; one doc per flavor (id = flavor id).
  static const String root = 'pixel_art';

  /// Admin allowlist; doc id = Firebase Auth uid, created manually in console.
  static const String admins = 'pixel_art_admins';

  static String flavorDoc(String flavorId) => '$root/$flavorId';

  // config/* singleton docs under each flavor.
  static String adsConfigDoc(String flavorId) => '$root/$flavorId/config/ads';
  static String appConfigDoc(String flavorId) => '$root/$flavorId/config/app';
  static String economyConfigDoc(String flavorId) =>
      '$root/$flavorId/config/economy';
  static String socialLinksDoc(String flavorId) =>
      '$root/$flavorId/config/social_links';
  static String achievementsConfigDoc(String flavorId) =>
      '$root/$flavorId/config/achievements';

  /// Remote (admin-published) artworks. Doc ids carry [remoteArtIdPrefix].
  static String artworksCol(String flavorId) => '$root/$flavorId/artworks';

  /// Sparse metadata overrides for bundled artworks (doc id = bundled art id).
  static String overridesCol(String flavorId) => '$root/$flavorId/overrides';

  /// Admin-only mirror of the app's bundled assets, seeded by
  /// tool/seed_bundled_index.py. The app never reads this.
  static String bundledIndexCol(String flavorId) =>
      '$root/$flavorId/bundled_index';

  /// Sent push notification campaigns history.
  static String pushCampaignsCol(String flavorId) =>
      '$root/$flavorId/push_campaigns';

  /// Registered artwork categories (doc id = category id slug).
  static String categoriesCol(String flavorId) => '$root/$flavorId/categories';

  /// Daily schedule (doc id = yyyy-MM-dd).
  static String dailyScheduleCol(String flavorId) =>
      '$root/$flavorId/daily_schedule';

  /// Daily completions and activity telemetry (doc id = yyyy-MM-dd).
  static String dailyStatsCol(String flavorId) =>
      '$root/$flavorId/daily_stats';

  /// Remote artwork ids are prefixed so they can never collide with bundled
  /// ids (which also keeps the app's per-art SharedPreferences keys stable).
  static const String remoteArtIdPrefix = 'rmt_';

  /// Promoted apps for cross-promotion across all flavors.
  static const String promotedAppsCol = '$root/common/promoted_apps';
}

/// Fields on the flavor root doc.
class FlavorDocFields {
  FlavorDocFields._();

  /// Monotonic int bumped by every catalog mutation; the app refetches the
  /// catalog only when this exceeds its cached version.
  static const String catalogVersion = 'catalogVersion';

  /// Bumped only when `overrides` change (tags, sortOrder, premium, hidden),
  /// allowing clients to skip re-downloading heavy `artworks` grids.
  static const String overridesVersion = 'overridesVersion';

  /// Bumped only when `artworks` change, allowing clients to skip
  /// re-downloading `overrides` when only remote art changes.
  static const String artworksVersion = 'artworksVersion';

  static const String updatedAt = 'updatedAt';
  static const String updatedBy = 'updatedBy';
}
