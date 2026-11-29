import 'package:flutter_test/flutter_test.dart';
import 'package:youdao_wordbook/core.dart';

void main() {
  test('Book 解析兼容 bookId/name', () {
    final b = Book.fromJson({'bookId': 'b1', 'bookName': '词典笔', 'wordCount': 12});
    expect(b.id, 'b1');
    expect(b.name, '词典笔');
    expect(b.count, 12);
  });

  test('WordItem 解析与时间格式化', () {
    final w = WordItem.fromJson({
      'itemId': 'i1',
      'bookId': 'b1',
      'word': 'apple',
      'trans': 'n. 苹果',
      'modifiedTime': 1700000000000,
    });
    expect(w.word, 'apple');
    expect(w.trans, 'n. 苹果');
    expect(w.time, startsWith('2023-11-15'));
  });

  test('毫秒/秒时间戳都能格式化', () {
    expect(formatYoudaoTime(1700000000), startsWith('2023-11-15'));
    expect(formatYoudaoTime(1700000000000), startsWith('2023-11-15'));
  });

  test('按字母排序不区分大小写', () {
    final items = [
      WordItem.fromJson({'word': 'banana'}),
      WordItem.fromJson({'word': 'Apple'}),
      WordItem.fromJson({'word': 'cherry'}),
    ];
    final sorted = sortWords(items, WordSort.alphaAsc);
    expect(sorted.map((e) => e.word).toList(), ['Apple', 'banana', 'cherry']);
  });

  test('按时间排序，空时间沉底', () {
    WordItem make(String word, String time) => WordItem(
          id: word,
          bookId: 'b1',
          bookName: '',
          word: word,
          trans: '',
          phonetic: '',
          time: time,
        );
    final items = [
      make('a', '2026-01-02 10:00'),
      make('b', '2026-03-04 09:00'),
      make('c', ''),
    ];
    expect(
      sortWords(items, WordSort.timeDesc).map((e) => e.word).toList(),
      ['b', 'a', 'c'],
    );
    expect(
      sortWords(items, WordSort.timeAsc).map((e) => e.word).toList(),
      ['a', 'b', 'c'],
    );
  });

  test('默认顺序不改动原列表', () {
    final items = [
      WordItem.fromJson({'word': 'z'}),
      WordItem.fromJson({'word': 'a'}),
    ];
    final sorted = sortWords(items, WordSort.api);
    expect(sorted.map((e) => e.word).toList(), ['z', 'a']);
  });

  test('Cookie 同名去重，后出现的覆盖', () {
    final s = YoudaoApi.normalizeCookie('a=1; b=2; a=3');
    expect(s, 'a=3; b=2');
  });
}
