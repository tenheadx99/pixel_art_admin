import 'package:cloud_firestore/cloud_firestore.dart';

/// Aggregated daily telemetry for completions and player activity.
/// Stored in Firestore at `pixel_art/{flavorId}/daily_stats/{yyyy-MM-dd}`.
class DailyActivityStat {
  final String dateKey;
  final DateTime date;
  final int completions;
  final int dailyPixelCompletions;
  final int uniqueArtworks;
  final List<String> completedArtworkIds;
  final Map<String, int> artworkCompletions;
  final DateTime? updatedAt;

  const DailyActivityStat({
    required this.dateKey,
    required this.date,
    this.completions = 0,
    this.dailyPixelCompletions = 0,
    this.uniqueArtworks = 0,
    this.completedArtworkIds = const [],
    this.artworkCompletions = const {},
    this.updatedAt,
  });

  factory DailyActivityStat.fromMap(String dateKey, Map<String, dynamic> map) {
    DateTime parsedDate;
    try {
      parsedDate = DateTime.parse(dateKey);
    } catch (_) {
      parsedDate = DateTime.now();
    }

    DateTime? updated;
    final rawUpdated = map['updatedAt'];
    if (rawUpdated is Timestamp) {
      updated = rawUpdated.toDate();
    } else if (rawUpdated is String) {
      updated = DateTime.tryParse(rawUpdated);
    }

    final rawArtIds = map['completedArtworkIds'] ?? map['artworks'];
    final List<String> artIds = [];
    if (rawArtIds is List) {
      artIds.addAll(rawArtIds.map((e) => e.toString()));
    }

    final rawArtCompletions = map['artworkCompletions'];
    final Map<String, int> artCompletions = {};
    if (rawArtCompletions is Map) {
      for (final e in rawArtCompletions.entries) {
        final val = e.value;
        if (val is num) {
          artCompletions[e.key.toString()] = val.toInt();
        }
      }
    }

    return DailyActivityStat(
      dateKey: dateKey,
      date: parsedDate,
      completions: (map['completions'] as num?)?.toInt() ?? 0,
      dailyPixelCompletions:
          (map['dailyPixelCompletions'] as num?)?.toInt() ?? 0,
      uniqueArtworks: (map['uniqueArtworks'] as num?)?.toInt() ??
          (map['artworks'] is num ? (map['artworks'] as num).toInt() : 0),
      completedArtworkIds: artIds,
      artworkCompletions: artCompletions,
      updatedAt: updated,
    );
  }

  Map<String, dynamic> toMap() => {
        'date': dateKey,
        'completions': completions,
        'dailyPixelCompletions': dailyPixelCompletions,
        'uniqueArtworks': uniqueArtworks,
        if (completedArtworkIds.isNotEmpty)
          'completedArtworkIds': completedArtworkIds,
        if (artworkCompletions.isNotEmpty)
          'artworkCompletions': artworkCompletions,
        if (updatedAt != null) 'updatedAt': Timestamp.fromDate(updatedAt!),
      };

  DailyActivityStat copyWith({
    int? completions,
    int? dailyPixelCompletions,
    int? uniqueArtworks,
    List<String>? completedArtworkIds,
    Map<String, int>? artworkCompletions,
    DateTime? updatedAt,
  }) {
    return DailyActivityStat(
      dateKey: dateKey,
      date: date,
      completions: completions ?? this.completions,
      dailyPixelCompletions:
          dailyPixelCompletions ?? this.dailyPixelCompletions,
      uniqueArtworks: uniqueArtworks ?? this.uniqueArtworks,
      completedArtworkIds: completedArtworkIds ?? this.completedArtworkIds,
      artworkCompletions: artworkCompletions ?? this.artworkCompletions,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}

