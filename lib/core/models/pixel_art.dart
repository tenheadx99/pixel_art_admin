import 'dart:ui' show Color;

/// Mirror of the app's PixelArt model (pixel_art_app/lib/data/models/
/// pixel_art.dart). The JSON wire format is the shared contract between the
/// app's bundled assets, Firestore artwork docs and this admin panel —
/// keep [toJson]/[fromJson] byte-compatible with the app.
class PixelArt {
  final String id;
  final String name;
  final int gridWidth;
  final int gridHeight;
  final List<List<int>> grid;
  final Map<int, Color> colorMap;
  final String thumbnailPath;
  final String category;
  final int difficulty;
  final bool isPremium;
  final String? tag;
  final int? tagExpiresAt;
  final int? diamondCost;

  /// Effective tag, or null if unset or expired.
  String? get activeTag {
    if (tag == null || tag!.isEmpty) return null;
    if (tagExpiresAt != null &&
        DateTime.now().millisecondsSinceEpoch >= tagExpiresAt!) {
      return null;
    }
    return tag;
  }

  /// Effective unlock cost in diamonds (per-artwork admin value, defaulting to 100).
  int get unlockDiamondCost => (diamondCost != null && diamondCost! > 0)
      ? diamondCost!
      : 100;

  /// Optional availability window for admin-published seasonal/limited art
  /// (bundled artworks always have null = always available).
  final DateTime? availableFrom;
  final DateTime? availableUntil;

  /// Uniform split layout for large artworks (1x1 = not split). A split
  /// artwork is colored one tile at a time; grid dims must divide evenly.
  final int partsX;
  final int partsY;

  PixelArt({
    required this.id,
    required this.name,
    required this.gridWidth,
    required this.gridHeight,
    required this.grid,
    required this.colorMap,
    this.thumbnailPath = '',
    this.category = 'General',
    this.difficulty = 1,
    this.isPremium = false,
    this.tag,
    this.tagExpiresAt,
    this.diamondCost,
    this.availableFrom,
    this.availableUntil,
    this.partsX = 1,
    this.partsY = 1,
  });

  int get totalCells => gridWidth * gridHeight;

  bool get isSplit => partsX > 1 || partsY > 1;
  int get partCount => partsX * partsY;
  int get partWidth => gridWidth ~/ partsX;
  int get partHeight => gridHeight ~/ partsY;

  // Single lazy scan shared by both getters (two separate late finals would
  // each walk the whole grid).
  late final (int, Set<int>) _gridScan = _scanGrid();

  int get fillableCells => _gridScan.$1;
  Set<int> get usedNumbers => _gridScan.$2;

  int get colorCount => usedNumbers.length;

  (int, Set<int>) _scanGrid() {
    int count = 0;
    final numbers = <int>{};
    for (final row in grid) {
      for (final cell in row) {
        if (cell > 0) {
          count++;
          numbers.add(cell);
        }
      }
    }
    return (count, numbers);
  }

  Color? colorForNumber(int number) => colorMap[number];

  PixelArt copyWith({
    String? name,
    String? category,
    int? difficulty,
    bool? isPremium,
    String? tag,
    int? tagExpiresAt,
    bool clearTag = false,
    bool clearTagExpiresAt = false,
    int? diamondCost,
    DateTime? availableFrom,
    DateTime? availableUntil,
    int? partsX,
    int? partsY,
  }) {
    final nextTag = clearTag ? null : (tag ?? this.tag);
    final nextTagExpiresAt = clearTag || clearTagExpiresAt
        ? null
        : (tagExpiresAt ?? this.tagExpiresAt);
    return PixelArt(
      id: id,
      name: name ?? this.name,
      gridWidth: gridWidth,
      gridHeight: gridHeight,
      grid: grid,
      colorMap: colorMap,
      thumbnailPath: thumbnailPath,
      category: category ?? this.category,
      difficulty: difficulty ?? this.difficulty,
      isPremium: isPremium ?? this.isPremium,
      tag: nextTag,
      tagExpiresAt: nextTagExpiresAt,
      diamondCost: diamondCost ?? this.diamondCost,
      availableFrom: availableFrom ?? this.availableFrom,
      availableUntil: availableUntil ?? this.availableUntil,
      partsX: partsX ?? this.partsX,
      partsY: partsY ?? this.partsY,
    );
  }

