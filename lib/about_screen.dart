import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

import 'settings.dart';

const String kGithubUrl = 'https://github.com/qkqwork/YoudaoPen-Wordbook-android';
const String _releasesApi =
    'https://api.github.com/repos/qkqwork/YoudaoPen-Wordbook-android/releases/latest';

class AboutScreen extends StatefulWidget {
  const AboutScreen({super.key});

  @override
  State<AboutScreen> createState() => _AboutScreenState();
}

class _AboutScreenState extends State<AboutScreen> {
  bool _checking = false;

  Future<void> _openUrl(String url) async {
    final uri = Uri.parse(url);
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('无法打开链接：$url')),
      );
    }
  }

  Future<void> _checkUpdate() async {
    setState(() => _checking = true);
    try {
      final resp = await http.get(
        Uri.parse(_releasesApi),
        headers: {'Accept': 'application/vnd.github+json', 'User-Agent': 'youdao-wordbook-app'},
      ).timeout(const Duration(seconds: 20));

      if (resp.statusCode != 200) {
        throw Exception('HTTP ${resp.statusCode}');
      }
      final data = jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
      final tag = '${data['tag_name'] ?? ''}'.replaceAll('v', '');
      final htmlUrl = '${data['html_url'] ?? kGithubUrl}';
      final name = '${data['name'] ?? tag}';
      final assets = (data['assets'] as List? ?? [])
          .whereType<Map>()
          .toList();
      String? apkUrl;
      for (final a in assets) {
        final n = '${a['name'] ?? ''}';
        if (n.endsWith('.apk')) {
          apkUrl = '${a['browser_download_url']}';
          break;
        }
      }

      if (!mounted) return;
      final hasNew = _isNewer(tag, kAppVersion);
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Row(
            children: [
              Icon(
                hasNew ? Icons.system_update : Icons.check_circle_outline,
                color: hasNew ? Colors.orange : Colors.green,
              ),
              const SizedBox(width: 8),
              Text(hasNew ? '发现新版本' : '已是最新版本'),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('当前版本：$kAppVersion'),
              Text('最新版本：${tag.isEmpty ? '未知' : tag}'),
              if (name.isNotEmpty && name != tag) ...[
                const SizedBox(height: 6),
                Text('发布标题：$name',
                    style: const TextStyle(fontSize: 12, color: Colors.grey)),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('关闭'),
            ),
            if (hasNew)
              FilledButton(
                onPressed: () {
                  Navigator.pop(ctx);
                  _openUrl(apkUrl ?? htmlUrl);
                },
                child: Text(apkUrl != null ? '下载 APK' : '去 Release 页面'),
              ),
          ],
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('检查更新失败：$e')),
      );
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  /// 简单的版本比较：按段比较数字
  bool _isNewer(String remote, String local) {
    if (remote.isEmpty) return false;
    final r = remote.split('.').map((e) => int.tryParse(e) ?? 0).toList();
    final l = local.split('.').map((e) => int.tryParse(e) ?? 0).toList();
    final len = r.length > l.length ? r.length : l.length;
    for (var i = 0; i < len; i++) {
      final rv = i < r.length ? r[i] : 0;
      final lv = i < l.length ? l[i] : 0;
      if (rv != lv) return rv > lv;
    }
    return false;
  }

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
                    leading: const Icon(Icons.link),
                    title: const Text('GitHub 项目地址'),
                    subtitle: const Text(kGithubUrl,
                        style: TextStyle(fontSize: 11)),
                    trailing: const Icon(Icons.open_in_new, size: 18),
                    onTap: () => _openUrl(kGithubUrl),
                  ),
                  const Divider(height: 1),
                  ListTile(
                    leading: const Icon(Icons.system_update_outlined),
                    title: const Text('检查更新'),
                    subtitle: const Text('对比 GitHub 上最新的 Release'),
                    trailing: _checking
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.chevron_right),
                    onTap: _checking ? null : _checkUpdate,
                  ),
                  const Divider(height: 1),
                  ListTile(
                    leading: const Icon(Icons.menu_book_outlined),
                    title: const Text('用途'),
                    subtitle: Text(
                      '管理有道词典笔同步到有道账号的单词本，支持增删改查、'
                      '生词本/已背本复习与 PDF / Word / Markdown 导出。'
                      '非官方客户端，仅用于个人学习。',
                      style: TextStyle(
                          fontSize: 12, height: 1.5, color: theme.colorScheme.outline),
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
