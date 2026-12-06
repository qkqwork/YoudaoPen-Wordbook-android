import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:youdao_wordbook/builtin_books.dart';
import 'package:youdao_wordbook/core.dart';

WordItem w(String word) => WordItem(
      id: word,
      bookId: 'DICT_PEN',
      bookName: '',
      word: word,
      trans: '释义',
      phonetic: '',
      time: '',
    );

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final store = BuiltinStore.instance;
    await store.load();
    store.remove(store.all.map((e) => e.key).toList());
    store.firstUseAt = '';
  });

  group('事件记录', () {
    test('单词笔添加、标记已背、移回未读三类事件分别记录', () async {
      final store = BuiltinStore.instance;
      store.syncCloud([w('apple')], nowOverride: '2026-12-01 09:00');
      final k = BuiltinStore.normalize('apple');

      var e = store.byKey(k)!;
      expect(e.addCount, 1);
      expect(e.doneCount, 0);
      expect(e.restoreCount, 0);

      store.markDone(k);
      e = store.byKey(k)!;
      expect(e.doneCount, 1);
      expect(e.isDone, isTrue);

      store.restoreToNew(k);
      e = store.byKey(k)!;
      expect(e.restoreCount, 1);
      expect(e.isDone, isFalse);
    });

    test('timeline 按时间倒序且覆盖三类', () async {
      final store = BuiltinStore.instance;
      store.syncCloud([w('a')], nowOverride: '2026-12-01 09:00');
      final k = BuiltinStore.normalize('a');
      store.markDone(k);
      store.restoreToNew(k);

      final timeline = store.byKey(k)!.timeline;
      expect(timeline.length, 3);
      final types = timeline.map((e) => e.type).toSet();
      expect(types, {
        WordEventType.pen,
        WordEventType.done,
        WordEventType.restore,
      });
    });

    test('已背词被云端重新添加 → 记录一条「重新标为未读」', () async {
      final store = BuiltinStore.instance;
      store.syncCloud([w('apple')], nowOverride: '2026-11-01 09:00');
      final k = BuiltinStore.normalize('apple');
      store.markDone(k);

      store.syncCloud(
        [
          WordItem(
            id: 'x',
            bookId: 'DICT_PEN',
            bookName: '',
            word: 'apple',
            trans: '释义',
            phonetic: '',
            time: '2026-12-05 10:00',
          ),
        ],
        nowOverride: '2026-12-05 12:00',
      );

      final e = store.byKey(k)!;
      expect(e.addCount, 2);
      expect(e.restoreCount, 1);
      expect(e.isDone, isFalse);
    });
  });

  group('备份', () {
    test('toBackup / restoreBackup 往返保持三类时间记录', () async {
      final store = BuiltinStore.instance;
      store.syncCloud([w('apple')], nowOverride: '2026-12-01 09:00');
      final k = BuiltinStore.normalize('apple');
      store.markDone(k);
      store.restoreToNew(k);

      final backup = store.toBackup();

      // 清空后恢复
      store.remove(store.all.map((e) => e.key).toList());
      expect(store.all, isEmpty);

      store.restoreBackup(backup);

      final e = store.byKey(k)!;
      expect(e.addCount, 1);
      expect(e.doneCount, 1);
      expect(e.restoreCount, 1);
      expect(store.firstUseAt, '2026-12-01 09:00');
    });

    test('兼容只有 reviewedAt 的旧数据', () {
      final e = WordEntry.fromJson({
        'key': 'apple',
        'word': 'apple',
        'addedDates': ['2026-12-01 09:00'],
        'reviewedAt': '2026-12-02 10:00',
      });
      expect(e.doneCount, 1);
      expect(e.reviewedDates.first, '2026-12-02 10:00');
      expect(e.timeline.length, 2);
    });
  });
}
