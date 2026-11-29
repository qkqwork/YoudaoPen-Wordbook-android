import 'package:flutter/material.dart';

import 'settings.dart';

class AboutScreen extends StatelessWidget {
  const AboutScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('关于')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 32, 24, 40),
        child: Column(
          children: [
            Container(
              width: 88,
              height: 88,
              decoration: BoxDecoration(
                color: const Color(0xFF1F4E79),
                borderRadius: BorderRadius.circular(22),
              ),
              alignment: Alignment.center,
              child: const Text(
                '词',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 46,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(height: 16),
            const Text('词典笔单词本',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            Text('版本 $kAppVersion',
                style: TextStyle(fontSize: 13, color: theme.colorScheme.outline)),
            const SizedBox(height: 28),
            Card(
              child: Column(
                children: [
                  const ListTile(
                    leading: Icon(Icons.person_outline),
                    title: Text('作者'),
                    trailing: Text('qkqwork'),
                  ),
                  const Divider(height: 1),
                  const ListTile(
                    leading: Icon(Icons.auto_awesome_outlined),
                    title: Text('powered by'),
                    trailing: Text('DeepSeek Harness'),
                  ),
                  const Divider(height: 1),
                  ListTile(
                    leading: const Icon(Icons.menu_book_outlined),
                    title: const Text('用途'),
                    subtitle: Text(
                      '管理有道词典笔同步到有道账号的单词本，支持增删改查与 PDF / Word 导出。'
                      '非官方客户端，仅用于个人学习。',
                      style: TextStyle(fontSize: 12, height: 1.5, color: theme.colorScheme.outline),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),
            Text(
              '单词数据来自有道账号云端，本应用不做任何上传。',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 11, color: theme.colorScheme.outline),
            ),
          ],
        ),
      ),
    );
  }
}
