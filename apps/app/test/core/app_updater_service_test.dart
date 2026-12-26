import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:saldo/data/services/app_updater_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('checkForUpdate detects newer version or buildNumber and resolves apkUrl & sha256', () async {
    final client = MockClient((_) async => http.Response(
          jsonEncode({
            'version': '1.0.2',
            'buildNumber': 3,
            'apkUrl': '/downloads/saldo-arm64-v8a-release.apk',
            'sha256': 'ABCDEF1234',
            'publishedAt': '2026-12-26',
          }),
          200,
        ));
    final updater = AppUpdaterService(httpClient: client, androidInAppOverride: true);

    final newer = await updater.checkForUpdate(currentVersion: '1.0.1', currentBuildNumber: 2);
    expect(newer.isNewer, isTrue);
    expect(newer.version, '1.0.2');
    expect(newer.buildNumber, 3);
    expect(newer.sha256, 'abcdef1234');
    expect(newer.downloadUri.toString(), 'https://saldo-finance-iota.vercel.app/downloads/saldo-arm64-v8a-release.apk');

    final same = await updater.checkForUpdate(currentVersion: '1.0.2', currentBuildNumber: 3);
    expect(same.isNewer, isFalse);
  });

  test('downloadAndInstall streams progress, handles permission flow, and retries installDownloaded', () async {
    const channel = MethodChannel('saldo/updater_test');
    final recordedCalls = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      recordedCalls.add(call.method);
      if (call.method == 'downloadAndInstall') {
        expect(call.arguments, {'apkUrl': 'https://saldo-finance-iota.vercel.app/downloads/saldo-arm64-v8a-release.apk', 'expectedSha256': 'abc123'});
        // Simulate native progress callback during download.
        await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.handlePlatformMessage(
          channel.name,
          const StandardMethodCodec().encodeMethodCall(const MethodCall('onProgress', {'progress': 0.5})),
          (_) {},
        );
        return 'needs_permission';
      }
      if (call.method == 'installDownloaded') {
        return 'launched';
      }
      return null;
    });
    addTearDown(() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));

    final updater = AppUpdaterService(channel: channel, androidInAppOverride: true);
    final info = AppUpdateInfo(
      version: '1.0.2',
      buildNumber: 3,
      isNewer: true,
      downloadUri: Uri.parse('https://saldo-finance-iota.vercel.app/downloads/saldo-arm64-v8a-release.apk'),
      sha256: 'abc123',
    );

    final seenProgress = <double>[];
    final first = await updater.downloadAndInstall(info, onProgress: seenProgress.add);
    expect(first.status, UpdateInstallStatus.needsPermission);
    expect(seenProgress, [0.5]);

    final second = await updater.installDownloaded(info);
    expect(second.status, UpdateInstallStatus.launched);
    expect(recordedCalls, ['downloadAndInstall', 'installDownloaded']);
  });
}
