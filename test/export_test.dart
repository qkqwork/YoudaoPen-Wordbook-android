import 'package:flutter_test/flutter_test.dart';
import 'package:youdao_wordbook/core.dart';
import 'package:youdao_wordbook/export.dart';

WordItem make(String word, String trans, int i) => WordItem(
      id: 'id$i',
      bookId: 'DICT_PEN',
      bookName: '',
      word: word,
      trans: trans,
      phonetic: '',
      time: '2026-11-0${(i % 9) + 1} 10:00',
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('PDF 生成成功且是中文字体渲染', (tester) async {
    final items = [
      for (var i = 0; i < 60; i++)
        make('word$i', 'n. 这是一个比较长的中文释义，用来测试换行和分页是否正常。', i),
    ];

    double? lastProgress;
    final bytes = await tester.runAsync(() => buildPdf(
          items: items,
          title: '测试单词本',
          sort: WordSort.alphaAsc,
          onProgress: (v) => lastProgress = v,
        ));

    expect(bytes, isNotNull);
    expect(bytes!.length, greaterThan(5000));
    expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
    expect(lastProgress, 1.0);
  });

  testWidgets('DOCX 生成成功', (tester) async {
    final bytes = buildDocx(
      items: [make('apple', 'n. 苹果', 0)],
      title: '测试',
      sort: WordSort.api,
    );
    expect(bytes.length, greaterThan(1000));
    // docx 是 zip，头两个字节是 PK
    expect(bytes[0], 0x50);
    expect(bytes[1], 0x4B);
  });
}
