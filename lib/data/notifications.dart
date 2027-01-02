import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../domain/finance.dart';
import '../domain/models.dart';

/// A dated alert the app wants to surface — either in-app through the
/// notifications center or via a native scheduled notification (when the
/// platform permits it). The pure-Dart function [computeScheduledAlerts]
/// builds these from the active portfolio so scheduling and UI listing
/// share one source of truth.
enum AlertKind {
  reminder,
  documentExpiry,
  scheduledContribution,
  staleValuation,
  childGraduation,
}

class ScheduledAlert {
  final String id;
  final String title;
  final String body;
  final DateTime fireAt;
  final AlertKind kind;
  const ScheduledAlert({
    required this.id,
    required this.title,
    required this.body,
    required this.fireAt,
    required this.kind,
  });

  /// A stable 31-bit integer id derived from the string id so the OS can
  /// de-duplicate reschedules without us having to persist the mapping.
  int get nativeId {
    var hash = 0;
    for (final code in id.codeUnits) {
      hash = ((hash << 5) - hash + code) & 0x7fffffff;
    }
    return hash;
  }
}

/// Canonical dismissal key shared between in-app NotificationCenter and
/// native scheduled notifications so dismissing an alert suppresses both.
String alertDismissalKey(
  String source,
  String sourceId,
  DateTime occurrence,
) =>
    '$source:$sourceId:${occurrence.toUtc().toIso8601String()}';

bool isAlertDismissed(
  Set<String> dismissed,
  String source,
  String sourceId,
  DateTime occurrence,
) {
  if (dismissed.contains(alertDismissalKey(source, sourceId, occurrence))) {
    return true;
  }
  // Backward-compatibility with legacy local-ISO & enum-name keys persisted
  // before canonical UTC unification.
  final legacySource = switch (source) {
    'document' => 'documentExpiry',
    'stale' => 'staleValuation',
    'schedule' => 'scheduledContribution',
    _ => source,
  };
  return dismissed.contains('$source:$sourceId:${occurrence.toIso8601String()}') ||
      dismissed
          .contains('$legacySource:$sourceId:${occurrence.toIso8601String()}') ||
      dismissed.contains(
          '$legacySource:$sourceId:${occurrence.toUtc().toIso8601String()}');
}

List<ScheduledAlert> computeScheduledAlerts(
    PortfolioState state, DateTime now,
    {Duration reminderLead = const Duration(days: 1),
    Duration documentLead = const Duration(days: 14),
    Duration staleAfter = const Duration(days: 365)}) {
  final out = <ScheduledAlert>[];
  final opts = state.notificationOptions;
  final dismissed = state.dismissedAlertKeys;

  bool isDismissed(String source, String sourceId, DateTime occurrence) =>
      isAlertDismissed(dismissed, source, sourceId, occurrence);

  if (opts.upcomingReminders) {
    for (final r in state.reminders.where((x) => !x.completed)) {
      if (isDismissed('reminder', r.id, r.dueAt)) continue;
      final fire = r.dueAt.subtract(reminderLead);
      if (fire.isAfter(now)) {
        out.add(ScheduledAlert(
          id: 'reminder-${r.id}',
          title: 'Reminder due soon',
          body: r.title,
          fireAt: fire,
          kind: AlertKind.reminder,
        ));
      }
    }
  }

  if (opts.expiringDocuments) {
    for (final d
        in state.documents.where((x) => !x.archived && x.expiresAt != null)) {
      if (isDismissed('document', d.id, d.expiresAt!)) continue;
      final fire = d.expiresAt!.subtract(documentLead);
      if (fire.isAfter(now)) {
        out.add(ScheduledAlert(
          id: 'document-${d.id}',
          title: 'Document renewal approaching',
          body: '${d.title} expires on ${_formatDay(d.expiresAt!)}',
          fireAt: fire,
          kind: AlertKind.documentExpiry,
        ));
      }
    }
  }

  for (final s
      in dueSchedules(state.scheduled, now.add(const Duration(days: 30)))) {
    if (isDismissed('schedule', s.id, s.nextFire)) continue;
    if (s.nextFire.isAfter(now)) {
      out.add(ScheduledAlert(
        id: 'schedule-${s.id}',
        title: 'Scheduled contribution due',
        body: '${s.name} · UGX ${_formatAmount(s.amountUgx)}',
        fireAt: s.nextFire,
        kind: AlertKind.scheduledContribution,
      ));
    }
  }

  if (opts.staleValuations) {
    for (final a in state.assets.where((x) => !x.archived)) {
      if (isDismissed('stale', a.id, a.valuedAt)) continue;
      final aging = now.difference(a.valuedAt);
      // Already-stale alerts report fireAt == now in the pure model;
      // LocalNotificationScheduler.syncWith clamps <= now to now + 1 min
      // before calling zonedSchedule.
      final fireAt = aging > staleAfter ? now : a.valuedAt.add(staleAfter);
      out.add(ScheduledAlert(
        id: 'stale-${a.id}',
        title: aging > staleAfter
            ? 'Valuation overdue'
            : 'Valuation getting stale',
        body: aging > staleAfter
            ? '${a.name} has not been revalued in over a year'
            : '${a.name} has not been revalued in a year',
        fireAt: fireAt,
        kind: AlertKind.staleValuation,
      ));
    }
  }

  // Child / minor sub-account age-limit graduation alerts
  for (final a in state.assets.where((x) => !x.archived)) {
    if (!a.isChildAccount || !a.isSubAccount) continue;
    final gradDate = a.graduationDate;
    if (gradDate == null) continue;
    if (isDismissed('graduation', a.id, gradDate)) continue;
    final due = a.isDueForGraduation(now);
    final approaching = a.isApproachingGraduation(now, 90);
    if (due || approaching) {
      out.add(ScheduledAlert(
        id: 'graduation-${a.id}',
        title: due
            ? 'Child sub-account ready to graduate'
            : 'Child account age limit approaching',
        body: due
            ? '${a.name} reached age ${a.effectiveGraduationAge} — promote to an independent account'
            : '${a.name} reaches age ${a.effectiveGraduationAge} on ${_formatDay(gradDate)}',
        fireAt: due ? now : gradDate.subtract(const Duration(days: 30)),
        kind: AlertKind.childGraduation,
      ));
    }
  }

  return out..sort((a, b) => a.fireAt.compareTo(b.fireAt));
}

