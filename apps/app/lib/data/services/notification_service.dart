/// Native Android local notification service for warm morning & evening reminders.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'local_prefs.dart';

/// Preference keys for daily expense reminder scheduling.
abstract final class NotificationPrefKeys {
  static const String enabled = 'reminders_enabled';
  static const String morningHour = 'reminders_morning_hour';
  static const String morningMinute = 'reminders_morning_minute';
  static const String eveningHour = 'reminders_evening_hour';
  static const String eveningMinute = 'reminders_evening_minute';
}

/// Snapshot of configured daily morning and evening reminder windows.
@immutable
class ReminderSettings {
  const ReminderSettings({
    this.enabled = true,
    this.morningHour = 9,
    this.morningMinute = 0,
    this.eveningHour = 21,
    this.eveningMinute = 0,
  });

  final bool enabled;
  final int morningHour;
  final int morningMinute;
  final int eveningHour;
  final int eveningMinute;

  ReminderSettings copyWith({
    bool? enabled,
    int? morningHour,
    int? morningMinute,
    int? eveningHour,
    int? eveningMinute,
  }) {
    return ReminderSettings(
      enabled: enabled ?? this.enabled,
      morningHour: morningHour ?? this.morningHour,
      morningMinute: morningMinute ?? this.morningMinute,
      eveningHour: eveningHour ?? this.eveningHour,
      eveningMinute: eveningMinute ?? this.eveningMinute,
    );
  }
}

/// Formats 24h hour/minute into clean 12-hour copy such as `9:00 AM`.
String formatReminderTime(int hour, int minute) {
  final period = hour >= 12 ? 'PM' : 'AM';
  final displayHour = switch (hour % 12) {
    0 => 12,
    final h => h,
  };
  final paddedMinute = minute.toString().padLeft(2, '0');
  return '$displayHour:$paddedMinute $period';
}

/// Bridges Flutter UI to Android `AlarmManager` & `NotificationManager`.
class NotificationService {
  NotificationService({
    LocalPrefs? prefs,
    MethodChannel? channel,
  })  : _prefs = prefs ?? LocalPrefs(),
        _channel = channel ?? const MethodChannel('saldo/notifications');

  final LocalPrefs _prefs;
  final MethodChannel _channel;

  Future<ReminderSettings> loadSettings() async {
    final mHourRaw = await _prefs.getString(NotificationPrefKeys.morningHour);
    final mMinRaw = await _prefs.getString(NotificationPrefKeys.morningMinute);
    final eHourRaw = await _prefs.getString(NotificationPrefKeys.eveningHour);
    final eMinRaw = await _prefs.getString(NotificationPrefKeys.eveningMinute);

    return ReminderSettings(
      enabled: true,
      morningHour: int.tryParse(mHourRaw ?? '') ?? 9,
      morningMinute: int.tryParse(mMinRaw ?? '') ?? 0,
      eveningHour: int.tryParse(eHourRaw ?? '') ?? 21,
      eveningMinute: int.tryParse(eMinRaw ?? '') ?? 0,
    );
  }

  /// Ensures compulsory daily check-in reminders are armed on app startup.
  Future<bool> ensureCompulsoryScheduled() async {
    final current = await loadSettings();
    return saveAndApply(current);
  }

  /// Requests Android notification permission (API 33+) and schedules
  /// compulsory daily morning and evening check-ins.
  Future<bool> saveAndApply(ReminderSettings settings) async {
    final forced = settings.copyWith(enabled: true);
    final granted = await requestPermission();
    await _prefs.setString(NotificationPrefKeys.enabled, 'true');
    await _prefs.setString(
      NotificationPrefKeys.morningHour,
      forced.morningHour.toString(),
    );
    await _prefs.setString(
      NotificationPrefKeys.morningMinute,
      forced.morningMinute.toString(),
    );
    await _prefs.setString(
      NotificationPrefKeys.eveningHour,
      forced.eveningHour.toString(),
    );
    await _prefs.setString(
      NotificationPrefKeys.eveningMinute,
      forced.eveningMinute.toString(),
    );

    if (!granted) return false;

    await _invokeSafe<bool>('scheduleDailyReminders', <String, Object?>{
      'morningHour': forced.morningHour,
      'morningMinute': forced.morningMinute,
      'eveningHour': forced.eveningHour,
      'eveningMinute': forced.eveningMinute,
    });
    return true;
  }

  Future<bool> requestPermission() async {
    final granted = await _invokeSafe<bool>('requestNotificationPermission');
    return granted ?? true;
  }

  Future<void> sendTestReminder({bool isEvening = false}) async {
    await requestPermission();
    await _invokeSafe<bool>('showTestReminder', <String, Object?>{
      'isEvening': isEvening,
    });
  }

  Future<T?> _invokeSafe<T>(String method, [Object? arguments]) async {
    try {
      return await _channel.invokeMethod<T>(method, arguments);
    } on MissingPluginException {
      return null;
    } on FlutterError {
      return null;
    } on AssertionError {
      return null;
    }
  }
}
