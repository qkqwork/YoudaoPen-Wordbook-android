import 'package:flutter_test/flutter_test.dart';
import 'package:youdao_wordbook/core.dart';
import 'package:youdao_wordbook/export.dart';

WordItem w(String word, {String trans = 'n. 释义', String time = '2026-11-01 10:00'}) =>
    WordItem(
      id: word,
      bookId: 'b',
      bookName: '',
      word: word,
      trans: trans,
      phonetic: '',
      time: time,
    );

void main() {
  group('按字母分表', () {
    test('A-Z 顺序，其他与中文在末尾', () {
      final items = [
        w('banana'),
        w('apple'),
        w('123'),
        w('中文词'),
        w('Apple'),
      ];
      final sections = buildSections(sortWords(items, WordSort.alphaAsc), WordSort.alphaAsc);
      expect(sections.map((s) => s.title).toList(), ['A', 'B', '其他', '中文']);
      expect(sections.first.items.length, 2); // apple + Apple
    });
  });

  group('按日期分表', () {
    test('单日超过 10 个词单独成表', () {
      final items = [
        for (var i = 0; i < 12; i++) w('w$i', time: '2026-11-02 10:0$i'),
        w('x', time: '2026-11-01 09:00'),
      ];
      final sections =
          buildSections(sortWords(items, WordSort.timeAsc), WordSort.timeAsc);
      expect(sections.length, 2);
      expect(sections[0].title, '2026-11-01');
      expect(sections[1].title, '2026-11-02');
      expect(sections[1].items.length, 12);
    });

    test('累计 7 天或 30 个词就换表', () {
      final items = <WordItem>[];
      // 8 天，每天 3 个词：前 7 天 21 个词一张表，第 8 天另一张
      for (var d = 1; d <= 8; d++) {
        for (var i = 0; i < 3; i++) {
          items.add(w('w${d}_$i', time: '2026-11-0$d 10:00'));
        }
      }
      final sections =
          buildSections(sortWords(items, WordSort.timeAsc), WordSort.timeAsc);
      expect(sections.length, 2);
      expect(sections[0].items.length, 21);
      expect(sections[0].title, '2026-11-01 ~ 11-07');
      expect(sections[1].title, '2026-11-08');
    });

    test('单词数达到 30 也换表', () {
      final items = <WordItem>[];
      // 2 天 × 16 个词 = 32，第一天 16 不超 30，加第二天会超，所以分两张
      for (var d = 1; d <= 2; d++) {
        for (var i = 0; i < 16; i++) {
          items.add(w('w${d}_$i', time: '2026-11-0$d 10:00'));
        }
      }
      final sections =
          buildSections(sortWords(items, WordSort.timeAsc), WordSort.timeAsc);
      expect(sections.length, 2);
      expect(sections[0].items.length, 16);
    });
  });

  group('非单词优先', () {
    test('大写开头、中文、空释义都算非单词', () {
      expect(isSuspiciousWord(w('Hello')), isTrue);
      expect(isSuspiciousWord(w('中文')), isTrue);
      expect(isSuspiciousWord(w('apple', trans: '')), isTrue);
      expect(isSuspiciousWord(w('good-bye')), isFalse);
      expect(isSuspiciousWord(w('apple')), isFalse);
    });

    test('排序后分成两组', () {
      final items = [w('apple'), w('Banana'), w('cat'), w('中文')];
      final sorted = sortWords(items, WordSort.suspiciousFirst);
      expect(sorted.take(2).every(isSuspiciousWord), isTrue);
      expect(sorted.skip(2).every((e) => !isSuspiciousWord(e)), isTrue);

      final sections = buildSections(sorted, WordSort.suspiciousFirst);
      expect(sections.length, 2);
      expect(sections.first.title, contains('疑似非单词'));
      expect(sections.last.title, contains('常规单词'));
    });
  });
}
