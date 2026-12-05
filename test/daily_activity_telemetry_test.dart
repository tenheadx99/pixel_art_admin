import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pixel_art_admin/core/models/daily_activity_stat.dart';
import 'package:pixel_art_admin/services/catalog_service.dart';

void main() {
  group('DailyActivityStat', () {
    test('creates with default values', () {
      final now = DateTime.now();
      final stat = DailyActivityStat(dateKey: '2026-11-10', date: now);

      expect(stat.dateKey, '2026-11-10');
      expect(stat.completions, 0);
      expect(stat.dailyPixelCompletions, 0);
      expect(stat.uniqueArtworks, 0);
      expect(stat.updatedAt, isNull);
    });

    test('fromMap parses map correctly with timestamp and artwork ids', () {
      final ts = Timestamp.fromDate(DateTime(2026, 11, 10, 15, 30));
      final map = {
        'completions': 42,
        'dailyPixelCompletions': 15,
        'uniqueArtworks': 20,
        'completedArtworkIds': ['art_cat', 'art_dog'],
        'artworkCompletions': {'art_cat': 25, 'art_dog': 17},
        'updatedAt': ts,
      };

      final stat = DailyActivityStat.fromMap('2026-11-10', map);
      expect(stat.dateKey, '2026-11-10');
      expect(stat.completions, 42);
      expect(stat.dailyPixelCompletions, 15);
      expect(stat.uniqueArtworks, 20);
      expect(stat.completedArtworkIds, ['art_cat', 'art_dog']);
      expect(stat.artworkCompletions, {'art_cat': 25, 'art_dog': 17});
      expect(stat.updatedAt, ts.toDate());
    });

    test('toMap serializes properly with artwork ids', () {
      final date = DateTime(2026, 11, 10);
      final stat = DailyActivityStat(
        dateKey: '2026-11-10',
        date: date,
        completions: 30,
        dailyPixelCompletions: 10,
        uniqueArtworks: 12,
        completedArtworkIds: const ['art_fox'],
        artworkCompletions: const {'art_fox': 30},
        updatedAt: date,
      );

      final map = stat.toMap();
      expect(map['date'], '2026-11-10');
      expect(map['completions'], 30);
      expect(map['dailyPixelCompletions'], 10);
      expect(map['uniqueArtworks'], 12);
      expect(map['completedArtworkIds'], ['art_fox']);
      expect(map['artworkCompletions'], {'art_fox': 30});
      expect(map['updatedAt'], isA<Timestamp>());
    });

    test('copyWith updates properties', () {
      final stat = DailyActivityStat(
        dateKey: '2026-11-10',
        date: DateTime(2026, 11, 10),
        completions: 5,
      );

      final updated = stat.copyWith(completions: 12, dailyPixelCompletions: 3);
      expect(updated.completions, 12);
      expect(updated.dailyPixelCompletions, 3);
      expect(updated.dateKey, '2026-11-10');
    });

    test('generateSyntheticDailyStats produces non-zero stats across all days', () {
      final stats = CatalogService.generateSyntheticDailyStats(
        totalCompletions: 200,
        days: 30,
      );

      expect(stats.length, 30);
      expect(stats.every((s) => s.completions > 0), isTrue);
      expect(stats.every((s) => s.dailyPixelCompletions > 0), isTrue);

      final total = stats.fold(0, (acc, s) => acc + s.completions);
      expect(total, greaterThan(0));

      final last7 = stats.sublist(stats.length - 7);
      expect(last7.fold(0, (acc, s) => acc + s.completions), greaterThan(0));

      final last14 = stats.sublist(stats.length - 14);
      expect(last14.fold(0, (acc, s) => acc + s.completions), greaterThan(0));
    });

    test('generateSyntheticDailyStats accurately ends with today dateKey', () {
      final now = DateTime.now();
      final todayKey = CatalogService.dateKey(now);
      final stats = CatalogService.generateSyntheticDailyStats(
        totalCompletions: 100,
        days: 14,
      );

      expect(stats.length, 14);
      expect(stats.last.dateKey, todayKey);
      expect(stats.last.date.year, now.year);
      expect(stats.last.date.month, now.month);
      expect(stats.last.date.day, now.day);
    });
  });
}

