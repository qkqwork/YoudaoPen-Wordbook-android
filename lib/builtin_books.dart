import 'dart:convert';

import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'core.dart';

/// 事件类型：单词笔添加 / 标记已背 / 重新标为未读
enum WordEventType { pen, done, restore }

/// 一条带类型的时间记录
class WordEvent {
  const WordEvent(this.time, this.type);

  final String time;
  final WordEventType type;
}

/// 内置单词本里的一个单词条目。
///
/// 三组时间分开存，UI 再按类型着色展示：
/// - [addedDates]  单词笔（云端）添加 / 手动添加
/// - [reviewedDates] 标记为已背
/// - [restoreDates] 从已背本移回未读
class WordEntry {
  WordEntry({
    required this.key,
    required this.word,
    this.trans = '',
    this.phonetic = '',
    List<String>? addedDates,
    List<String>? reviewedDates,
    List<String>? restoreDates,
    this.reviewedAt = '',
  })  : addedDates = addedDates ?? <String>[],
        reviewedDates = reviewedDates ?? <String>[],
        restoreDates = restoreDates ?? <String>[];

  /// 归一化后的键（小写去空格），用于判重
  final String key;

  /// 显示用的原始写法
  final String word;

  String trans;
  String phonetic;

  /// 每次「被加入」的时间，`yyyy-MM-dd HH:mm`
  final List<String> addedDates;

  /// 每次标记已背的时间
  final List<String> reviewedDates;

  /// 每次从已背本移回生词本的时间
  final List<String> restoreDates;

  /// 最近一次移入「已背本」的时间；空字符串表示仍在「生词本」
  String reviewedAt;

  int get addCount => addedDates.length;

  int get doneCount => reviewedDates.length;

  int get restoreCount => restoreDates.length;

  String get firstAddedAt => addedDates.isEmpty ? '' : addedDates.first;

  String get lastAddedAt => addedDates.isEmpty ? '' : addedDates.last;

  bool get isDone => reviewedAt.isNotEmpty;

  /// 全部事件按时间倒序
  List<WordEvent> get timeline {
    final list = <WordEvent>[
      for (final t in addedDates) WordEvent(t, WordEventType.pen),
      for (final t in reviewedDates) WordEvent(t, WordEventType.done),
      for (final t in restoreDates) WordEvent(t, WordEventType.restore),
    ];
    list.sort((a, b) => b.time.compareTo(a.time));
    return list;
  }

  Map<String, dynamic> toJson() => {
        'key': key,
        'word': word,
        'trans': trans,
        'phonetic': phonetic,
        'addedDates': addedDates,
        'reviewedDates': reviewedDates,
        'restoreDates': restoreDates,
        'reviewedAt': reviewedAt,
      };

  factory WordEntry.fromJson(Map<String, dynamic> j) {
    final added = (j['addedDates'] as List? ?? []).whereType<String>().toList();
    var reviewed = (j['reviewedDates'] as List? ?? []).whereType<String>().toList();
    final reviewedAt = '${j['reviewedAt'] ?? ''}';
    // 兼容旧数据：只有 reviewedAt，没有 reviewedDates
    if (reviewed.isEmpty && reviewedAt.isNotEmpty) reviewed = [reviewedAt];
    return WordEntry(
      key: '${j['key'] ?? ''}',
      word: '${j['word'] ?? ''}',
      trans: '${j['trans'] ?? ''}',
      phonetic: '${j['phonetic'] ?? ''}',
      addedDates: added,
      reviewedDates: reviewed,
      restoreDates: (j['restoreDates'] as List? ?? []).whereType<String>().toList(),
      reviewedAt: reviewedAt,
    );
  }
}

/// 内置「生词本」与「已背本」的存储与业务逻辑。
///
/// 只用一份 Map 存储，两个本子都是它的派生视图：
/// - reviewedAt 为空 → 生词本
/// - reviewedAt 非空 → 已背本
class BuiltinStore {
  BuiltinStore._();

  static final BuiltinStore instance = BuiltinStore._();

  /// 生词本（未背）
  static const String newBookId = 'bin_new';

  /// 已背本
  static const String doneBookId = 'bin_done';

  static const String newBookName = '生词本';
  static const String doneBookName = '已背本';

  static const String _key = 'builtin_wordbooks_v1';
  static const String _kFirstUse = 'builtin_first_use_at';

