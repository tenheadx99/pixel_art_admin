import 'package:flutter/material.dart';

/// Supported social and web platforms in the admin panel.
enum SocialPlatformPreset {
  instagram(
    id: 'instagram',
    displayName: 'Instagram',
    defaultTitle: 'Instagram Page',
    defaultSubtitle: 'Follow for new art & updates',
    defaultUrlHint: 'https://instagram.com/your_page',
    defaultIcon: 'instagram',
    defaultColor: Color(0xFFE1306C),
    iconData: Icons.camera_alt_rounded,
  ),
  facebook(
    id: 'facebook',
    displayName: 'Facebook',
    defaultTitle: 'Facebook Page',
    defaultSubtitle: 'Join our coloring community',
    defaultUrlHint: 'https://facebook.com/your_page',
    defaultIcon: 'facebook',
    defaultColor: Color(0xFF1877F2),
    iconData: Icons.facebook,
  ),
  youtube(
    id: 'youtube',
    displayName: 'YouTube',
    defaultTitle: 'YouTube Channel',
    defaultSubtitle: 'Watch coloring tutorials & timelapses',
    defaultUrlHint: 'https://youtube.com/@your_channel',
    defaultIcon: 'youtube',
    defaultColor: Color(0xFFFF0000),
    iconData: Icons.smart_display_rounded,
  ),
  discord(
    id: 'discord',
    displayName: 'Discord',
    defaultTitle: 'Discord Server',
    defaultSubtitle: 'Chat with colorists and creators',
    defaultUrlHint: 'https://discord.gg/your_invite',
    defaultIcon: 'discord',
    defaultColor: Color(0xFF5865F2),
    iconData: Icons.discord,
  ),
  x(
    id: 'x',
    displayName: 'X (Twitter)',
    defaultTitle: 'X (Twitter)',
    defaultSubtitle: 'Follow for news & announcements',
    defaultUrlHint: 'https://x.com/your_handle',
    defaultIcon: 'x',
    defaultColor: Color(0xFF1DA1F2),
    iconData: Icons.alternate_email_rounded,
  ),
  tiktok(
    id: 'tiktok',
    displayName: 'TikTok',
    defaultTitle: 'TikTok',
    defaultSubtitle: 'Fun coloring videos & trends',
    defaultUrlHint: 'https://tiktok.com/@your_handle',
    defaultIcon: 'tiktok',
    defaultColor: Color(0xFFFE2C55),
    iconData: Icons.tiktok,
  ),
  telegram(
    id: 'telegram',
    displayName: 'Telegram',
    defaultTitle: 'Telegram Channel',
    defaultSubtitle: 'Get instant art drop alerts',
    defaultUrlHint: 'https://t.me/your_channel',
    defaultIcon: 'telegram',
    defaultColor: Color(0xFF229ED9),
    iconData: Icons.telegram,
  ),
  reddit(
    id: 'reddit',
    displayName: 'Reddit',
    defaultTitle: 'Reddit Community',
    defaultSubtitle: 'Share your completed masterpieces',
    defaultUrlHint: 'https://reddit.com/r/your_community',
    defaultIcon: 'reddit',
    defaultColor: Color(0xFFFF4500),
    iconData: Icons.reddit,
  ),
  pinterest(
    id: 'pinterest',
    displayName: 'Pinterest',
    defaultTitle: 'Pinterest Boards',
    defaultSubtitle: 'Discover pixel inspirations',
    defaultUrlHint: 'https://pinterest.com/your_profile',
    defaultIcon: 'pinterest',
    defaultColor: Color(0xFFE60023),
    iconData: Icons.push_pin_rounded,
  ),
  threads(
    id: 'threads',
    displayName: 'Threads',
    defaultTitle: 'Threads',
    defaultSubtitle: 'Daily coloring chat',
    defaultUrlHint: 'https://threads.net/@your_handle',
    defaultIcon: 'threads',
    defaultColor: Color(0xFF111111),
    iconData: Icons.alternate_email_rounded,
  ),
  website(
    id: 'website',
    displayName: 'Website',
    defaultTitle: 'Official Website',
    defaultSubtitle: 'Visit our official home',
    defaultUrlHint: 'https://yourwebsite.com',
    defaultIcon: 'website',
    defaultColor: Color(0xFF00A8FF),
    iconData: Icons.language_rounded,
  ),
  custom(
    id: 'custom',
    displayName: 'Custom Web Page',
    defaultTitle: 'Visit Web Page',
    defaultSubtitle: 'Special link or campaign',
    defaultUrlHint: 'https://...',
    defaultIcon: 'link',
    defaultColor: Color(0xFF706FD3),
    iconData: Icons.link_rounded,
  );

