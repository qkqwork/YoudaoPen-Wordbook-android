import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'core.dart';

/// 本地数据缓存：
/// - 单词本列表持久化到磁盘，冷启动先渲染旧数据再后台刷新
/// - 单词全量缓存在内存，5 分钟内重进不重复拉取
class DataCache {
  DataCache._();

  static final DataCache instance = DataCache._();

  static const Duration ttl = Duration(minutes: 5);
  static const String _kBooks = 'cache_books_v1';

  List<Book> books = [];
  DateTime? booksAt;

  /// 本次启动是否已经刷新过一次（用于「每次启动刷新一次」）
  bool refreshedThisLaunch = false;

  final Map<String, List<WordItem>> words = {};
  final Map<String, DateTime> wordsAt = {};

  bool get hasBooks => books.isNotEmpty;

  bool get booksFresh =>
      booksAt != null && DateTime.now().difference(booksAt!) < ttl;

  bool wordsFresh(String bookId) {
    final at = wordsAt[bookId];
    return words[bookId] != null && at != null && DateTime.now().difference(at) < ttl;
  }

  Future<void> load() async {
    final sp = await SharedPreferences.getInstance();
    final raw = sp.getString(_kBooks);
    if (raw == null || raw.isEmpty) return;
    try {
      final data = jsonDecode(raw) as Map<String, dynamic>;
      books = (data['books'] as List? ?? [])
          .whereType<Map>()
          .map((e) => Book.fromJson(e.cast<String, dynamic>()))
          .toList();
      booksAt = DateTime.tryParse('${data['at'] ?? ''}');
    } catch (_) {
      books = [];
      booksAt = null;
    }
  }

  Future<void> saveBooks(List<Book> value) async {
    books = value;
    booksAt = DateTime.now();
    refreshedThisLaunch = true;
    final sp = await SharedPreferences.getInstance();
    await sp.setString(
      _kBooks,
      jsonEncode({
        'at': booksAt!.toIso8601String(),
        'books': [
          for (final b in value)
            {
              'id': b.id,
              'name': b.name,
              'count': b.count,
              'isDefault': b.isDefault,
            },
        ],
      }),
    );
  }

  void saveWords(String bookId, List<WordItem> value) {
    words[bookId] = value;
    wordsAt[bookId] = DateTime.now();
  }

  void invalidateWords([String? bookId]) {
    if (bookId == null) {
      wordsAt.clear();
    } else {
      wordsAt.remove(bookId);
    }
  }

  void invalidateBooks() {
    booksAt = null;
  }
}
