import 'package:cloud_firestore/cloud_firestore.dart';

import '../core/schema/festive_campaign.dart';
import '../core/schema/firestore_paths.dart';
import '../core/schema/home_engagement_config.dart';
import '../core/schema/shelf_config.dart';
import 'catalog_service.dart';

/// Service responsible for managing the Home Screen layout:
/// - Reordering, enabling/disabling, and creating horizontal shelves.
/// - Dynamic seasonal and festive dialog popups.
/// - Home engagement features (Hero banner, Daily spotlight, Mystery gifts).
/// Every save automatically bumps `catalogVersion` on `pixel_art/{flavor}`
/// so client apps update their home layout without needing an app update.
class HomeLayoutService {
  final FirebaseFirestore _db;
  final CatalogService? _catalogService;

  HomeLayoutService({
    FirebaseFirestore? firestore,
    CatalogService? catalogService,
  })  : _db = firestore ?? FirebaseFirestore.instance,
        _catalogService = catalogService;

  DocumentReference<Map<String, dynamic>> _flavorDoc(String flavorId) =>
      _db.doc(FirestorePaths.flavorDoc(flavorId));

  /// Load current configured shelves for [flavorId].
  /// Falls back to [ShelfConfig.defaultShelves] if not yet customized.
  Future<List<ShelfConfig>> loadShelves(String flavorId) async {
    try {
      final snap = await _flavorDoc(flavorId).get();
      final data = snap.data();
      if (data != null && data.containsKey('shelves')) {
        final raw = data['shelves'];
        if (raw is List) {
          final list = raw
              .whereType<Map>()
              .map((m) => ShelfConfig.fromMap(Map<String, dynamic>.from(m)))
              .toList();
          list.sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
          if (list.isNotEmpty) return list;
        }
      }
    } catch (_) {}
    return ShelfConfig.defaultShelves();
  }

  /// Load current festive/seasonal campaign.
  Future<FestiveCampaign> loadFestiveCampaign(String flavorId) async {
    try {
      final snap = await _flavorDoc(flavorId).get();
      final data = snap.data();
      if (data != null && data.containsKey('festiveCampaign')) {
        final raw = data['festiveCampaign'];
        if (raw is Map) {
          return FestiveCampaign.fromMap(Map<String, dynamic>.from(raw));
        }
      }
    } catch (_) {}
    return const FestiveCampaign();
  }

  /// Load home engagement configuration (hero banner, spotlight, gift box).
  Future<HomeEngagementConfig> loadHomeEngagement(String flavorId) async {
    try {
      final snap = await _flavorDoc(flavorId).get();
      final data = snap.data();
      if (data != null && data.containsKey('homeEngagement')) {
        final raw = data['homeEngagement'];
        if (raw is Map) {
          return HomeEngagementConfig.fromMap(Map<String, dynamic>.from(raw));
        }
      }
    } catch (_) {}
    return const HomeEngagementConfig();
  }

  /// Atomically save the full home layout: shelves, festive campaign, and engagement.
  /// Bumps `catalogVersion` so all mobile users get the updated home screen.
  Future<void> saveFullHomeLayout({
    required String flavorId,
    required List<ShelfConfig> shelves,
    required FestiveCampaign festiveCampaign,
    required HomeEngagementConfig engagement,
  }) async {
    final batch = _db.batch();
    final docRef = _flavorDoc(flavorId);

    // Ensure sortOrder is normalized
    final normalizedShelves = <Map<String, dynamic>>[];
    for (int i = 0; i < shelves.length; i++) {
      normalizedShelves.add(
        shelves[i].copyWith(sortOrder: i * 10).toMap(),
      );
    }

    batch.set(
      docRef,
      {
        'shelves': normalizedShelves,
        'festiveCampaign': festiveCampaign.toMap(),
        'homeEngagement': engagement.toMap(),
        FlavorDocFields.catalogVersion: FieldValue.increment(1),
        FlavorDocFields.updatedAt: FieldValue.serverTimestamp(),
      },
      SetOptions(merge: true),
    );

    await batch.commit();
    _catalogService?.bumpCatalogVersion(flavorId);
  }
}

