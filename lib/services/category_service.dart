import 'package:cloud_firestore/cloud_firestore.dart';

import '../core/schema/category_item.dart';
import '../core/schema/firestore_paths.dart';
import 'catalog_service.dart';

/// Service responsible for managing artwork categories at
/// `pixel_art/{flavor}/categories/{categoryId}`, including ordering, renaming,
/// batch updates to artworks, and merging.
class CategoryService {
  final FirebaseFirestore _db;
  final CatalogService? _catalogService;

  CategoryService({
    FirebaseFirestore? firestore,
    CatalogService? catalogService,
  })  : _db = firestore ?? FirebaseFirestore.instance,
        _catalogService = catalogService;

  static const int _maxDocsPerBatch = 200;

  CollectionReference<Map<String, dynamic>> _col(String flavorId) =>
      _db.collection(FirestorePaths.categoriesCol(flavorId));

  /// Stream of registered categories for [flavorId] sorted by sortOrder, then name.
  Stream<List<CategoryItem>> watchCategories(String flavorId) {
    return _col(flavorId).snapshots().map((snap) {
      final items = snap.docs
          .map((d) => CategoryItem.fromMap(d.id, d.data()))
          .toList();
      items.sort((a, b) {
        final c = a.sortOrder.compareTo(b.sortOrder);
        return c != 0 ? c : a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });
      return items;
    });
  }

  /// Get current categories once.
  Future<List<CategoryItem>> getCategories(String flavorId) async {
    final snap = await _col(flavorId).get();
    final items = snap.docs
        .map((d) => CategoryItem.fromMap(d.id, d.data()))
        .toList();
    items.sort((a, b) {
      final c = a.sortOrder.compareTo(b.sortOrder);
      return c != 0 ? c : a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return items;
  }

  /// Create or update a single category.
  Future<void> saveCategory(String flavorId, CategoryItem category) async {
    final docRef = _col(flavorId).doc(category.id);
    final existing = await docRef.get();
    final now = DateTime.now();
    final data = category.copyWith(
      createdAt: existing.exists ? category.createdAt : (category.createdAt ?? now),
      updatedAt: now,
    ).toMap();

    await docRef.set(data, SetOptions(merge: true));
  }

  /// Update display ordering for a list of categories.
  Future<void> reorderCategories(
    String flavorId,
    List<CategoryItem> categories,
  ) async {
    final batch = _db.batch();
    for (int i = 0; i < categories.length; i++) {
      final cat = categories[i];
      final docRef = _col(flavorId).doc(cat.id);
      batch.update(docRef, {
        'sortOrder': i * 10,
        'updatedAt': DateTime.now().millisecondsSinceEpoch,
      });
    }
    await batch.commit();
  }

  /// Delete a category document.
  Future<void> deleteCategory(String flavorId, String categoryId) async {
    await _col(flavorId).doc(categoryId).delete();
  }

  /// Batch update: renames [oldName] to [newName] across:
  /// 1. Remote artworks in `artworksCol`
  /// 2. Overrides in `overridesCol`
  /// 3. Bundled index artworks needing a new override
  ///
  /// Then automatically bumps `catalogVersion` so live apps receive the update.
  /// Returns the total number of affected artwork documents.
  Future<int> renameCategoryInArtworks(
    String flavorId, {
    required String oldName,
    required String newName,
  }) async {
    final oldTrimmed = oldName.trim();
    final newTrimmed = newName.trim();
    if (oldTrimmed.isEmpty || newTrimmed.isEmpty || oldTrimmed == newTrimmed) {
      return 0;
    }

    final (bundledSnap, remoteSnap, overridesSnap) = await (
      _db.collection(FirestorePaths.bundledIndexCol(flavorId)).get(),
      _db.collection(FirestorePaths.artworksCol(flavorId)).get(),
      _db.collection(FirestorePaths.overridesCol(flavorId)).get(),
    ).wait;

    final overrides = <String, Map<String, dynamic>>{
      for (final d in overridesSnap.docs) d.id: Map<String, dynamic>.from(d.data()),
    };

    final writes = <void Function(WriteBatch)>[];

    // 1. Remote artworks
    for (final doc in remoteSnap.docs) {
      final cat = doc.data()['category'] as String?;
      if (cat == oldTrimmed) {
        writes.add((batch) {
          batch.update(doc.reference, {'category': newTrimmed});
        });
      }
    }

    // 2. Existing Overrides
    for (final doc in overridesSnap.docs) {
      final cat = doc.data()['category'] as String?;
      if (cat == oldTrimmed) {
        writes.add((batch) {
          batch.update(doc.reference, {'category': newTrimmed});
        });
      }
    }

    // 3. Bundled artworks whose base category is oldTrimmed and not overridden yet
    for (final doc in bundledSnap.docs) {
      final baseCat = doc.data()['category'] as String?;
      if (baseCat == oldTrimmed) {
        final existingOverride = overrides[doc.id];
        // If there's an override that doesn't specify category, or no override at all:
        if (existingOverride == null || existingOverride['category'] == null) {
          final overrideRef = _db.doc('${FirestorePaths.overridesCol(flavorId)}/${doc.id}');
          writes.add((batch) {
            batch.set(
              overrideRef,
              {'category': newTrimmed},
              SetOptions(merge: true),
            );
          });
        }
      }
    }

    if (writes.isEmpty) return 0;

    // Commit writes in safe batches of up to _maxDocsPerBatch
    for (int i = 0; i < writes.length; i += _maxDocsPerBatch) {
      final end = (i + _maxDocsPerBatch < writes.length) ? i + _maxDocsPerBatch : writes.length;
      final batch = _db.batch();
      for (int j = i; j < end; j++) {
        writes[j](batch);
      }
      // If this is the last chunk, bump catalogVersion
      if (end == writes.length) {
        batch.set(
          _db.doc(FirestorePaths.flavorDoc(flavorId)),
          {
            FlavorDocFields.catalogVersion: FieldValue.increment(1),
            FlavorDocFields.updatedAt: FieldValue.serverTimestamp(),
          },
          SetOptions(merge: true),
        );
      }
      await batch.commit();
    }

    _catalogService?.invalidateCache(flavorId);
    return writes.length;
  }

  /// Automatically seeds initial `CategoryItem` docs from distinct categories
  /// present in [entries] if the categories collection in Firestore is currently empty.
  Future<int> seedInitialCategoriesFromCatalog(
    String flavorId,
    List<CatalogEntry> entries,
  ) async {
    final existing = await getCategories(flavorId);
    if (existing.isNotEmpty) return 0;

    final distinctNames = <String>{};
    for (final entry in entries) {
      final cat = entry.category.trim();
      if (cat.isNotEmpty && cat.toLowerCase() != 'all') {
        distinctNames.add(cat);
      }
    }

    if (distinctNames.isEmpty) {
      distinctNames.add('General');
    }

    final sorted = distinctNames.toList()..sort();
    final batch = _db.batch();
    final now = DateTime.now();

    for (int i = 0; i < sorted.length; i++) {
      final name = sorted[i];
      final item = CategoryItem(
        id: CategoryItem.slugify(name),
        name: name,
        iconEmoji: CategoryItem.suggestEmoji(name),
        sortOrder: i * 10,
        isActive: true,
        createdAt: now,
        updatedAt: now,
      );
      final docRef = _col(flavorId).doc(item.id);
      batch.set(docRef, item.toMap());
    }

    await batch.commit();
    return sorted.length;
  }
}

