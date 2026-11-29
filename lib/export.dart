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
// DOCX（手写 OOXML，不依赖额外模板）
// ---------------------------------------------------------------------------

/// XML 转义（Word 文档里所有文本都要过一遍）
String _esc(String s) => s
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&apos;');

String _run(String text, {bool bold = false, int size = 21}) {
  final props = StringBuffer()
    ..write('<w:rPr>')
    ..write('<w:rFonts w:ascii="Calibri" w:hAnsi="Calibri" w:eastAsia="宋体"/>')
    ..write(bold ? '<w:b/>' : '')
    ..write('<w:sz w:val="$size"/><w:szCs w:val="$size"/>')
    ..write('</w:rPr>');
  return '<w:r>$props<w:t xml:space="preserve">${_esc(text)}</w:t></w:r>';
}

String _para(String inner, {String align = 'left', int spacing = 60}) {
  return '<w:p><w:pPr><w:spacing w:after="$spacing"/>'
      '<w:jc w:val="$align"/></w:pPr>$inner</w:p>';
}

String _cell(String text, {required int pct, bool bold = false, String fill = ''}) {
  final shade = fill.isEmpty ? '' : '<w:shd w:val="clear" w:color="auto" w:fill="$fill"/>';
  return '<w:tc><w:tcPr><w:tcW w:w="$pct" w:type="pct"/>$shade'
      '<w:vAlign w:val="center"/></w:tcPr>'
      '${_para(_run(text, bold: bold), spacing: 20)}</w:tc>';
}

