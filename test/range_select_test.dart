import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:youdao_wordbook/builtin_books.dart';
import 'package:youdao_wordbook/core.dart';

WordItem w(String word, {String trans = '释义'}) => WordItem(
      id: word,
      bookId: 'DICT_PEN',
      bookName: '',
      word: word,
      trans: trans,
      phonetic: '',
      time: '',
    );

/// 模拟列表页的范围选择逻辑，确认「点首尾两项选中区间」是正确的
void simulateRangeSelect(
  List<String> visible,
  Set<String> selected,
  int? anchor,
  int idx,
) {
  if (selected.contains(visible[idx])) {
    selected.remove(visible[idx]);
    return;
  }
  if (anchor != null && anchor >= 0 && anchor < visible.length) {
    final a = anchor < idx ? anchor : idx;
    final b = anchor < idx ? idx : anchor;
    for (var i = a; i <= b; i++) {
      selected.add(visible[i]);
    }
  } else {
    selected.add(visible[idx]);
  }
}

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final store = BuiltinStore.instance;
    await store.load();
    store.remove(store.all.map((e) => e.key).toList());
    store.firstUseAt = '';
  });

  test('范围选择：先点第 2 项再点第 5 项，选中 2~5', () {
    final visible = ['a', 'b', 'c', 'd', 'e', 'f'];
    final selected = <String>{};
    simulateRangeSelect(visible, selected, null, 1); // 点 b
    simulateRangeSelect(visible, selected, 1, 4); // 点 e
    expect(selected, {'b', 'c', 'd', 'e'});
  });

  test('范围选择：反向（先下后上）也成立', () {
    final visible = ['a', 'b', 'c', 'd', 'e'];
    final selected = <String>{};
    simulateRangeSelect(visible, selected, null, 3); // 点 d
    simulateRangeSelect(visible, selected, 3, 1); // 点 b
    expect(selected, {'b', 'c', 'd'});
  });

  test('范围选择：点已选中项是取消，不扩展区间', () {
    final visible = ['a', 'b', 'c'];
    final selected = <String>{'a'};
    simulateRangeSelect(visible, selected, 0, 0);
    expect(selected, isEmpty);
  });

  group('内置本导出', () {
    test('生词本按最近添加时间导出', () async {
      final store = BuiltinStore.instance;
      store.syncCloud([w('apple'), w('banana')], nowOverride: '2026-12-01 09:00');
      final items = [
        for (final e in store.newWords)
          entryToItem(e.word, e.trans, time: e.lastAddedAt),
      ];
      expect(items.length, 2);
      expect(items.first.time, '2026-12-01 09:00');
    });

    test('已背本导出用已背时间', () async {
      final store = BuiltinStore.instance;
      store.syncCloud([w('apple')], nowOverride: '2026-12-01 09:00');
      store.markDone(BuiltinStore.normalize('apple'));
      final e = store.doneWords.first;
      expect(e.reviewedAt.isNotEmpty, isTrue);
      final item = entryToItem(e.word, e.trans, time: e.reviewedAt);
      expect(item.time, e.reviewedAt);
    });

    test('排序：字母序与时间序都能作用于内置本', () async {
      final store = BuiltinStore.instance;
      store.syncCloud([w('cherry'), w('apple'), w('banana')],
          nowOverride: '2026-12-01 09:00');
      final items = [
        for (final e in store.newWords) entryToItem(e.word, e.trans),
      ];
      final byAlpha = sortWords(items, WordSort.alphaAsc);
      expect(byAlpha.map((e) => e.word).toList(), ['apple', 'banana', 'cherry']);

      final byTime = sortWords(items, WordSort.timeDesc);
      expect(byTime.length, 3);
    });
  });
}
