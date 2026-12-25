import 'package:flutter_test/flutter_test.dart';
import 'package:saldo/data/services/local_prefs.dart';
import 'package:saldo/data/services/notification_service.dart';

void main() {
  test('formatReminderTime formats morning and evening cleanly', () {
    expect(formatReminderTime(0, 5), '12:05 AM');
    expect(formatReminderTime(9, 0), '9:00 AM');
    expect(formatReminderTime(12, 30), '12:30 PM');
    expect(formatReminderTime(21, 0), '9:00 PM');
  });

  test('NotificationService enforces compulsory enabled state and persists custom windows', () async {
    final prefs = LocalPrefs();
    final service = NotificationService(prefs: prefs);

    final initial = await service.loadSettings();
    expect(initial.enabled, isTrue);
    expect(initial.morningHour, 9);
    expect(initial.eveningHour, 21);

    const updated = ReminderSettings(
      enabled: false,
      morningHour: 8,
      morningMinute: 30,
      eveningHour: 22,
      eveningMinute: 15,
    );
    final applied = await service.saveAndApply(updated);
    expect(applied, isTrue);

    final reloaded = await service.loadSettings();
    expect(reloaded.enabled, isTrue);
    expect(reloaded.morningHour, 8);
    expect(reloaded.morningMinute, 30);
    expect(reloaded.eveningHour, 22);
    expect(reloaded.eveningMinute, 15);
  });
}
