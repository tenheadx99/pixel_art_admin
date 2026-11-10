/// Additional engagement & growth features on the mobile home screen:
/// Top Hero Banner, Daily Spotlight Artwork, and Mystery Gift Box.
/// Persisted in Firestore root doc `pixel_art/{flavor}` under `homeEngagement`.
class HomeEngagementConfig {
  final bool heroBannerEnabled;
  final String heroBannerTitle;
  final String heroBannerSubtitle;
  final String heroBannerBadge;
  final String heroBannerGradient; // 'sunset', 'ocean', 'cyber', 'aurora'
  final String heroBannerTargetType; // 'category', 'shelf', 'artwork', 'shop'
  final String? heroBannerTargetId;

  final bool dailySpotlightEnabled;
  final String? dailySpotlightArtId;
  final String dailySpotlightTitle;

  final bool mysteryGiftBoxEnabled;
  final int mysteryGiftDiamonds;

  const HomeEngagementConfig({
    this.heroBannerEnabled = false,
    this.heroBannerTitle = 'Weekend Pixel Festival',
    this.heroBannerSubtitle = 'Exclusive new artworks & double XP active!',
    this.heroBannerBadge = 'FEATURED',
    this.heroBannerGradient = 'sunset',
    this.heroBannerTargetType = 'category',
    this.heroBannerTargetId,
    this.dailySpotlightEnabled = true,
    this.dailySpotlightArtId,
    this.dailySpotlightTitle = 'Artist of the Day Pick',
    this.mysteryGiftBoxEnabled = true,
    this.mysteryGiftDiamonds = 20,
  });

  HomeEngagementConfig copyWith({
    bool? heroBannerEnabled,
    String? heroBannerTitle,
    String? heroBannerSubtitle,
    String? heroBannerBadge,
    String? heroBannerGradient,
    String? heroBannerTargetType,
    String? heroBannerTargetId,
    bool? dailySpotlightEnabled,
    String? dailySpotlightArtId,
    String? dailySpotlightTitle,
    bool? mysteryGiftBoxEnabled,
    int? mysteryGiftDiamonds,
  }) {
    return HomeEngagementConfig(
      heroBannerEnabled: heroBannerEnabled ?? this.heroBannerEnabled,
      heroBannerTitle: heroBannerTitle ?? this.heroBannerTitle,
      heroBannerSubtitle: heroBannerSubtitle ?? this.heroBannerSubtitle,
      heroBannerBadge: heroBannerBadge ?? this.heroBannerBadge,
      heroBannerGradient: heroBannerGradient ?? this.heroBannerGradient,
      heroBannerTargetType: heroBannerTargetType ?? this.heroBannerTargetType,
      heroBannerTargetId: heroBannerTargetId ?? this.heroBannerTargetId,
      dailySpotlightEnabled:
          dailySpotlightEnabled ?? this.dailySpotlightEnabled,
      dailySpotlightArtId: dailySpotlightArtId ?? this.dailySpotlightArtId,
      dailySpotlightTitle: dailySpotlightTitle ?? this.dailySpotlightTitle,
      mysteryGiftBoxEnabled:
          mysteryGiftBoxEnabled ?? this.mysteryGiftBoxEnabled,
      mysteryGiftDiamonds: mysteryGiftDiamonds ?? this.mysteryGiftDiamonds,
    );
  }

  factory HomeEngagementConfig.fromMap(Map<String, dynamic> map) {
    return HomeEngagementConfig(
      heroBannerEnabled: map['heroBannerEnabled'] as bool? ?? false,
      heroBannerTitle: map['heroBannerTitle'] as String? ?? 'Weekend Pixel Festival',
      heroBannerSubtitle: map['heroBannerSubtitle'] as String? ?? 'Exclusive new artworks & double XP active!',
      heroBannerBadge: map['heroBannerBadge'] as String? ?? 'FEATURED',
      heroBannerGradient: map['heroBannerGradient'] as String? ?? 'sunset',
      heroBannerTargetType: map['heroBannerTargetType'] as String? ?? 'category',
      heroBannerTargetId: map['heroBannerTargetId'] as String?,
      dailySpotlightEnabled: map['dailySpotlightEnabled'] as bool? ?? true,
      dailySpotlightArtId: map['dailySpotlightArtId'] as String?,
      dailySpotlightTitle: map['dailySpotlightTitle'] as String? ?? 'Artist of the Day Pick',
      mysteryGiftBoxEnabled: map['mysteryGiftBoxEnabled'] as bool? ?? true,
      mysteryGiftDiamonds: (map['mysteryGiftDiamonds'] as num?)?.toInt() ?? 20,
    );
  }

  Map<String, dynamic> toMap() => {
        'heroBannerEnabled': heroBannerEnabled,
        'heroBannerTitle': heroBannerTitle,
        'heroBannerSubtitle': heroBannerSubtitle,
        'heroBannerBadge': heroBannerBadge,
        'heroBannerGradient': heroBannerGradient,
        'heroBannerTargetType': heroBannerTargetType,
        if (heroBannerTargetId != null) 'heroBannerTargetId': heroBannerTargetId,
        'dailySpotlightEnabled': dailySpotlightEnabled,
        if (dailySpotlightArtId != null)
          'dailySpotlightArtId': dailySpotlightArtId,
        'dailySpotlightTitle': dailySpotlightTitle,
        'mysteryGiftBoxEnabled': mysteryGiftBoxEnabled,
        'mysteryGiftDiamonds': mysteryGiftDiamonds,
      };
}

