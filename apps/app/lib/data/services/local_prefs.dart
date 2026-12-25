/// Lightweight shared-preferences wrapper backed by the native Android channel
/// with an in-memory fallback for tests and non-Android hosts.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Preference keys used across Saldo authentication and session persistence.
abstract final class LocalPrefsKeys {
  static const String lastAuthMethod = 'last_auth_method';
  static const String accessToken = 'auth_access_token';
  static const String refreshToken = 'auth_refresh_token';
  static const String userEmail = 'auth_user_email';
  static const String userName = 'auth_user_name';
  static const String userId = 'auth_user_id';
  static const String offlineMode = 'auth_offline_mode';
  static const String ledgerSnapshotPrefix = 'ledger_snapshot_';
  static const String pendingSyncOpsPrefix = 'pending_sync_ops_';
}

/// Async key-value store over `MethodChannel('saldo/prefs')`.
class LocalPrefs {
  LocalPrefs({
    MethodChannel? channel,
    Map<String, String>? initialMemory,
  })  : _channel = channel ?? const MethodChannel('saldo/prefs'),
        _memory = Map<String, String>.from(initialMemory ?? const {});

  final MethodChannel _channel;
  final Map<String, String> _memory;

  /// Reads a string value for [key], returning `null` if unset.
  Future<String?> getString(String key) async {
    if (_memory.containsKey(key)) {
      return _memory[key];
    }
    try {
      final value = await _channel.invokeMethod<String>(
        'getString',
        <String, Object?>{'key': key},
      );
      if (value != null) {
        _memory[key] = value;
      }
      return value;
    } on MissingPluginException {
      return _memory[key];
    } on FlutterError {
      return _memory[key];
    } on AssertionError {
      return _memory[key];
    }
  }

  /// Stores [value] for [key].
  Future<void> setString(String key, String value) async {
    _memory[key] = value;
    try {
      await _channel.invokeMethod<void>(
        'setString',
        <String, Object?>{'key': key, 'value': value},
      );
    } on MissingPluginException {
      // In-memory fallback already updated for widget/unit tests.
    } on FlutterError {
      // Binding not initialized in pure unit test; keep in-memory fallback.
    } on AssertionError {
      // BinaryMessenger not initialized in pure unit test; keep in-memory fallback.
    }
  }

  /// Removes [key] from persistent and fallback storage.
  Future<void> remove(String key) async {
    _memory.remove(key);
    try {
      await _channel.invokeMethod<void>(
        'remove',
        <String, Object?>{'key': key},
      );
    } on MissingPluginException {
      // In-memory fallback already updated.
    } on FlutterError {
      // Binding not initialized in pure unit test; keep in-memory fallback.
    } on AssertionError {
      // BinaryMessenger not initialized in pure unit test; keep in-memory fallback.
    }
  }

  /// Clears active auth session keys while preserving [LocalPrefsKeys.lastAuthMethod].
  Future<void> clearSession() async {
    await remove(LocalPrefsKeys.accessToken);
    await remove(LocalPrefsKeys.refreshToken);
    await remove(LocalPrefsKeys.userEmail);
    await remove(LocalPrefsKeys.userName);
    await remove(LocalPrefsKeys.userId);
    await remove(LocalPrefsKeys.offlineMode);
  }
}
