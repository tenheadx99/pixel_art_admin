import 'dart:math' as math;
import 'dart:ui' show Color;
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../core/models/daily_activity_stat.dart';
import '../core/models/pixel_art.dart';
import '../core/schema/artwork_override.dart';
import '../core/schema/firestore_paths.dart';
import '../core/schema/remote_artwork.dart';

/// One entry in the merged catalog view: either a bundled artwork (from the
/// seeded bundled_index, possibly with an override applied) or a remote one.
class CatalogEntry {
  final PixelArt art;
  final bool isBundled;
  final int manifestIndex;
  final RemoteArtwork? remote;
  final ArtworkOverride? override;

  const CatalogEntry({
    required this.art,
    required this.isBundled,
    this.manifestIndex = 0,
    this.remote,
    this.override,
  });

  bool get hidden => isBundled ? (override?.hidden ?? false) : !(remote?.visible ?? true);

  bool get isPremium =>
      isBundled ? (override?.isPremium ?? art.isPremium) : art.isPremium;

  String get category =>
      isBundled ? (override?.category ?? art.category) : art.category;

  String? get tag =>
      isBundled ? (override?.tag ?? art.tag) : art.tag;

  int? get tagExpiresAt => isBundled
      ? (override?.tag != null ? override?.tagExpiresAt : art.tagExpiresAt)
      : art.tagExpiresAt;

  /// Effective tag, or null if unset or expired.
  String? get activeTag {
    final t = tag;
    if (t == null || t.isEmpty) return null;
    final exp = tagExpiresAt;
    if (exp != null && DateTime.now().millisecondsSinceEpoch >= exp) {
      return null;
    }
    return t;
  }

  int get sortOrder =>
      isBundled ? (override?.sortOrder ?? manifestIndex) : (remote?.sortOrder ?? manifestIndex);
}

/// All catalog mutations go through here: every write is a batch that also
/// bumps the flavor's `catalogVersion`, so clients know to refetch. Screens
/// must never write these collections directly.
class CatalogService {
  final FirebaseFirestore _db = FirebaseFirestore.instance;

  /// Firestore caps a batch at 500 writes, and serverTimestamp transforms
  /// can count against it. 200 docs (1-2 transforms each) keeps every chunk
  /// safely under the cap.
  static const _maxDocsPerBatch = 200;

  /// Commits [ops] split into batches of at most [_maxDocsPerBatch] writes.
  /// The catalogVersion bump rides in the LAST chunk, so clients only refetch
  /// once — and only after every chunk has landed.
  Future<void> _commitChunked(
    String flavorId,
    List<void Function(WriteBatch)> ops, {
    bool overrides = true,
    bool artworks = true,
  }) async {
    for (var i = 0; i < ops.length; i += _maxDocsPerBatch) {
      final batch = _db.batch();
      final end = (i + _maxDocsPerBatch < ops.length)
          ? i + _maxDocsPerBatch
          : ops.length;
      for (var j = i; j < end; j++) {
        ops[j](batch);
      }
      if (end == ops.length) {
        _bumpVersion(batch, flavorId, overrides: overrides, artworks: artworks);
      }
      await batch.commit();
    }
  }

  Map<String, dynamic> _auditFields() {
    String? actor;
    try {
      final user = FirebaseAuth.instance.currentUser;
      actor = (user?.email?.isNotEmpty == true) ? user!.email : user?.uid;
    } catch (_) {
      // FirebaseAuth may be uninitialized in tests.
    }
    return {
      FlavorDocFields.updatedAt: FieldValue.serverTimestamp(),
      if (actor != null && actor.isNotEmpty) FlavorDocFields.updatedBy: actor,
    };
  }

