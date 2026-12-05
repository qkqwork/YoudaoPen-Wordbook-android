import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';

import 'core.dart';

// ---------------------------------------------------------------------------
// 分表规则
// ---------------------------------------------------------------------------

/// 导出时的一个表格：表头 + 内容
class ExportSection {
  const ExportSection(this.title, this.items);

  final String title;
  final List<WordItem> items;
}

String _dayOf(String time) {
  if (time.length >= 10) return time.substring(0, 10);
  return '未知日期';
}

/// 按排序方式把单词拆成多张表
List<ExportSection> buildSections(List<WordItem> sorted, WordSort mode) {
  switch (mode) {
    case WordSort.alphaAsc:
      return _byLetter(sorted);
    case WordSort.timeAsc:
    case WordSort.timeDesc:
      return _byDate(sorted);
    case WordSort.suspiciousFirst:
      final bad = sorted.where(isSuspiciousWord).toList();
      final good = sorted.where((w) => !isSuspiciousWord(w)).toList();
      return [
        if (bad.isNotEmpty) ExportSection('疑似非单词（${bad.length}）', bad),
        if (good.isNotEmpty) ExportSection('常规单词（${good.length}）', good),
      ];
    case WordSort.api:
      return [ExportSection('全部单词（${sorted.length}）', sorted)];
  }
}

List<ExportSection> _byLetter(List<WordItem> items) {
  final groups = <String, List<WordItem>>{};
  for (final w in items) {
    final word = w.word.trim();
    final first = word.isEmpty ? '' : word[0];
    String key;
    if (RegExp(r'[A-Za-z]').hasMatch(first)) {
      key = first.toUpperCase();
    } else if (RegExp(r'[\u4e00-\u9fff]').hasMatch(first)) {
      key = '中文';
    } else {
      key = '其他';
    }
    groups.putIfAbsent(key, () => []).add(w);
  }

  final out = <ExportSection>[];
  final letters = groups.keys.where((k) => k.length == 1).toList()..sort();
  for (final k in letters) {
    out.add(ExportSection(k, groups[k]!));
  }
  if (groups.containsKey('其他')) {
    out.add(ExportSection('其他', groups['其他']!));
  }
  if (groups.containsKey('中文')) {
    out.add(ExportSection('中文', groups['中文']!));
  }
  return out;
}

/// 日期分表规则：
/// - 单日超过 10 个词：这一天单独一张表
/// - 否则按天累计，本表达到 7 天或 30 个词就换新表
/// - 表头写单日日期，或日期范围
List<ExportSection> _byDate(List<WordItem> items) {
  final days = <String, List<WordItem>>{};
  final order = <String>[];
  for (final w in items) {
    final d = _dayOf(w.time);
    if (!days.containsKey(d)) {
      days[d] = [];
      order.add(d);
    }
    days[d]!.add(w);
  }

  final out = <ExportSection>[];
  var cur = <WordItem>[];
  final curDays = <String>[];

  String titleOf(List<String> ds) {
    if (ds.length == 1) return ds.first;
    final start = ds.first;
    final end = ds.last;
    return start.substring(0, 7) == end.substring(0, 7)
        ? '$start ~ ${end.substring(5)}'
        : '$start ~ $end';
  }

  void flush() {
    if (cur.isEmpty) return;
    out.add(ExportSection(titleOf(curDays), List.of(cur)));
    cur = <WordItem>[];
    curDays.clear();
  }

  for (final d in order) {
    final list = days[d]!;
    if (list.length > 10) {
      flush();
      out.add(ExportSection(d, List.of(list)));
      continue;
    }
    if (curDays.length >= 7 || (cur.isNotEmpty && cur.length + list.length > 30)) {
      flush();
    }
    curDays.add(d);
    cur.addAll(list);
  }
  flush();
  return out;
}

// ---------------------------------------------------------------------------
// DOCX（手写 OOXML，不依赖额外模板）
// ---------------------------------------------------------------------------

String _esc(String s) => s
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&apos;');

String _run(String text, {bool bold = false, int size = 21, String color = '', bool white = false}) {
  final props = StringBuffer()
    ..write('<w:rPr>')
    ..write('<w:rFonts w:ascii="Calibri" w:hAnsi="Calibri" w:eastAsia="宋体"/>')
    ..write(bold ? '<w:b/>' : '')
    ..write(white ? '<w:color w:val="FFFFFF"/>' : (color.isEmpty ? '' : '<w:color w:val="$color"/>'))
    ..write('<w:sz w:val="$size"/><w:szCs w:val="$size"/>')
    ..write('</w:rPr>');
  return '<w:r>$props<w:t xml:space="preserve">${_esc(text)}</w:t></w:r>';
}

