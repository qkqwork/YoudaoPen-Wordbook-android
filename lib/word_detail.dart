import 'package:flutter/material.dart';

import 'builtin_books.dart';

/// 事件类型的视觉样式
class _EventStyle {
  const _EventStyle(this.label, this.icon, this.color);

  final String label;
  final IconData icon;
  final Color color;
}

_EventStyle _styleOf(WordEventType type, ColorScheme scheme) {
  switch (type) {
    case WordEventType.pen:
      return _EventStyle('单词笔添加', Icons.edit_note, scheme.primary);
    case WordEventType.done:
      return _EventStyle('标记已背', Icons.check_circle, scheme.tertiary);
    case WordEventType.restore:
      return _EventStyle('重新标为未读', Icons.undo, scheme.error);
  }
}

/// 单词详情弹窗：释义 + 事件时间标签（按类型着色）+ 统计说明。
Future<void> showWordDetail(
  BuildContext context,
  WordEntry entry, {
  bool showReviewed = true,
}) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (ctx) {
      final theme = Theme.of(ctx);
      final events = entry.timeline;

      return SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(ctx).size.height * 0.85,
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text(
                        entry.word,
                        style: const TextStyle(
                          fontSize: 26,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    _CountBadge(entry: entry),
                  ],
                ),
                if (entry.phonetic.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      '/${entry.phonetic}/',
                      style: TextStyle(
                        fontSize: 14,
                        color: theme.colorScheme.outline,
                      ),
                    ),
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
                    entry.trans.isEmpty ? '（暂无释义）' : entry.trans,
                    style: const TextStyle(fontSize: 15, height: 1.6),
                  ),
                ),
                const SizedBox(height: 18),
                // 统计摘要
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _StatChip(
                      label: '单词笔添加',
                      count: entry.addCount,
                      color: _styleOf(WordEventType.pen, theme.colorScheme).color,
                    ),
                    _StatChip(
                      label: '标记已背',
                      count: entry.doneCount,
                      color: _styleOf(WordEventType.done, theme.colorScheme).color,
                    ),
                    _StatChip(
                      label: '重新标为未读',
                      count: entry.restoreCount,
                      color: _styleOf(WordEventType.restore, theme.colorScheme).color,
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                Row(
                  children: [
                    Icon(Icons.history, size: 16, color: theme.colorScheme.primary),
                    const SizedBox(width: 6),
                    Text(
                      '时间记录（共 ${events.length} 条）',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: theme.colorScheme.primary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                if (events.isEmpty)
                  Text('无记录', style: TextStyle(color: theme.colorScheme.outline))
                else
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final ev in events) _EventChip(event: ev),
                    ],
                  ),
                if (showReviewed && entry.isDone) ...[
                  const SizedBox(height: 18),
                  Row(
                    children: [
                      Icon(Icons.check_circle_outline,
                          size: 16, color: theme.colorScheme.tertiary),
                      const SizedBox(width: 6),
                      Text(
                        '当前状态：已背（${entry.reviewedAt}）',
                        style: TextStyle(
                          fontSize: 13,
                          color: theme.colorScheme.tertiary,
                        ),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 20),
                _ExplainBox(entry: entry),
              ],
            ),
          ),
        ),
      );
    },
  );
}

class _CountBadge extends StatelessWidget {
  const _CountBadge({required this.entry});

  final WordEntry entry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: theme.colorScheme.primaryContainer,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '已加入 ${entry.addCount} 次',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: theme.colorScheme.onPrimaryContainer,
            ),
          ),
          const SizedBox(width: 4),
          InkWell(
            onTap: () => showCountHint(context, entry),
            borderRadius: BorderRadius.circular(12),
            child: Icon(
              Icons.info_outline,
              size: 15,
              color: theme.colorScheme.onPrimaryContainer,
            ),
          ),
        ],
      ),
    );
  }
}

/// ⓘ 说明：解释三类标签的含义
void showCountHint(BuildContext context, WordEntry entry) {
  showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('这些标签是什么意思？'),
      content: const Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '全部统计都来自本地记录，不是云端数据。',
            style: TextStyle(fontSize: 13, height: 1.6),
          ),
          SizedBox(height: 12),
          _HintRow(
            icon: Icons.edit_note,
            title: '单词笔添加',
            desc: '词典笔扫进云端后同步进生词本的时间。次数越多，说明这个词你反复忘记。首次同步的整批词记为第一次使用本应用的日期。',
          ),
          SizedBox(height: 10),
          _HintRow(
            icon: Icons.check_circle,
            title: '标记已背',
            desc: '你在生词本里右滑（或批量）把它标为已背的时间。',
          ),
          SizedBox(height: 10),
          _HintRow(
            icon: Icons.undo,
            title: '重新标为未读',
            desc: '从已背本移回生词本、需要重新背的时间；云端又出现更晚的添加时间时也会自动记一条。',
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('知道了')),
      ],
    ),
  );
}

class _HintRow extends StatelessWidget {
  const _HintRow({required this.icon, required this.title, required this.desc});

  final IconData icon;
  final String title;
  final String desc;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 16, color: scheme.primary),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title,
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
              Text(desc,
                  style: TextStyle(fontSize: 12, height: 1.5, color: scheme.outline)),
            ],
          ),
        ),
      ],
    );
  }
}

class _EventChip extends StatelessWidget {
  const _EventChip({required this.event});

  final WordEvent event;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final style = _styleOf(event.type, scheme);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: style.color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: style.color.withValues(alpha: 0.45)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(style.icon, size: 13, color: style.color),
          const SizedBox(width: 5),
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                event.time,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: style.color,
                ),
              ),
              Text(
                style.label,
                style: TextStyle(fontSize: 10, color: style.color.withValues(alpha: 0.8)),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _StatChip extends StatelessWidget {
  const _StatChip({required this.label, required this.count, required this.color});

  final String label;
  final int count;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label, style: TextStyle(fontSize: 12, color: color)),
          const SizedBox(width: 6),
          Text('$count',
              style: TextStyle(
                  fontSize: 13, fontWeight: FontWeight.w700, color: color)),
        ],
      ),
    );
  }
}

class _ExplainBox extends StatelessWidget {
  const _ExplainBox({required this.entry});

  final WordEntry entry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final String text;
    if (entry.addCount <= 1 && entry.restoreCount == 0) {
      text = '这是这个词第一次记录。如果之后它又被扫进云端，会再记一条「单词笔添加」。';
    } else if (entry.restoreCount > 0) {
      text = '这个词被移回未读 ${entry.restoreCount} 次、重新添加 ${entry.addCount} 次，'
          '说明反复忘记，建议重点复习。';
    } else {
      text = '这个词已被重新加入 ${entry.addCount} 次，说明反复忘记，建议重点复习。';
    }

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.lightbulb_outline, size: 16, color: theme.colorScheme.primary),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 12,
                height: 1.5,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