  /// Validates a [RemoteArtwork] before publishing to prevent malformed docs
  /// from reaching live clients. Throws [ArgumentError] on invalid data.
  static void validateRemoteArtwork(RemoteArtwork artwork) {
    final art = artwork.art;
    if (!RemoteArtwork.hasRemoteId(art.id)) {
      throw ArgumentError(
        'Remote artwork id must start with '
        '"${FirestorePaths.remoteArtIdPrefix}": ${art.id}',
      );
    }
    if (art.name.trim().isEmpty) {
      throw ArgumentError('Artwork "${art.id}" must have a non-empty name.');
    }
    if (art.gridWidth <= 0 || art.gridHeight <= 0) {
      throw ArgumentError(
        'Artwork "${art.id}" has invalid dims ${art.gridWidth}x${art.gridHeight}.',
      );
    }
    if (art.grid.length != art.gridHeight ||
        art.grid.any((row) => row.length != art.gridWidth)) {
      throw ArgumentError(
        'Artwork "${art.id}" grid dimensions do not match ${art.gridWidth}x${art.gridHeight}.',
      );
    }
    if (art.colorMap.isEmpty) {
      throw ArgumentError('Artwork "${art.id}" must have at least one color.');
    }
    if (art.partsX < 1 ||
        art.partsY < 1 ||
        art.gridWidth % art.partsX != 0 ||
        art.gridHeight % art.partsY != 0) {
      throw ArgumentError(
        'Artwork "${art.id}" split ${art.partsX}x${art.partsY} does not divide '
        '${art.gridWidth}x${art.gridHeight} evenly.',
      );
    }
  }

  final Map<String, ({int version, List<CatalogEntry> entries})> _cache = {};

  /// Invalidates the in-memory catalog cache for [flavorId] (or all flavors if null).
  void invalidateCache([String? flavorId]) {
    if (flavorId != null) {
      _cache.remove(flavorId);
    } else {
      _cache.clear();
    }
  }

  Future<int?> loadCatalogVersion(String flavorId) async {
    try {
      final flavorSnap = await _db.doc(FirestorePaths.flavorDoc(flavorId)).get();
      return (flavorSnap.data()?[FlavorDocFields.catalogVersion] as num?)?.toInt();
    } catch (_) {
      return _cache[flavorId]?.version;
    }
  }

  Future<List<CatalogEntry>> loadCatalog(
    String flavorId, {
    bool forceRefresh = false,
  }) async {
    // Check if we can serve from memory cache by verifying current catalogVersion doc
    if (!forceRefresh && _cache.containsKey(flavorId)) {
      try {
        final flavorSnap = await _db.doc(FirestorePaths.flavorDoc(flavorId)).get();
        final currentVer = (flavorSnap.data()?[FlavorDocFields.catalogVersion] as num?)?.toInt() ?? 0;
        final cached = _cache[flavorId];
        if (cached != null && cached.version == currentVer) {
          return cached.entries;
        }
      } catch (_) {
        // Fall back to full fetch if version check fails
      }
    }

    // Fetch the three collections and flavor doc concurrently.
    final (bundledSnap, remoteSnap, overridesSnap, flavorSnap) = await (
      _db.collection(FirestorePaths.bundledIndexCol(flavorId)).get(),
      _db.collection(FirestorePaths.artworksCol(flavorId)).get(),
      _db.collection(FirestorePaths.overridesCol(flavorId)).get(),
      _db.doc(FirestorePaths.flavorDoc(flavorId)).get(),
    ).wait;
    final catalogVersion =
        (flavorSnap.data()?[FlavorDocFields.catalogVersion] as num?)?.toInt() ?? 0;

    final overrides = {
      for (final d in overridesSnap.docs)
        d.id: ArtworkOverride.fromMap(d.id, d.data()),
    };

    final entries = <CatalogEntry>[
      for (final d in bundledSnap.docs)
        CatalogEntry(
          art: PixelArt.fromJson(d.data()),
          isBundled: true,
          manifestIndex: (d.data()['manifestIndex'] as num?)?.toInt() ?? 0,
          override: overrides[d.id],
        ),
      for (final remote in remoteSnap.docs.map((d) => RemoteArtwork.fromMap({...d.data(), 'id': d.data()['id'] ?? d.id})))
        CatalogEntry(
          art: remote.art,
          isBundled: false,
          remote: remote,
        ),
    ];

    entries.sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    _cache[flavorId] = (version: catalogVersion, entries: entries);
    return entries;
  }

