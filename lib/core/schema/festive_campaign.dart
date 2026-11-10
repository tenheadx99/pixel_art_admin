/// Configuration for a seasonal or festive dialog popup in the mobile app.
/// Persisted in Firestore root doc `pixel_art/{flavor}` under `festiveCampaign`.
class FestiveCampaign {
  final bool isEnabled;
  final String campaignId;
  final String title;
  final String emoji;
  final String message;
  final String themeGradient; // 'gold', 'crimson', 'purple', 'spring', 'cyber', 'sunset'
  final int rewardDiamonds;
  final String buttonLabel;
  final String targetType; // 'none', 'category', 'shelf', 'artwork'
  final String? targetId;
  final DateTime? startDate;
  final DateTime? endDate;

  const FestiveCampaign({
    this.isEnabled = false,
    this.campaignId = 'campaign_default',
    this.title = 'Special Festive Celebration!',
    this.emoji = '🎉',
    this.message = 'Join the celebration and unlock special artworks with free bonus diamonds!',
    this.themeGradient = 'gold',
    this.rewardDiamonds = 50,
    this.buttonLabel = 'Claim Bonus & Explore',
    this.targetType = 'none',
    this.targetId,
    this.startDate,
    this.endDate,
  });

  FestiveCampaign copyWith({
    bool? isEnabled,
    String? campaignId,
    String? title,
    String? emoji,
    String? message,
    String? themeGradient,
    int? rewardDiamonds,
    String? buttonLabel,
    String? targetType,
    String? targetId,
    DateTime? startDate,
    DateTime? endDate,
  }) {
    return FestiveCampaign(
      isEnabled: isEnabled ?? this.isEnabled,
      campaignId: campaignId ?? this.campaignId,
      title: title ?? this.title,
      emoji: emoji ?? this.emoji,
      message: message ?? this.message,
      themeGradient: themeGradient ?? this.themeGradient,
      rewardDiamonds: rewardDiamonds ?? this.rewardDiamonds,
      buttonLabel: buttonLabel ?? this.buttonLabel,
      targetType: targetType ?? this.targetType,
      targetId: targetId ?? this.targetId,
      startDate: startDate ?? this.startDate,
      endDate: endDate ?? this.endDate,
    );
  }

  factory FestiveCampaign.fromMap(Map<String, dynamic> map) {
    DateTime? parseDate(dynamic val) {
      if (val == null) return null;
      if (val is DateTime) return val;
      if (val is num) return DateTime.fromMillisecondsSinceEpoch(val.toInt());
      if (val is String) return DateTime.tryParse(val);
      return null;
    }

    return FestiveCampaign(
      isEnabled: map['isEnabled'] as bool? ?? false,
      campaignId: map['campaignId'] as String? ?? 'campaign_${DateTime.now().millisecondsSinceEpoch}',
      title: map['title'] as String? ?? 'Special Festive Celebration!',
      emoji: map['emoji'] as String? ?? '🎉',
      message: map['message'] as String? ?? '',
      themeGradient: map['themeGradient'] as String? ?? 'gold',
      rewardDiamonds: (map['rewardDiamonds'] as num?)?.toInt() ?? 50,
      buttonLabel: map['buttonLabel'] as String? ?? 'Claim Bonus & Explore',
      targetType: map['targetType'] as String? ?? 'none',
      targetId: map['targetId'] as String?,
      startDate: parseDate(map['startDate']),
      endDate: parseDate(map['endDate']),
    );
  }

  Map<String, dynamic> toMap() => {
        'isEnabled': isEnabled,
        'campaignId': campaignId,
        'title': title,
        'emoji': emoji,
        'message': message,
        'themeGradient': themeGradient,
        'rewardDiamonds': rewardDiamonds,
        'buttonLabel': buttonLabel,
        'targetType': targetType,
        if (targetId != null && targetId!.isNotEmpty) 'targetId': targetId,
        if (startDate != null) 'startDate': startDate!.millisecondsSinceEpoch,
        if (endDate != null) 'endDate': endDate!.millisecondsSinceEpoch,
      };

  bool get isActiveNow {
    if (!isEnabled) return false;
    final now = DateTime.now();
    if (startDate != null && now.isBefore(startDate!)) return false;
    if (endDate != null && now.isAfter(endDate!)) return false;
    return true;
  }
}

