import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import 'builtin_books.dart';

/// 每日背单词提醒。
///
/// 用系统通知在固定时间提醒，内容带上生词本剩余待背数量。
class ReminderService {
  ReminderService._();

  static final ReminderService instance = ReminderService._();

  static const String _kEnabled = 'reminder_enabled';
  static const String _kHour = 'reminder_hour';
  static const String _kMinute = 'reminder_minute';
  static const int _notifId = 1001;
  static const String _channelId = 'word_reminder';

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();

  bool enabled = false;
  int hour = 20;
  int minute = 0;
  bool _ready = false;

  String get timeLabel =>
      '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';

  Future<void> init() async {
    final sp = await SharedPreferences.getInstance();
    enabled = sp.getBool(_kEnabled) ?? false;
    hour = sp.getInt(_kHour) ?? 20;
    minute = sp.getInt(_kMinute) ?? 0;

    tzdata.initializeTimeZones();
    _setLocalZone();

    const android = AndroidInitializationSettings('@mipmap/ic_launcher');
    const ios = DarwinInitializationSettings();
    try {
      await _plugin.initialize(
        const InitializationSettings(android: android, iOS: ios),
      );
      _ready = true;
    } catch (_) {
      _ready = false;
    }

    if (enabled) {
      // 重装/重启后补登记一次
      await _reschedule();
    }
  }

  void _setLocalZone() {
    try {
      final offsetHours = DateTime.now().timeZoneOffset.inHours;
      final name = offsetHours >= 0 ? 'Etc/GMT-$offsetHours' : 'Etc/GMT+${-offsetHours}';
      tz.setLocalLocation(tz.getLocation(name));
    } catch (_) {
      try {
        tz.setLocalLocation(tz.getLocation('Asia/Shanghai'));
      } catch (_) {}
    }
  }

  /// 请求通知权限（Android 13+ 需要）
  Future<bool> requestPermission() async {
    if (!_ready) return false;
    final android = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    if (android == null) return true;
    final granted = await android.requestNotificationsPermission();
    return granted ?? true;
  }

  Future<void> setEnabled(bool value) async {
    enabled = value;
    final sp = await SharedPreferences.getInstance();
    await sp.setBool(_kEnabled, value);
    if (value) {
      await requestPermission();
      await _reschedule();
    } else {
      await _plugin.cancel(_notifId);
    }
  }

  Future<void> setTime(int h, int m) async {
    hour = h;
    minute = m;
    final sp = await SharedPreferences.getInstance();
    await sp.setInt(_kHour, h);
    await sp.setInt(_kMinute, m);
    if (enabled) await _reschedule();
  }

  Future<void> _reschedule() async {
    if (!_ready) return;
    await _plugin.cancel(_notifId);

    final remaining = BuiltinStore.instance.newCount;
    final body = remaining > 0
        ? '生词本还有 $remaining 个单词等你复习，点开看看吧'
        : '今天也来复习几个单词吧';

    final next = _nextInstanceOf(hour, minute);

    try {
      await _plugin.zonedSchedule(
        _notifId,
        '该背单词啦 📖',
        body,
        next,
        const NotificationDetails(
          android: AndroidNotificationDetails(
            _channelId,
            '背单词提醒',
            channelDescription: '每天固定时间提醒复习生词本',
            importance: Importance.high,
            priority: Priority.high,
          ),
          iOS: DarwinNotificationDetails(),
        ),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        matchDateTimeComponents: DateTimeComponents.time,
        payload: 'reminder',
      );
    } catch (_) {
      // 权限被拒或系统限制，静默忽略，设置页会显示状态
    }
  }

  tz.TZDateTime _nextInstanceOf(int h, int m) {
    final now = tz.TZDateTime.now(tz.local);
    var scheduled =
        tz.TZDateTime(tz.local, now.year, now.month, now.day, h, m);
    if (!scheduled.isAfter(now)) {
      scheduled = scheduled.add(const Duration(days: 1));
    }
    return scheduled;
  }

  /// 供设置页展示的权限状态
  Future<bool> canSchedule() async {
    if (!_ready) return false;
    final android = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    if (android == null) return true;
    final enabled = await android.areNotificationsEnabled();
    return enabled ?? true;
  }
}
