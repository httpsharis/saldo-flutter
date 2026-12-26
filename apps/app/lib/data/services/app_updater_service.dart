/// Free in-app self-updater checking Vercel `version.json` and installing verified APKs on Android.
library;

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

import '../../core/config.dart';

/// Parsed release metadata fetched from `version.json`.
@immutable
class AppUpdateInfo {
  const AppUpdateInfo({
    required this.version,
    required this.buildNumber,
    required this.isNewer,
    this.downloadUri,
    this.sha256 = '',
    this.publishedAt = '',
  });

  final String version;
  final int buildNumber;
  final bool isNewer;
  final Uri? downloadUri;
  final String sha256;
  final String publishedAt;
}

/// Outcome of triggering an in-app update install.
enum UpdateInstallStatus { launched, needsPermission, fallbackOpened, failed }

@immutable
class UpdateInstallResult {
  const UpdateInstallResult(this.status, [this.message]);
  final UpdateInstallStatus status;
  final String? message;
}

/// Checks `version.json`, streams verified APKs over `saldo/updater` on Android,
/// and falls back cleanly to external URL launch on other platforms.
class AppUpdaterService {
  AppUpdaterService({
    this.httpClient,
    MethodChannel? channel,
    this.androidInAppOverride,
  }) : _channel = channel ?? const MethodChannel('saldo/updater');

  static const String manifestUrl = 'https://saldo-finance-iota.vercel.app/version.json';

  final http.Client? httpClient;
  final MethodChannel _channel;
  final bool? androidInAppOverride;

  bool get supportsInAppInstall =>
      androidInAppOverride ?? (!kIsWeb && defaultTargetPlatform == TargetPlatform.android);

  /// Fetches remote `version.json` and compares against the installed version/build.
  Future<AppUpdateInfo> checkForUpdate({
    String currentVersion = AppConfig.appVersion,
    int currentBuildNumber = AppConfig.appBuildNumber,
  }) async {
    final client = httpClient ?? http.Client();
    final ownsClient = httpClient == null;
    try {
      final res = await client.get(Uri.parse(manifestUrl));
      if (res.statusCode != 200) throw const FormatException('Update check unavailable.');
      final map = Map<String, Object?>.from(jsonDecode(res.body) as Map);
      final remoteVersion = map['version']?.toString().trim() ?? currentVersion;
      final remoteBuild = (map['buildNumber'] as num?)?.toInt() ?? 0;
      final rawUrl = (map['apkUrl'] ?? map['downloadUrl'] ?? map['url'])?.toString().trim() ?? '';
      final sha = map['sha256']?.toString().trim().toLowerCase() ?? '';
      final publishedAt = map['publishedAt']?.toString().trim() ?? '';
      final newer = isNewerVersion(remoteVersion, currentVersion) || remoteBuild > currentBuildNumber;
      return AppUpdateInfo(
        version: remoteVersion,
        buildNumber: remoteBuild,
        isNewer: newer,
        downloadUri: rawUrl.isEmpty ? null : Uri.parse(manifestUrl).resolve(rawUrl),
        sha256: sha,
        publishedAt: publishedAt,
      );
    } finally {
      if (ownsClient) client.close();
    }
  }

  /// Downloads & verifies the APK natively on Android (reporting 0..1 progress)
  /// and opens Android's native 1-tap package update dialog.
  Future<UpdateInstallResult> downloadAndInstall(
    AppUpdateInfo info, {
    void Function(double progress)? onProgress,
  }) async {
    final uri = info.downloadUri;
    if (uri == null) return const UpdateInstallResult(UpdateInstallStatus.failed, 'No download link available.');
    if (!supportsInAppInstall) {
      final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
      return opened
          ? const UpdateInstallResult(UpdateInstallStatus.fallbackOpened)
          : const UpdateInstallResult(UpdateInstallStatus.failed, 'Could not open download link.');
    }

    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onProgress' && onProgress != null) {
        final args = call.arguments as Map<Object?, Object?>?;
        final progress = (args?['progress'] as num?)?.toDouble() ?? -1.0;
        onProgress(progress);
      }
    });
    try {
      final outcome = await _channel.invokeMethod<String>('downloadAndInstall', <String, Object?>{
        'apkUrl': uri.toString(),
        'expectedSha256': info.sha256,
      });
      return _mapOutcome(outcome);
    } on PlatformException catch (e) {
      return UpdateInstallResult(UpdateInstallStatus.failed, e.message ?? 'Update download failed.');
    } on MissingPluginException {
      final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
      return opened
          ? const UpdateInstallResult(UpdateInstallStatus.fallbackOpened)
          : const UpdateInstallResult(UpdateInstallStatus.failed, 'In-app installer is unavailable.');
    } finally {
      _channel.setMethodCallHandler(null);
    }
  }

  /// Retries opening Android's installer for an already-downloaded verified APK
  /// after the user enables "Install unknown apps" permission.
  Future<UpdateInstallResult> installDownloaded(AppUpdateInfo info) async {
    if (!supportsInAppInstall) return const UpdateInstallResult(UpdateInstallStatus.failed, 'Android only.');
    try {
      final outcome = await _channel.invokeMethod<String>('installDownloaded', <String, Object?>{
        'expectedSha256': info.sha256,
      });
      return _mapOutcome(outcome);
    } on PlatformException catch (e) {
      return UpdateInstallResult(UpdateInstallStatus.failed, e.message ?? 'Could not open installer.');
    } on MissingPluginException {
      return const UpdateInstallResult(UpdateInstallStatus.failed, 'In-app installer is unavailable.');
    }
  }

  UpdateInstallResult _mapOutcome(String? outcome) => switch (outcome) {
        'launched' => const UpdateInstallResult(UpdateInstallStatus.launched),
        'needs_permission' => const UpdateInstallResult(
            UpdateInstallStatus.needsPermission,
            'Allow "Install unknown apps" for Saldo, then tap Install update.',
          ),
        _ => const UpdateInstallResult(UpdateInstallStatus.failed, 'Could not launch update installer.'),
      };

  static bool isNewerVersion(String remote, String current) {
    final r = remote.split('.').map((p) => int.tryParse(p) ?? 0).toList();
    final c = current.split('.').map((p) => int.tryParse(p) ?? 0).toList();
    for (var i = 0; i < (r.length > c.length ? r.length : c.length); i++) {
      final rv = i < r.length ? r[i] : 0;
      final cv = i < c.length ? c[i] : 0;
      if (rv != cv) return rv > cv;
    }
    return false;
  }
}
