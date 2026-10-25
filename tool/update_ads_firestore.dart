import 'dart:convert';
import 'dart:io';
import 'package:googleapis_auth/auth_io.dart';
import 'package:http/http.dart' as http;

class FlavorAdIds {
  final String flavorId;
  final String bannerAdUnitId;
  final String interstitialAdUnitId;
  final String rewardedAdUnitId;
  final String rewardedInterstitialAdUnitId;
  final String nativeAdUnitId;
  final String appOpenAdUnitId;

  const FlavorAdIds({
    required this.flavorId,
    required this.bannerAdUnitId,
    required this.interstitialAdUnitId,
    required this.rewardedAdUnitId,
    required this.rewardedInterstitialAdUnitId,
    required this.nativeAdUnitId,
    required this.appOpenAdUnitId,
  });
}

const updates = [
  FlavorAdIds(
    flavorId: 'stitch',
    bannerAdUnitId: 'ca-app-pub-7469053965996793/7432465476',
    interstitialAdUnitId: 'ca-app-pub-7469053965996793/5561725467',
    rewardedInterstitialAdUnitId: 'ca-app-pub-7469053965996793/6119383808',
    rewardedAdUnitId: 'ca-app-pub-7469053965996793/1211416910',
    nativeAdUnitId: 'ca-app-pub-7469053965996793/7668269198',
    appOpenAdUnitId: 'ca-app-pub-7469053965996793/6337866499',
  ),
  FlavorAdIds(
    flavorId: 'diamond',
    bannerAdUnitId: 'ca-app-pub-7469053965996793/7042328094',
    interstitialAdUnitId: 'ca-app-pub-7469053965996793/1622480459',
    rewardedInterstitialAdUnitId: 'ca-app-pub-7469053965996793/5763151427',
    rewardedAdUnitId: 'ca-app-pub-7469053965996793/9309398789',
    nativeAdUnitId: 'ca-app-pub-7469053965996793/2398621486',
    appOpenAdUnitId: 'ca-app-pub-7469053965996793/1254814799',
  ),
  FlavorAdIds(
    flavorId: 'original',
    bannerAdUnitId: 'ca-app-pub-7469053965996793/5927812118',
    interstitialAdUnitId: 'ca-app-pub-7469053965996793/1102860845',
    rewardedInterstitialAdUnitId: 'ca-app-pub-7469053965996793/6759257064',
    rewardedAdUnitId: 'ca-app-pub-7469053965996793/4133093722',
    nativeAdUnitId: 'ca-app-pub-7469053965996793/4614730448',
    appOpenAdUnitId: 'ca-app-pub-7469053965996793/7585253572',
  ),
  FlavorAdIds(
    flavorId: 'anime',
    bannerAdUnitId: 'ca-app-pub-7469053965996793/9827528678',
    interstitialAdUnitId: 'ca-app-pub-7469053965996793/1862153607',
    rewardedInterstitialAdUnitId: 'ca-app-pub-7469053965996793/9292342051',
    rewardedAdUnitId: 'ca-app-pub-7469053965996793/2184753081',
    nativeAdUnitId: 'ca-app-pub-7469053965996793/5324167726',
    appOpenAdUnitId: 'ca-app-pub-7469053965996793/5888283667',
  ),
  FlavorAdIds(
    flavorId: 'bible',
    bannerAdUnitId: 'ca-app-pub-7469053965996793/3502538332',
    interstitialAdUnitId: 'ca-app-pub-7469053965996793/1649655754',
    rewardedInterstitialAdUnitId: 'ca-app-pub-7469053965996793/3484472449',
    rewardedAdUnitId: 'ca-app-pub-7469053965996793/9636701846',
    nativeAdUnitId: 'ca-app-pub-7469053965996793/2792091897',
    appOpenAdUnitId: 'ca-app-pub-7469053965996793/1757466962',
  ),
];

Future<void> main() async {
  final file = File('/home/rameshx99/Downloads/om108-5c015-firebase-adminsdk-fbsvc-d17fdb4254.json');
  if (!file.existsSync()) {
    print('Service account file not found!');
    return;
  }
  final creds = ServiceAccountCredentials.fromJson(file.readAsStringSync());
  final client = await clientViaServiceAccount(creds, [
    'https://www.googleapis.com/auth/datastore',
    'https://www.googleapis.com/auth/cloud-platform',
  ]);

  final nowIso = DateTime.now().toUtc().toIso8601String();

  for (final item in updates) {
    final fields = {
      'bannerAdUnitId': {'stringValue': item.bannerAdUnitId},
      'interstitialAdUnitId': {'stringValue': item.interstitialAdUnitId},
      'rewardedAdUnitId': {'stringValue': item.rewardedAdUnitId},
      'rewardedInterstitialAdUnitId': {'stringValue': item.rewardedInterstitialAdUnitId},
      'nativeAdUnitId': {'stringValue': item.nativeAdUnitId},
      'appOpenAdUnitId': {'stringValue': item.appOpenAdUnitId},
      'updatedAt': {'timestampValue': nowIso},
    };

    final maskParams = [
      'updateMask.fieldPaths=bannerAdUnitId',
      'updateMask.fieldPaths=interstitialAdUnitId',
      'updateMask.fieldPaths=rewardedAdUnitId',
      'updateMask.fieldPaths=rewardedInterstitialAdUnitId',
      'updateMask.fieldPaths=nativeAdUnitId',
      'updateMask.fieldPaths=appOpenAdUnitId',
      'updateMask.fieldPaths=updatedAt',
    ].join('&');

    final url = Uri.parse(
      'https://firestore.googleapis.com/v1/projects/om108-5c015/databases/(default)/documents/pixel_art/${item.flavorId}/config/ads?$maskParams',
    );

    final body = jsonEncode({'fields': fields});
    final resp = await client.patch(
      url,
      headers: {'Content-Type': 'application/json'},
      body: body,
    );

    print('Updated ${item.flavorId}: status ${resp.statusCode}');
    if (resp.statusCode != 200) {
      print('  Error: ${resp.body}');
    } else {
      print('  Success: ${resp.body}');
    }
  }

  client.close();
}
