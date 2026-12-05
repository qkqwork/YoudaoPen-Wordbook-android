import 'package:flutter/material.dart';

import 'builtin_books.dart';
import 'builtin_screen.dart';
import 'cache.dart';
import 'core.dart';
import 'drag_scrollbar.dart';
import 'export_ui.dart';
import 'local_repo.dart';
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
  final TextEditingController _search = TextEditingController();

  List<Book> _cloudBooks = [];
  List<Book> _localBooks = [];
  bool _loading = true;
  String? _error;
  String _query = '';

  /// 离线/本地模式：云端拉取失败，改用缓存
  bool _offline = false;
  bool _offlineDialogShown = false;

  /// 最近一次拉到的云端全量单词，供搜索和内置本同步复用
  List<WordItem>? _lastCloudWords;

  /// 全量单词缓存，用于「搜索单词」
  List<_IndexedWord> _wordIndex = [];
  bool _indexLoading = false;
  bool _indexReady = false;

  @override
  void initState() {
    super.initState();
    final cache = DataCache.instance;
    // 冷启动先用磁盘缓存渲染，避免白屏
    if (cache.hasBooks) {
      _cloudBooks = List.of(cache.books);
      _loading = false;
    }
    if (cache.hasBooks) {
      _localBooks = List.of(LocalRepo.instance.books);
    }
    _load(silent: cache.hasBooks, force: !cache.refreshedThisLaunch);
  }

  @override
  void dispose() {
    _scroll.dispose();
    _search.dispose();
    super.dispose();
  }

  /// [force] 忽略 5 分钟缓存；[silent] 不显示整页 loading
  Future<void> _load({bool silent = false, bool force = false}) async {
    _localBooks = List.of(LocalRepo.instance.books);
    final cache = DataCache.instance;

    // 5 分钟内且不是强制刷新 → 直接用缓存
    if (!force && cache.booksFresh) {
      if (mounted) {
        setState(() {
          _cloudBooks = List.of(cache.books);
          _localBooks = List.of(LocalRepo.instance.books);
          _loading = false;
        });
      }
      return;
    }

    if (!silent && _cloudBooks.isEmpty) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }

    List<Book> cloud = [];
    String? error;
    try {
      cloud = await _api.books();
      await cache.saveBooks(cloud);
      _offline = false;
    } catch (e) {
      error = e is ApiException ? e.message : '$e';
      // 刷新失败 → 退回缓存，切本地模式
      if (cache.hasBooks) {
        cloud = List.of(cache.books);
        _offline = true;
      }
    }
    if (!mounted) return;
    setState(() {
      _cloudBooks = cloud;
      _localBooks = List.of(LocalRepo.instance.books);
      _error = error;
      _loading = false;
      if (!silent) {
        _indexReady = false;
        _wordIndex = [];
      }
    });

    if (_offline && !_offlineDialogShown) {
      _offlineDialogShown = true;
      _showOfflineDialog(error ?? '网络请求失败');
    }

    // 云端可用时，把新词同步进内置生词本
    if (!_offline) {
      _syncBuiltin();
    }
  }

  Future<void> _syncBuiltin() async {
    try {
      final words = _lastCloudWords ?? await _api.allWords();
      _lastCloudWords = words;
      final added = BuiltinStore.instance.syncCloud(words);
      if (added.isEmpty || !mounted) return;
      setState(() {});
    } catch (_) {
      // 同步失败不影响主流程
    }
  }

  void _showOfflineDialog(String reason) {
    if (!mounted) return;
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.cloud_off, color: Colors.orange),
            SizedBox(width: 8),
            Text('已切换到本地模式'),
          ],
        ),
        content: Text(
          '刷新云端数据失败：$reason\n\n'
          '已改用本地缓存的内容，单词本、生词本、已背本和导出仍然可用。\n'
          '网络恢复后点右上角「刷新」即可重新同步。',
          style: const TextStyle(fontSize: 13, height: 1.6),
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(ctx);
              _load(force: true);
            },
            child: const Text('重试'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('继续使用本地'),
          ),
        ],
      ),
    );
  }

  String _bookName(String id) {
    for (final b in [..._cloudBooks, ..._localBooks]) {
      if (b.id == id) return b.name;
    }
    if (id == 'DICT_PEN') return '词典笔单词本';
    return '未知单词本';
  }

  bool _isDefaultBook(Book b) => b.id == 'DICT_PEN';

  Future<void> _ensureIndex() async {
    if (_indexReady || _indexLoading) return;
    setState(() => _indexLoading = true);
    final index = <_IndexedWord>[];
    try {
      final cloud = _lastCloudWords ?? await _api.allWords();
      _lastCloudWords = cloud;
      for (final w in cloud) {
        index.add(_IndexedWord(w, w.bookId.isEmpty ? 'DICT_PEN' : w.bookId));
      }
    } catch (_) {
      // 云端失败就只搜本地
    }
    for (final b in _localBooks) {
      for (final w in LocalRepo.instance.words(b.id)) {
        index.add(_IndexedWord(w, b.id));
      }
    }
    if (!mounted) return;
    setState(() {
      _wordIndex = index;
      _indexReady = true;
      _indexLoading = false;
    });
  }

  void _onQueryChanged(String v) {
    setState(() => _query = v);
    if (v.trim().isNotEmpty) _ensureIndex();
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

  Future<void> _openBook(Book b) async {
    if (BuiltinStore.isBuiltinId(b.id)) {
      await Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => BuiltinScreen(bookId: b.id)),
      );
    } else {
      await Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => WordsScreen(book: b)),
      );
    }
    if (mounted) _load(silent: true);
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
            onPressed: _loading ? null : () => _load(force: true),
            icon: const Icon(Icons.refresh),
          ),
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
        label: const Text('单词本'),
      ),
      body: _buildBody(),
    );
  }

  Widget _buildBody() {
    // 已经有数据时不要整页 loading（返回本页、下拉刷新都是静默刷新）
    if (_loading && _cloudBooks.isEmpty && _localBooks.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }

    final q = _query.trim().toLowerCase();
    final books = [..._cloudBooks, ..._localBooks]
        .where((b) => q.isEmpty || b.name.toLowerCase().contains(q))
        .toList();

    return Column(
      children: [
        if (_offline) _offlineBanner(),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
          child: TextField(
            controller: _search,
            onChanged: _onQueryChanged,
            decoration: InputDecoration(
              isDense: true,
              hintText: '搜索单词本或单词',
              prefixIcon: const Icon(Icons.search, size: 20),
              suffixIcon: _query.isEmpty
                  ? null
                  : IconButton(
                      icon: const Icon(Icons.clear, size: 18),
                      onPressed: () {
                        _search.clear();
                        _onQueryChanged('');
                      },
                    ),
              filled: true,
              fillColor: Theme.of(context).colorScheme.surfaceContainerHighest,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide.none,
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide.none,
              ),
            ),
          ),
        ),
        Expanded(child: _buildList(books, q)),
      ],
    );
  }

  Widget _offlineBanner() {
    return Container(
      width: double.infinity,
      color: const Color(0xFFFFF4E0),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      child: Row(
        children: [
          const Icon(Icons.cloud_off, size: 15, color: Color(0xFF9A6A00)),
          const SizedBox(width: 8),
          const Expanded(
            child: Text(
              '本地模式：显示的是缓存数据，云端同步已暂停',
              style: TextStyle(fontSize: 12, color: Color(0xFF9A6A00)),
            ),
          ),
          TextButton(
            onPressed: () => _load(force: true),
            style: TextButton.styleFrom(
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.symmetric(horizontal: 8),
            ),
            child: const Text('重试', style: TextStyle(fontSize: 12)),
          ),
        ],
      ),
    );
  }

  Widget _buildList(List<Book> books, String q) {
    final children = <Widget>[];

    if (_error != null) {
      children.add(Card(
        child: ListTile(
          leading: const Icon(Icons.cloud_off),
          title: const Text('云端单词本读取失败'),
          subtitle: Text(_error!, style: const TextStyle(fontSize: 12)),
          trailing: TextButton(onPressed: _load, child: const Text('重试')),
        ),
      ));
    }

    // 内置生词本 / 已背本置顶
    if (q.isEmpty) {
      children.add(_sectionTitle('内置'));
      children.add(_builtinTile(BuiltinStore.newBookId));
      children.add(_builtinTile(BuiltinStore.doneBookId));
    }

    final cloud = books.where((b) => !b.isLocal).toList();
    final local = books.where((b) => b.isLocal).toList();

    if (cloud.isNotEmpty) {
      children.add(_sectionTitle('云端（有道账号）'));
      children.addAll(cloud.map(_bookTile));
    }
    if (local.isNotEmpty) {
      children.add(_sectionTitle('本地（只在这台手机上）'));
      children.addAll(local.map(_bookTile));
    }

    if (q.isNotEmpty) {
      children.addAll(_wordResults(q));
    }

    if (children.isEmpty) {
      children.add(Padding(
        padding: const EdgeInsets.only(top: 80),
        child: Column(
          children: [
            const Icon(Icons.search_off, size: 48, color: Colors.grey),
            const SizedBox(height: 12),
            Text('没有找到「$_query」', style: const TextStyle(color: Colors.grey)),
          ],
        ),
      ));
    }

    return RefreshIndicator(
      onRefresh: () => _load(),
      child: Stack(
        children: [
          ListView(
            controller: _scroll,
            padding: const EdgeInsets.fromLTRB(12, 0, 20, 96),
            children: children,
          ),
          Positioned(
            top: 0,
            bottom: 0,
            right: 0,
            child: DragScrollbar(controller: _scroll),
          ),
        ],
      ),
    );
  }

  List<Widget> _wordResults(String q) {
    if (!_indexReady) {
      return [
        _sectionTitle('包含「$_query」的单词'),
        const Padding(
          padding: EdgeInsets.all(20),
          child: Center(
            child: SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(strokeWidth: 2.5),
            ),
          ),
        ),
      ];
    }

    final matched = <String, List<_IndexedWord>>{};
    for (final entry in _wordIndex) {
      final word = entry.item.word.toLowerCase();
      if (word.contains(q)) {
        matched.putIfAbsent(word, () => []).add(entry);
      }
    }
    if (matched.isEmpty) return [];

    final keys = matched.keys.toList()..sort();
    return [
      _sectionTitle('包含「$_query」的单词（${keys.length}）'),
      for (final key in keys.take(60)) ..._wordCard(key, matched[key]!),
    ];
  }

  List<Widget> _wordCard(String key, List<_IndexedWord> entries) {
    final first = entries.first.item;
    final bookNames = <String>[];
    for (final e in entries) {
      final name = _bookName(e.bookId);
      if (!bookNames.contains(name)) bookNames.add(name);
    }

    return [
      Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Card(
          margin: EdgeInsets.zero,
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () {
              final book = [..._cloudBooks, ..._localBooks]
                  .where((b) => b.id == entries.first.bookId)
                  .toList();
              if (book.isNotEmpty) _openBook(book.first);
            },
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(first.word,
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                  if (first.trans.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        first.trans,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 12,
                            color: Theme.of(context).colorScheme.onSurfaceVariant),
                      ),
                    ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final name in bookNames)
                        _BookTag(
                          name: name,
                          isLocal: entries
                              .firstWhere((e) => _bookName(e.bookId) == name)
                              .bookId
                              .startsWith('local_'),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ];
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

  /// 内置生词本 / 已背本卡片
  Widget _builtinTile(String id) {
    final theme = Theme.of(context);
    final store = BuiltinStore.instance;
    final isDone = id == BuiltinStore.doneBookId;
    final count = isDone ? store.doneCount : store.newCount;

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Card(
        margin: EdgeInsets.zero,
        color: isDone
            ? Color.alphaBlend(
                theme.colorScheme.tertiary.withValues(alpha: 0.06),
                theme.cardTheme.color ?? theme.colorScheme.surface,
              )
            : Color.alphaBlend(
                theme.colorScheme.primary.withValues(alpha: 0.06),
                theme.cardTheme.color ?? theme.colorScheme.surface,
              ),
        child: ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          leading: CircleAvatar(
            backgroundColor:
                isDone ? theme.colorScheme.tertiaryContainer : theme.colorScheme.primaryContainer,
            child: Icon(
              isDone ? Icons.check_circle_outline : Icons.auto_stories_outlined,
              color: isDone
                  ? theme.colorScheme.onTertiaryContainer
                  : theme.colorScheme.onPrimaryContainer,
            ),
          ),
          title: Row(
            children: [
              Flexible(
                child: Text(
                  isDone ? BuiltinStore.doneBookName : BuiltinStore.newBookName,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              const SizedBox(width: 6),
              _Badge(text: '内置', color: theme.colorScheme.secondary),
            ],
          ),
          subtitle: Text(
            isDone ? '$count 个已背 · 按日期分组' : '$count 个待背 · 右滑标为已背',
            style: const TextStyle(fontSize: 12, color: Colors.grey),
          ),
          trailing: const Icon(Icons.chevron_right, color: Colors.grey),
          onTap: () => _openBook(BuiltinStore.bookOf(id)),
        ),
      ),
    );
  }

  Widget _bookTile(Book b) {
    final theme = Theme.of(context);
    final isDefault = _isDefaultBook(b);
    final count = b.isLocal ? LocalRepo.instance.count(b.id) : b.count;

    // 云端词典笔本：比主题色略灰一点，并标记为默认
    final Color cardColor = isDefault
        ? Color.alphaBlend(
            theme.colorScheme.onSurface.withValues(alpha: 0.05),
            theme.colorScheme.surface,
          )
        : (theme.cardTheme.color ?? theme.colorScheme.surface);

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Card(
        margin: EdgeInsets.zero,
        color: cardColor,
        child: ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          leading: CircleAvatar(
            backgroundColor: b.isLocal
                ? theme.colorScheme.tertiaryContainer
                : theme.colorScheme.primaryContainer,
            child: Icon(
              b.isLocal ? Icons.phone_android : Icons.cloud_outlined,
              color: b.isLocal
                  ? theme.colorScheme.onTertiaryContainer
                  : theme.colorScheme.onPrimaryContainer,
            ),
          ),
          title: Row(
            children: [
              Flexible(child: Text(b.name, overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w600))),
              if (isDefault) ...[
                const SizedBox(width: 6),
                _Badge(text: '默认', color: theme.colorScheme.primary),
              ],
            ],
          ),
          subtitle: Text(
            b.isLocal ? '$count 个单词 · 本地' : '$count 个单词 · 云端${isDefault ? ' · 不可修改' : ''}',
            style: const TextStyle(fontSize: 12, color: Colors.grey),
          ),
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
          onTap: () => _openBook(b),
        ),
      ),
    );
  }
}

class _IndexedWord {
  const _IndexedWord(this.item, this.bookId);

  final WordItem item;
  final String bookId;
}

class _Badge extends StatelessWidget {
  const _Badge({required this.text, required this.color});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(text, style: TextStyle(fontSize: 10, color: color)),
    );
  }
}

class _BookTag extends StatelessWidget {
  const _BookTag({required this.name, required this.isLocal});

  final String name;
  final bool isLocal;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = isLocal ? scheme.tertiary : scheme.primary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(isLocal ? Icons.phone_android : Icons.cloud_outlined, size: 11, color: color),
          const SizedBox(width: 4),
          Text(name, style: TextStyle(fontSize: 10, color: color)),
        ],
      ),
    );
  }
}