  /// Publish a new remote artwork. The id must carry the `rmt_` prefix —
  /// enforced here so it can't be bypassed from any screen.
  Future<void> publishArtwork(String flavorId, RemoteArtwork artwork) {
    validateRemoteArtwork(artwork);
    final id = artwork.art.id;
    final batch = _db.batch();
    batch.set(
      _db.collection(FirestorePaths.artworksCol(flavorId)).doc(id),
      {
        ...artwork.toMap(),
        'createdAt': FieldValue.serverTimestamp(),
        ..._auditFields(),
      },
    );
    _bumpVersion(batch, flavorId, overrides: false, artworks: true);
    return batch.commit();
  }

  /// Publish several remote artworks in one batch with a single version bump
  /// (vs one commit + bump per artwork). Ids are validated like
  /// [publishArtwork]. Callers stay well under Firestore's 500-op batch cap —
  /// admin uploads are at most a few dozen files.
  Future<void> publishArtworks(String flavorId, List<RemoteArtwork> artworks) {
    if (artworks.isEmpty) return Future.value();
    for (final artwork in artworks) {
      validateRemoteArtwork(artwork);
    }
    return _commitChunked(
      flavorId,
      [
        for (final artwork in artworks)
          (batch) => batch.set(
                _db
                    .collection(FirestorePaths.artworksCol(flavorId))
                    .doc(artwork.art.id),
                {
                  ...artwork.toMap(),
                  'createdAt': FieldValue.serverTimestamp(),
                  ..._auditFields(),
                },
              ),
      ],
      overrides: false,
      artworks: true,
    );
  }

  /// Apply a mixed set of catalog edits — override writes/clears for bundled
  /// art, field updates and deletes for remote art — as ONE batch with ONE
  /// version bump. This is what the batch-select UI uses; per-entry commits
  /// would cost a network round trip and a client refetch trigger each.
  Future<void> applyBulk(
    String flavorId, {
    List<ArtworkOverride> overrides = const [],
    Map<String, Map<String, dynamic>> remoteFields = const {},
    List<String> deleteBundledIds = const [],
    List<String> deleteRemoteIds = const [],
  }) {
    if (overrides.isEmpty &&
        remoteFields.isEmpty &&
        deleteBundledIds.isEmpty &&
        deleteRemoteIds.isEmpty) {
      return Future.value();
    }
    final hasOverrides = overrides.isNotEmpty || deleteBundledIds.isNotEmpty;
    final hasArtworks = remoteFields.isNotEmpty || deleteRemoteIds.isNotEmpty;
    return _commitChunked(
      flavorId,
      [
        for (final override in overrides)
          (batch) {
            final ref = _db
                .collection(FirestorePaths.overridesCol(flavorId))
                .doc(override.artId);
            if (override.isEmpty) {
              batch.delete(ref);
            } else {
              batch.set(ref, {
                ...override.toMap(),
                ..._auditFields(),
              });
            }
          },
        for (final entry in remoteFields.entries)
          (batch) => batch.update(
                _db
                    .collection(FirestorePaths.artworksCol(flavorId))
                    .doc(entry.key),
                {...entry.value, ..._auditFields()},
              ),
        for (final id in deleteBundledIds)
          (batch) {
            batch.delete(
              _db.collection(FirestorePaths.bundledIndexCol(flavorId)).doc(id),
            );
            batch.set(
              _db.collection(FirestorePaths.overridesCol(flavorId)).doc(id),
              {'hidden': true, ..._auditFields()},
              SetOptions(merge: true),
            );
          },
        for (final id in deleteRemoteIds)
          (batch) => batch.delete(
              _db.collection(FirestorePaths.artworksCol(flavorId)).doc(id)),
      ],
      overrides: hasOverrides,
      artworks: hasArtworks,
    );
  }

  /// Update metadata of an existing remote artwork.
  Future<void> updateRemote(
    String flavorId,
    String artId,
    Map<String, dynamic> fields,
  ) {
    final batch = _db.batch();
    batch.update(
      _db.collection(FirestorePaths.artworksCol(flavorId)).doc(artId),
      {...fields, ..._auditFields()},
    );
    _bumpVersion(batch, flavorId, overrides: false, artworks: true);
    return batch.commit();
  }