String _para(String inner, {String align = 'left', int spacing = 60, String shading = ''}) {
  final shd = shading.isEmpty ? '' : '<w:shd w:val="clear" w:color="auto" w:fill="$shading"/>';
  return '<w:p><w:pPr><w:spacing w:after="$spacing"/>$shd'
      '<w:jc w:val="$align"/></w:pPr>$inner</w:p>';
}

String _cell(String text, {required int pct, bool bold = false, String fill = '', int size = 24}) {
  final shade = fill.isEmpty ? '' : '<w:shd w:val="clear" w:color="auto" w:fill="$fill"/>';
  return '<w:tc><w:tcPr><w:tcW w:w="$pct" w:type="pct"/>$shade'
      '<w:vAlign w:val="center"/></w:tcPr>'
      '${_para(_run(text, bold: bold, size: size), spacing: 40)}</w:tc>';
}

String _docxTable(List<WordItem> items) {
  final b = StringBuffer()
    ..write('<w:tbl><w:tblPr><w:tblW w:w="5000" w:type="pct"/>'
        '<w:tblBorders>'
        '<w:top w:val="single" w:sz="4" w:color="BFBFBF"/>'
        '<w:left w:val="single" w:sz="4" w:color="BFBFBF"/>'
        '<w:bottom w:val="single" w:sz="4" w:color="BFBFBF"/>'
        '<w:right w:val="single" w:sz="4" w:color="BFBFBF"/>'
        '<w:insideH w:val="single" w:sz="4" w:color="BFBFBF"/>'
        '<w:insideV w:val="single" w:sz="4" w:color="BFBFBF"/>'
        '</w:tblBorders>'
        '<w:tblCellMar>'
        '<w:top w:w="60" w:type="dxa"/><w:left w:w="120" w:type="dxa"/>'
        '<w:bottom w:w="60" w:type="dxa"/><w:right w:w="120" w:type="dxa"/>'
        '</w:tblCellMar>'
        '</w:tblPr>'
        '<w:tblGrid><w:gridCol w:w="700"/><w:gridCol w:w="3200"/>'
        '<w:gridCol w:w="3000"/></w:tblGrid>')
    ..write('<w:tr><w:trPr><w:tblHeader/></w:trPr>'
        '${_cell('#', pct: 500, bold: true, fill: '1F4E79', size: 22)}'
        '${_cell('单词', pct: 2300, bold: true, fill: '1F4E79', size: 22)}'
        '${_cell('释义', pct: 2200, bold: true, fill: '1F4E79', size: 22)}'
        '</w:tr>');

  for (var i = 0; i < items.length; i++) {
    final w = items[i];
    final fill = i.isEven ? 'F2F6FB' : 'FFFFFF';
    b.write('<w:tr>'
        '${_cell('${i + 1}', pct: 500, fill: fill, size: 22)}'
        '${_cell(w.word, pct: 2300, bold: true, fill: fill, size: 25)}'
        '${_cell(w.trans, pct: 2200, fill: fill, size: 23)}'
        '</w:tr>');
  }
  b.write('</w:tbl>');
  return b.toString();
}

