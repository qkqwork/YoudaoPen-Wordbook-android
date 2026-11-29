import 'package:flutter/material.dart';

import 'books_screen.dart';
import 'core.dart';
import 'login_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SessionStore.load();
  runApp(const YoudaoApp());
}

class YoudaoApp extends StatelessWidget {
  const YoudaoApp({super.key});

  @override
  Widget build(BuildContext context) {
    final hasCookie = (SessionStore.cookie ?? '').isNotEmpty;
    return MaterialApp(
      title: '词典笔单词本',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF1F4E79)),
        scaffoldBackgroundColor: const Color(0xFFF7F9FC),
        appBarTheme: const AppBarTheme(
          centerTitle: false,
          elevation: 0,
          scrolledUnderElevation: 0.5,
          backgroundColor: Color(0xFFF7F9FC),
        ),
      ),
      home: hasCookie ? const BooksScreen() : const LoginScreen(),
    );
  }
}