String _formatDay(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
String _formatAmount(int ugx) {
  final buf = ugx.toString();
  final parts = <String>[];
  for (var i = buf.length; i > 0; i -= 3) {
    parts.add(buf.substring(i - 3 < 0 ? 0 : i - 3, i));
  }
  return parts.reversed.join(',');
}

/// Thin wrapper around `flutter_local_notifications`. All UI code depends on
/// this abstract contract so widget tests can use a no-op implementation.
abstract class NotificationScheduler {
  Future<void> initialize();
  Future<void> syncWith(List<ScheduledAlert> alerts);
  Future<List<int>> listPending();
  Future<void> cancelAll();
}

class NoopNotificationScheduler implements NotificationScheduler {
  final Set<int> _ids = <int>{};
  @override
  Future<void> initialize() async {}
  @override
  Future<void> cancelAll() async => _ids.clear();
  @override
  Future<List<int>> listPending() async => _ids.toList();
  @override
  Future<void> syncWith(List<ScheduledAlert> alerts) async {
    _ids
      ..clear()
      ..addAll(alerts.map((a) => a.nativeId));
  }
}

class LocalNotificationScheduler implements NotificationScheduler {
  LocalNotificationScheduler({
    FlutterLocalNotificationsPlugin? plugin,
    this.onNotificationTap,
  }) : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  final FlutterLocalNotificationsPlugin _plugin;
  final void Function(String? payload)? onNotificationTap;
  bool _initialized = false;

  /// Resolves a matching IANA timezone from the device's current UTC offset
  /// (preferring Africa/Kampala for EAT +03:00) so scheduled alerts fire in
  /// the user's actual local time rather than UTC.
  static void configureLocalTimezone() {
    tzdata.initializeTimeZones();
    final now = DateTime.now();
    final targetOffsetMs = now.timeZoneOffset.inMilliseconds;
    if (targetOffsetMs == const Duration(hours: 3).inMilliseconds) {
      try {
        tz.setLocalLocation(tz.getLocation('Africa/Kampala'));
        return;
      } catch (_) {}
    }
    for (final loc in tz.timeZoneDatabase.locations.values) {
      if (loc.currentTimeZone.offset == targetOffsetMs) {
        tz.setLocalLocation(loc);
        return;
      }
    }
    tz.setLocalLocation(tz.UTC);
  }

  @override
  Future<void> initialize() async {
    if (_initialized) return;
    configureLocalTimezone();
    const android = AndroidInitializationSettings('@mipmap/ic_launcher');
    const darwin = DarwinInitializationSettings(
        requestAlertPermission: true,
        requestBadgePermission: true,
        requestSoundPermission: false);
    await _plugin.initialize(
      const InitializationSettings(android: android, iOS: darwin),
      onDidReceiveNotificationResponse: (response) {
        onNotificationTap?.call(response.payload);
      },
    );
    try {
      await _plugin
          .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>()
          ?.requestNotificationsPermission();
    } catch (_) {
      // Older Android APIs or headless environments do not expose the prompt.
    }
    _initialized = true;
  }

  @override
  Future<void> cancelAll() async => _plugin.cancelAll();

  @override
  Future<List<int>> listPending() async {
    final pending = await _plugin.pendingNotificationRequests();
    return pending.map((p) => p.id).toList();
  }

  @override
  Future<void> syncWith(List<ScheduledAlert> alerts) async {
    if (!_initialized) await initialize();
    await _plugin.cancelAll();
    const details = NotificationDetails(
        android: AndroidNotificationDetails(
          'lonyogang_reminders',
          'LonyoGang reminders',
          channelDescription: 'Portfolio reminders, document renewals and schedules',
          importance: Importance.defaultImportance,
          priority: Priority.defaultPriority,
        ),
        iOS: DarwinNotificationDetails());
    final now = DateTime.now();
    // Next morning 09:00 local time prevents overdue stale-valuation alerts
    // from spamming 1 minute after every single portfolio edit.
    final nextMorning = DateTime(now.year, now.month, now.day + 1, 9, 0);
    for (final alert in alerts) {
      final fireAt = alert.fireAt.isAfter(now)
          ? alert.fireAt
          : (alert.kind == AlertKind.staleValuation
              ? nextMorning
              : now.add(const Duration(minutes: 1)));
      try {
        await _plugin.zonedSchedule(
          alert.nativeId,
          alert.title,
          alert.body,
          tz.TZDateTime.from(fireAt, tz.local),
          details,
          payload: alert.id,
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          uiLocalNotificationDateInterpretation:
              UILocalNotificationDateInterpretation.absoluteTime,
        );
      } catch (e) {
        debugPrint('Could not schedule ${alert.id}: $e');
      }
    }
  }
}