String _docxXml(List<ExportSection> sections, String title, String subtitle) {
  final now = DateFormat('yyyy-MM-dd HH:mm').format(DateTime.now());
  final count = sections.fold<int>(0, (n, s) => n + s.items.length);
  final meta = '共 $count 个单词 ｜ 导出于 $now'
      '${subtitle.isEmpty ? '' : ' ｜ 排序：$subtitle'}';
  final b = StringBuffer()
    ..write('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
    ..write('<w:document '
        'xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" '
        'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">')
    ..write('<w:body>');

  b.write(_para(_run(title, bold: true, size: 44, white: true), spacing: 120,
      shading: '1F4E79'));
  b.write(_para(_run(meta, size: 20, white: true), spacing: 260,
      shading: '1F4E79'));

  for (final s in sections) {
    b.write(_para(_run(s.title, bold: true, size: 28, color: '1F4E79'),
        spacing: 80, shading: 'EAF1FA'));
    b.write(_docxTable(s.items));
    b.write(_para('', spacing: 160));
  }

  b.write('<w:sectPr><w:pgSz w:w="11906" w:h="16838"/>'
      '<w:pgMar w:top="1134" w:right="1134" w:bottom="1134" w:left="1134" '
      'w:header="720" w:footer="720" w:gutter="0"/></w:sectPr>');
  b.write('</w:body></w:document>');
  return b.toString();
}

Uint8List buildDocx({
  required List<WordItem> items,
  required String title,
  WordSort sort = WordSort.api,
}) {
  const contentTypes = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
      '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
      '<Default Extension="xml" ContentType="application/xml"/>'
      '<Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>'
      '</Types>';

  const rels = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>'
      '</Relationships>';

  final sorted = sortWords(items, sort);
  final sections = buildSections(sorted, sort);

  final archive = Archive();
  void add(String name, String content) {
    final bytes = utf8.encode(content);
    archive.addFile(ArchiveFile(name, bytes.length, bytes));
  }

  add('[Content_Types].xml', contentTypes);
  add('_rels/.rels', rels);
  add('word/document.xml', _docxXml(sections, title, wordSortLabel(sort)));

  final zipped = ZipEncoder().encode(archive);
  return Uint8List.fromList(zipped ?? const []);
}

// ---------------------------------------------------------------------------
// PDF（纯 Dart 生成，内置思源黑体，不依赖 WebView 打印引擎）
// ---------------------------------------------------------------------------

pw.Font? _cjkFont;

Future<pw.Font> _loadCjkFont() async {
  if (_cjkFont != null) return _cjkFont!;
  final data = await rootBundle.load('assets/fonts/NotoSansSC.ttf');
  _cjkFont = pw.Font.ttf(data);
  return _cjkFont!;
}

pw.Widget _pdfCell(
  String text, {
  bool header = false,
  bool bold = false,
  pw.TextAlign align = pw.TextAlign.left,
}) {
  return pw.Padding(
    padding: pw.EdgeInsets.symmetric(horizontal: 6, vertical: header ? 7 : 8),
    child: pw.Text(
      text,
      textAlign: align,
      style: pw.TextStyle(
        fontSize: header ? 12 : 11,
        color: header ? PdfColors.white : PdfColors.black,
        fontWeight: header || bold ? pw.FontWeight.bold : pw.FontWeight.normal,
      ),
    ),
  );
}

/// 一整张表：表头用 repeat:true，跨页时自动重复表头，不会错行
pw.Widget _pdfTable(List<WordItem> items) {
  return pw.Table(
    border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.5),
    columnWidths: {
      0: const pw.FixedColumnWidth(30),
      1: const pw.FixedColumnWidth(130),
      2: const pw.FlexColumnWidth(),
    },
    children: [
      pw.TableRow(
        repeat: true,
        decoration: const pw.BoxDecoration(color: PdfColor.fromInt(0xFF1F4E79)),
        children: [
          _pdfCell('#', header: true, align: pw.TextAlign.center),
          _pdfCell('单词', header: true),
          _pdfCell('释义', header: true),
        ],
      ),
      for (var i = 0; i < items.length; i++)
        pw.TableRow(
          decoration: i.isEven
              ? const pw.BoxDecoration(color: PdfColor.fromInt(0xFFF2F6FB))
              : null,
          children: [
            _pdfCell('${i + 1}', align: pw.TextAlign.center),
            _pdfCell(items[i].word, bold: true),
            _pdfCell(items[i].trans),
          ],
        ),
    ],
  );
}

