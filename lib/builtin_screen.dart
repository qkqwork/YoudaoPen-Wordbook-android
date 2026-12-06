import 'package:flutter/material.dart';

import 'builtin_books.dart';
import 'drag_scrollbar.dart';
import 'word_detail.dart';

/// 内置「生词本 / 已背本」页面。
///
/// 生词本：右滑 → 移入已背本（带滑动动画）
/// 已背本：按日期分组，灰色小字日期标题
class BuiltinScreen extends StatefulWidget {
  const BuiltinScreen({super.key, required this.bookId, this.rootMode = false});

  final String bookId;
  final bool rootMode;

  @override
  State<BuiltinScreen> createState() => _BuiltinScreenState();
}

class _BuiltinScreenState extends State<BuiltinScreen> {
  final ScrollController _scroll = ScrollController();
  final TextEditingController _search = TextEditingController();

  String _query = '';
  bool _selecting = false;
  final Set<String> _selected = {};

  bool get _isDoneBook => widget.bookId == BuiltinStore.doneBookId;
  String get _title => _isDoneBook ? '已背本' : '生词本';

  @override
  void dispose() {
    _scroll.dispose();
    _search.dispose();
    super.dispose();
  }

  List<WordEntry> get _visible {
    final q = _query.trim().toLowerCase();
    final source = _isDoneBook ? BuiltinStore.instance.doneWords : BuiltinStore.instance.newWords;
    if (q.isEmpty) return source;
    return source
        .where((e) =>
            e.word.toLowerCase().contains(q) ||
            e.trans.toLowerCase().contains(q))
        .toList();
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(msg),
      duration: const Duration(seconds: 2),
    ));
  }

  void _markDone(WordEntry e) {
    BuiltinStore.instance.markDone(e.key);
    setState(() {});
    _toast('「${e.word}」已移入已背本');
  }

  void _restore(WordEntry e) {
    BuiltinStore.instance.restoreToNew(e.key);
    setState(() {});
    _toast('「${e.word}」已移回生词本');
  }

  // -------------------------------------------------------------------
  // 多选
  // -------------------------------------------------------------------

  void _enterSelection(WordEntry e) {
    setState(() {
      _selecting = true;
      _selected.add(e.key);
    });
  }

  void _toggle(WordEntry e) {
    setState(() {
      if (_selected.contains(e.key)) {
        _selected.remove(e.key);
      } else {
        _selected.add(e.key);
      }
      if (_selected.isEmpty) _selecting = false;
    });
  }

  void _exitSelection() {
    setState(() {
      _selecting = false;
      _selected.clear();
    });
  }

  void _selectAll() {
    final list = _visible;
    setState(() {
      if (_selected.length == list.length) {
        _selected.clear();
        _selecting = false;
      } else {
        _selected
          ..clear()
          ..addAll(list.map((e) => e.key));
      }
    });
  }

  Future<void> _batchMove() async {
    if (_selected.isEmpty) return;
    if (_isDoneBook) {
      BuiltinStore.instance.restoreMany(_selected.toList());
      _toast('已移回生词本 ${_selected.length} 个');
    } else {
      BuiltinStore.instance.markDoneMany(_selected.toList());
      _toast('已移入已背本 ${_selected.length} 个');
    }
    _exitSelection();
    setState(() {});
  }

  Future<void> _batchDelete() async {
    if (_selected.isEmpty) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('删除 ${_selected.length} 个单词'),
        content: const Text('会同时从生词本/已背本移除记录，无法恢复。'),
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
    BuiltinStore.instance.remove(_selected.toList());
    _exitSelection();
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_selecting,
      onPopInvokedWithResult: (didPop, _) {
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
      ),
    );
  }

  AppBar _selectionBar() => AppBar(
        automaticallyImplyLeading: false,
        title: Text('已选 ${_selected.length}'),
      );

  AppBar _normalBar() {
    return AppBar(
      automaticallyImplyLeading: !widget.rootMode,
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(_title),
          Text(
            _isDoneBook
                ? '${BuiltinStore.instance.doneCount} 个已背单词'
                : '${BuiltinStore.instance.newCount} 个待背单词',
            style: const TextStyle(fontSize: 11, color: Colors.grey),
          ),
        ],
      ),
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

  Widget _selectionActions() {
    final scheme = Theme.of(context).colorScheme;
    Widget circle(IconData icon, String tip, VoidCallback onTap, {bool danger = false}) {
      return FloatingActionButton.small(
        heroTag: 'bin_$tip',
        tooltip: tip,
        backgroundColor: danger ? scheme.errorContainer : scheme.secondaryContainer,
        foregroundColor: danger ? scheme.onErrorContainer : scheme.onSecondaryContainer,
        onPressed: onTap,
        child: Icon(icon, size: 22),
      );
    }

    return Positioned(
      right: 16,
      bottom: 24,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          circle(Icons.select_all, '全选', _selectAll),
          const SizedBox(height: 12),
          circle(_isDoneBook ? Icons.undo : Icons.check_circle_outline,
              _isDoneBook ? '移回生词本' : '移入已背本', _batchMove),
          const SizedBox(height: 12),
          circle(Icons.delete_outline, '删除', _batchDelete, danger: true),
          const SizedBox(height: 12),
          circle(Icons.close, '退出多选', _exitSelection),
        ],
      ),
    );
  }

  Widget _buildBody() {
    final list = _visible;

    if (list.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                _isDoneBook ? Icons.check_circle_outline : Icons.auto_stories_outlined,
                size: 56,
                color: Colors.grey,
              ),
              const SizedBox(height: 14),
              Text(
                _query.isNotEmpty
                    ? '没有找到「$_query」'
                    : (_isDoneBook ? '还没有背过的单词' : '生词本是空的'),
                style: const TextStyle(color: Colors.grey),
              ),
              const SizedBox(height: 8),
              Text(
                _query.isNotEmpty
                    ? ''
                    : (_isDoneBook
                        ? '在生词本里右滑单词，就会把它标记为已背'
                        : '从云端同步到的生词会自动出现在这里'),
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 12, color: Colors.grey),
              ),
            ],
          ),
        ),
      );
    }

    return Stack(
      children: [
        _isDoneBook ? _buildGroupedList(list) : _buildFlatList(list),
        Positioned(
          top: 0,
          bottom: 0,
          right: 0,
          child: DragScrollbar(controller: _scroll),
        ),
      ],
    );
  }

  /// 生词本：平铺
  Widget _buildFlatList(List<WordEntry> list) {
    return ListView.separated(
      controller: _scroll,
      padding: const EdgeInsets.fromLTRB(12, 8, 20, 96),
      itemCount: list.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (ctx, i) => _swipeTile(list[i]),
    );
  }

  /// 已背本：按日期分组，灰色小字日期标题
  Widget _buildGroupedList(List<WordEntry> list) {
    final groups = <String, List<WordEntry>>{};
    for (final e in list) {
      final day = e.reviewedAt.length >= 10 ? e.reviewedAt.substring(0, 10) : '未知日期';
      groups.putIfAbsent(day, () => []).add(e);
    }
    final days = groups.keys.toList()..sort((a, b) => b.compareTo(a));

    final children = <Widget>[];
    for (final day in days) {
      children.add(_DateHeader(day: day, count: groups[day]!.length));
      for (final e in groups[day]!) {
        children.add(_swipeTile(e));
      }
    }

    return ListView(
      controller: _scroll,
      padding: const EdgeInsets.fromLTRB(12, 4, 20, 96),
      children: children,
    );
  }

  Widget _swipeTile(WordEntry e) {
    final theme = Theme.of(context);
    final selected = _selected.contains(e.key);

    final tile = Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: selected ? theme.colorScheme.primaryContainer : theme.cardTheme.color,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: _selecting ? () => _toggle(e) : () => showWordDetail(context, e),
        onLongPress: _selecting ? null : () => _enterSelection(e),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          child: Row(
            children: [
              if (_selecting)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: Icon(
                    selected ? Icons.check_circle : Icons.radio_button_unchecked,
                    size: 22,
                    color: selected ? theme.colorScheme.primary : theme.colorScheme.outline,
                  ),
                ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      e.word,
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                    ),
                    if (e.trans.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          e.trans,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            height: 1.35,
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    const SizedBox(height: 6),
                    _countRow(e),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );

    if (_selecting) return tile;

    // 生词本右滑 → 已背；已背本右滑 → 移回生词本
    return Dismissible(
      key: ValueKey('${e.key}_$_isDoneBook'),
      direction: DismissDirection.startToEnd,
      // 先播放滑出动画，动画结束后再改数据，手感更顺
      confirmDismiss: (_) async => true,
      onDismissed: (_) {
        if (_isDoneBook) {
          _restore(e);
        } else {
          _markDone(e);
        }
      },
      background: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.only(left: 22),
        alignment: Alignment.centerLeft,
        decoration: BoxDecoration(
          color: _isDoneBook ? theme.colorScheme.tertiaryContainer : Colors.green.shade500,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              _isDoneBook ? Icons.undo : Icons.check_circle,
              color: _isDoneBook ? theme.colorScheme.onTertiaryContainer : Colors.white,
            ),
            const SizedBox(width: 8),
            Text(
              _isDoneBook ? '移回生词本' : '标为已背',
              style: TextStyle(
                color: _isDoneBook ? theme.colorScheme.onTertiaryContainer : Colors.white,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
      child: tile,
    );
  }

  Widget _countRow(WordEntry e) {
    final theme = Theme.of(context);
    final kids = <Widget>[
      Text(
        '已加入 ${e.addCount} 次',
        style: TextStyle(fontSize: 11, color: theme.colorScheme.outline),
      ),
      const SizedBox(width: 3),
      InkWell(
        onTap: () => showCountHint(context, e),
        borderRadius: BorderRadius.circular(10),
        child: Icon(
          Icons.info_outline,
          size: 13,
          color: theme.colorScheme.outline,
        ),
      ),
    ];
    if (e.doneCount > 0) {
      kids
        ..add(const SizedBox(width: 10))
        ..add(Icon(Icons.check_circle, size: 11, color: theme.colorScheme.tertiary))
        ..add(const SizedBox(width: 3))
        ..add(Text('已背 ${e.doneCount} 次',
            style: TextStyle(fontSize: 11, color: theme.colorScheme.tertiary)));
    }
    if (e.restoreCount > 0) {
      kids
        ..add(const SizedBox(width: 10))
        ..add(Icon(Icons.undo, size: 11, color: theme.colorScheme.error))
        ..add(const SizedBox(width: 3))
        ..add(Text('移回未读 ${e.restoreCount} 次',
            style: TextStyle(fontSize: 11, color: theme.colorScheme.error)));
    }
    return Row(children: kids);
  }
}

class _DateHeader extends StatelessWidget {
  const _DateHeader({required this.day, required this.count});

  final String day;
  final int count;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 14, 4, 8),
      child: Row(
        children: [
          Container(
            width: 3,
            height: 14,
            decoration: BoxDecoration(
              color: theme.colorScheme.outlineVariant,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            day,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: theme.colorScheme.outline,
            ),
          ),
          const SizedBox(width: 8),
          Text(
            '$count 个',
            style: TextStyle(fontSize: 11, color: theme.colorScheme.outline.withValues(alpha: 0.7)),
          ),
        ],
      ),
    );
  }
}
