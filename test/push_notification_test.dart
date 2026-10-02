import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:pixel_art_admin/core/models/push_campaign.dart';

void main() {
  group('PushCampaign Model', () {
    test('serializes and deserializes correctly', () {
      final now = DateTime(2026, 10, 2, 16, 0);
      final campaign = PushCampaign(
        id: 'camp_123',
        title: 'Your Daily Pixel is ready 🎨',
        body: 'Start your morning with a relaxing canvas.',
        imageUrl: 'https://example.com/art.png',
        targetType: 'topic',
        target: 'pixelart_original',
        flavorId: 'original',
        action: 'open_daily_art',
        actionData: null,
        customData: const {'category': 'animals', 'source': 'admin_push'},
        status: 'sent',
        messageId: 'projects/om108-5c015/messages/msg_999',
        error: null,
        sentBy: 'admin@tenhead.com',
        sentAt: now,
      );

      final map = campaign.toMap();
      expect(map['title'], 'Your Daily Pixel is ready 🎨');
      expect(map['target'], 'pixelart_original');
      expect(map['status'], 'sent');
      expect(map['customData'], {'category': 'animals', 'source': 'admin_push'});

      final fromMap = PushCampaign.fromMap('camp_123', map);
      expect(fromMap.id, 'camp_123');
      expect(fromMap.title, campaign.title);
      expect(fromMap.body, campaign.body);
      expect(fromMap.imageUrl, campaign.imageUrl);
      expect(fromMap.target, campaign.target);
      expect(fromMap.flavorId, campaign.flavorId);
      expect(fromMap.action, 'open_daily_art');
      expect(fromMap.customData['category'], 'animals');
      expect(fromMap.status, 'sent');
      expect(fromMap.messageId, 'projects/om108-5c015/messages/msg_999');
      expect(fromMap.sentBy, 'admin@tenhead.com');
      expect(fromMap.sentAt, now);
    });

    test('handles fallback when fields are missing', () {
      final emptyMap = <String, dynamic>{};
      final campaign = PushCampaign.fromMap('doc_1', emptyMap);

      expect(campaign.id, 'doc_1');
      expect(campaign.title, '');
      expect(campaign.body, '');
      expect(campaign.targetType, 'topic');
      expect(campaign.target, '');
      expect(campaign.status, 'sent');
      expect(campaign.customData, isEmpty);
      expect(campaign.messageId, isNull);
    });
  });

  group('Service Account JSON Validation', () {
    test('validates valid service account JSON structure', () {
      final validJson = jsonEncode({
        'type': 'service_account',
        'project_id': 'om108-5c015',
        'private_key_id': 'key123',
        'private_key': '-----BEGIN PRIVATE KEY-----\nMIIEvgIBADANBgkqhkiG9w0BAQEFAASCBKgwggSkAgEAAoIBAQC...\n-----END PRIVATE KEY-----\n',
        'client_email': 'firebase-adminsdk-xyz@om108-5c015.iam.gserviceaccount.com',
      });

      final decoded = jsonDecode(validJson) as Map<String, dynamic>;
      expect(decoded.containsKey('project_id'), isTrue);
      expect(decoded.containsKey('private_key'), isTrue);
      expect(decoded.containsKey('client_email'), isTrue);
      expect(decoded['project_id'], 'om108-5c015');
    });

    test('fails on missing critical keys', () {
      final invalidJson = jsonEncode({
        'type': 'service_account',
        'project_id': 'om108-5c015',
      });

      final decoded = jsonDecode(invalidJson) as Map<String, dynamic>;
      final hasAllKeys = decoded.containsKey('project_id') &&
          decoded.containsKey('private_key') &&
          decoded.containsKey('client_email');
      expect(hasAllKeys, isFalse);
    });
  });
}