  /// Copy with new grid/palette data, preserving every other field. Palette
  /// edits must go through this (not [copyWith], which deliberately can't
  /// touch grid data) so a fresh instance resets the lazy grid-scan cache.
  PixelArt copyWithGrid({
    List<List<int>>? grid,
    Map<int, Color>? colorMap,
  }) {
    return PixelArt(
      id: id,
      name: name,
      gridWidth: gridWidth,
      gridHeight: gridHeight,
      grid: grid ?? this.grid,
      colorMap: colorMap ?? this.colorMap,
      thumbnailPath: thumbnailPath,
      category: category,
      difficulty: difficulty,
      isPremium: isPremium,
      tag: tag,
      tagExpiresAt: tagExpiresAt,
      diamondCost: diamondCost,
      availableFrom: availableFrom,
      availableUntil: availableUntil,
      partsX: partsX,
      partsY: partsY,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'gridWidth': gridWidth,
      'gridHeight': gridHeight,
      'grid': grid.map((row) => row.join(',')).join(';'),
      'colorMap': colorMap.map((k, v) => MapEntry(k.toString(), v.toARGB32())),
      'category': category,
      'difficulty': difficulty,
      'isPremium': isPremium,
      if (tag != null && tag!.isNotEmpty) 'tag': tag,
      if (tag != null && tag!.isNotEmpty && tagExpiresAt != null)
        'tagExpiresAt': tagExpiresAt,
      if (diamondCost != null && diamondCost! > 0) 'diamondCost': diamondCost,
      if (availableFrom != null)
        'availableFrom': availableFrom!.toIso8601String(),
      if (availableUntil != null)
        'availableUntil': availableUntil!.toIso8601String(),
      if (partsX > 1 || partsY > 1) ...{'partsX': partsX, 'partsY': partsY},
    };
  }

  factory PixelArt.fromJson(Map<String, dynamic> json) {
    final width = (json['gridWidth'] as num).toInt();
    final height = (json['gridHeight'] as num).toInt();
    final gridStr = json['grid'] as String;
    final grid = _parseGridString(gridStr, width, height);

    final colorMapRaw = json['colorMap'] as Map<String, dynamic>;
    final colorMap = colorMapRaw.map(
      (k, v) => MapEntry(int.parse(k), Color(int.parse(v.toString()))),
    );

    final rawId = (json['id'] as String?)?.isNotEmpty == true
        ? json['id'] as String
        : (json['artId'] as String? ?? '');

    return PixelArt(
      id: rawId,
      name: json['name'] as String,
      gridWidth: width,
      gridHeight: height,
      grid: grid,
      colorMap: colorMap,
      category: json['category'] as String? ?? 'General',
      difficulty: (json['difficulty'] as num?)?.toInt() ?? 1,
      isPremium: json['isPremium'] as bool? ?? false,
      tag: json['tag'] as String?,
      tagExpiresAt: (json['tagExpiresAt'] as num?)?.toInt(),
      diamondCost: (json['diamondCost'] as num?)?.toInt(),
      availableFrom: DateTime.tryParse(json['availableFrom'] as String? ?? ''),
      availableUntil: DateTime.tryParse(json['availableUntil'] as String? ?? ''),
      partsX: (json['partsX'] as num?)?.toInt() ?? 1,
      partsY: (json['partsY'] as num?)?.toInt() ?? 1,
    );
  }

  /// Fast zero-allocation parser for semicolon/comma-delimited grid strings.
  /// Scans character codes directly instead of creating millions of substring
  /// allocations during catalog parsing.
  static List<List<int>> _parseGridString(
    String str,
    int width,
    int height,
  ) {
    if (str.isEmpty || width <= 0 || height <= 0) {
      throw FormatException('Invalid dimensions or empty grid: ${width}x$height');
    }
    final grid = List.generate(height, (_) => List<int>.filled(width, 0));
    var row = 0;
    var col = 0;
    var currentNum = 0;
    var hasNum = false;

    final len = str.length;
    for (var i = 0; i < len; i++) {
      final code = str.codeUnitAt(i);
      if (code >= 48 && code <= 57) {
        currentNum = currentNum * 10 + (code - 48);
        hasNum = true;
      } else if (code == 44) { // ','
        if (!hasNum) {
          throw const FormatException('Empty cell value in grid string');
        }
        if (row >= height || col >= width) {
          throw FormatException(
            'grid has extra cells beyond ${width}x$height',
          );
        }
        grid[row][col] = currentNum;
        col++;
        currentNum = 0;
        hasNum = false;
      } else if (code == 59) { // ';'
        if (!hasNum) {
          throw const FormatException('Empty cell value before semicolon');
        }
        if (row >= height || col >= width) {
          throw FormatException(
            'grid has extra cells beyond ${width}x$height',
          );
        }
        grid[row][col] = currentNum;
        if (col != width - 1) {
          throw FormatException(
            'Row $row has ${col + 1} columns but gridWidth is $width',
          );
        }
        row++;
        col = 0;
        currentNum = 0;
        hasNum = false;
      } else if (code == 32 || code == 10 || code == 13) {
        continue;
      } else {
        throw FormatException('Unexpected character code $code in grid string');
      }
    }

    if (hasNum) {
      if (row < height && col < width) {
        grid[row][col] = currentNum;
        col++;
      }
    }

    if (row != height - 1 || col != width) {
      throw FormatException(
        'grid is ${row + (col > 0 ? 1 : 0)} rows but gridWidth/gridHeight say ${width}x$height',
      );
    }

    return grid;
  }
}
