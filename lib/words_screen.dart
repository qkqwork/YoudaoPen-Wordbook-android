import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'core.dart';
import 'export_ui.dart';
import 'login_screen.dart';

class WordsScreen extends StatefulWidget {
  const WordsScreen({super.key, required this.book, this.rootMode = false});

  final Book book;

  /// 账号下只有一个单词本时，这个页面就是首页：不显示返回箭头，菜单里给退出登录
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
  bool _done = false;
  String? _error;
  String _query = '';
  WordSort _sort = WordSort.api;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      if (!_scroll.hasClients) return;
      if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 400) {
        _loadMore();
      }
    });
    _reload();
  }

  @override
  void dispose() {
    _scroll.dispose();
    _search.dispose();
    super.dispose();
  }

  Future<void> _reload() async {
    setState(() {
      _items.clear();
      _done = false;
      _error = null;
      _total = 0;
    });
    await _loadMore();
  }

  Future<void> _loadMore() async {
    if (_loading || _done || _error != null) return;
    setState(() => _loading = true);
    try {
      final page = await _api.words(
        bookId: widget.book.id,
        offset: _items.length,
        limit: 100,
      );
      if (!mounted) return;
      setState(() {
        _items.addAll(page.items);
        _total = page.total;
        if (page.items.isEmpty || _items.length >= page.total) _done = true;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e is ApiException ? e.message : '$e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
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
            w.word.toLowerCase().contains(q) ||
            w.trans.toLowerCase().contains(q))
        .toList();
  }

  Future<void> _changeSort() async {
    final picked = await pickWordSort(context, current: _sort);
    if (picked == null || !mounted || picked == _sort) return;
    setState(() => _sort = picked);
    if (picked == WordSort.api || _done) return;

    // 换成排序视图时要把剩余分页补齐，否则只有前 100 个词参与排序
    while (!_done && _error == null && mounted) {
      await _loadMore();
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

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _addWord() async {
    final ctrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('添加单词'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(
            border: OutlineInputBorder(),
            hintText: '输入单词或词组',
          ),
          onSubmitted: (_) => Navigator.pop(ctx, true),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('添加')),
        ],
      ),
    );
    if (ok != true) return;
    final word = ctrl.text.trim();
    if (word.isEmpty) return;
    try {
      await _api.addWord(word, bookId: widget.book.id);
      _toast('已添加：$word');
      await _reload();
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
      await _api.deleteWord(item.id);
      if (!mounted) return false;
      setState(() => _items.removeWhere((e) => e.id == item.id));
      _toast('已删除');
      return true;
    } catch (e) {
      _toast('删除失败：$e');
      return false;
    }
  }

  Future<void> _move(WordItem item) async {
    List<Book> books;
    try {
      books = await _api.books();
    } catch (e) {
      _toast('读取单词本失败：$e');
      return;
    }
    if (!mounted) return;
    final targets = books.where((b) => b.id != item.bookId).toList();
    if (targets.isEmpty) {
      _toast('没有其他单词本可移动');
      return;
    }
    final target = await showDialog<Book>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text('把「${item.word}」移动到'),
        children: [
          for (final b in targets)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, b),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Text(b.name),
              ),
            ),
        ],
      ),
    );
    if (target == null) return;
    try {
      await _api.moveWord(item.id, target.id);
      if (!mounted) return;
      _toast('已移动到「${target.name}」');
      await _reload();
    } catch (e) {
      _toast('移动失败：$e');
    }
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
                  Text(item.word, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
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
                _move(item);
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
      final items = await _api.allWords(bookId: widget.book.id);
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: !widget.rootMode,
        title: Text(widget.book.name),
        actions: [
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
          if (widget.rootMode)
            PopupMenuButton<String>(
              onSelected: (v) {
                if (v == 'refresh') _reload();
                if (v == 'logout') _logout();
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'refresh', child: Text('刷新')),
                PopupMenuItem(value: 'logout', child: Text('退出登录 / 切换账号')),
              ],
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
                fillColor: Colors.white,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: Color(0xFFE6E6E6)),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: Color(0xFFE6E6E6)),
                ),
              ),
            ),
          ),
        ),
      ),
      body: _buildBody(),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _addWord,
        icon: const Icon(Icons.add),
        label: const Text('添加单词'),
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
                  _loadMore();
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

    final list = _filtered;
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
                Text(' ｜ 匹配 ${list.length} 个',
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
            child: ListView.separated(
              controller: _scroll,
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 96),
              itemCount: list.length,
              separatorBuilder: (_, __) => const SizedBox(height: 6),
              itemBuilder: (ctx, i) {
                final w = list[i];
                return Dismissible(
                  key: ValueKey(w.id.isEmpty ? '${w.word}_$i' : w.id),
                  direction: DismissDirection.endToStart,
                  background: Container(
                    alignment: Alignment.centerRight,
                    padding: const EdgeInsets.only(right: 20),
                    decoration: BoxDecoration(
                      color: Colors.red.shade400,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(Icons.delete, color: Colors.white),
                  ),
                  confirmDismiss: (_) => _confirmDelete(w),
                  child: Material(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(12),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => _showActions(w),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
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
                                    style: const TextStyle(
                                        fontSize: 16, fontWeight: FontWeight.w600),
                                  ),
                                ),
                                if (w.time.isNotEmpty)
                                  Text(w.time,
                                      style: const TextStyle(
                                          fontSize: 11, color: Colors.grey)),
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
                                      fontSize: 13, color: Colors.grey.shade700, height: 1.35),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}