  final String id;
  final String displayName;
  final String defaultTitle;
  final String defaultSubtitle;
  final String defaultUrlHint;
  final String defaultIcon;
  final Color defaultColor;
  final IconData iconData;

  const SocialPlatformPreset({
    required this.id,
    required this.displayName,
    required this.defaultTitle,
    required this.defaultSubtitle,
    required this.defaultUrlHint,
    required this.defaultIcon,
    required this.defaultColor,
    required this.iconData,
  });

  static SocialPlatformPreset fromString(String? key) {
    if (key == null) return SocialPlatformPreset.custom;
    final normalized = key.trim().toLowerCase();
    for (final p in SocialPlatformPreset.values) {
      if (p.id == normalized) return p;
    }
    if (normalized == 'twitter') return SocialPlatformPreset.x;
    if (normalized == 'web' || normalized == 'globe') return SocialPlatformPreset.website;
    return SocialPlatformPreset.custom;
  }
}

/// A single social link configured in Firestore for an app flavor.
class SocialLinkConfig {
  final String id;
  final String platform;
  final String title;
  final String? subtitle;
  final String url;
  final String? iconKey;
  final String? colorHex;
  final bool isEnabled;
  final int order;
  final String openMode;

  const SocialLinkConfig({
    required this.id,
    required this.platform,
    required this.title,
    this.subtitle,
    required this.url,
    this.iconKey,
    this.colorHex,
    this.isEnabled = true,
    this.order = 0,
    this.openMode = 'external',
  });

  SocialPlatformPreset get platformPreset =>
      SocialPlatformPreset.fromString(platform);

  bool get isInstagram => platformPreset == SocialPlatformPreset.instagram;

  IconData get resolvedIcon {
    final key = (iconKey ?? platform).toLowerCase().trim();
    switch (key) {
      case 'instagram':
        return Icons.camera_alt_rounded;
      case 'facebook':
        return Icons.facebook;
      case 'youtube':
        return Icons.smart_display_rounded;
      case 'discord':
        return Icons.discord;
      case 'x':
      case 'twitter':
        return Icons.alternate_email_rounded;
      case 'tiktok':
        return Icons.tiktok;
      case 'telegram':
        return Icons.telegram;
      case 'reddit':
        return Icons.reddit;
      case 'snapchat':
        return Icons.snapchat;
      case 'pinterest':
        return Icons.push_pin_rounded;
      case 'threads':
        return Icons.alternate_email_rounded;
      case 'website':
      case 'web':
      case 'globe':
        return Icons.language_rounded;
      case 'email':
      case 'mail':
        return Icons.email_outlined;
      case 'support':
        return Icons.support_agent_rounded;
      case 'community':
      case 'group':
        return Icons.groups_rounded;
      case 'star':
        return Icons.star_rounded;
      case 'heart':
        return Icons.favorite_rounded;
      case 'sparkles':
        return Icons.auto_awesome_rounded;
      default:
        return platformPreset.iconData;
    }
  }

  Color get resolvedColor {
    if (colorHex != null && colorHex!.trim().isNotEmpty) {
      final hex = colorHex!.trim().replaceAll('#', '');
      if (hex.length == 6) {
        final val = int.tryParse('FF$hex', radix: 16);
        if (val != null) return Color(val);
      } else if (hex.length == 8) {
        final val = int.tryParse(hex, radix: 16);
        if (val != null) return Color(val);
      }
    }
    return platformPreset.defaultColor;
  }

