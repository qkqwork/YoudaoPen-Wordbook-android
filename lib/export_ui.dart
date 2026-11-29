import 'dart:typed_data';

import 'package:flutter/material.dart';

import 'core.dart';
import 'export.dart';

enum ExportFormat { pdf, docx }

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

/// 导出流程：选排序 → 选格式 → 生成 → 系统分享。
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
  final sorted = sortWords(items, order);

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
                Text('${sorted.length} 个单词',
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
          const SizedBox(height: 8),
        ],
      ),
    ),
  );
  if (format == null || !context.mounted) return;

  final messenger = ScaffoldMessenger.of(context);
  final navigator = Navigator.of(context);
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const AlertDialog(
      content: Row(
        children: [
          SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5)),
          SizedBox(width: 16),
          Text('正在生成…'),
        ],
      ),
    ),
  );

  try {
    Uint8List bytes;
    String ext;
    if (format == ExportFormat.pdf) {
      final out = await buildPdf(
        items: sorted,
        title: title,
        subtitle: wordSortLabel(order),
      );
      if (out == null) throw Exception('PDF 生成失败');
      bytes = out;
      ext = 'pdf';
    } else {
      bytes = buildDocx(
        items: sorted,
        title: title,
        subtitle: wordSortLabel(order),
      );
      ext = 'docx';
    }
    final file = await writeTempFile(bytes, '${safeFileName(title)}.$ext');
    navigator.pop(); // 关掉进度框
    await shareFile(file, text: title);
    messenger.showSnackBar(
      SnackBar(content: Text('已生成 ${sorted.length} 个单词的 $ext 文件')),
    );
  } catch (e) {
    navigator.pop();
    messenger.showSnackBar(SnackBar(content: Text('导出失败：$e')));
  }
}
