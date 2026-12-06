import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'builtin_books.dart';
import 'cache.dart';
import 'core.dart';
import 'drag_scrollbar.dart';
import 'export_ui.dart';
import 'local_repo.dart';
import 'settings_screen.dart';
import 'word_detail.dart';

/// 列表里的分割线占位（非单词 / 常规单词之间）
class _DividerEntry {
  const _DividerEntry();
}

class WordsScreen extends StatefulWidget {
  const WordsScreen({super.key, required this.book, this.rootMode = false});

  final Book book;

  /// 账号下只有一个单词本时，这个页面就是首页：不显示返回箭头
  final bool rootMode;

  @override
  State<WordsScreen> createState() => _WordsScreenState();
}

class _WordsScreenState extends State<WordsScreen> {
  final YoudaoApi _api = YoudaoApi();
  final ScrollController _scroll = ScrollController();
  final TextEditingController _search = TextEditingController();

  final List<WordItem> _items = [];
  int _total = 0;
  bool _loading = false;
  // 全量加载后恒为 true，保留字段便于后续做增量刷新
  // ignore: unused_field
  bool _done = false;
  String? _error;
  String _query = '';
  WordSort _sort = WordSort.api;

  bool _selecting = false;
  final Set<String> _selected = {};

  /// 范围选择的起点（当前排序下的列表下标）
  int? _rangeAnchor;

  bool get _isLocal => widget.book.isLocal;

  @override
  void initState() {
    super.initState();
    _openWithCache();
  }

