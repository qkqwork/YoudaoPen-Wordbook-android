import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 版本号在打包时同步维护（与 pubspec 的 versionName 一致）
const String kAppVersion = '1.0.1';
const String kAppAuthor = 'qkqwork';

/// 全局外观设置：主题模式 + 主题色，持久化到 SharedPreferences。
class AppSettings extends ChangeNotifier {
  AppSettings._();

  static final AppSettings instance = AppSettings._();

  static const String _kThemeMode = 'app_theme_mode';
  static const String _kSeed = 'app_seed_color';

  /// 可选主题色
  static const List<int> palette = [
    0xFF1F4E79, // 有道蓝
    0xFF2E7D32, // 墨绿
    0xFF6A1B9A, // 紫罗兰
    0xFFC62828, // 朱红
    0xFF00695C, // 青碧
    0xFF37474F, // 石墨
  ];

  ThemeMode themeMode = ThemeMode.system;
  int seed = palette.first;

  Future<void> load() async {
    final sp = await SharedPreferences.getInstance();
    final mode = sp.getInt(_kThemeMode);
    if (mode != null && mode >= 0 && mode < ThemeMode.values.length) {
      themeMode = ThemeMode.values[mode];
    }
    seed = sp.getInt(_kSeed) ?? palette.first;
    notifyListeners();
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    themeMode = mode;
    notifyListeners();
    final sp = await SharedPreferences.getInstance();
    await sp.setInt(_kThemeMode, mode.index);
  }

  Future<void> setSeed(int value) async {
    seed = value;
    notifyListeners();
    final sp = await SharedPreferences.getInstance();
    await sp.setInt(_kSeed, value);
  }

  /// 备份恢复后让界面按新设置刷新
  void refresh() => notifyListeners();

  String get themeModeLabel {
    switch (themeMode) {
      case ThemeMode.system:
        return '跟随系统';
      case ThemeMode.light:
        return '浅色';
      case ThemeMode.dark:
        return '深色';
    }
  }

  ThemeData buildTheme(Brightness brightness) {
    final scheme = ColorScheme.fromSeed(
      seedColor: Color(seed),
      brightness: brightness,
    );
    final bg = brightness == Brightness.light
        ? const Color(0xFFF7F9FC)
        : scheme.surface;
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: bg,
      appBarTheme: AppBarTheme(
        centerTitle: false,
        elevation: 0,
        scrolledUnderElevation: 0.5,
        backgroundColor: bg,
      ),
      cardTheme: CardThemeData(
        color: brightness == Brightness.light
            ? Colors.white
            : scheme.surfaceContainerHigh,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: scheme.outlineVariant),
        ),
      ),
    );
  }
}
