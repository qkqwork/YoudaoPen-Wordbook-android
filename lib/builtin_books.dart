import 'dart:convert';

import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'core.dart';

/// 内置单词本里的一个单词条目。
///
/// [addedDates] 记录每一次「被加入」的时间，第一个是首次加入（首次使用 App 的日期）。
/// 之所以是列表，是因为一个单词可能反复不会、反复被重新扫进云端。
class WordEntry {
  WordEntry({
    required this.key,
    required this.word,
    this.trans = '',
    this.phonetic = '',
    List<String>? addedDates,
    this.reviewedAt = '',
  }) : addedDates = addedDates ?? <String>[];

  /// 归一化后的键（小写去空格），用于判重
  final String key;

  /// 显示用的原始写法
  final String word;

  String trans;
  String phonetic;

  /// 每次加入的时间，`yyyy-MM-dd HH:mm`
  final List<String> addedDates;

  /// 移入「已背本」的时间；空字符串表示仍在「生词本」
  String reviewedAt;

  int get addCount => addedDates.length;

  String get firstAddedAt => addedDates.isEmpty ? '' : addedDates.first;

  String get lastAddedAt => addedDates.isEmpty ? '' : addedDates.last;

  bool get isDone => reviewedAt.isNotEmpty;

  Map<String, dynamic> toJson() => {
        'key': key,
        'word': word,
        'trans': trans,
        'phonetic': phonetic,
        'addedDates': addedDates,
        'reviewedAt': reviewedAt,
      };

  factory WordEntry.fromJson(Map<String, dynamic> j) => WordEntry(
        key: '${j['key'] ?? ''}',
        word: '${j['word'] ?? ''}',
        trans: '${j['trans'] ?? ''}',
        phonetic: '${j['phonetic'] ?? ''}',
        addedDates: (j['addedDates'] as List? ?? [])
            .whereType<String>()
            .toList(),
        reviewedAt: '${j['reviewedAt'] ?? ''}',
      );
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

      // 云端时间更新 → 再次不会
      if (cloudTime.isNotEmpty && _isNewer(cloudTime, existing.lastAddedAt)) {
        existing.addedDates.add(cloudTime);
        // 回到生词本重新背
        existing.reviewedAt = '';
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
    e.reviewedAt = _now();
    _persist();
  }

  void markDoneMany(Iterable<String> keys) {
    final now = _now();
    for (final k in keys) {
      final e = _entries[k];
      if (e != null) e.reviewedAt = now;
    }
    _persist();
  }

  /// 已背本 → 生词本（移回）
  void restoreToNew(String key) {
    final e = _entries[key];
    if (e == null) return;
    e.reviewedAt = '';
    _persist();
  }

  void restoreMany(Iterable<String> keys) {
    for (final k in keys) {
      final e = _entries[k];
      if (e != null) e.reviewedAt = '';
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
    final existing = _entries[key];
    if (existing != null) {
      existing.addedDates.add(_now());
      existing.reviewedAt = '';
      if (trans.isNotEmpty) existing.trans = trans;
      _persist();
      return existing;
    }
    final entry = WordEntry(
      key: key,
      word: word.trim(),
      trans: trans,
      addedDates: [_now()],
    );
    _entries[key] = entry;
    if (firstUseAt.isEmpty) firstUseAt = _now();
    _persist();
    return entry;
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