String _docxXml(List<WordItem> items, String title, String subtitle) {
  final now = DateFormat('yyyy-MM-dd HH:mm').format(DateTime.now());
  final meta = '共 ${items.length} 个单词 ｜ 导出于 $now'
      '${subtitle.isEmpty ? '' : ' ｜ 排序：$subtitle'}';
  final b = StringBuffer()
    ..write('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
    ..write('<w:document '
        'xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" '
        'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">')
    ..write('<w:body>');

  b.write(_para(_run(title, bold: true, size: 36), spacing: 120));
  b.write(_para(_run(meta, size: 18), spacing: 240));

  b.write('<w:tbl><w:tblPr><w:tblW w:w="5000" w:type="pct"/>'
      '<w:tblBorders>'
      '<w:top w:val="single" w:sz="4" w:color="BFBFBF"/>'
      '<w:left w:val="single" w:sz="4" w:color="BFBFBF"/>'
      '<w:bottom w:val="single" w:sz="4" w:color="BFBFBF"/>'
      '<w:right w:val="single" w:sz="4" w:color="BFBFBF"/>'
      '<w:insideH w:val="single" w:sz="4" w:color="BFBFBF"/>'
      '<w:insideV w:val="single" w:sz="4" w:color="BFBFBF"/>'
      '</w:tblBorders></w:tblPr>'
      '<w:tblGrid><w:gridCol w:w="700"/><w:gridCol w:w="3200"/>'
      '<w:gridCol w:w="3000"/></w:tblGrid>');

  b.write('<w:tr>'
      '${_cell('#', pct: 500, bold: true, fill: '1F4E79')}'
      '${_cell('单词', pct: 2300, bold: true, fill: '1F4E79')}'
      '${_cell('释义', pct: 2200, bold: true, fill: '1F4E79')}'
      '</w:tr>');

  for (var i = 0; i < items.length; i++) {
    final w = items[i];
    final fill = i.isEven ? 'F2F6FB' : 'FFFFFF';
    b.write('<w:tr>'
        '${_cell('${i + 1}', pct: 500, fill: fill)}'
        '${_cell(w.word, pct: 2300, fill: fill)}'
        '${_cell(w.trans, pct: 2200, fill: fill)}'
        '</w:tr>');
  }
  b.write('</w:tbl>');
  b.write(_para('', spacing: 0));
  b.write('<w:sectPr><w:pgSz w:w="11906" w:h="16838"/>'
      '<w:pgMar w:top="1134" w:right="1134" w:bottom="1134" w:left="1134" '
      'w:header="720" w:footer="720" w:gutter="0"/></w:sectPr>');
  b.write('</w:body></w:document>');
  return b.toString();
}

Uint8List buildDocx({
  required List<WordItem> items,
  required String title,
  String subtitle = '',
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

  final archive = Archive();
  void add(String name, String content) {
    final bytes = utf8.encode(content);
    archive.addFile(ArchiveFile(name, bytes.length, bytes));
  }

  add('[Content_Types].xml', contentTypes);
  add('_rels/.rels', rels);
  add('word/document.xml', _docxXml(items, title, subtitle));

  final zipped = ZipEncoder().encode(archive);
  return Uint8List.fromList(zipped ?? const []);
}

// ---------------------------------------------------------------------------
// PDF（纯 Dart 生成，内置思源黑体子集字体，不依赖 WebView 打印引擎）
// ---------------------------------------------------------------------------

pw.Font? _cjkFont;

Future<pw.Font> _loadCjkFont() async {
  if (_cjkFont != null) return _cjkFont!;
  final data = await rootBundle.load('assets/fonts/NotoSansSC.ttf');
  _cjkFont = pw.Font.ttf(data);
  return _cjkFont!;
}

/// [onProgress] 会收到 0.0 ~ 1.0 的进度，用于界面上的进度条。
Future<Uint8List> buildPdf({
  required List<WordItem> items,
  required String title,
  String subtitle = '',
  void Function(double value)? onProgress,
}) async {
  onProgress?.call(0.02);
  final font = await _loadCjkFont();
  onProgress?.call(0.10);

  final now = DateFormat('yyyy-MM-dd HH:mm').format(DateTime.now());
  final meta = '共 ${items.length} 个单词 ｜ 导出于 $now'
      '${subtitle.isEmpty ? '' : ' ｜ 排序：$subtitle'}';

  final doc = pw.Document(
    theme: pw.ThemeData.withFont(base: font, bold: font),
  );

  final widgets = <pw.Widget>[
    pw.Text(title, style: pw.TextStyle(fontSize: 19, fontWeight: pw.FontWeight.bold)),
    pw.SizedBox(height: 2),
    pw.Text(meta, style: const pw.TextStyle(fontSize: 8.5, color: PdfColors.grey700)),
    pw.SizedBox(height: 8),
  ];

  // 表格按块拆开，MultiPage 才能在页与页之间自动分页
  const perChunk = 18;
  final total = items.length;
  for (var i = 0; i < total; i += perChunk) {
    final end = (i + perChunk < total) ? i + perChunk : total;
    final chunk = items.sublist(i, end);
    widgets.add(
      pw.TableHelper.fromTextArray(
        headers: i == 0 ? const ['#', '单词', '释义'] : null,
        data: [
          for (var j = 0; j < chunk.length; j++)
            ['${i + j + 1}', chunk[j].word, chunk[j].trans],
        ],
        headerDecoration: const pw.BoxDecoration(color: PdfColor.fromInt(0xFF1F4E79)),
        headerStyle: pw.TextStyle(
          color: PdfColors.white,
          fontSize: 9,
          fontWeight: pw.FontWeight.bold,
        ),
        cellStyle: const pw.TextStyle(fontSize: 9),
        cellAlignments: {
          0: pw.Alignment.center,
          1: pw.Alignment.centerLeft,
          2: pw.Alignment.centerLeft,
        },
        columnWidths: {
          0: const pw.FixedColumnWidth(24),
          1: const pw.FixedColumnWidth(118),
          2: const pw.FlexColumnWidth(),
        },
        cellPadding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 3),
        border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.4),
        oddRowDecoration: const pw.BoxDecoration(color: PdfColor.fromInt(0xFFF2F6FB)),
      ),
    );
    widgets.add(pw.SizedBox(height: 10));
    onProgress?.call(0.10 + 0.55 * (end / total));
  }

  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.fromLTRB(28, 28, 28, 26),
      build: (_) => widgets,
      footer: (ctx) => pw.Align(
        alignment: pw.Alignment.centerRight,
        child: pw.Text(
          '${ctx.pageNumber} / ${ctx.pagesCount}',
          style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey600),
        ),
      ),
    ),
  );

  onProgress?.call(0.70);
  final bytes = await doc.save();
  onProgress?.call(1.0);
  return bytes;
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
