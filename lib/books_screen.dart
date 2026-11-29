import 'package:flutter/material.dart';

import 'core.dart';
import 'export_ui.dart';
import 'local_repo.dart';
import 'login_screen.dart';
import 'settings_screen.dart';
import 'words_screen.dart';

class BooksScreen extends StatefulWidget {
  const BooksScreen({super.key});

  @override
  State<BooksScreen> createState() => _BooksScreenState();
}

class _BooksScreenState extends State<BooksScreen> {
  final YoudaoApi _api = YoudaoApi();
  final ScrollController _scroll = ScrollController();

  List<Book> _cloudBooks = [];
  List<Book> _localBooks = [];
  bool _loading = true;
  bool _redirecting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    _localBooks = List.of(LocalRepo.instance.books);

    List<Book> cloud = [];
    String? error;
    try {
      cloud = await _api.books();
    } catch (e) {
      error = e is ApiException ? e.message : '$e';
    }
    if (!mounted) return;

    final all = [...cloud, ..._localBooks];
    if (all.length == 1 && error == null) {
      setState(() => _redirecting = true);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(
            builder: (_) => WordsScreen(book: all.first, rootMode: true),
          ),
        );
      });
      return;
    }

    setState(() {
      _cloudBooks = cloud;
      _localBooks = List.of(LocalRepo.instance.books);
      _error = error;
      _loading = false;
    });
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
      final localItems = [
        for (final b in _localBooks) ...LocalRepo.instance.words(b.id),
      ];
      final merged = [...items, ...localItems];
      if (!mounted) return;
      Navigator.of(context).pop();
      if (merged.isEmpty) {
        messenger.showSnackBar(const SnackBar(content: Text('没有可导出的单词')));
        return;
      }
      await exportWords(context, items: merged, title: '全部单词本');
    } catch (e) {
      if (!mounted) return;
      Navigator.of(context).pop();
      messenger.showSnackBar(SnackBar(content: Text('导出失败：$e')));
    }
  }

  Future<void> _createLocalBook() async {
    final ctrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('新建本地单词本'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(
            border: OutlineInputBorder(),
            hintText: '给单词本起个名字',
          ),
          onSubmitted: (_) => Navigator.pop(ctx, true),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('创建')),
        ],
      ),
    );
    if (ok != true) return;
    final name = ctrl.text.trim();
    if (name.isEmpty) return;
    LocalRepo.instance.createBook(name);
    await _load();
  }

  Future<void> _renameLocalBook(Book book) async {
    final ctrl = TextEditingController(text: book.name);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('重命名单词本'),
        content: TextField(controller: ctrl, autofocus: true),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('保存')),
        ],
      ),
    );
    if (ok != true) return;
    final name = ctrl.text.trim();
    if (name.isEmpty) return;
    LocalRepo.instance.renameBook(book.id, name);
    await _load();
  }

  Future<void> _deleteLocalBook(Book book) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除单词本'),
        content: Text('「${book.name}」里的 ${LocalRepo.instance.count(book.id)} 个单词会一起删掉，无法恢复。'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    LocalRepo.instance.deleteBook(book.id);
    await _load();
  }

  Future<void> _relogin() async {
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
            tooltip: '导出全部单词',
            onPressed: _loading ? null : _exportAll,
            icon: const Icon(Icons.ios_share),
          ),
          IconButton(
            tooltip: '设置',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const SettingsScreen()),
            ),
            icon: const Icon(Icons.settings_outlined),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _createLocalBook,
        icon: const Icon(Icons.add),
        label: const Text('本地单词本'),
      ),
      body: _buildBody(),
    );
  }

  Widget _buildBody() {
    if (_loading || _redirecting) {
      return const Center(child: CircularProgressIndicator());
    }

    final entries = <Widget>[];
    if (_error != null) {
      entries.add(Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
        child: Card(
          child: ListTile(
            leading: const Icon(Icons.cloud_off),
            title: const Text('云端单词本读取失败'),
            subtitle: Text(_error!, style: const TextStyle(fontSize: 12)),
            trailing: TextButton(onPressed: _load, child: const Text('重试')),
          ),
        ),
      ));
      entries.add(Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Row(
          children: [
            const Expanded(child: Text('本地单词本不受影响，仍可正常使用',
                style: TextStyle(fontSize: 12, color: Colors.grey))),
            TextButton(onPressed: _relogin, child: const Text('重新登录')),
          ],
        ),
      ));
    }

    if (_cloudBooks.isNotEmpty) {
      entries.add(_sectionTitle('云端（有道账号）'));
      for (final b in _cloudBooks) {
        entries.add(_bookTile(b));
      }
    }

    if (_localBooks.isNotEmpty) {
      entries.add(_sectionTitle('本地（只在这台手机上）'));
      for (final b in _localBooks) {
        entries.add(_bookTile(b));
      }
    }

    if (entries.isEmpty) {
      entries.add(const Padding(
        padding: EdgeInsets.only(top: 100),
        child: Center(
          child: Column(
            children: [
              Icon(Icons.menu_book_outlined, size: 56, color: Colors.grey),
              SizedBox(height: 12),
              Text('还没有单词本', style: TextStyle(color: Colors.grey)),
              SizedBox(height: 6),
              Text('点右下角新建一个本地单词本，或用词典笔同步云端单词',
                  style: TextStyle(fontSize: 12, color: Colors.grey)),
            ],
          ),
        ),
      ));
    }

    return RefreshIndicator(
      onRefresh: _load,
      child: Scrollbar(
        controller: _scroll,
        thumbVisibility: true,
        child: ListView(
          controller: _scroll,
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 96),
          children: entries,
        ),
      ),
    );
  }

  Widget _sectionTitle(String text) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 14, 6, 8),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: Theme.of(context).colorScheme.primary,
        ),
      ),
    );
  }

  Widget _bookTile(Book b) {
    final count = b.isLocal ? LocalRepo.instance.count(b.id) : b.count;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Card(
        margin: EdgeInsets.zero,
        child: ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          leading: CircleAvatar(
            backgroundColor: b.isLocal
                ? Theme.of(context).colorScheme.tertiaryContainer
                : Theme.of(context).colorScheme.primaryContainer,
            child: Icon(
              b.isLocal ? Icons.phone_android : Icons.cloud_outlined,
              color: b.isLocal
                  ? Theme.of(context).colorScheme.onTertiaryContainer
                  : Theme.of(context).colorScheme.onPrimaryContainer,
            ),
          ),
          title: Text(b.name, style: const TextStyle(fontWeight: FontWeight.w600)),
          subtitle: Text('$count 个单词',
              style: const TextStyle(fontSize: 12, color: Colors.grey)),
          trailing: b.isLocal
              ? PopupMenuButton<String>(
                  onSelected: (v) {
                    if (v == 'rename') _renameLocalBook(b);
                    if (v == 'delete') _deleteLocalBook(b);
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'rename', child: Text('重命名')),
                    PopupMenuItem(value: 'delete', child: Text('删除')),
                  ],
                )
              : const Icon(Icons.chevron_right, color: Colors.grey),
          onTap: () async {
            await Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => WordsScreen(book: b)),
            );
            if (mounted) _load();
          },
        ),
      ),
    );
  }
}
