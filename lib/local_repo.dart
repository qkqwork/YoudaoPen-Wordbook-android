import 'dart:convert';
import 'dart:math';

import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'core.dart';

/// 本地单词本：完全存在手机里，不碰云端接口。
/// 数据结构：{ "books": [{id,name,createdAt}], "words": { bookId: [WordItem...] } }
class LocalRepo {
  LocalRepo._();

  static final LocalRepo instance = LocalRepo._();

  static const String _key = 'local_wordbooks_v1';

  final List<Book> _books = [];
  final Map<String, List<WordItem>> _words = {};

  List<Book> get books => List.unmodifiable(_books);

  bool get isEmpty => _books.isEmpty;

  Future<void> load() async {
    final sp = await SharedPreferences.getInstance();
    final raw = sp.getString(_key);
    if (raw == null || raw.isEmpty) return;
    try {
      final data = jsonDecode(raw) as Map<String, dynamic>;
      _books
        ..clear()
        ..addAll((data['books'] as List? ?? [])
            .whereType<Map>()
            .map((e) => Book(
                  id: '${e['id']}',
                  name: '${e['name']}',
                  isLocal: true,
                )));
      _words.clear();
      final w = data['words'] as Map<String, dynamic>? ?? {};
      w.forEach((bookId, list) {
        _words[bookId] = (list as List)
            .whereType<Map>()
            .map((e) => WordItem.fromJson(e.cast<String, dynamic>()))
            .toList();
      });
    } catch (_) {
      // 数据损坏就当作空的，避免整个 App 起不来
      _books.clear();
      _words.clear();
    }
  }

  Future<void> _persist() async {
    final sp = await SharedPreferences.getInstance();
    final data = {
      'books': [
        for (final b in _books) {'id': b.id, 'name': b.name},
      ],
      'words': {
        for (final e in _words.entries)
          e.key: [for (final w in e.value) w.toJson()],
      },
    };
    await sp.setString(_key, jsonEncode(data));
  }

  Book? bookById(String id) {
    for (final b in _books) {
      if (b.id == id) return b;
    }
    return null;
  }

  List<WordItem> words(String bookId) => List.unmodifiable(_words[bookId] ?? const []);

  int count(String bookId) => _words[bookId]?.length ?? 0;

  Book createBook(String name) {
    final id = 'local_${DateTime.now().millisecondsSinceEpoch}_${Random().nextInt(999)}';
    final book = Book(id: id, name: name.trim().isEmpty ? '未命名单词本' : name.trim(), isLocal: true);
    _books.add(book);
    _words[id] = [];
    _persist();
    return book;
  }

  void renameBook(String bookId, String name) {
    final i = _books.indexWhere((b) => b.id == bookId);
    if (i < 0) return;
    _books[i] = Book(id: bookId, name: name.trim(), isLocal: true);
    _persist();
  }

  void deleteBook(String bookId) {
    _books.removeWhere((b) => b.id == bookId);
    _words.remove(bookId);
    _persist();
  }

  WordItem addWord(
    String bookId,
    String word, {
    String trans = '',
    String time = '',
  }) {
    final item = WordItem(
      id: 'w_${DateTime.now().microsecondsSinceEpoch}',
      bookId: bookId,
      bookName: '',
      word: word.trim(),
      trans: trans.trim(),
      phonetic: '',
      time: time.isEmpty
          ? DateFormat('yyyy-MM-dd HH:mm').format(DateTime.now())
          : time,
    );
    _words.putIfAbsent(bookId, () => []).insert(0, item);
    _persist();
    return item;
  }

  void updateWord(String bookId, WordItem item) {
    final list = _words[bookId];
    if (list == null) return;
    final i = list.indexWhere((e) => e.id == item.id);
    if (i < 0) return;
    list[i] = item;
    _persist();
  }

  void deleteWords(String bookId, Set<String> ids) {
    _words[bookId]?.removeWhere((w) => ids.contains(w.id));
    _persist();
  }

  /// 移动：从 [from] 移到 [to]，保留原 id 与时间
  void moveWords(String from, String to, Set<String> ids) {
    final src = _words[from];
    if (src == null) return;
    final moving = src.where((w) => ids.contains(w.id)).toList();
    src.removeWhere((w) => ids.contains(w.id));
    final dst = _words.putIfAbsent(to, () => []);
    dst.insertAll(0, moving.map((w) => w.copyWith(bookId: to)));
    _persist();
  }

  /// 复制：生成新 id，时间保留
  void copyWords(String from, Iterable<WordItem> items, String to) {
    final dst = _words.putIfAbsent(to, () => []);
    final now = DateTime.now().microsecondsSinceEpoch;
    var i = 0;
    for (final w in items) {
      dst.insert(
        0,
        w.copyWith(id: 'w_${now}_${i++}', bookId: to),
      );
    }
    _persist();
  }
}