  factory SocialLinkConfig.fromMap(Map<String, dynamic> map, {String? defaultId}) {
    int parsedOrder = 0;
    final o = map['order'];
    if (o is num) {
      parsedOrder = o.toInt();
    } else if (o is String) {
      parsedOrder = int.tryParse(o) ?? 0;
    }

    bool parsedEnabled = true;
    final en = map['isEnabled'] ?? map['enabled'] ?? map['active'];
    if (en is bool) {
      parsedEnabled = en;
    } else if (en is String) {
      parsedEnabled = en.toLowerCase() != 'false';
    }

    return SocialLinkConfig(
      id: (map['id'] as String?) ?? defaultId ?? DateTime.now().millisecondsSinceEpoch.toString(),
      platform: (map['platform'] as String?)?.trim() ?? 'custom',
      title: (map['title'] as String?)?.trim() ?? '',
      subtitle: (map['subtitle'] as String?)?.trim(),
      url: (map['url'] as String?)?.trim() ?? '',
      iconKey: (map['iconKey'] as String?)?.trim(),
      colorHex: (map['colorHex'] as String?)?.trim(),
      isEnabled: parsedEnabled,
      order: parsedOrder,
      openMode: (map['openMode'] as String?)?.trim() ?? 'external',
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'platform': platform,
      'title': title,
      if (subtitle != null && subtitle!.isNotEmpty) 'subtitle': subtitle,
      'url': url,
      if (iconKey != null && iconKey!.isNotEmpty) 'iconKey': iconKey,
      if (colorHex != null && colorHex!.isNotEmpty) 'colorHex': colorHex,
      'isEnabled': isEnabled,
      'order': order,
      'openMode': openMode,
    };
  }

  SocialLinkConfig copyWith({
    String? id,
    String? platform,
    String? title,
    String? subtitle,
    String? url,
    String? iconKey,
    String? colorHex,
    bool? isEnabled,
    int? order,
    String? openMode,
  }) {
    return SocialLinkConfig(
      id: id ?? this.id,
      platform: platform ?? this.platform,
      title: title ?? this.title,
      subtitle: subtitle ?? this.subtitle,
      url: url ?? this.url,
      iconKey: iconKey ?? this.iconKey,
      colorHex: colorHex ?? this.colorHex,
      isEnabled: isEnabled ?? this.isEnabled,
      order: order ?? this.order,
      openMode: openMode ?? this.openMode,
    );
  }
}

/// The complete social links document stored at `pixel_art/{flavor}/config/social_links`.
class SocialLinksConfig {
  final bool isEnabled;
  final String sectionTitle;
  final List<SocialLinkConfig> links;

  const SocialLinksConfig({
    this.isEnabled = true,
    this.sectionTitle = 'COMMUNITY & SOCIAL',
    this.links = const [],
  });

  factory SocialLinksConfig.fromMap(Map<String, dynamic> map) {
    bool enabled = true;
    final en = map['isEnabled'] ?? map['enabled'];
    if (en is bool) {
      enabled = en;
    } else if (en is String) {
      enabled = en.toLowerCase() != 'false';
    }

    final rawTitle = (map['sectionTitle'] as String?)?.trim();
    final title = (rawTitle != null && rawTitle.isNotEmpty)
        ? rawTitle
        : 'COMMUNITY & SOCIAL';

    final rawLinks = map['links'];
    final List<SocialLinkConfig> parsedLinks = [];
    if (rawLinks is List) {
      for (int i = 0; i < rawLinks.length; i++) {
        final item = rawLinks[i];
        if (item is Map<String, dynamic>) {
          parsedLinks.add(SocialLinkConfig.fromMap(item, defaultId: 'link_$i'));
        } else if (item is Map) {
          parsedLinks.add(
            SocialLinkConfig.fromMap(Map<String, dynamic>.from(item), defaultId: 'link_$i'),
          );
        }
      }
    }

    return SocialLinksConfig(
      isEnabled: enabled,
      sectionTitle: title,
      links: parsedLinks,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'isEnabled': isEnabled,
      'sectionTitle': sectionTitle,
      'links': links.map((l) => l.toMap()).toList(),
    };
  }

  SocialLinksConfig copyWith({
    bool? isEnabled,
    String? sectionTitle,
    List<SocialLinkConfig>? links,
  }) {
    return SocialLinksConfig(
      isEnabled: isEnabled ?? this.isEnabled,
      sectionTitle: sectionTitle ?? this.sectionTitle,
      links: links ?? this.links,
    );
  }
}

