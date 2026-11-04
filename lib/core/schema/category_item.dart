/// Artwork category model representing a registered category in Firestore
/// at `pixel_art/{flavor}/categories/{categoryId}`.
class CategoryItem {
  final String id;
  final String name;
  final String iconEmoji;
  final int sortOrder;
  final bool isActive;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  const CategoryItem({
    required this.id,
    required this.name,
    this.iconEmoji = '🎨',
    this.sortOrder = 0,
    this.isActive = true,
    this.createdAt,
    this.updatedAt,
  });

  /// Derives a clean alphanumeric slug from a category name.
  /// E.g. "Food & Drinks" -> "food_and_drinks", "Animals" -> "animals".
  static String slugify(String name) {
    final trimmed = name.trim().toLowerCase();
    if (trimmed.isEmpty) return 'general';
    final replaced = trimmed
        .replaceAll('&', 'and')
        .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    return replaced.isEmpty ? 'general' : replaced;
  }

  /// Suggests a fitting emoji icon based on common category keywords,
  /// matching the visual heuristics used by the client app.
  static String suggestEmoji(String name) {
    final lower = name.toLowerCase().trim();
    if (lower == 'all') return '✨';
    if (lower.contains('animal') ||
        lower.contains('cat') ||
        lower.contains('dog') ||
        lower.contains('pet') ||
        lower.contains('wild') ||
        lower.contains('lion')) {
      return '🐾';
    }
    if (lower.contains('food') ||
        lower.contains('fruit') ||
        lower.contains('sweet') ||
        lower.contains('cake') ||
        lower.contains('candy') ||
        lower.contains('pizza') ||
        lower.contains('burger') ||
        lower.contains('drink')) {
      return '🍕';
    }
    if (lower.contains('mandala') ||
        lower.contains('pattern') ||
        lower.contains('geometric')) {
      return '🏵️';
    }
    if (lower.contains('nature') ||
        lower.contains('flower') ||
        lower.contains('garden') ||
        lower.contains('plant') ||
        lower.contains('tree')) {
      return '🌿';
    }
    if (lower.contains('bird')) return '🦜';
    if (lower.contains('fantasy') ||
        lower.contains('magic') ||
        lower.contains('monster') ||
        lower.contains('myth')) {
      return '🔮';
    }
    if (lower.contains('vehicle') ||
        lower.contains('car') ||
        lower.contains('transport') ||
        lower.contains('plane')) {
      return '🚗';
    }
    if (lower.contains('people') ||
        lower.contains('face') ||
        lower.contains('character') ||
        lower.contains('human')) {
      return '👤';
    }
    if (lower.contains('simple') ||
        lower.contains('easy') ||
        lower.contains('beginner')) {
      return '⭐';
    }
    if (lower.contains('ocean') ||
        lower.contains('sea') ||
        lower.contains('fish') ||
        lower.contains('underwater')) {
      return '🐠';
    }
    if (lower.contains('space') ||
        lower.contains('galaxy') ||
        lower.contains('star') ||
        lower.contains('scifi') ||
        lower.contains('sci-fi')) {
      return '🚀';
    }
    if (lower.contains('holiday') ||
        lower.contains('christmas') ||
        lower.contains('halloween') ||
        lower.contains('easter') ||
        lower.contains('party')) {
      return '🎉';
    }
    return '🎨';
  }

  factory CategoryItem.fromMap(String id, Map<String, dynamic> map) {
    DateTime? parseDate(dynamic v) {
      if (v == null) return null;
      if (v is DateTime) return v;
      if (v is int) return DateTime.fromMillisecondsSinceEpoch(v);
      if (v is String) return DateTime.tryParse(v);
      // Handles Firestore Timestamp dynamically without hard import dependency
      try {
        final toDate = (v as dynamic).toDate;
        if (toDate is Function) return toDate() as DateTime;
      } catch (_) {}
      return null;
    }

    final name = (map['name'] as String?)?.trim() ?? id;
    final emoji = (map['iconEmoji'] as String?)?.trim();

    return CategoryItem(
      id: id,
      name: name.isEmpty ? id : name,
      iconEmoji: (emoji != null && emoji.isNotEmpty) ? emoji : suggestEmoji(name),
      sortOrder: (map['sortOrder'] as num?)?.toInt() ?? 0,
      isActive: map['isActive'] as bool? ?? true,
      createdAt: parseDate(map['createdAt']),
      updatedAt: parseDate(map['updatedAt']),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'name': name,
      'iconEmoji': iconEmoji,
      'sortOrder': sortOrder,
      'isActive': isActive,
      if (createdAt != null) 'createdAt': createdAt!.millisecondsSinceEpoch,
      if (updatedAt != null) 'updatedAt': updatedAt!.millisecondsSinceEpoch,
    };
  }

  CategoryItem copyWith({
    String? id,
    String? name,
    String? iconEmoji,
    int? sortOrder,
    bool? isActive,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return CategoryItem(
      id: id ?? this.id,
      name: name ?? this.name,
      iconEmoji: iconEmoji ?? this.iconEmoji,
      sortOrder: sortOrder ?? this.sortOrder,
      isActive: isActive ?? this.isActive,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CategoryItem &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          name == other.name &&
          iconEmoji == other.iconEmoji &&
          sortOrder == other.sortOrder &&
          isActive == other.isActive;

  @override
  int get hashCode => Object.hash(id, name, iconEmoji, sortOrder, isActive);

  @override
  String toString() =>
      'CategoryItem(id: $id, name: $name, iconEmoji: $iconEmoji, sortOrder: $sortOrder, isActive: $isActive)';
}

