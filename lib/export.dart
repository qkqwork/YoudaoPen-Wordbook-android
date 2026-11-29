import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';

import 'core.dart';

String _esc(String s) => s
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&apos;');

// ---------------------------------------------------------------------------
// DOCX（手写 OOXML，不依赖额外模板）
// ---------------------------------------------------------------------------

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
// PDF（走系统 WebView 打印，中文用系统字体，不需要打包字体文件）
// ---------------------------------------------------------------------------

String buildHtml({
  required List<WordItem> items,
  required String title,
  String subtitle = '',
}) {
  final now = DateFormat('yyyy-MM-dd HH:mm').format(DateTime.now());
  final meta = '共 ${items.length} 个单词 ｜ 导出于 $now'
      '${subtitle.isEmpty ? '' : ' ｜ 排序：$subtitle'}';
  final rows = StringBuffer();
  for (var i = 0; i < items.length; i++) {
    final w = items[i];
    rows.write('<tr><td class="n">${i + 1}</td>'
        '<td class="w">${_esc(w.word)}</td>'
        '<td>${_esc(w.trans)}</td></tr>');
  }
  return '''<!DOCTYPE html>
<html><head><meta charset="utf-8"/>
<style>
  body{font-family:"Noto Sans CJK SC","Noto Sans SC","Source Han Sans SC","Microsoft YaHei",sans-serif;
       font-size:11pt;color:#222;margin:0;}
  h1{font-size:19pt;margin:0 0 2mm;color:#1F4E79;}
  .meta{color:#666;font-size:9pt;margin-bottom:5mm;}
  table{width:100%;border-collapse:collapse;}
  th,td{border:0.3mm solid #ccc;padding:1.2mm 2mm;vertical-align:top;text-align:left;}
  th{background:#1F4E79;color:#fff;}
  td.n{width:8mm;color:#888;text-align:center;}
  td.w{width:42mm;font-weight:600;}
  tr:nth-child(even) td{background:#F2F6FB;}
</style></head>
<body>
  <h1>${_esc(title)}</h1>
  <div class="meta">$meta</div>
  <table><thead><tr><th>#</th><th>单词</th><th>释义</th></tr></thead>
  <tbody>$rows</tbody></table>
</body></html>''';
}

Future<Uint8List?> buildPdf({
  required List<WordItem> items,
  required String title,
  String subtitle = '',
}) {
  return Printing.convertHtml(
    html: buildHtml(items: items, title: title, subtitle: subtitle),
  );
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