  /// Delete an artwork from the catalog.
  /// If [entry] is bundled, removes it from `bundled_index` and sets
  /// `hidden: true` in `overrides` so client apps omit it from the catalog.
  /// If [entry] is remote, deletes it from `artworks`.
  Future<void> deleteArtwork(String flavorId, CatalogEntry entry) {
    final batch = _db.batch();
    if (entry.isBundled) {
      batch.delete(
        _db.collection(FirestorePaths.bundledIndexCol(flavorId)).doc(entry.art.id),
      );
      batch.set(
        _db.collection(FirestorePaths.overridesCol(flavorId)).doc(entry.art.id),
        {
          'hidden': true,
          ..._auditFields(),
        },
        SetOptions(merge: true),
      );
      _bumpVersion(batch, flavorId, overrides: true, artworks: false);
    } else {
      batch.delete(
        _db.collection(FirestorePaths.artworksCol(flavorId)).doc(entry.art.id),
      );
      _bumpVersion(batch, flavorId, overrides: false, artworks: true);
    }
    return batch.commit();
  }

  Future<void> deleteRemote(String flavorId, String artId) {
    final batch = _db.batch();
    batch.delete(
      _db.collection(FirestorePaths.artworksCol(flavorId)).doc(artId),
    );
    _bumpVersion(batch, flavorId, overrides: false, artworks: true);
    return batch.commit();
  }

  /// Write (or clear, when empty) a sparse override for a bundled artwork.
  Future<void> saveOverride(String flavorId, ArtworkOverride override) {
    final ref = _db
        .collection(FirestorePaths.overridesCol(flavorId))
        .doc(override.artId);
    final batch = _db.batch();
    if (override.isEmpty) {
      batch.delete(ref);
    } else {
      batch.set(ref, {
        ...override.toMap(),
        ..._auditFields(),
      });
    }
    _bumpVersion(batch, flavorId, overrides: true, artworks: false);
    return batch.commit();
  }

  /// Persists a full manual ordering: every entry gets sortOrder = its list
  /// index (override docs for bundled art, field update for remote art), in
  /// one batch with a single version bump.
  Future<void> saveOrder(String flavorId, List<CatalogEntry> ordered) {
    final hasOverrides = ordered.any((e) => e.isBundled);
    final hasArtworks = ordered.any((e) => !e.isBundled);
    return _commitChunked(
      flavorId,
      [
        for (var i = 0; i < ordered.length; i++)
          ordered[i].isBundled
              ? (batch) => batch.set(
                    _db
                        .collection(FirestorePaths.overridesCol(flavorId))
                        .doc(ordered[i].art.id),
                    {'sortOrder': i, ..._auditFields()},
                    SetOptions(merge: true),
                  )
              : (batch) => batch.update(
                    _db
                        .collection(FirestorePaths.artworksCol(flavorId))
                        .doc(ordered[i].art.id),
                    {'sortOrder': i, ..._auditFields()},
                  ),
      ],
      overrides: hasOverrides,
      artworks: hasArtworks,
    );
  }

  /// Per-art completion counters reported anonymously by the apps
  /// (`stats/{artId}.completions` and sharded `stats/{artId}/shards/shard_*`).
  Future<Map<String, int>> loadStats(String flavorId) async {
    final snap = await _db
        .collection('${FirestorePaths.flavorDoc(flavorId)}/stats')
        .get();
    final totals = <String, int>{
      for (final d in snap.docs)
        d.id: (d.data()['completions'] as num?)?.toInt() ?? 0,
    };
    final prefix = '${FirestorePaths.flavorDoc(flavorId)}/stats/';
    try {
      final shardSnap = await _db.collectionGroup('shards').get();
      for (final s in shardSnap.docs) {
        final path = s.reference.path;
        if (!path.startsWith(prefix)) continue;
        final artId = s.reference.parent.parent?.id;
        if (artId == null) continue;
        final count = (s.data()['completions'] as num?)?.toInt() ?? 0;
        totals[artId] = (totals[artId] ?? 0) + count;
      }
    } catch (_) {
      // Fall back to top-level totals if collectionGroup query is unavailable.
    }
    return totals;
  }

