import 'dart:ui' show Color;

/// Flavor identity — must stay in sync with the app's
/// pixel_art_app/lib/config/flavor.dart. These ids are the Firestore flavor
/// doc ids and the `--dart-define=FLAVOR=` values.
class Flavor {
  final String id;
  final String displayName;
  final String androidAppId;
  final String? admobAppId;
  final bool gemStyle;
  final Color brandColor;

  const Flavor({
    required this.id,
    required this.displayName,
    required this.androidAppId,
    this.admobAppId,
    this.gemStyle = false,
    required this.brandColor,
  });

  /// Path to the flavor-specific launcher icon asset
  String get iconAssetPath => 'assets/icons/flavors/$id.png';
}

const List<Flavor> kFlavors = [
  Flavor(
    id: 'original',
    displayName: 'Pixely',
    androidAppId: 'com.tenhead.pixelyart',
    admobAppId: 'ca-app-pub-7469053965996793~6638258557',
    brandColor: Color(0xFF8A2BE2),
  ),
  Flavor(
    id: 'devotional',
    displayName: 'Divine Pixels',
    androidAppId: 'com.tenhead.divinepixels',
    admobAppId: 'ca-app-pub-7469053965996793~3225607674',
    brandColor: Color(0xFFFF6D00),
  ),
  Flavor(
    id: 'anime',
    displayName: 'Anime Pixels',
    androidAppId: 'com.tenhead.animepixels',
    admobAppId: 'ca-app-pub-7469053965996793~9417209994',
    brandColor: Color(0xFFFF4FA3),
  ),
  Flavor(
    id: 'pixelcalm',
    displayName: 'PixelCalm',
    androidAppId: 'com.tenhead.pixelcalm',
    admobAppId: 'ca-app-pub-9064606616675657~1632911716',
    brandColor: Color(0xFF7C9070),
  ),
  Flavor(
    id: 'diamond',
    displayName: 'Gem Art',
    androidAppId: 'com.tenhead.gemart',
    admobAppId: 'ca-app-pub-7469053965996793~7951340229',
    gemStyle: true,
    brandColor: Color(0xFF12C2E9),
  ),
  Flavor(
    id: 'bible',
    displayName: 'Bible Pixels',
    androidAppId: 'com.tenhead.bible',
    admobAppId: 'ca-app-pub-7469053965996793~1329082397',
    brandColor: Color(0xFF1A3FA8),
  ),
  Flavor(
    id: 'stitch',
    displayName: 'Cross Stitch',
    androidAppId: 'com.tenhead.craftcolor',
    admobAppId: 'ca-app-pub-7469053965996793~3461430873',
    brandColor: Color(0xFFC2185B),
  ),
  Flavor(
    id: 'bead',
    displayName: 'Bead Art',
    androidAppId: 'com.tenhead.beadart',
    admobAppId: 'ca-app-pub-7469053965996793~6638258557',
    brandColor: Color(0xFF00B4D8),
  ),
  Flavor(
    id: 'brick',
    displayName: 'Brick Art',
    androidAppId: 'com.tenhead.brickart',
    admobAppId: 'ca-app-pub-7469053965996793~6638258557',
    brandColor: Color(0xFFE53935),
  ),
  Flavor(
    id: 'knit',
    displayName: 'Knit Art',
    androidAppId: 'com.tenhead.knitart',
    admobAppId: 'ca-app-pub-7469053965996793~6638258557',
    brandColor: Color(0xFF00897B),
  ),
  Flavor(
    id: 'mosaic',
    displayName: 'Mosaic Art',
    androidAppId: 'com.tenhead.mosaicart',
    admobAppId: 'ca-app-pub-7469053965996793~6638258557',
    brandColor: Color(0xFF1E88E5),
  ),
  Flavor(
    id: 'glow',
    displayName: 'Glow Art',
    androidAppId: 'com.tenhead.glowart',
    admobAppId: 'ca-app-pub-7469053965996793~6638258557',
    brandColor: Color(0xFF8E24AA),
  ),
  Flavor(
    id: 'sticker',
    displayName: 'Sticker Art',
    androidAppId: 'com.tenhead.stickerart',
    admobAppId: 'ca-app-pub-7469053965996793~6638258557',
    brandColor: Color(0xFFFF5722),
  ),
  Flavor(
    id: 'quilt',
    displayName: 'Quilt Art',
    androidAppId: 'com.tenhead.quiltart',
    admobAppId: 'ca-app-pub-7469053965996793~6638258557',
    brandColor: Color(0xFF8D6E63),
  ),
  Flavor(
    id: 'voxel',
    displayName: 'Voxel Art',
    androidAppId: 'com.tenhead.voxelart',
    admobAppId: 'ca-app-pub-7469053965996793~6638258557',
    brandColor: Color(0xFF0288D1),
  ),
  Flavor(
    id: 'chroma_number',
    displayName: 'Chroma Number',
    androidAppId: 'com.tenhead.colorapp',
    admobAppId: 'ca-app-pub-3940256099942544~3347511713',
    brandColor: Color(0xFF6366F1),
  ),
];

Flavor flavorById(String id) => kFlavors.firstWhere(
      (f) => f.id == id,
      orElse: () => kFlavors.first,
    );

/// Remote Config key prefix. The original flavor predates the flavor system
/// and kept its `pixelyart` prefix; every other flavor uses its own name.
/// Mirrors `FlavorConfig.getFlavorKey` in the app.
String rcKeyPrefix(String flavorId) =>
    flavorId == 'original' ? 'pixelyart' : flavorId;
