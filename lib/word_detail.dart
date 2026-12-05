import 'package:flutter/material.dart';

import 'builtin_books.dart';

/// 单词详情弹窗：释义 + 加入日期标签（每个日期一个 chip）+ 次数说明。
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
      final dates = entry.addedDates.reversed.toList();

      return SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(ctx).size.height * 0.8,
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
                    _CountBadge(count: entry.addCount, entry: entry),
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
                const SizedBox(height: 20),
                Row(
                  children: [
                    Icon(Icons.history, size: 16, color: theme.colorScheme.primary),
                    const SizedBox(width: 6),
                    Text(
                      '加入日期（共 ${entry.addCount} 次）',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: theme.colorScheme.primary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                if (dates.isEmpty)
                  Text('无记录', style: TextStyle(color: theme.colorScheme.outline))
                else
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (var i = dates.length - 1; i >= 0; i--)
                        _DateChip(
                          date: dates[i],
                          index: i + 1,
                          isFirst: i == dates.length - 1,
                        ),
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
                        '已背：${entry.reviewedAt}',
                        style: TextStyle(
                          fontSize: 13,
                          color: theme.colorScheme.tertiary,
                        ),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 20),
                _ExplainBox(count: entry.addCount),
              ],
            ),
          ),
        ),
      );
    },
  );
}

class _CountBadge extends StatelessWidget {
  const _CountBadge({required this.count, required this.entry});

  final int count;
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
            '已加入 $count 次',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: theme.colorScheme.onPrimaryContainer,
            ),
          ),
          const SizedBox(width: 4),
          InkWell(
            onTap: () => _showHint(context, entry),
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

void _showHint(BuildContext context, WordEntry entry) {
  showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('「已加入 N 次」是什么意思？'),
      content: const Text(
        '这里统计的是本地记录，不是云端数据。\n\n'
        '· 第一次加入：记为第一次使用本应用的日期\n'
        '· 之后每次云端出现更新的添加时间，说明这个词又被扫进词典笔了，'
        '通常意味着「又忘了」，于是次数 +1、记录新日期\n\n'
        '所以次数越多，代表这个词你反复忘记、需要重点复习。',
        style: TextStyle(fontSize: 13, height: 1.6),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('知道了')),
      ],
    ),
  );
}

void _showHintPublic(BuildContext context, WordEntry entry) => _showHint(context, entry);

class _DateChip extends StatelessWidget {
  const _DateChip({required this.date, required this.index, this.isFirst = false});

  final String date;
  final int index;
  final bool isFirst;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: isFirst
            ? theme.colorScheme.primaryContainer
            : theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: isFirst
              ? theme.colorScheme.primary.withValues(alpha: 0.4)
              : theme.colorScheme.outlineVariant,
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            date,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: isFirst
                  ? theme.colorScheme.onPrimaryContainer
                  : theme.colorScheme.onSurfaceVariant,
            ),
          ),
          Text(
            isFirst ? '第 1 次 · 首次' : '第 $index 次',
            style: TextStyle(
              fontSize: 10,
              color: theme.colorScheme.outline,
            ),
          ),
        ],
      ),
    );
  }
}

class _ExplainBox extends StatelessWidget {
  const _ExplainBox({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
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
              count <= 1
                  ? '这是这个词第一次记录。如果之后它又被扫进云端，次数会 +1。'
                  : '这个词已被重新加入 $count 次，说明反复忘记，建议重点复习。',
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

/// 供外部（列表里的 ⓘ）复用
Future<void> showCountHint(BuildContext context, WordEntry entry) async {
  _showHintPublic(context, entry);
}
