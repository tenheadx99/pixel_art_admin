/// Configuration for a horizontal artwork shelf.
/// Persisted in Firestore root doc `pixel_art/{flavor}` under the `shelves` key.
class ShelfConfig {
  final String id;
  final String title;
  final String emoji;
  final String type; // 'top10', 'seasonal', 'new', 'quick', 'category', 'custom'
  final String? subtitle;
  final String? category;
  final String? tag;
  final List<String>? artworkIds;
  final bool isEnabled;
  final int sortOrder;

  const ShelfConfig({
    required this.id,
    required this.title,
    this.emoji = '🎨',
    this.type = 'category',
    this.subtitle,
    this.category,
    this.tag,
    this.artworkIds,
    this.isEnabled = true,
    this.sortOrder = 0,
  });

  ShelfConfig copyWith({
    String? id,
    String? title,
    String? emoji,
    String? type,
    String? subtitle,
    String? category,
    String? tag,
    List<String>? artworkIds,
    bool? isEnabled,
    int? sortOrder,
  }) {
    return ShelfConfig(
      id: id ?? this.id,
      title: title ?? this.title,
      emoji: emoji ?? this.emoji,
      type: type ?? this.type,
      subtitle: subtitle ?? this.subtitle,
      category: category ?? this.category,
      tag: tag ?? this.tag,
      artworkIds: artworkIds ?? this.artworkIds,
      isEnabled: isEnabled ?? this.isEnabled,
      sortOrder: sortOrder ?? this.sortOrder,
    );
  }

  factory ShelfConfig.fromMap(Map<String, dynamic> map) {
    return ShelfConfig(
      id: map['id'] as String? ?? '',
      title: map['title'] as String? ?? 'Collection',
      emoji: map['emoji'] as String? ?? '🎨',
      type: map['type'] as String? ?? 'category',
      subtitle: map['subtitle'] as String?,
      category: map['category'] as String?,
      tag: map['tag'] as String?,
      artworkIds: (map['artworkIds'] as List<dynamic>?)
          ?.map((e) => e.toString())
          .toList(),
      isEnabled: map['isEnabled'] as bool? ?? true,
      sortOrder: (map['sortOrder'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'title': title,
        'emoji': emoji,
        'type': type,
        if (subtitle != null) 'subtitle': subtitle,
        if (category != null) 'category': category,
        if (tag != null) 'tag': tag,
        if (artworkIds != null) 'artworkIds': artworkIds,
        'isEnabled': isEnabled,
        'sortOrder': sortOrder,
      };

  /// Sensible default starter shelves matching the mobile catalog.
  static List<ShelfConfig> defaultShelves() => const [
        ShelfConfig(
          id: 'shelf_top10',
          title: 'Top 10 Must-Plays',
          emoji: '🔥',
          type: 'top10',
          subtitle: 'Most played and loved by pixel artists',
          sortOrder: 0,
        ),
        ShelfConfig(
          id: 'shelf_seasonal',
          title: 'Seasonal Highlights',
          emoji: '✨',
          type: 'seasonal',
          subtitle: 'Fresh celebration and festive picks',
          sortOrder: 10,
        ),
        ShelfConfig(
          id: 'shelf_new',
          title: 'New & Trending',
          emoji: '⚡',
          type: 'new',
          subtitle: 'Freshly arrived artworks',
          sortOrder: 20,
        ),
        ShelfConfig(
          id: 'shelf_quick',
          title: 'Quick & Easy',
          emoji: '☕',
          type: 'quick',
          subtitle: 'Complete in under 5 minutes',
          sortOrder: 30,
        ),
      ];
}

