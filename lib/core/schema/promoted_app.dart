class PromotedApp {
  final String id;
  final String title;
  final String tagline;
  final String packageName;
  final String? playStoreUrl;
  final String? appStoreUrl;
  final String iconUrl;
  final String? bannerUrl;
  final double rating;
  final String downloadCount;
  final String? badge; // 'HOT', 'NEW', 'FEATURED'
  final int sortOrder;
  final bool enabled;
  final List<String> targetFlavors;

  const PromotedApp({
    required this.id,
    required this.title,
    required this.tagline,
    required this.packageName,
    this.playStoreUrl,
    this.appStoreUrl,
    required this.iconUrl,
    this.bannerUrl,
    this.rating = 4.8,
    this.downloadCount = '100K+',
    this.badge,
    this.sortOrder = 0,
    this.enabled = true,
    this.targetFlavors = const ['all'],
  });

  factory PromotedApp.fromMap(String id, Map<String, dynamic> map) {
    double parsedRating = 4.8;
    final r = map['rating'];
    if (r is num) {
      parsedRating = r.toDouble();
    } else if (r is String) {
      parsedRating = double.tryParse(r) ?? 4.8;
    }

    int parsedSortOrder = 0;
    final so = map['sortOrder'];
    if (so is num) {
      parsedSortOrder = so.toInt();
    } else if (so is String) {
      parsedSortOrder = int.tryParse(so) ?? 0;
    }

    bool parsedEnabled = true;
    final en = map['enabled'];
    if (en is bool) {
      parsedEnabled = en;
    } else if (en is String) {
      parsedEnabled = en.toLowerCase() != 'false';
    }

    List<String> parsedTargets = const ['all'];
    final tf = map['targetFlavors'];
    if (tf is List) {
      parsedTargets = tf.map((e) => e.toString()).toList();
    } else if (tf is String) {
      parsedTargets = [tf];
    }

    return PromotedApp(
      id: id.isNotEmpty ? id : (map['id'] as String? ?? ''),
      title: map['title'] as String? ?? '',
      tagline: map['tagline'] as String? ?? '',
      packageName: map['packageName'] as String? ?? '',
      playStoreUrl: map['playStoreUrl'] as String?,
      appStoreUrl: map['appStoreUrl'] as String?,
      iconUrl: map['iconUrl'] as String? ?? '',
      bannerUrl: map['bannerUrl'] as String?,
      rating: parsedRating,
      downloadCount: map['downloadCount'] as String? ?? '50K+',
      badge: map['badge'] as String?,
      sortOrder: parsedSortOrder,
      enabled: parsedEnabled,
      targetFlavors: parsedTargets,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'title': title,
      'tagline': tagline,
      'packageName': packageName,
      if (playStoreUrl != null) 'playStoreUrl': playStoreUrl,
      if (appStoreUrl != null) 'appStoreUrl': appStoreUrl,
      'iconUrl': iconUrl,
      if (bannerUrl != null) 'bannerUrl': bannerUrl,
      'rating': rating,
      'downloadCount': downloadCount,
      if (badge != null && badge!.isNotEmpty) 'badge': badge,
      'sortOrder': sortOrder,
      'enabled': enabled,
      'targetFlavors': targetFlavors,
    };
  }

  PromotedApp copyWith({
    String? title,
    String? tagline,
    String? packageName,
    String? playStoreUrl,
    String? appStoreUrl,
    String? iconUrl,
    String? bannerUrl,
    double? rating,
    String? downloadCount,
    String? badge,
    int? sortOrder,
    bool? enabled,
    List<String>? targetFlavors,
  }) {
    return PromotedApp(
      id: id,
      title: title ?? this.title,
      tagline: tagline ?? this.tagline,
      packageName: packageName ?? this.packageName,
      playStoreUrl: playStoreUrl ?? this.playStoreUrl,
      appStoreUrl: appStoreUrl ?? this.appStoreUrl,
      iconUrl: iconUrl ?? this.iconUrl,
      bannerUrl: bannerUrl ?? this.bannerUrl,
      rating: rating ?? this.rating,
      downloadCount: downloadCount ?? this.downloadCount,
      badge: badge ?? this.badge,
      sortOrder: sortOrder ?? this.sortOrder,
      enabled: enabled ?? this.enabled,
      targetFlavors: targetFlavors ?? this.targetFlavors,
    );
  }
}
