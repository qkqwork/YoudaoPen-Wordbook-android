import 'package:flutter/material.dart';

import 'books_screen.dart';
import 'builtin_books.dart';
import 'cache.dart';
import 'core.dart';
import 'local_repo.dart';
import 'login_screen.dart';
import 'notifications.dart';
import 'settings.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SessionStore.load();
  await LocalRepo.instance.load();
  await BuiltinStore.instance.load();
  await DataCache.instance.load();
  await AppSettings.instance.load();
  await ReminderService.instance.init();
  runApp(const YoudaoApp());
}

class YoudaoApp extends StatelessWidget {
  const YoudaoApp({super.key});

  @override
  Widget build(BuildContext context) {
    final hasCookie = (SessionStore.cookie ?? '').isNotEmpty;
    return AnimatedBuilder(
      animation: AppSettings.instance,
      builder: (context, _) => MaterialApp(
        title: '词典笔单词本',
        debugShowCheckedModeBanner: false,
        theme: AppSettings.instance.buildTheme(Brightness.light),
        darkTheme: AppSettings.instance.buildTheme(Brightness.dark),
        themeMode: AppSettings.instance.themeMode,
        home: hasCookie ? const BooksScreen() : const LoginScreen(),
      ),
    );
  }
}
