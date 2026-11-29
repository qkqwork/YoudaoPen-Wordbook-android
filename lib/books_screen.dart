import 'package:flutter/material.dart';

import 'core.dart';
import 'export_ui.dart';
import 'login_screen.dart';
import 'words_screen.dart';

class BooksScreen extends StatefulWidget {
  const BooksScreen({super.key});

  @override
  State<BooksScreen> createState() => _BooksScreenState();
}

class _BooksScreenState extends State<BooksScreen> {
  final YoudaoApi _api = YoudaoApi();

  List<Book> _books = [];
  bool _loading = true;
  bool _redirecting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final books = await _api.books();
      if (!mounted) return;

      // 只有一个单词本时没必要让用户多点一次，直接进单词列表
      if (books.length == 1) {
        setState(() => _redirecting = true);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          Navigator.of(context).pushReplacement(
            MaterialPageRoute(
              builder: (_) => WordsScreen(book: books.first, rootMode: true),
            ),
          );
        });
        return;
      }

      setState(() {
        _books = books;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e is ApiException ? e.message : '$e';
        _loading = false;
      });
    }
  }

  Future<void> _exportAll() async {
    final messenger = ScaffoldMessenger.of(context);
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const AlertDialog(
        content: Row(
          children: [
            SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5)),
            SizedBox(width: 16),
            Text('正在拉取全部单词…'),
          ],
        ),
      ),
    );
    try {
      final items = await _api.allWords();
      if (!mounted) return;
      Navigator.of(context).pop();
      if (items.isEmpty) {
        messenger.showSnackBar(const SnackBar(content: Text('账号下没有单词')));
        return;
      }
      await exportWords(context, items: items, title: '有道单词本');
    } catch (e) {
      if (!mounted) return;
      Navigator.of(context).pop();
      messenger.showSnackBar(SnackBar(content: Text('导出失败：$e')));
    }
  }

  Future<void> _logout() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('退出登录'),
        content: const Text('会清除本机保存的 Cookie，重新登录后单词不受影响。'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('退出')),
        ],
      ),
    );
    if (ok != true) return;
    await SessionStore.clear();
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const LoginScreen()),
      (route) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('单词本'),
            if ((SessionStore.nickname ?? '').isNotEmpty)
              Text(
                '账号：${SessionStore.nickname}',
                style: const TextStyle(fontSize: 11, color: Colors.grey),
              ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: '刷新',
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh),
          ),
          PopupMenuButton<String>(
            onSelected: (v) {
              if (v == 'export') _exportAll();
              if (v == 'debug') _showDebug();
              if (v == 'logout') _logout();
            },
            itemBuilder: (ctx) => const [
              PopupMenuItem(value: 'export', child: Text('导出全部单词')),
              PopupMenuItem(value: 'debug', child: Text('调试信息')),
              PopupMenuItem(value: 'logout', child: Text('退出登录 / 切换账号')),
            ],
          ),
        ],
      ),
      body: _buildBody(),
    );
  }

  Future<void> _showDebug() async {
    final api = YoudaoApi();
    String text;
    try {
      text = await api.debugReport();
    } catch (e) {
      text = '采集失败：$e';
    }
    if (!mounted) return;
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('调试信息'),
        content: SizedBox(
          width: double.maxFinite,
          child: SingleChildScrollView(
            child: SelectableText(
              text,
              style: const TextStyle(fontSize: 11, height: 1.4),
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('关闭')),
        ],
      ),
    );
  }

  Future<void> _relogin() async {
    await SessionStore.clear();
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const LoginScreen()),
      (route) => false,
    );
  }

  Widget _buildBody() {
    if (_loading || _redirecting) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return _ErrorView(
        message: _error!,
        onRetry: _load,
        onRelogin: () async {
          await SessionStore.clear();
          if (!mounted) return;
          Navigator.of(context).pushAndRemoveUntil(
            MaterialPageRoute(builder: (_) => const LoginScreen()),
            (route) => false,
          );
        },
      );
    }
    if (_books.isEmpty) {
      final nick = SessionStore.nickname ?? '';
      return RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.symmetric(horizontal: 28),
          children: [
            const SizedBox(height: 90),
            const Icon(Icons.menu_book_outlined, size: 56, color: Colors.grey),
            const SizedBox(height: 14),
            Center(
              child: Text(
                nick.isEmpty ? '当前账号下没有单词本' : '当前账号「$nick」下没有单词本',
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.grey),
              ),
            ),
            const SizedBox(height: 10),
            const Center(
              child: Text(
                '如果电脑上能看到单词，说明 App 登录的不是同一个账号。\n'
                '用和电脑端相同的方式登录（比如都用微信扫码），再试一次。',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.grey, fontSize: 12, height: 1.5),
              ),
            ),
            const SizedBox(height: 22),
            Center(
              child: FilledButton.tonal(
                onPressed: _relogin,
                child: const Text('切换账号重新登录'),
              ),
            ),
            Center(
              child: TextButton(
                onPressed: _showDebug,
                child: const Text('查看调试信息'),
              ),
            ),
          ],
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
        itemCount: _books.length,
        separatorBuilder: (_, __) => const SizedBox(height: 8),
        itemBuilder: (ctx, i) {
          final b = _books[i];
          return Card(
            elevation: 0,
            margin: EdgeInsets.zero,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: const BorderSide(color: Color(0xFFE8ECF2)),
            ),
            child: ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              leading: CircleAvatar(
                backgroundColor: const Color(0xFFEAF1FA),
                child: const Icon(Icons.auto_stories_outlined, color: Color(0xFF1F4E79)),
              ),
              title: Text(b.name, style: const TextStyle(fontWeight: FontWeight.w600)),
              subtitle: Text('${b.count} 个单词', style: const TextStyle(fontSize: 12, color: Colors.grey)),
              trailing: const Icon(Icons.chevron_right, color: Colors.grey),
              onTap: () async {
                await Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => WordsScreen(book: b)),
                );
                if (mounted) _load();
              },
            ),
          );
        },
      ),
    );
  }
}

class _ErrorView extends StatelessWidget {
  const _ErrorView({
    required this.message,
    required this.onRetry,
    required this.onRelogin,
  });

  final String message;
  final VoidCallback onRetry;
  final VoidCallback onRelogin;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.cloud_off, size: 48, color: Colors.grey),
            const SizedBox(height: 14),
            Text(message, textAlign: TextAlign.center, style: const TextStyle(color: Colors.grey)),
            const SizedBox(height: 20),
            FilledButton.tonal(onPressed: onRetry, child: const Text('重试')),
            TextButton(onPressed: onRelogin, child: const Text('重新登录')),
          ],
        ),
      ),
    );
  }
}
