/// Sparse metadata override for a BUNDLED artwork, stored at
/// `pixel_art/{flavor}/overrides/{bundledArtId}`. Only set fields apply;
/// grid data is never overridden.
class ArtworkOverride {
  final String artId;
  final bool? hidden;
  final bool? isPremium;
  final int? diamondCost;
  final String? category;
  final int? sortOrder;
  final String? tag;
  final int? tagExpiresAt;

  const ArtworkOverride({
    required this.artId,
    this.hidden,
    this.isPremium,
    this.diamondCost,
    this.category,
    this.sortOrder,
    this.tag,
    this.tagExpiresAt,
  });

  bool get isEmpty =>
      hidden == null &&
      isPremium == null &&
      diamondCost == null &&
      category == null &&
      sortOrder == null &&
      tag == null &&
      tagExpiresAt == null;

  factory ArtworkOverride.fromMap(String artId, Map<String, dynamic> map) {
    final cat = map['category'] as String?;
    return ArtworkOverride(
      artId: artId,
      hidden: map['hidden'] as bool?,
      isPremium: map['isPremium'] as bool?,
      diamondCost: (map['diamondCost'] as num?)?.toInt(),
      category: (cat == null || cat.isEmpty) ? null : cat,
      sortOrder: (map['sortOrder'] as num?)?.toInt(),
      tag: map['tag'] as String?,
      tagExpiresAt: (map['tagExpiresAt'] as num?)?.toInt(),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      if (hidden != null) 'hidden': hidden,
      if (isPremium != null) 'isPremium': isPremium,
      if (diamondCost != null) 'diamondCost': diamondCost,
      if (category != null) 'category': category,
      if (sortOrder != null) 'sortOrder': sortOrder,
      if (tag != null && tag!.isNotEmpty) 'tag': tag,
      if (tag != null && tag!.isNotEmpty && tagExpiresAt != null)
        'tagExpiresAt': tagExpiresAt,
    };
  }
}
