import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import 'core.dart';
import 'export.dart';

enum ExportFormat { pdf, docx, markdown }

/// 让用户选排序方式；返回 null 表示取消。
Future<WordSort?> pickWordSort(
  BuildContext context, {
  WordSort current = WordSort.api,
}) {
  return showModalBottomSheet<WordSort>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 4, 20, 8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text('排序方式',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
            ),
          ),
          for (final mode in WordSort.values)
            ListTile(
              title: Text(wordSortLabel(mode)),
              trailing: mode == current
                  ? const Icon(Icons.check, color: Color(0xFF1F4E79))
                  : null,
              onTap: () => Navigator.pop(ctx, mode),
            ),
          const SizedBox(height: 8),
        ],
      ),
    ),
  );
}

/// 导出流程：选排序 → 选格式 → 生成（带进度）→ 系统分享。
Future<void> exportWords(
  BuildContext context, {
  required List<WordItem> items,
  required String title,
  WordSort defaultSort = WordSort.api,
}) async {
  if (items.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('没有可导出的单词')),
    );
    return;
  }

  final order = await pickWordSort(context, current: defaultSort);
  if (order == null || !context.mounted) return;

  final format = await showModalBottomSheet<ExportFormat>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
            child: Row(
              children: [
                const Expanded(
                  child: Text('导出格式',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                ),
                Text('${items.length} 个单词',
                    style: const TextStyle(color: Colors.grey, fontSize: 12)),
              ],
            ),
          ),
          ListTile(
            leading: const Icon(Icons.picture_as_pdf_outlined, color: Colors.redAccent),
            title: const Text('PDF'),
            subtitle: const Text('排版好看，适合打印和分享'),
            onTap: () => Navigator.pop(ctx, ExportFormat.pdf),
          ),
          ListTile(
            leading: const Icon(Icons.description_outlined, color: Colors.blue),
            title: const Text('Word (.docx)'),
            subtitle: const Text('可以继续编辑，Excel/Word 都能打开'),
            onTap: () => Navigator.pop(ctx, ExportFormat.docx),
          ),
          ListTile(
            leading: const Icon(Icons.code, color: Colors.teal),
            title: const Text('Markdown (.md)'),
            subtitle: const Text('纯文本表格，方便贴给 AI 做个性化分析'),
            onTap: () => Navigator.pop(ctx, ExportFormat.markdown),
          ),
          const SizedBox(height: 8),
        ],
      ),
    ),
  );
  if (format == null || !context.mounted) return;

  final messenger = ScaffoldMessenger.of(context);
  final navigator = Navigator.of(context);
  final progress = ValueNotifier<double>(0);
  final label = format == ExportFormat.pdf ? 'PDF' : 'Word';

  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => AlertDialog(
      title: Row(
        children: [
          Expanded(child: Text('正在生成 $label')),
          const SizedBox(width: 8),
        ],
      ),
      content: ValueListenableBuilder<double>(
        valueListenable: progress,
        builder: (_, value, __) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            LinearProgressIndicator(
              value: value > 0 && value < 1 ? value : null,
              minHeight: 6,
              borderRadius: BorderRadius.circular(3),
            ),
            const SizedBox(height: 12),
            Text(
              '${items.length} 个单词 ｜ ${(value * 100).clamp(0, 100).toStringAsFixed(0)}%',
              style: const TextStyle(fontSize: 12, color: Colors.grey),
            ),
          ],
        ),
      ),
    ),
  );

  try {
    Uint8List bytes;
    String ext;
    if (format == ExportFormat.pdf) {
      bytes = await buildPdf(
        items: items,
        title: title,
        sort: order,
        onProgress: (v) => progress.value = v,
      );
      ext = 'pdf';
    } else if (format == ExportFormat.markdown) {
      progress.value = 0.4;
      final text = buildMarkdown(items: items, title: title, sort: order);
      bytes = Uint8List.fromList(utf8.encode(text));
      progress.value = 1;
      ext = 'md';
    } else {
      progress.value = 0.3;
      bytes = buildDocx(items: items, title: title, sort: order);
      progress.value = 1;
      ext = 'docx';
    }
    final file = await writeTempFile(bytes, '${safeFileName(title)}.$ext');
    navigator.pop(); // 关掉进度框
    await shareFile(file, text: title);
    messenger.showSnackBar(
      SnackBar(content: Text('已生成 ${items.length} 个单词的 $ext 文件')),
    );
  } catch (e) {
    navigator.pop();
    messenger.showSnackBar(SnackBar(content: Text('导出失败：$e')));
  }
}