Future<Uint8List> buildPdf({
  required List<WordItem> items,
  required String title,
  WordSort sort = WordSort.api,
  void Function(double value)? onProgress,
}) async {
  onProgress?.call(0.02);
  final font = await _loadCjkFont();
  onProgress?.call(0.10);

  final sorted = sortWords(items, sort);
  final sections = buildSections(sorted, sort);

  final now = DateFormat('yyyy-MM-dd HH:mm').format(DateTime.now());
  final meta = '共 ${sorted.length} 个单词 ｜ 导出于 $now ｜ 排序：${wordSortLabel(sort)}';

  final doc = pw.Document(theme: pw.ThemeData.withFont(base: font, bold: font));

  // 页眉式标题块：主题色竖条 + 大标题 + 元信息
  final headerBlock = pw.Container(
    margin: const pw.EdgeInsets.only(bottom: 14),
    padding: const pw.EdgeInsets.fromLTRB(14, 12, 14, 12),
    decoration: pw.BoxDecoration(
      color: PdfColor.fromInt(0xFF1F4E79),
      borderRadius: pw.BorderRadius.circular(8),
    ),
    child: pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Text(title,
            style: pw.TextStyle(
                fontSize: 22,
                fontWeight: pw.FontWeight.bold,
                color: PdfColors.white)),
        pw.SizedBox(height: 4),
        pw.Text(meta,
            style: const pw.TextStyle(fontSize: 9.5, color: PdfColors.grey300)),
      ],
    ),
  );

  final widgets = <pw.Widget>[headerBlock];

  for (var i = 0; i < sections.length; i++) {
    final s = sections[i];
    widgets
      ..add(pw.Container(
        margin: const pw.EdgeInsets.only(bottom: 6),
        child: pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.center,
          children: [
            pw.Container(
              width: 4,
              height: 18,
              decoration: const pw.BoxDecoration(
                color: PdfColor.fromInt(0xFF1F4E79),
                borderRadius: pw.BorderRadius.horizontal(
                  left: pw.Radius.circular(2),
                  right: pw.Radius.circular(2),
                ),
              ),
            ),
            pw.SizedBox(width: 8),
            pw.Expanded(
              child: pw.Container(
                padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: const pw.BoxDecoration(color: PdfColor.fromInt(0xFFEAF1FA)),
                child: pw.Text(s.title,
                    style: pw.TextStyle(
                        fontSize: 13,
                        fontWeight: pw.FontWeight.bold,
                        color: PdfColor.fromInt(0xFF1F4E79))),
              ),
            ),
          ],
        ),
      ))
      ..add(_pdfTable(s.items))
      ..add(pw.SizedBox(height: 18));
    onProgress?.call(0.10 + 0.6 * ((i + 1) / sections.length));
  }

  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.fromLTRB(28, 26, 28, 30),
      build: (_) => widgets,
      footer: (ctx) => pw.Container(
        alignment: pw.Alignment.center,
        padding: const pw.EdgeInsets.only(top: 6),
        decoration: const pw.BoxDecoration(
          border: pw.Border(
            top: pw.BorderSide(color: PdfColors.grey400, width: 0.5),
          ),
        ),
        child: pw.Text(
          '${ctx.pageNumber} / ${ctx.pagesCount}',
          style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey600),
        ),
      ),
    ),
  );

  onProgress?.call(0.75);
  final bytes = await doc.save();
  onProgress?.call(1.0);
  return bytes;
}

// ---------------------------------------------------------------------------
// Markdown（便于贴给 AI 做个性化分析）
// ---------------------------------------------------------------------------

String buildMarkdown({
  required List<WordItem> items,
  required String title,
  WordSort sort = WordSort.api,
}) {
  final sorted = sortWords(items, sort);
  final sections = buildSections(sorted, sort);
  final now = DateFormat('yyyy-MM-dd HH:mm').format(DateTime.now());

  final b = StringBuffer()
    ..writeln('# $title')
    ..writeln()
    ..writeln('> 共 ${sorted.length} 个单词 ｜ 导出于 $now ｜ 排序：${wordSortLabel(sort)}')
    ..writeln()
    ..writeln('> 说明：本文件由「词典笔单词本」导出，供 AI 做个性化学习分析。')
    ..writeln();

  for (final s in sections) {
    b
      ..writeln('## ${s.title}（${s.items.length}）')
      ..writeln()
      ..writeln('| # | 单词 | 释义 |')
      ..writeln('| --- | --- | --- |');
    for (var i = 0; i < s.items.length; i++) {
      final w = s.items[i];
      final trans = w.trans.replaceAll('\n', '<br>').replaceAll('|', '\\|');
      final word = w.word.replaceAll('|', '\\|');
      b.writeln('| ${i + 1} | $word | $trans |');
    }
    b.writeln();
  }

  return b.toString();
}

// ---------------------------------------------------------------------------
// 落盘 + 分享
// ---------------------------------------------------------------------------

String safeFileName(String raw) {
  final cleaned = raw.replaceAll(RegExp(r'[\\/:*?"<>|\s]'), '_').trim();
  return cleaned.isEmpty ? 'wordbook' : cleaned;
}

Future<File> writeTempFile(Uint8List bytes, String name) async {
  final dir = await getTemporaryDirectory();
  final file = File('${dir.path}/$name');
  await file.writeAsBytes(bytes, flush: true);
  return file;
}

Future<void> shareFile(File file, {String? text}) async {
  await Share.shareXFiles([XFile(file.path)], text: text);
}
