import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'builtin_books.dart';
import 'cache.dart';
import 'core.dart';
import 'local_repo.dart';
import 'notifications.dart';
import 'settings.dart';

/// 备份文件的格式版本
const int kBackupVersion = 1;

/// 应用数据备份 / 恢复。
///
/// 导出一个 JSON，包含：
/// - 账号 Cookie 与昵称（换机后免登录）
/// - 本地单词本、内置生词本/已背本（含全部时间记录）
/// - 偏好设置：主题、提醒时间
class BackupService {
  BackupService._();

  static final BackupService instance = BackupService._();

  static const String _kThemeMode = 'app_theme_mode';
  static const String _kSeed = 'app_seed_color';
  static const String _kReminderEnabled = 'reminder_enabled';
  static const String _kReminderHour = 'reminder_hour';
  static const String _kReminderMinute = 'reminder_minute';
  static const String _kLocalBooks = 'local_wordbooks_v1';

  Future<Map<String, dynamic>> buildBackup() async {
    final sp = await SharedPreferences.getInstance();
    return {
      'app': 'youdao-wordbook',
      'version': kBackupVersion,
      'appVersion': kAppVersion,
      'exportedAt': DateTime.now().toIso8601String(),
      'account': {
        'cookie': SessionStore.cookie ?? '',
        'nickname': SessionStore.nickname ?? '',
      },
      'settings': {
        'themeMode': sp.getInt(_kThemeMode),
        'seedColor': sp.getInt(_kSeed),
        'reminderEnabled': sp.getBool(_kReminderEnabled),
        'reminderHour': sp.getInt(_kReminderHour),
        'reminderMinute': sp.getInt(_kReminderMinute),
      },
      'builtin': BuiltinStore.instance.toBackup(),
      'localBooks': jsonDecode(sp.getString(_kLocalBooks) ?? '{}'),
    };
  }

  /// 生成备份文件并调起系统分享
  Future<File> exportToFile() async {
    final data = await buildBackup();
    final text = const JsonEncoder.withIndent('  ').convert(data);
    final stamp = DateTime.now()
        .toIso8601String()
        .substring(0, 19)
        .replaceAll(':', '')
        .replaceAll('-', '')
        .replaceAll('T', '_');
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/词典笔单词本备份_$stamp.json');
    await file.writeAsString(text, flush: true);
    return file;
  }

  Future<void> shareBackup() async {
    final file = await exportToFile();
    await Share.shareXFiles(
      [XFile(file.path)],
      text: '词典笔单词本数据备份',
    );
  }

  /// 校验并恢复
  Future<BackupRestoreResult> restore(
    Uint8List bytes, {
    bool replace = false,
  }) async {
    final Map<String, dynamic> data;
    try {
      data = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
    } catch (_) {
      throw const FormatException('不是有效的备份文件（JSON 解析失败）');
    }

    if ('${data['app'] ?? ''}' != 'youdao-wordbook') {
      throw const FormatException('不是本应用导出的备份文件');
    }

    final sp = await SharedPreferences.getInstance();

    // 账号
    final account = data['account'];
    if (account is Map) {
      final cookie = '${account['cookie'] ?? ''}';
      final nick = '${account['nickname'] ?? ''}';
      if (cookie.isNotEmpty) {
        await SessionStore.save(cookie, nick: nick.isEmpty ? null : nick);
      }
    }

    // 设置
    final settings = data['settings'];
    if (settings is Map) {
      final mode = settings['themeMode'];
      if (mode is int) {
        await sp.setInt(_kThemeMode, mode);
        AppSettings.instance.themeMode =
            (mode >= 0 && mode < ThemeMode.values.length)
                ? ThemeMode.values[mode]
                : ThemeMode.system;
      }
      final seed = settings['seedColor'];
      if (seed is int) {
        await sp.setInt(_kSeed, seed);
        AppSettings.instance.seed = seed;
      }
      final en = settings['reminderEnabled'];
      if (en is bool) {
        await sp.setBool(_kReminderEnabled, en);
        ReminderService.instance.enabled = en;
      }
      final h = settings['reminderHour'];
      if (h is int) {
        await sp.setInt(_kReminderHour, h);
        ReminderService.instance.hour = h;
      }
      final m = settings['reminderMinute'];
      if (m is int) {
        await sp.setInt(_kReminderMinute, m);
        ReminderService.instance.minute = m;
      }
      AppSettings.instance.refresh();
    }

    // 内置生词本 / 已背本
    final builtin = data['builtin'];
    if (builtin is Map) {
      BuiltinStore.instance
          .restoreBackup(builtin.cast<String, dynamic>(), merge: !replace);
    }

    // 本地单词本
    final localBooks = data['localBooks'];
    if (localBooks is Map && localBooks.isNotEmpty) {
      final encoded = jsonEncode(localBooks);
      if (replace) {
        await sp.setString(_kLocalBooks, encoded);
      } else {
        // 合并：保留原有本子，按 id 覆盖同名的
        final existing = sp.getString(_kLocalBooks);
        if (existing == null || existing.isEmpty) {
          await sp.setString(_kLocalBooks, encoded);
        } else {
          try {
            final a = jsonDecode(existing) as Map<String, dynamic>;
            final b = localBooks;
            final mergedBooks = <dynamic>[
              ...(a['books'] as List? ?? []),
              ...(b['books'] as List? ?? []),
            ];
            final mergedWords = <String, dynamic>{
              ...(a['words'] as Map? ?? {}),
              ...(b['words'] as Map? ?? {}),
            };
            await sp.setString(
              _kLocalBooks,
              jsonEncode({'books': mergedBooks, 'words': mergedWords}),
            );
          } catch (_) {
            await sp.setString(_kLocalBooks, encoded);
          }
        }
      }
      await LocalRepo.instance.load();
    }

    // 让缓存失效，下次拉取用新数据
    DataCache.instance.invalidateBooks();

    return BackupRestoreResult(
      accountRestored: (SessionStore.cookie ?? '').isNotEmpty,
      builtinWords: BuiltinStore.instance.all.length,
      localBooks: LocalRepo.instance.books.length,
      exportedAt: '${data['exportedAt'] ?? ''}',
      appVersion: '${data['appVersion'] ?? ''}',
    );
  }
}

class BackupRestoreResult {
  const BackupRestoreResult({
    required this.accountRestored,
    required this.builtinWords,
    required this.localBooks,
    required this.exportedAt,
    required this.appVersion,
  });

  final bool accountRestored;
  final int builtinWords;
  final int localBooks;
  final String exportedAt;
  final String appVersion;
}