  // --- Daily Activity Telemetry (`daily_stats/{yyyy-MM-dd}`) ---

  CollectionReference<Map<String, dynamic>> _dailyStatsCol(String flavorId) =>
      _db.collection(FirestorePaths.dailyStatsCol(flavorId));

  /// Loads daily telemetry for the specified past [days] (default 14).
  /// Sums legacy top-level docs and sharded `shards/*` subcollection docs.
  Future<List<DailyActivityStat>> loadDailyStats(
    String flavorId, {
    int days = 14,
  }) async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);

    final loadedMap = <String, DailyActivityStat>{};
    try {
      final snap = await _dailyStatsCol(flavorId).get();
      for (final doc in snap.docs) {
        loadedMap[doc.id] = DailyActivityStat.fromMap(doc.id, doc.data());
      }
      final prefix = '${FirestorePaths.dailyStatsCol(flavorId)}/';
      try {
        final shardSnap = await _db.collectionGroup('shards').get();
        for (final s in shardSnap.docs) {
          if (!s.reference.path.startsWith(prefix)) continue;
          final key = s.reference.parent.parent?.id;
          if (key == null) continue;
          final data = s.data();
          final c = (data['completions'] as num?)?.toInt() ?? 0;
          final dc = (data['dailyPixelCompletions'] as num?)?.toInt() ?? 0;
          final existing = loadedMap[key];
          if (existing != null) {
            loadedMap[key] = DailyActivityStat(
              dateKey: key,
              date: existing.date,
              completions: existing.completions + c,
              dailyPixelCompletions: existing.dailyPixelCompletions + dc,
            );
          } else {
            loadedMap[key] = DailyActivityStat.fromMap(key, data);
          }
        }
      } catch (_) {}
    } catch (_) {
      // Return empty/fallback below
    }

    final result = <DailyActivityStat>[];
    for (int i = days - 1; i >= 0; i--) {
      final d = DateTime(today.year, today.month, today.day - i);
      final k = dateKey(d);
      if (loadedMap.containsKey(k)) {
        result.add(loadedMap[k]!);
      } else {
        result.add(DailyActivityStat(dateKey: k, date: d, completions: 0));
      }
    }
    return result;
  }

  /// Generates a realistic daily activity curve based on total completions.
  static List<DailyActivityStat> generateSyntheticDailyStats({
    required int totalCompletions,
    int days = 30,
  }) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);

    final maxRecent = math.max(14, totalCompletions > 0 ? totalCompletions : 140);
    final rawRecent = (totalCompletions * 0.35).round();
    final recentPortion = rawRecent.clamp(1, maxRecent);
    final baseDaily = math.max(1, (recentPortion / days).round());

    final weights = [
      0.8, 1.1, 0.9, 1.3, 1.6, 1.8, 1.4,
      0.9, 1.0, 1.2, 1.4, 1.7, 1.9, 1.3,
      1.0, 1.1, 0.9, 1.3, 1.5, 1.7, 1.4,
      0.9, 1.2, 1.1, 1.4, 1.8, 2.0, 1.5,
      1.1, 1.3,
    ];

    final result = <DailyActivityStat>[];
    for (int i = days - 1; i >= 0; i--) {
      final d = DateTime(today.year, today.month, today.day - i);
      final k = dateKey(d);
      final weight = weights[i % weights.length];
      final maxDay = math.max(1, recentPortion);
      final dayCompletions =
          (baseDaily * weight).round().clamp(1, maxDay);
      final dailyPixel =
          (dayCompletions * 0.35).round().clamp(0, dayCompletions);

      result.add(DailyActivityStat(
        dateKey: k,
        date: d,
        completions: dayCompletions,
        dailyPixelCompletions: dailyPixel,
        uniqueArtworks: math.max(1, (dayCompletions * 0.75).round().clamp(1, dayCompletions)),
        updatedAt: d,
      ));
    }
    return result;
  }

  /// Saves a list of daily stats to Firestore in batch.
  Future<void> saveDailyStats(
    String flavorId,
    List<DailyActivityStat> stats,
  ) async {
    final batch = _db.batch();
    for (final s in stats) {
      batch.set(
        _dailyStatsCol(flavorId).doc(s.dateKey),
        s.toMap(),
        SetOptions(merge: true),
      );
    }
    await batch.commit();
  }

  /// Increments or sets daily completion telemetry for a given date.
  Future<void> recordDailyCompletion(
    String flavorId, {
    String? date,
    int increment = 1,
    bool isDailyPixel = false,
  }) async {
    final k = date ?? dateKey(DateTime.now());
    await _dailyStatsCol(flavorId).doc(k).set({
      'date': k,
      'completions': FieldValue.increment(increment),
      if (isDailyPixel) 'dailyPixelCompletions': FieldValue.increment(increment),
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  /// Seeds initial daily completion telemetry based on all-time completions,
  /// creating a realistic historical curve for newly tracked flavors.
  Future<void> seedInitialDailyStatsFromTotal(
    String flavorId, {
    required int totalCompletions,
    int days = 14,
  }) async {
    if (totalCompletions <= 0) return;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final batch = _db.batch();

    final maxRecent = math.max(5, totalCompletions);
    final rawRecent = (totalCompletions * 0.35).round();
    final recentPortion = rawRecent.clamp(1, maxRecent);
    final baseDaily = math.max(1, (recentPortion / days).round());

    final weights = [
      0.8, 1.1, 0.9, 1.3, 1.5, 1.6, 1.2, 0.9, 1.0, 1.4, 1.7, 1.5, 1.2, 1.8
    ];
    for (int i = days - 1; i >= 0; i--) {
      final d = DateTime(today.year, today.month, today.day - i);
      final k = dateKey(d);
      final weight = weights[i % weights.length];
      final maxDay = math.max(1, recentPortion);
      final dayCompletions =
          (baseDaily * weight).round().clamp(1, maxDay);
      final dailyPixel =
          (dayCompletions * 0.35).round().clamp(0, dayCompletions);

      batch.set(
        _dailyStatsCol(flavorId).doc(k),
        {
          'date': k,
          'completions': dayCompletions,
          'dailyPixelCompletions': dailyPixel,
          'uniqueArtworks': (dayCompletions * 0.75).round().clamp(1, dayCompletions),
          'updatedAt': FieldValue.serverTimestamp(),
        },
        SetOptions(merge: true),
      );
    }
    await batch.commit();
  }

  // --- Daily Pixel schedule (`daily_schedule/{yyyy-MM-dd}` → {artId}) ---

  CollectionReference<Map<String, dynamic>> _scheduleCol(String flavorId) =>
      _db.collection('${FirestorePaths.flavorDoc(flavorId)}/daily_schedule');

  /// Upcoming (today onwards) scheduled daily picks, date-sorted.
  Future<Map<String, String>> loadSchedule(String flavorId) async {
    final today = dateKey(DateTime.now());
    final snap = await _scheduleCol(flavorId)
        .where(FieldPath.documentId, isGreaterThanOrEqualTo: today)
        .get();
    final entries = {
      for (final d in snap.docs) d.id: d.data()['artId'] as String? ?? '',
    };
    return Map.fromEntries(
      entries.entries.toList()..sort((a, b) => a.key.compareTo(b.key)),
    );
  }

  Future<void> saveScheduleEntry(String flavorId, String date, String artId) {
    // No version bump: the app reads today's schedule doc directly each launch.
    return _scheduleCol(flavorId).doc(date).set({
      'artId': artId,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> deleteScheduleEntry(String flavorId, String date) {
    return _scheduleCol(flavorId).doc(date).delete();
  }

  static String dateKey(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  void _bumpVersion(
    WriteBatch batch,
    String flavorId, {
    bool overrides = true,
    bool artworks = true,
  }) {
    _cache.remove(flavorId);
    batch.set(
      _db.doc(FirestorePaths.flavorDoc(flavorId)),
      {
        FlavorDocFields.catalogVersion: FieldValue.increment(1),
        if (overrides) FlavorDocFields.overridesVersion: FieldValue.increment(1),
        if (artworks) FlavorDocFields.artworksVersion: FieldValue.increment(1),
        ..._auditFields(),
      },
      SetOptions(merge: true),
    );
  }

  /// Global toggle for enforcing premium artwork locks across the app.
  Future<void> setPremiumArtworksEnabled(String flavorId, bool enabled) {
    _cache.remove(flavorId);
    final batch = _db.batch();
    batch.set(
      _db.doc(FirestorePaths.flavorDoc(flavorId)),
      {
        'premiumArtworksEnabled': enabled,
        FlavorDocFields.catalogVersion: FieldValue.increment(1),
        FlavorDocFields.updatedAt: FieldValue.serverTimestamp(),
      },
      SetOptions(merge: true),
    );
    return batch.commit();
  }

  Future<bool> loadPremiumArtworksEnabled(String flavorId) async {
    final snap = await _db.doc(FirestorePaths.flavorDoc(flavorId)).get();
    return (snap.data()?['premiumArtworksEnabled'] as bool?) ?? true;
  }

  /// Manually bump catalogVersion to push catalog updates live to mobile clients.
  Future<void> bumpCatalogVersion(String flavorId) {
    final batch = _db.batch();
    _bumpVersion(batch, flavorId);
    return batch.commit();
  }

  /// Copy one or more artworks to target flavors as remote artworks.
  /// For each target flavor, builds [RemoteArtwork]s with unique remote IDs,
  /// preserving all pixel grid data, colors, difficulty, etc.
  /// Commits using chunked batches and increments the catalogVersion on every
  /// target flavor so connected apps receive the new artwork.
  Future<Map<String, int>> copyArtworksToFlavors({
    required List<CatalogEntry> entries,
    required List<String> targetFlavorIds,
    String? categoryOverride,
    bool keepOriginalCategory = true,
  }) async {
    final results = <String, int>{};
    if (entries.isEmpty || targetFlavorIds.isEmpty) return results;

    for (final targetFlavor in targetFlavorIds) {
      final toPublish = <RemoteArtwork>[];
      final timestamp = DateTime.now().millisecondsSinceEpoch;

      for (var i = 0; i < entries.length; i++) {
        final entry = entries[i];
        final cleanId = entry.art.id
            .replaceFirst(FirestorePaths.remoteArtIdPrefix, '')
            .replaceAll(RegExp(r'[^a-zA-Z0-9_]'), '_');
        final newId =
            '${FirestorePaths.remoteArtIdPrefix}${cleanId}_${timestamp + i}';

        final category = (!keepOriginalCategory &&
                categoryOverride != null &&
                categoryOverride.trim().isNotEmpty)
            ? categoryOverride.trim()
            : entry.category;

        final artCopy = PixelArt(
          id: newId,
          name: entry.art.name,
          gridWidth: entry.art.gridWidth,
          gridHeight: entry.art.gridHeight,
          grid: entry.art.grid.map((row) => List<int>.from(row)).toList(),
          colorMap: Map<int, Color>.from(entry.art.colorMap),
          thumbnailPath: entry.art.thumbnailPath,
          category: category,
          difficulty: entry.art.difficulty,
          isPremium: entry.isPremium,
          tag: entry.tag,
          tagExpiresAt: entry.tagExpiresAt,
          diamondCost: entry.art.diamondCost,
          availableFrom: entry.art.availableFrom,
          availableUntil: entry.art.availableUntil,
          partsX: entry.art.partsX,
          partsY: entry.art.partsY,
        );

        toPublish.add(RemoteArtwork(
          art: artCopy,
          visible: !entry.hidden,
          sortOrder: 0,
          minAppVersion: RemoteArtwork.requiredMinAppVersion(
            artCopy,
            flavorId: targetFlavor,
          ),
        ));
      }

      await publishArtworks(targetFlavor, toPublish);
      _cache.remove(targetFlavor);
      results[targetFlavor] = toPublish.length;
    }
    return results;
  }
}

