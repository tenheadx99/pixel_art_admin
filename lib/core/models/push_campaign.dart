import 'package:cloud_firestore/cloud_firestore.dart';

enum PushTargetType {
  flavorTopic,
  allFlavors,
  customTopic,
  deviceToken,
}

class PushCampaign {
  final String id;
  final String title;
  final String body;
  final String? imageUrl;
  final String targetType;
  final String target;
  final String flavorId;
  final String? action;
  final String? actionData;
  final Map<String, String> customData;
  final String status; // 'sent', 'failed', 'queued'
  final String? messageId;
  final String? error;
  final String? sentBy;
  final DateTime sentAt;

  const PushCampaign({
    required this.id,
    required this.title,
    required this.body,
    this.imageUrl,
    required this.targetType,
    required this.target,
    required this.flavorId,
    this.action,
    this.actionData,
    this.customData = const {},
    required this.status,
    this.messageId,
    this.error,
    this.sentBy,
    required this.sentAt,
  });

  Map<String, dynamic> toMap() {
    return {
      'title': title,
      'body': body,
      'imageUrl': imageUrl,
      'targetType': targetType,
      'target': target,
      'flavorId': flavorId,
      'action': action,
      'actionData': actionData,
      'customData': customData,
      'status': status,
      'messageId': messageId,
      'error': error,
      'sentBy': sentBy,
      'sentAt': Timestamp.fromDate(sentAt),
    };
  }

  factory PushCampaign.fromMap(String id, Map<String, dynamic> map) {
    DateTime parseDate(dynamic val) {
      if (val is Timestamp) return val.toDate();
      if (val is int) return DateTime.fromMillisecondsSinceEpoch(val);
      if (val is String) return DateTime.tryParse(val) ?? DateTime.now();
      return DateTime.now();
    }

    Map<String, String> parseCustomData(dynamic val) {
      if (val is Map) {
        return val.map((k, v) => MapEntry(k.toString(), v.toString()));
      }
      return const {};
    }

    return PushCampaign(
      id: id,
      title: (map['title'] as String?) ?? '',
      body: (map['body'] as String?) ?? '',
      imageUrl: map['imageUrl'] as String?,
      targetType: (map['targetType'] as String?) ?? 'topic',
      target: (map['target'] as String?) ?? '',
      flavorId: (map['flavorId'] as String?) ?? '',
      action: map['action'] as String?,
      actionData: map['actionData'] as String?,
      customData: parseCustomData(map['customData']),
      status: (map['status'] as String?) ?? 'sent',
      messageId: map['messageId'] as String?,
      error: map['error'] as String?,
      sentBy: map['sentBy'] as String?,
      sentAt: parseDate(map['sentAt']),
    );
  }
}