  @override
  void dispose() {
    _scroll.dispose();
    _search.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------------
  // 数据
  // ---------------------------------------------------------------------

  /// 进入单词本时一次性拉全量（搜索需要全量），5 分钟内走缓存。
  Future<void> _reload({bool force = false}) async {
    if (_isLocal) {
      final words = LocalRepo.instance.words(widget.book.id);
      if (!mounted) return;
      setState(() {
        _items
          ..clear()
          ..addAll(words);
        _total = words.length;
        _done = true;
        _error = null;
        _loading = false;
        _selected.clear();
        _selecting = false;
      });
      return;
    }

    final cache = DataCache.instance;
    if (!force && cache.wordsFresh(widget.book.id)) {
      final cached = cache.words[widget.book.id]!;
      if (!mounted) return;
      setState(() {
        _items
          ..clear()
          ..addAll(cached);
        _total = cached.length;
        _done = true;
        _error = null;
        _loading = false;
        _selected.clear();
        _selecting = false;
      });
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
      _selected.clear();
      _selecting = false;
    });

    try {
      final all = await _api.allWords(bookId: widget.book.id);
      cache.saveWords(widget.book.id, all);
      if (!mounted) return;
      setState(() {
        _items
          ..clear()
          ..addAll(all);
        _total = all.length;
        _done = true;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e is ApiException ? e.message : '$e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// 有缓存时先把缓存显示出来，再后台刷新
  Future<void> _openWithCache() async {
    final cache = DataCache.instance;
    final cached = cache.words[widget.book.id];
    if (!_isLocal && cached != null) {
      setState(() {
        _items
          ..clear()
          ..addAll(cached);
        _total = cached.length;
        _done = true;
        _loading = false;
      });
    }
    await _reload(force: false);
  }

  List<WordItem>? _sortedCache;
  int _sortedKey = -1;

  List<WordItem> get _sortedItems {
    final key = _items.length * 10 + _sort.index;
    if (_sortedCache == null || _sortedKey != key) {
      _sortedCache = _sort == WordSort.api ? List.of(_items) : sortWords(_items, _sort);
      _sortedKey = key;
    }
    return _sortedCache!;
  }

  List<WordItem> get _filtered {
    final sorted = _sortedItems;
    if (_query.trim().isEmpty) return sorted;
    final q = _query.trim().toLowerCase();
    return sorted
        .where((w) =>
            w.word.toLowerCase().contains(q) || w.trans.toLowerCase().contains(q))
        .toList();
  }

  List<Object> get _entries {
    final list = _filtered;
    if (_sort != WordSort.suspiciousFirst) return list;
    final idx = list.indexWhere((w) => !isSuspiciousWord(w));
    if (idx <= 0 || idx >= list.length) return list;
    return [
      ...list.sublist(0, idx),
      const _DividerEntry(),
      ...list.sublist(idx),
    ];
  }

  // ---------------------------------------------------------------------
  // 排序 / 导出
  // ---------------------------------------------------------------------

  Future<void> _changeSort() async {
    final picked = await pickWordSort(context, current: _sort);
    if (picked == null || !mounted || picked == _sort) return;
    setState(() {
      _sort = picked;
      // 排序变了，列表下标也变了，清掉范围起点
      _rangeAnchor = null;
    });
  }

  Future<void> _export() async {
    final messenger = ScaffoldMessenger.of(context);
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const AlertDialog(
        content: Row(
          children: [
            SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5)),
            SizedBox(width: 16),
            Text('正在拉取单词…'),
          ],
        ),
      ),
    );
    try {
      final items = _isLocal
          ? LocalRepo.instance.words(widget.book.id)
          : await _api.allWords(bookId: widget.book.id);
      if (!mounted) return;
      Navigator.of(context).pop();
      await exportWords(
        context,
        items: items,
        title: widget.book.name,
        defaultSort: _sort,
      );
    } catch (e) {
      if (!mounted) return;
      Navigator.of(context).pop();
      messenger.showSnackBar(SnackBar(content: Text('导出失败：$e')));
    }
  }

  // ---------------------------------------------------------------------
  // 增删改
  // ---------------------------------------------------------------------

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _addWord() async {
    final wordCtrl = TextEditingController();
    final transCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('添加单词'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: wordCtrl,
              autofocus: true,
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                labelText: '单词或词组',
              ),
            ),
            if (_isLocal) ...[
              const SizedBox(height: 10),
              TextField(
                controller: transCtrl,
                maxLines: 2,
                decoration: const InputDecoration(
                  border: OutlineInputBorder(),
                  labelText: '释义（可选）',
                ),
              ),
            ],
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('添加')),
        ],
      ),
    );
    if (ok != true) return;
    final word = wordCtrl.text.trim();
    if (word.isEmpty) return;

    try {
      if (_isLocal) {
        LocalRepo.instance.addWord(widget.book.id, word, trans: transCtrl.text);
      } else {
        await _api.addWord(word, bookId: widget.book.id);
      }
      _toast('已添加：$word');
      await _reload(force: true);
    } catch (e) {
      _toast('添加失败：$e');
    }
  }

  Future<bool> _confirmDelete(WordItem item) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除单词'),
        content: Text('确定删除「${item.word}」吗？删除后无法恢复。'),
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
    if (ok != true) return false;
    try {
      if (_isLocal) {
        LocalRepo.instance.deleteWords(widget.book.id, {item.id});
        if (!mounted) return false;
        setState(() {
          _items.removeWhere((e) => e.id == item.id);
          _total = _items.length;
        });
      } else {
        await _api.deleteWord(item.id);
        if (!mounted) return false;
        setState(() => _items.removeWhere((e) => e.id == item.id));
      }
      _toast('已删除');
      // 同步更新缓存，避免下次进入读到旧列表
      if (!_isLocal) DataCache.instance.saveWords(widget.book.id, List.of(_items));
      return true;
    } catch (e) {
      _toast('删除失败：$e');
      return false;
    }
  }

  Future<List<Book>> _allBooks() async {
    List<Book> cloud = [];
    try {
      cloud = await _api.books();
    } catch (_) {
      // 云端挂了也让本地可用
    }
    return [...cloud, ...LocalRepo.instance.books];
  }

  Future<Book?> _pickBook(String title, List<Book> books) {
    final targets = books.where((b) => b.id != widget.book.id).toList();
    if (targets.isEmpty) {
      _toast('没有其他单词本可选');
      return Future.value(null);
    }
    return showDialog<Book>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text(title),
        children: [
          for (final b in targets)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, b),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Row(
                  children: [
                    Icon(b.isLocal ? Icons.phone_android : Icons.cloud_outlined, size: 18),
                    const SizedBox(width: 8),
                    Expanded(child: Text(b.name)),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _copyWords(List<WordItem> items) async {
    if (items.isEmpty) return;
    final books = await _allBooks();
    if (!mounted) return;
    final target = await _pickBook('复制到…', books);
    if (target == null) return;

    try {
      if (target.isLocal) {
        LocalRepo.instance.copyWords(widget.book.id, items, target.id);
      } else {
        for (final w in items) {
          await _api.addWord(w.word, bookId: target.id);
        }
      }
      _toast('已复制 ${items.length} 个单词到「${target.name}」');
      if (!target.isLocal) DataCache.instance.invalidateWords(target.id);
      setState(() {
        _selecting = false;
        _selected.clear();
      });
    } catch (e) {
      _toast('复制失败：$e');
    }
  }

  Future<void> _moveWords(List<WordItem> items) async {
    if (items.isEmpty) return;
    if (!_isLocal && items.length > 1) {
      _toast('云端单词本暂不支持批量移动，可改用「复制」');
      return;
    }
    final books = await _allBooks();
    if (!mounted) return;
    final target = await _pickBook('移动到…', books);
    if (target == null) return;

    try {
      if (_isLocal && target.isLocal) {
        LocalRepo.instance.moveWords(
            widget.book.id, target.id, items.map((e) => e.id).toSet());
        await _reload(force: true);
      } else if (_isLocal && !target.isLocal) {
        for (final w in items) {
          await _api.addWord(w.word, bookId: target.id);
        }
        LocalRepo.instance
            .deleteWords(widget.book.id, items.map((e) => e.id).toSet());
        DataCache.instance.invalidateWords(target.id);
        await _reload(force: true);
      } else if (!_isLocal && target.isLocal) {
        final w = items.first;
        LocalRepo.instance.addWord(target.id, w.word, trans: w.trans, time: w.time);
        await _api.deleteWord(w.id);
        await _reload(force: true);
      } else {
        final w = items.first;
        await _api.moveWord(w.id, target.id);
        DataCache.instance.invalidateWords(target.id);
        await _reload(force: true);
      }
      if (!mounted) return;
      _toast('已移动 ${items.length} 个单词到「${target.name}」');
      setState(() {
        _selecting = false;
        _selected.clear();
      });
    } catch (e) {
      _toast('移动失败：$e');
    }
  }

  Future<void> _deleteSelected() async {
    final ids = Set<String>.from(_selected);
    if (ids.isEmpty) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('删除 ${ids.length} 个单词'),
        content: const Text('删除后无法恢复。'),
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

    final navigator = Navigator.of(context);
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const AlertDialog(
        content: Row(
          children: [
            SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5)),
            SizedBox(width: 16),
            Text('正在删除…'),
          ],
        ),
      ),
    );
    try {
      if (_isLocal) {
        LocalRepo.instance.deleteWords(widget.book.id, ids);
      } else {
        for (final id in ids) {
          await _api.deleteWord(id);
        }
      }
      navigator.pop();
      if (!mounted) return;
      setState(() {
        _items.removeWhere((e) => ids.contains(e.id));
        _selecting = false;
        _selected.clear();
        _total = _isLocal ? _items.length : (_total - ids.length).clamp(0, 1 << 30);
      });
      if (!_isLocal) DataCache.instance.saveWords(widget.book.id, List.of(_items));
      _toast('已删除 ${ids.length} 个单词');
    } catch (e) {
      navigator.pop();
      _toast('删除失败：$e');
    }
  }

  /// 点击单词：显示详情（释义 + 加入日期表）
  void _showDetail(WordItem item) {
    final entry = BuiltinStore.instance.byWord(item.word);
    if (entry != null) {
      showWordDetail(context, entry);
      return;
    }
    // 没有本地记录的词：展示一个只有释义的简单详情
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) {
        final theme = Theme.of(ctx);
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(item.word,
                    style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w700)),
                if (item.phonetic.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text('/${item.phonetic}/',
                        style: TextStyle(fontSize: 14, color: theme.colorScheme.outline)),
                  ),
                const SizedBox(height: 14),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    item.trans.isEmpty ? '（暂无释义）' : item.trans,
                    style: const TextStyle(fontSize: 15, height: 1.6),
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  item.time.isEmpty ? '' : '添加时间：${item.time}',
                  style: TextStyle(fontSize: 12, color: theme.colorScheme.outline),
                ),
                const SizedBox(height: 8),
                Text(
                  '该词暂无本地学习记录（只有在「生词本」中的词才会记录加入次数）',
                  style: TextStyle(fontSize: 11, color: theme.colorScheme.outline),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _showActions(WordItem item) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(item.word,
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                  if (item.trans.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(item.trans,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Colors.grey, fontSize: 13)),
                    ),
                ],
              ),
            ),
            const Divider(height: 1),
            ListTile(
              leading: const Icon(Icons.checklist),
              title: const Text('多选'),
              subtitle: const Text('批量复制 / 移动 / 删除'),
              onTap: () {
                Navigator.pop(ctx);
                _enterSelection(item);
              },
            ),
            ListTile(
              leading: const Icon(Icons.copy_outlined),
              title: const Text('复制单词'),
              onTap: () async {
                await Clipboard.setData(ClipboardData(text: item.word));
                if (ctx.mounted) Navigator.pop(ctx);
                _toast('已复制');
              },
            ),
            ListTile(
              leading: const Icon(Icons.drive_file_move_outline),
              title: const Text('移动到其他单词本'),
              onTap: () {
                Navigator.pop(ctx);
                _moveWords([item]);
              },
            ),
            ListTile(
              leading: const Icon(Icons.file_copy_outlined),
              title: const Text('复制到其他单词本'),
              onTap: () {
                Navigator.pop(ctx);
                _copyWords([item]);
              },
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline, color: Colors.red),
              title: const Text('删除', style: TextStyle(color: Colors.red)),
              onTap: () {
                Navigator.pop(ctx);
                _confirmDelete(item);
              },
            ),
            const SizedBox(height: 6),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------
  // 多选
  // ---------------------------------------------------------------------

  void _enterSelection(WordItem item) {
    setState(() {
      _selecting = true;
      _selected.add(item.id);
      _rangeAnchor = _filtered.indexWhere((x) => x.id == item.id);
    });
  }

  /// 已选中起点后再点另一项 → 选中区间内全部
  void _toggleSelect(WordItem item) {
    final list = _filtered;
    final idx = list.indexWhere((x) => x.id == item.id);

    setState(() {
      if (_selected.contains(item.id)) {
        _selected.remove(item.id);
        if (_rangeAnchor == idx) _rangeAnchor = null;
      } else if (_rangeAnchor != null &&
          idx >= 0 &&
          _rangeAnchor! >= 0 &&
          _rangeAnchor! < list.length) {
        final a = _rangeAnchor! < idx ? _rangeAnchor! : idx;
        final b = _rangeAnchor! < idx ? idx : _rangeAnchor!;
        for (var i = a; i <= b; i++) {
          _selected.add(list[i].id);
        }
        _toast('已选中第 ${a + 1}–${b + 1} 项，共 ${b - a + 1} 个');
        _rangeAnchor = null;
      } else {
        _selected.add(item.id);
        _rangeAnchor = idx;
      }
      if (_selected.isEmpty) {
        _selecting = false;
        _rangeAnchor = null;
      }
    });
  }

  void _selectAll() {
    final list = _filtered;
    setState(() {
      if (_selected.length == list.length) {
        _selected.clear();
        _selecting = false;
        _rangeAnchor = null;
      } else {
        _selected
          ..clear()
          ..addAll(list.map((e) => e.id));
        _rangeAnchor = null;
      }
    });
  }

  List<WordItem> get _selectedItems =>
      _items.where((w) => _selected.contains(w.id)).toList();

  void _exitSelection() {
    setState(() {
      _selecting = false;
      _selected.clear();
      _rangeAnchor = null;
    });
  }

  // ---------------------------------------------------------------------
  // 构建
  // ---------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_selecting,
      onPopInvokedWithResult: (didPop, result) {
        // 多选状态下按返回（含边缘返回手势）先退出多选，而不是退出页面
        if (!didPop && _selecting) _exitSelection();
      },
      child: Scaffold(
        appBar: _selecting ? _selectionBar() : _normalBar(),
        body: Stack(
          children: [
            _buildBody(),
            if (_selecting) _selectionActions(),
          ],
        ),
        floatingActionButton: _selecting
            ? null
            : FloatingActionButton.extended(
                onPressed: _addWord,
                icon: const Icon(Icons.add),
                label: const Text('添加单词'),
              ),
      ),
    );
  }

  /// 多选时右侧一列圆形操作按钮
  Widget _selectionActions() {
    return Positioned(
      right: 16,
      bottom: 24,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _circleAction(Icons.select_all, '全选', _selectAll),
          const SizedBox(height: 12),
          _circleAction(Icons.file_copy_outlined, '复制到',
              () => _copyWords(_selectedItems)),
          const SizedBox(height: 12),
          _circleAction(Icons.drive_file_move_outline, '移动到',
              () => _moveWords(_selectedItems)),
          const SizedBox(height: 12),
          _circleAction(Icons.delete_outline, '删除', _deleteSelected, danger: true),
          const SizedBox(height: 12),
          _circleAction(Icons.close, '退出多选', _exitSelection),
        ],
      ),
    );
  }

  Widget _circleAction(IconData icon, String tooltip, VoidCallback onTap,
      {bool danger = false}) {
    final scheme = Theme.of(context).colorScheme;
    return FloatingActionButton.small(
      heroTag: 'sel_$tooltip',
      tooltip: tooltip,
      backgroundColor: danger ? scheme.errorContainer : scheme.secondaryContainer,
      foregroundColor: danger ? scheme.onErrorContainer : scheme.onSecondaryContainer,
      onPressed: onTap,
      child: Icon(icon, size: 22),
    );
  }

  AppBar _selectionBar() {
    return AppBar(
      automaticallyImplyLeading: false,
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('已选 ${_selected.length}'),
          if (_rangeAnchor != null)
            const Text(
              '再点一项可选中区间',
              style: TextStyle(fontSize: 11, color: Colors.grey),
            ),
        ],
      ),
    );
  }

  AppBar _normalBar() {
    return AppBar(
      automaticallyImplyLeading: !widget.rootMode,
      title: Text(widget.book.name),
      actions: [
        IconButton(
          tooltip: '刷新',
          onPressed: _loading ? null : () => _reload(force: true),
          icon: const Icon(Icons.refresh),
        ),
        IconButton(
          tooltip: '排序',
          onPressed: _changeSort,
          icon: const Icon(Icons.sort),
        ),
        IconButton(
          tooltip: '导出',
          onPressed: _export,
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
      bottom: PreferredSize(
        preferredSize: const Size.fromHeight(58),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
          child: TextField(
            controller: _search,
            onChanged: (v) => setState(() => _query = v),
            decoration: InputDecoration(
              isDense: true,
              hintText: '搜索单词或释义',
              prefixIcon: const Icon(Icons.search, size: 20),
              suffixIcon: _query.isEmpty
                  ? null
                  : IconButton(
                      icon: const Icon(Icons.clear, size: 18),
                      onPressed: () {
                        _search.clear();
                        setState(() => _query = '');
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
      ),
    );
  }

  Widget _buildBody() {
    if (_items.isEmpty && _loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null && _items.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.cloud_off, size: 48, color: Colors.grey),
              const SizedBox(height: 12),
              Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.grey)),
              const SizedBox(height: 16),
              FilledButton.tonal(
                onPressed: () {
                  setState(() => _error = null);
                  _reload(force: true);
                },
                child: const Text('重试'),
              ),
            ],
          ),
        ),
      );
    }
    if (_items.isEmpty) {
      return RefreshIndicator(
        onRefresh: _reload,
        child: ListView(
          children: const [
            SizedBox(height: 120),
            Icon(Icons.inbox_outlined, size: 56, color: Colors.grey),
            SizedBox(height: 12),
            Center(child: Text('这个单词本还是空的', style: TextStyle(color: Colors.grey))),
          ],
        ),
      );
    }

    final entries = _entries;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
          child: Row(
            children: [
              Text('共 $_total 个单词',
                  style: const TextStyle(fontSize: 12, color: Colors.grey)),
              if (_sort != WordSort.api)
                Text(' ｜ ${wordSortShort(_sort)}',
                    style: const TextStyle(fontSize: 12, color: Colors.grey)),
              if (_query.isNotEmpty)
                Text(' ｜ 匹配 ${_filtered.length} 个',
                    style: const TextStyle(fontSize: 12, color: Colors.grey)),
              const Spacer(),
              if (_loading)
                const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
            ],
          ),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _reload,
            child: Stack(
              children: [
                ListView.separated(
                  controller: _scroll,
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(12, 0, 20, 96),
                  itemCount: entries.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 6),
                  itemBuilder: (ctx, i) {
                    final entry = entries[i];
                    if (entry is _DividerEntry) {
                      return const _SectionDivider(text: '以下为常规单词');
                    }
                    return _wordTile(entry as WordItem);
                  },
                ),
                Positioned(
                  top: 0,
                  bottom: 0,
                  right: 0,
                  child: DragScrollbar(controller: _scroll),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _wordTile(WordItem w) {
    final theme = Theme.of(context);
    final selected = _selected.contains(w.id);

    return Card(
      margin: EdgeInsets.zero,
      color: selected ? theme.colorScheme.primaryContainer : null,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: _selecting ? () => _toggleSelect(w) : () => _showDetail(w),
        onLongPress: _selecting ? null : () => _showActions(w),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 14, 10),
          child: Row(
            children: [
              if (_selecting)
                Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: Icon(
                    selected ? Icons.check_circle : Icons.radio_button_unchecked,
                    color: selected ? theme.colorScheme.primary : theme.colorScheme.outline,
                    size: 22,
                  ),
                ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Expanded(
                          child: Text(
                            w.word,
                            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                          ),
                        ),
                        if (w.time.isNotEmpty)
                          Text(w.time,
                              style: const TextStyle(fontSize: 11, color: Colors.grey)),
                      ],
                    ),
                    if (w.trans.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 5),
                        child: Text(
                          w.trans,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 13,
                              color: theme.colorScheme.onSurfaceVariant,
                              height: 1.35),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SectionDivider extends StatelessWidget {
  const _SectionDivider({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Expanded(child: Divider(color: theme.colorScheme.outlineVariant)),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Text(
              text,
              style: TextStyle(fontSize: 11, color: theme.colorScheme.outline),
            ),
          ),
          Expanded(child: Divider(color: theme.colorScheme.outlineVariant)),
        ],
      ),
    );
  }
}