  final Map<String, WordEntry> _entries = {};

  /// 首次使用本应用的日期（首次同步的所有单词都记这个日期）
  String firstUseAt = '';

  bool get isEmpty => _entries.isEmpty;

  static bool isBuiltinId(String id) => id == newBookId || id == doneBookId;

  static Book bookOf(String id) {
    if (id == doneBookId) {
      return const Book(
        id: doneBookId,
        name: doneBookName,
        isLocal: true,
        isBuiltin: true,
      );
    }
    return const Book(
      id: newBookId,
      name: newBookName,
      isLocal: true,
      isBuiltin: true,
    );
  }

  static String normalize(String word) =>
      word.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

  static String _now() => DateFormat('yyyy-MM-dd HH:mm').format(DateTime.now());

  Future<void> load() async {
    final sp = await SharedPreferences.getInstance();
    firstUseAt = sp.getString(_kFirstUse) ?? '';
    final raw = sp.getString(_key);
    if (raw == null || raw.isEmpty) return;
    try {
      final data = jsonDecode(raw) as Map<String, dynamic>;
      _entries
        ..clear()
        ..addAll(Map.fromEntries(
          (data['entries'] as List? ?? [])
              .whereType<Map>()
              .map((e) => WordEntry.fromJson(e.cast<String, dynamic>()))
              .where((e) => e.key.isNotEmpty)
              .map((e) => MapEntry(e.key, e)),
        ));
    } catch (_) {
      _entries.clear();
    }
  }

  Future<void> _persist() async {
    final sp = await SharedPreferences.getInstance();
    await sp.setString(
      _key,
      jsonEncode({
        'entries': [for (final e in _entries.values) e.toJson()],
      }),
    );
    if (firstUseAt.isNotEmpty) await sp.setString(_kFirstUse, firstUseAt);
  }

  // -------------------------------------------------------------------
  // 视图
  // -------------------------------------------------------------------

  /// 生词本：未背的词，按最近加入时间倒序
  List<WordEntry> get newWords {
    final list = _entries.values.where((e) => !e.isDone).toList()
      ..sort((a, b) => b.lastAddedAt.compareTo(a.lastAddedAt));
    return list;
  }

  /// 已背本：已背的词，按背诵时间倒序
  List<WordEntry> get doneWords {
    final list = _entries.values.where((e) => e.isDone).toList()
      ..sort((a, b) => b.reviewedAt.compareTo(a.reviewedAt));
    return list;
  }

  int get newCount => _entries.values.where((e) => !e.isDone).length;

  int get doneCount => _entries.values.where((e) => e.isDone).length;

  WordEntry? byKey(String key) => _entries[key];

  WordEntry? byWord(String word) => _entries[normalize(word)];

  List<WordEntry> get all => _entries.values.toList();

  // -------------------------------------------------------------------
  // 同步
  // -------------------------------------------------------------------

  /// 把云端单词同步进生词本。
  ///
  /// 规则：
  /// - 没见过 → 新建，加入日期记为 [now]（首次同步时记首次使用日期）
  /// - 见过且云端时间比上次加入时间更新 → 认为「又忘了」，追加日期、次数 +1，并回到生词本
  /// - 其余情况不动，仅补全释义/音标
  ///
  /// 返回本次新增（含再次加入）的单词条目，供 UI 提示。
  List<WordEntry> syncCloud(List<WordItem> cloudWords, {String? nowOverride}) {
    final firstTime = firstUseAt.isEmpty;
    if (firstTime) {
      firstUseAt = nowOverride ?? _now();
    }
    final stamp = nowOverride ?? _now();
    final touched = <WordEntry>[];

    for (final w in cloudWords) {
      final key = normalize(w.word);
      if (key.isEmpty) continue;

      final existing = _entries[key];
      final cloudTime = w.time.isEmpty ? '' : w.time;

      if (existing == null) {
        // 首次同步整批词 → 统一记首次使用日期
        final date = firstTime ? firstUseAt : stamp;
        final entry = WordEntry(
          key: key,
          word: w.word.trim(),
          trans: w.trans,
          phonetic: w.phonetic,
          addedDates: [date],
        );
        _entries[key] = entry;
        touched.add(entry);
        continue;
      }

      // 补全信息
      if (existing.trans.isEmpty && w.trans.isNotEmpty) existing.trans = w.trans;
      if (existing.phonetic.isEmpty && w.phonetic.isNotEmpty) {
        existing.phonetic = w.phonetic;
      }

      // 云端时间更新 → 再次不会（回到生词本，并记录一条「重新标为未读」）
      if (cloudTime.isNotEmpty && _isNewer(cloudTime, existing.lastAddedAt)) {
        existing.addedDates.add(cloudTime);
        // 之前已背过 → 相当于被重新打回未读
        if (existing.isDone) {
          existing.restoreDates.add(stamp);
          existing.reviewedAt = '';
        }
        touched.add(existing);
      }
    }

    if (touched.isNotEmpty || firstTime) _persist();
    return touched;
  }

