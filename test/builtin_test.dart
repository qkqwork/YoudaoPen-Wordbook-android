import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:youdao_wordbook/builtin_books.dart';
import 'package:youdao_wordbook/core.dart';

WordItem w(String word, {String time = ''}) => WordItem(
      id: word,
      bookId: 'DICT_PEN',
      bookName: '',
      word: word,
      trans: '释义',
      phonetic: '',
      time: time,
    );

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final store = BuiltinStore.instance;
    await store.load();
    store.remove(store.all.map((e) => e.key).toList());
    store.firstUseAt = '';
  });

  test('首次同步：所有词次数为 1，日期为首次使用日期', () async {
    final store = BuiltinStore.instance;
    final touched = store.syncCloud(
      [w('apple'), w('banana')],
      nowOverride: '2026-12-01 09:00',
    );
    expect(touched.length, 2);
    expect(store.newCount, 2);
    expect(store.firstUseAt, '2026-12-01 09:00');
    for (final e in store.all) {
      expect(e.addCount, 1);
      expect(e.firstAddedAt, '2026-12-01 09:00');
    }
  });

  test('云端时间更新 → 次数 +1 并回到生词本', () async {
    final store = BuiltinStore.instance;
    store.syncCloud([w('apple', time: '2026-11-01 10:00')], nowOverride: '2026-12-01 09:00');
    final key = BuiltinStore.normalize('apple');
    expect(store.byKey(key)!.addCount, 1);

    // 背掉它
    store.markDone(key);
    expect(store.doneCount, 1);
    expect(store.newCount, 0);

    // 云端又出现了更新的时间 → 再次不会
    store.syncCloud([w('apple', time: '2026-12-05 20:00')]);
    final e = store.byKey(key)!;
    expect(e.addCount, 2);
    expect(e.isDone, isFalse); // 回到生词本
    expect(e.addedDates.last, '2026-12-05 20:00');
    expect(store.newCount, 1);
  });

  test('云端时间没变 → 不重复计数', () async {
    final store = BuiltinStore.instance;
    store.syncCloud([w('apple', time: '2026-11-01 10:00')], nowOverride: '2026-12-01 09:00');
    store.syncCloud([w('apple', time: '2026-11-01 10:00')]);
    store.syncCloud([w('apple', time: '2026-11-01 10:00')]);
    expect(store.byKey(BuiltinStore.normalize('apple'))!.addCount, 1);
  });

  test('已背本按日期分组', () async {
    final store = BuiltinStore.instance;
    store.syncCloud([w('a'), w('b'), w('c')], nowOverride: '2026-12-01 09:00');
    store.markDone(BuiltinStore.normalize('a'));
    final groups = store.doneGroupedByDate();
    expect(groups.length, 1);
    expect(groups.first.value.length, 1);
  });

  test('移回生词本', () async {
    final store = BuiltinStore.instance;
    store.syncCloud([w('a')], nowOverride: '2026-12-01 09:00');
    final k = BuiltinStore.normalize('a');
    store.markDone(k);
    expect(store.doneCount, 1);
    store.restoreToNew(k);
    expect(store.newCount, 1);
    expect(store.doneCount, 0);
  });
}
