import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:googleapis_auth/googleapis_auth.dart';
// ignore: implementation_imports
import 'package:googleapis_auth/src/service_account_client.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../core/models/push_campaign.dart';
import '../core/schema/firestore_paths.dart';

class PushNotificationService {
  static const String _prefKeyServiceAccount = 'fcm_service_account_json';
  static const List<String> _fcmScopes = [
    'https://www.googleapis.com/auth/firebase.messaging',
  ];

  final FirebaseFirestore _db = FirebaseFirestore.instance;
  AccessCredentials? _cachedCredentials;
  DateTime? _tokenExpiry;

  // ---------------------------------------------------------------------------
  // Credentials Management
  // ---------------------------------------------------------------------------

  Future<String?> getServiceAccountJson() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_prefKeyServiceAccount);
  }

  Future<Map<String, dynamic>?> getServiceAccountMap() async {
    final raw = await getServiceAccountJson();
    if (raw == null || raw.trim().isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) return decoded;
    } catch (_) {}
    return null;
  }

  Future<Map<String, dynamic>> getCredentialsInfo() async {
    final map = await getServiceAccountMap();
    if (map == null) {
      return {
        'hasCredentials': false,
        'projectId': null,
        'clientEmail': null,
      };
    }
    return {
      'hasCredentials': true,
      'projectId': map['project_id'] as String?,
      'clientEmail': map['client_email'] as String?,
    };
  }

  Future<void> saveServiceAccountJson(String jsonString) async {
    final trimmed = jsonString.trim();
    final decoded = jsonDecode(trimmed);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('JSON must be an object with service account fields');
    }
    if (!decoded.containsKey('project_id') ||
        !decoded.containsKey('private_key') ||
        !decoded.containsKey('client_email')) {
      throw const FormatException(
        'Missing required service account fields (project_id, client_email, private_key)',
      );
    }

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefKeyServiceAccount, trimmed);
    _cachedCredentials = null;
    _tokenExpiry = null;
  }

  Future<void> clearServiceAccount() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_prefKeyServiceAccount);
    _cachedCredentials = null;
    _tokenExpiry = null;
  }

  // ---------------------------------------------------------------------------
  // Token & Connection Testing
  // ---------------------------------------------------------------------------

  Future<String> _getAccessToken(Map<String, dynamic> saMap) async {
    final now = DateTime.now();
    if (_cachedCredentials != null &&
        _tokenExpiry != null &&
        _tokenExpiry!.isAfter(now.add(const Duration(minutes: 5)))) {
      return _cachedCredentials!.accessToken.data;
    }

    final credentials = ServiceAccountCredentials.fromJson(saMap);
    final client = http.Client();
    try {
      final access = await obtainAccessCredentialsViaServiceAccount(
        credentials,
        _fcmScopes,
        client,
      );
      _cachedCredentials = access;
      _tokenExpiry = access.accessToken.expiry;
      return access.accessToken.data;
    } finally {
      client.close();
    }
  }

  /// Verifies credentials by requesting an OAuth2 token.
  Future<Map<String, dynamic>> testConnection() async {
    final map = await getServiceAccountMap();
    if (map == null) {
      throw Exception('No Firebase Service Account credentials found. Please import your JSON key.');
    }
    final token = await _getAccessToken(map);
    return {
      'success': true,
      'projectId': map['project_id'],
      'clientEmail': map['client_email'],
      'tokenPrefix': token.substring(0, token.length > 10 ? 10 : token.length),
    };
  }

  // ---------------------------------------------------------------------------
  // FCM HTTP v1 Sending
  // ---------------------------------------------------------------------------

  Future<PushCampaign> sendNotification({
    required String flavorId,
    required String title,
    required String body,
    String? imageUrl,
    required PushTargetType targetType,
    required String target,
    String? action,
    String? actionData,
    Map<String, String> customData = const {},
    String? senderEmail,
    List<String> allFlavorIds = const [],
  }) async {
    final saMap = await getServiceAccountMap();
    if (saMap == null) {
      throw Exception(
        'Firebase Service Account is not configured. '
        'Please go to the Settings tab and add your Service Account JSON.',
      );
    }

    final projectId = saMap['project_id'] as String;
    final accessToken = await _getAccessToken(saMap);

    final cleanTitle = title.trim();
    final cleanBody = body.trim();
    final cleanImageUrl = (imageUrl != null && imageUrl.trim().isNotEmpty) ? imageUrl.trim() : null;

    // Determine target topics or token
    final List<String> topicsToSend = [];
    String? singleToken;

    switch (targetType) {
      case PushTargetType.flavorTopic:
        topicsToSend.add(target.trim().replaceFirst(RegExp(r'^/topics/'), ''));
        break;
      case PushTargetType.allFlavors:
        if (allFlavorIds.isNotEmpty) {
          for (final fid in allFlavorIds) {
            topicsToSend.add('pixelart_$fid');
          }
        } else {
          topicsToSend.add('pixelart_all');
        }
        break;
      case PushTargetType.customTopic:
        topicsToSend.add(target.trim().replaceFirst(RegExp(r'^/topics/'), ''));
        break;
      case PushTargetType.deviceToken:
        singleToken = target.trim();
        break;
    }

    final client = http.Client();
    final List<String> messageIds = [];
    String? lastError;
    bool anySuccess = false;

    try {
      final fcmEndpoint = Uri.parse('https://fcm.googleapis.com/v1/projects/$projectId/messages:send');

      // Shared data payload (values must all be strings)
      final dataPayload = <String, String>{
        'click_action': 'FLUTTER_NOTIFICATION_CLICK',
        'title': cleanTitle,
        'body': cleanBody,
        'flavor': flavorId,
        if (action != null && action.isNotEmpty) 'action': action,
        if (actionData != null && actionData.isNotEmpty) 'action_data': actionData,
        'image_url': ?cleanImageUrl,
        ...customData,
      };

      if (singleToken != null) {
        // Send to single device token
        final payload = _buildFcmPayload(
          token: singleToken,
          title: cleanTitle,
          body: cleanBody,
          imageUrl: cleanImageUrl,
          data: dataPayload,
        );

        final res = await client.post(
          fcmEndpoint,
          headers: {
            'Authorization': 'Bearer $accessToken',
            'Content-Type': 'application/json; UTF-8',
          },
          body: jsonEncode(payload),
        );

        if (res.statusCode >= 200 && res.statusCode < 300) {
          final resData = jsonDecode(res.body);
          messageIds.add(resData['name'] as String? ?? 'sent');
          anySuccess = true;
        } else {
          lastError = _extractError(res.body, res.statusCode);
        }
      } else {
        // Send to topic(s)
        for (final topic in topicsToSend) {
          final payload = _buildFcmPayload(
            topic: topic,
            title: cleanTitle,
            body: cleanBody,
            imageUrl: cleanImageUrl,
            data: dataPayload,
          );

          final res = await client.post(
            fcmEndpoint,
            headers: {
              'Authorization': 'Bearer $accessToken',
              'Content-Type': 'application/json; UTF-8',
            },
            body: jsonEncode(payload),
          );

          if (res.statusCode >= 200 && res.statusCode < 300) {
            final resData = jsonDecode(res.body);
            messageIds.add(resData['name'] as String? ?? 'sent');
            anySuccess = true;
          } else {
            lastError = _extractError(res.body, res.statusCode);
          }
        }
      }
    } catch (e) {
      lastError = e.toString();
    } finally {
      client.close();
    }

    final campaignStatus = anySuccess ? 'sent' : 'failed';
    final campaign = PushCampaign(
      id: '',
      title: cleanTitle,
      body: cleanBody,
      imageUrl: cleanImageUrl,
      targetType: targetType.name,
      target: target,
      flavorId: flavorId,
      action: action,
      actionData: actionData,
      customData: customData,
      status: campaignStatus,
      messageId: messageIds.isNotEmpty ? messageIds.join(', ') : null,
      error: lastError,
      sentBy: senderEmail,
      sentAt: DateTime.now(),
    );

    // Persist campaign record in Firestore
    try {
      final docRef = await _db
          .collection(FirestorePaths.pushCampaignsCol(flavorId))
          .add(campaign.toMap());
      return PushCampaign(
        id: docRef.id,
        title: campaign.title,
        body: campaign.body,
        imageUrl: campaign.imageUrl,
        targetType: campaign.targetType,
        target: campaign.target,
        flavorId: campaign.flavorId,
        action: campaign.action,
        actionData: campaign.actionData,
        customData: campaign.customData,
        status: campaign.status,
        messageId: campaign.messageId,
        error: campaign.error,
        sentBy: campaign.sentBy,
        sentAt: campaign.sentAt,
      );
    } catch (e) {
      if (kDebugMode) {
        print('Error saving push campaign to Firestore: $e');
      }
      return campaign;
    }
  }

  Map<String, dynamic> _buildFcmPayload({
    String? topic,
    String? token,
    required String title,
    required String body,
    String? imageUrl,
    required Map<String, String> data,
  }) {
    final message = <String, dynamic>{
      'topic': ?topic,
      'token': ?token,
      'notification': {
        'title': title,
        'body': body,
        'image': ?imageUrl,
      },
      'data': data,
      'android': {
        'priority': 'HIGH',
        'notification': {
          'channel_id': 'daily_reminders',
          'default_sound': true,
          'default_vibrate_timings': true,
          'image': ?imageUrl,
        },
      },
      'apns': {
        'payload': {
          'aps': {
            'sound': 'default',
            'badge': 1,
            'content-available': 1,
          },
        },
        if (imageUrl != null)
          'fcm_options': {
            'image': imageUrl,
          },
      },
    };

    return {'message': message};
  }

  String _extractError(String responseBody, int statusCode) {
    try {
      final decoded = jsonDecode(responseBody);
      if (decoded is Map && decoded.containsKey('error')) {
        final err = decoded['error'];
        if (err is Map && err.containsKey('message')) {
          return 'FCM $statusCode: ${err['message']}';
        }
      }
    } catch (_) {}
    return 'FCM error ($statusCode): $responseBody';
  }

  // ---------------------------------------------------------------------------
  // Firestore Campaign History
  // ---------------------------------------------------------------------------

  Stream<List<PushCampaign>> watchCampaigns(String flavorId) {
    return _db
        .collection(FirestorePaths.pushCampaignsCol(flavorId))
        .orderBy('sentAt', descending: true)
        .limit(60)
        .snapshots()
        .map((snap) => snap.docs
            .map((doc) => PushCampaign.fromMap(doc.id, doc.data()))
            .toList());
  }

  Future<void> deleteCampaign(String flavorId, String campaignId) async {
    await _db
        .collection(FirestorePaths.pushCampaignsCol(flavorId))
        .doc(campaignId)
        .delete();
  }
}