  static bool _isNewer(String a, String b) {
    if (b.isEmpty) return true;
    return a.compareTo(b) > 0;
  }

  // -------------------------------------------------------------------
  // 操作
  // -------------------------------------------------------------------

  /// 生词本 → 已背本
  void markDone(String key) {
    final e = _entries[key];
    if (e == null) return;
    final now = _now();
    e.reviewedAt = now;
    e.reviewedDates.add(now);
    _persist();
  }

  void markDoneMany(Iterable<String> keys) {
    final now = _now();
    for (final k in keys) {
      final e = _entries[k];
      if (e != null) {
        e.reviewedAt = now;
        e.reviewedDates.add(now);
      }
    }
    _persist();
  }

  /// 已背本 → 生词本（移回，记录一条「重新标为未读」）
  void restoreToNew(String key) {
    final e = _entries[key];
    if (e == null) return;
    e.reviewedAt = '';
    e.restoreDates.add(_now());
    _persist();
  }

  void restoreMany(Iterable<String> keys) {
    final now = _now();
    for (final k in keys) {
      final e = _entries[k];
      if (e != null) {
        e.reviewedAt = '';
        e.restoreDates.add(now);
      }
    }
    _persist();
  }

  void remove(Iterable<String> keys) {
    for (final k in keys) {
      _entries.remove(k);
    }
    _persist();
  }

  /// 手动往生词本加一个词
  WordEntry addManual(String word, {String trans = ''}) {
    final key = normalize(word);
    final now = _now();
    final existing = _entries[key];
    if (existing != null) {
      existing.addedDates.add(now);
      if (existing.isDone) {
        existing.restoreDates.add(now);
      }
      existing.reviewedAt = '';
      if (trans.isNotEmpty) existing.trans = trans;
      _persist();
      return existing;
    }
    final entry = WordEntry(
      key: key,
      word: word.trim(),
      trans: trans,
      addedDates: [now],
    );
    _entries[key] = entry;
    if (firstUseAt.isEmpty) firstUseAt = now;
    _persist();
    return entry;
  }

  // -------------------------------------------------------------------
  // 备份 / 恢复
  // -------------------------------------------------------------------

  /// 导出为可序列化的 Map（用于备份 JSON）
  Map<String, dynamic> toBackup() => {
        'firstUseAt': firstUseAt,
        'entries': [for (final e in _entries.values) e.toJson()],
      };

  /// 从备份恢复；[merge] 为 true 时按 key 合并（后到的覆盖），否则整体替换
  void restoreBackup(Map<String, dynamic> data, {bool merge = true}) {
    final incoming = <String, WordEntry>{};
    for (final raw in (data['entries'] as List? ?? [])) {
      if (raw is! Map) continue;
      final e = WordEntry.fromJson(raw.cast<String, dynamic>());
      if (e.key.isNotEmpty) incoming[e.key] = e;
    }

    if (!merge) _entries.clear();
    _entries.addAll(incoming);

    final fu = '${data['firstUseAt'] ?? ''}';
    if (fu.isNotEmpty) firstUseAt = fu;
    _persist();
  }

  /// 按日期分组的已背本：[(日期, 条目列表)]，日期倒序
  List<MapEntry<String, List<WordEntry>>> doneGroupedByDate() {
    final groups = <String, List<WordEntry>>{};
    for (final e in doneWords) {
      final day = e.reviewedAt.length >= 10
          ? e.reviewedAt.substring(0, 10)
          : '未知日期';
      groups.putIfAbsent(day, () => []).add(e);
    }
    final keys = groups.keys.toList()..sort((a, b) => b.compareTo(a));
    return [for (final k in keys) MapEntry(k, groups[k]!)];
  }
}
