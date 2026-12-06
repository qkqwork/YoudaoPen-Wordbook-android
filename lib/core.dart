import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 接口调用失败时抛出，message 直接展示给用户。
class ApiException implements Exception {
  ApiException(this.message, {this.code});

  final String message;
  final int? code;

  @override
  String toString() => message;
}

class Book {
  const Book({
    required this.id,
    required this.name,
    this.count = 0,
    this.isDefault = false,
    this.isLocal = false,
    this.isBuiltin = false,
  });

  final String id;
  final String name;
  final int count;
  final bool isDefault;

  /// 本地单词本（存在手机上，不参与云端同步）
  final bool isLocal;

  /// 内置的生词本 / 已背本（不可删除、不可重命名）
  final bool isBuiltin;

  factory Book.fromJson(Map<String, dynamic> j) {
    return Book(
      id: '${j['bookId'] ?? j['id'] ?? ''}',
      name: '${j['bookName'] ?? j['name'] ?? '未命名'}',
      count: int.tryParse('${j['wordCount'] ?? j['count'] ?? 0}') ?? 0,
      isDefault: j['isDefault'] == true,
      isLocal: j['isLocal'] == true,
      isBuiltin: j['isBuiltin'] == true,
    );
  }
}

class WordItem {
  WordItem({
    required this.id,
    required this.bookId,
    required this.bookName,
    required this.word,
    required this.trans,
    required this.phonetic,
    required this.time,
  });

  final String id;
  final String bookId;
  final String bookName;
  final String word;
  final String trans;
  final String phonetic;
  final String time;

  factory WordItem.fromJson(Map<String, dynamic> j) {
    return WordItem(
      id: '${j['itemId'] ?? j['id'] ?? ''}',
      bookId: '${j['bookId'] ?? ''}',
      bookName: '${j['bookName'] ?? ''}',
      word: '${j['word'] ?? j['query'] ?? ''}'.trim(),
      trans: '${j['trans'] ?? j['translation'] ?? j['explain'] ?? ''}'.trim(),
      phonetic: '${j['phonetic'] ?? j['usphone'] ?? j['ukphone'] ?? ''}'.trim(),
      time: formatYoudaoTime(j['modifiedTime'] ?? j['addTime']),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'word': word,
        'trans': trans,
        'phonetic': phonetic,
        'time': time,
      };

  WordItem copyWith({String? id, String? bookId, String? time}) => WordItem(
        id: id ?? this.id,
        bookId: bookId ?? this.bookId,
        bookName: bookName,
        word: word,
        trans: trans,
        phonetic: phonetic,
        time: time ?? this.time,
      );
}

class WordPage {
  const WordPage({required this.items, required this.total});

  final List<WordItem> items;
  final int total;
}

/// 单词排序方式
enum WordSort { api, suspiciousFirst, alphaAsc, timeDesc, timeAsc }

String wordSortLabel(WordSort s) {
  switch (s) {
    case WordSort.api:
      return '默认顺序（最近添加在前）';
    case WordSort.suspiciousFirst:
      return '非单词优先（疑似误加的排最前）';
    case WordSort.alphaAsc:
      return '字母顺序 A → Z';
    case WordSort.timeDesc:
      return '时间：新 → 旧';
    case WordSort.timeAsc:
      return '时间：旧 → 新';
  }
}

String wordSortShort(WordSort s) {
  switch (s) {
    case WordSort.api:
      return '默认';
    case WordSort.suspiciousFirst:
      return '非单词优先';
    case WordSort.alphaAsc:
      return 'A→Z';
    case WordSort.timeDesc:
      return '新→旧';
    case WordSort.timeAsc:
      return '旧→新';
  }
}

/// 判断是否为「不像正常单词」的条目：
/// 含除字母/空格/连字符以外的字符、首字母大写、释义为空、中文或非英文。
bool isSuspiciousWord(WordItem w) {
  final word = w.word.trim();
  if (word.isEmpty) return true;
  if (w.trans.trim().isEmpty) return true;
  if (!RegExp(r'^[A-Za-z \-]+$').hasMatch(word)) return true;
  final first = word[0];
  if (first.toUpperCase() == first && first.toLowerCase() != first) return true;
  return false;
}

/// 时间字符串统一为 `yyyy-MM-dd HH:mm`，可直接按字典序比较
List<WordItem> sortWords(List<WordItem> items, WordSort mode) {
  final list = [...items];
  int compareTime(WordItem a, WordItem b) => a.time.compareTo(b.time);

  switch (mode) {
    case WordSort.api:
      break;
    case WordSort.suspiciousFirst:
      list.sort((a, b) {
        final sa = isSuspiciousWord(a) ? 0 : 1;
        final sb = isSuspiciousWord(b) ? 0 : 1;
        if (sa != sb) return sa - sb;
        return a.word.toLowerCase().compareTo(b.word.toLowerCase());
      });
      break;
    case WordSort.alphaAsc:
      list.sort((a, b) {
        final c = a.word.toLowerCase().compareTo(b.word.toLowerCase());
        return c != 0 ? c : a.word.compareTo(b.word);
      });
      break;
    case WordSort.timeDesc:
      list.sort((a, b) {
        if (a.time.isEmpty != b.time.isEmpty) return a.time.isEmpty ? 1 : -1;
        return compareTime(b, a);
      });
      break;
    case WordSort.timeAsc:
      list.sort((a, b) {
        if (a.time.isEmpty != b.time.isEmpty) return a.time.isEmpty ? 1 : -1;
        return compareTime(a, b);
      });
      break;
  }
  return list;
}

/// 一个可导出的单词。内置本（生词本/已背本）与云端/本地本统一用它。
WordItem entryToItem(
  String word,
  String trans, {
  String time = '',
  String bookName = '',
  String phonetic = '',
}) =>
    WordItem(
      id: word,
      bookId: '',
      bookName: bookName,
      word: word,
      trans: trans,
      phonetic: phonetic,
      time: time,
    );

String formatYoudaoTime(dynamic v) {
  if (v == null) return '';
  final n = int.tryParse('$v');
  if (n != null && n > 100000000) {
    final ms = n < 100000000000 ? n * 1000 : n;
    final dt = DateTime.fromMillisecondsSinceEpoch(ms);
    return DateFormat('yyyy-MM-dd HH:mm').format(dt);
  }
  return '$v';
}

/// Cookie 的本地持久化。有道网页版的所有接口都靠它鉴权。
class SessionStore {
  static const String _key = 'youdao_cookie_v1';

  static String? cookie;
  static String? nickname;

  static Future<String?> load() async {
    final sp = await SharedPreferences.getInstance();
    cookie = sp.getString(_key);
    nickname = sp.getString('${_key}_nick');
    return cookie;
  }

  static Future<void> save(String value, {String? nick}) async {
    cookie = value;
    if (nick != null && nick.isNotEmpty) nickname = nick;
    final sp = await SharedPreferences.getInstance();
    await sp.setString(_key, value);
    if (nickname != null && nickname!.isNotEmpty) {
      await sp.setString('${_key}_nick', nickname!);
    }
  }

  static Future<void> clear() async {
    cookie = null;
    nickname = null;
    final sp = await SharedPreferences.getInstance();
    await sp.remove(_key);
    await sp.remove('${_key}_nick');
  }
}

class YoudaoApi {
  YoudaoApi({String? cookie})
      : cookie = normalizeCookie(cookie ?? SessionStore.cookie ?? '');

  final String cookie;

  /// WebView 里拿到的 Cookie 可能同名多份（不同 domain/path），
  /// 直接拼进请求头会让服务端读到错的那个，这里按名字去重、后者覆盖前者。
  static String normalizeCookie(String raw) {
    final map = <String, String>{};
    for (final part in raw.split(';')) {
      final t = part.trim();
      if (t.isEmpty) continue;
      final i = t.indexOf('=');
      if (i <= 0) continue;
      map[t.substring(0, i).trim()] = t.substring(i + 1);
    }
    return map.entries.map((e) => '${e.key}=${e.value}').join('; ');
  }

  /// 给「调试信息」用：不泄露 Cookie 值，只列出名字。
  String get cookieNames => cookie
      .split(';')
      .map((e) => e.trim().split('=').first)
      .where((e) => e.isNotEmpty)
      .join(', ');

  static const String base = 'https://dict.youdao.com';
  static const Duration _timeout = Duration(seconds: 25);

  static const String _ua =
      'Mozilla/5.0 (Linux; Android 14; Pixel 7) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/125.0.0.0 Mobile Safari/537.36';

  Map<String, String> get _headers => {
        'Cookie': cookie,
        'User-Agent': _ua,
        'Accept': 'application/json, text/plain, */*',
        'Accept-Language': 'zh-CN,zh;q=0.9',
        'X-Requested-With': 'XMLHttpRequest',
        'Referer': '$base/wordbook/wordlist',
      };

  Uri _uri(String path, [Map<String, String>? params]) {
    final uri = Uri.parse('$base$path');
    if (params == null || params.isEmpty) return uri;
    return uri.replace(queryParameters: params);
  }

  /// 全局复用一个 Client，复用 TCP/TLS 连接，避免每次请求重新握手（首屏提速明显）
  static final http.Client _client = http.Client();

  Future<Map<String, dynamic>> _getJson(
    String path, [
    Map<String, String>? params,
  ]) async {
    final resp = await _client
        .get(_uri(path, params), headers: _headers)
        .timeout(_timeout);
    return _decode(resp);
  }

  Map<String, dynamic> _decode(http.Response resp) {
    if (resp.statusCode != 200) {
      throw ApiException('服务器返回 HTTP ${resp.statusCode}');
    }
    final body = utf8.decode(resp.bodyBytes);
    dynamic decoded;
    try {
      decoded = jsonDecode(body);
    } catch (_) {
      throw ApiException('返回内容不是 JSON，登录状态可能已失效');
    }
    if (decoded is! Map) {
      throw ApiException('接口返回格式异常');
    }
    final map = decoded.cast<String, dynamic>();
    final code = map['code'];
    if (code != null && code != 0 && code != '0') {
      throw ApiException('${map['msg'] ?? '接口返回错误'}', code: int.tryParse('$code'));
    }
    return map;
  }

  /// 校验登录态：能拿到昵称就说明 Cookie 有效。
  Future<String> nickname() async {
    final d = await _getJson('/profile/nickname/my');
    final data = d['data'];
    if (data is Map) {
      return '${data['nickname'] ?? data['name'] ?? data['username'] ?? '已登录'}';
    }
    if (data is String && data.isNotEmpty) return data;
    return '已登录';
  }

  /// 排查用：把关键接口的真实返回原样带出来（不含 Cookie 值）。
  Future<String> debugReport() async {
    final sb = StringBuffer();
    sb.writeln('Cookie 名称：${cookieNames.isEmpty ? '(空)' : cookieNames}');

    try {
      final d = await _getJson('/profile/nickname/my');
      sb.writeln('昵称接口：${_clip(jsonEncode(d))}');
    } catch (e) {
      sb.writeln('昵称接口：$e');
    }

    try {
      final d = await _getJson('/wordbook/webapi/books');
      sb.writeln('books 接口：${_clip(jsonEncode(d))}');
    } catch (e) {
      sb.writeln('books 接口：$e');
    }

    try {
      final d = await _getJson('/wordbook/webapi/words', {'limit': '3', 'offset': '0'});
      sb.writeln('words 接口：${_clip(jsonEncode(d))}');
    } catch (e) {
      sb.writeln('words 接口：$e');
    }
    return sb.toString();
  }

  String _clip(String s, [int max = 420]) =>
      s.length <= max ? s : '${s.substring(0, max)}…';

  /// 单词本列表。
  /// `/books` 和 `/words?limit=50` 并发发出：前者有数据就直接用，
  /// 没有（词典笔账号常见）就用后者反推，两个请求同时在飞，首屏少一个来回。
  Future<List<Book>> books() async {
    final booksFuture = _getJson('/wordbook/webapi/books')
        .then(_parseBooks)
        .catchError((_) => <Book>[]);
    final wordsFuture = words(limit: 50, offset: 0)
        .catchError((_) => const WordPage(items: [], total: 0));

    final results = await Future.wait<Object>([booksFuture, wordsFuture]);
    final books = results[0] as List<Book>;
    if (books.isNotEmpty) return books;
    return _booksFromPage(results[1] as WordPage);
  }

  List<Book> _parseBooks(Map<String, dynamic> d) {
    final data = d['data'];
    final List raw;
    if (data is List) {
      raw = data;
    } else if (data is Map) {
      raw = (data['itemList'] ?? data['list'] ?? data['books'] ?? []) as List;
    } else {
      raw = const [];
    }
    return raw
        .whereType<Map>()
        .map((e) => Book.fromJson(e.cast<String, dynamic>()))
        .where((b) => b.id.isNotEmpty)
        .toList();
  }

  List<Book> _booksFromPage(WordPage page) {
    if (page.items.isEmpty) return const [];

    final byId = <String, Book>{};
    for (final w in page.items) {
      final id = w.bookId.isEmpty ? 'default' : w.bookId;
      final prev = byId[id];
      byId[id] = Book(
        id: id,
        name: _bookDisplayName(id, w.bookName),
        count: (prev?.count ?? 0) + 1,
        isDefault: id == 'default',
      );
    }
    // 只有一个分组时，用 total 校准数量（首屏只取了 50 条）
    if (byId.length == 1) {
      final only = byId.values.first;
      byId[only.id] = Book(
        id: only.id,
        name: only.name,
        count: page.total,
        isDefault: only.isDefault,
      );
    }
    return byId.values.toList();
  }

  String _bookDisplayName(String id, String name) {
    if (name.isNotEmpty && name != 'null') return name;
    switch (id) {
      case 'DICT_PEN':
        return '词典笔单词本';
      case 'default':
        return '默认单词本';
      default:
        return id;
    }
  }

  Future<WordPage> words({
    String? bookId,
    int limit = 100,
    int offset = 0,
  }) async {
    final params = <String, String>{
      'limit': '$limit',
      'offset': '$offset',
    };
    if (bookId != null && bookId.isNotEmpty) params['bookId'] = bookId;

    final d = await _getJson('/wordbook/webapi/words', params);
    final data = d['data'];
    if (data is! Map) return const WordPage(items: [], total: 0);

    final list = (data['itemList'] ?? const []) as List;
    final items = list
        .whereType<Map>()
        .map((e) => WordItem.fromJson(e.cast<String, dynamic>()))
        .where((w) => w.word.isNotEmpty)
        .toList();
    final total = int.tryParse('${data['total']}') ?? items.length;
    return WordPage(items: items, total: total);
  }

  /// 拉全某个单词本（或不传 bookId = 全部）的单词。
  Future<List<WordItem>> allWords({String? bookId}) async {
    final all = <WordItem>[];
    var offset = 0;
    var total = -1;
    while (true) {
      final page = await words(bookId: bookId, limit: 100, offset: offset);
      all.addAll(page.items);
      total = page.total;
      if (page.items.isEmpty) break;
      offset += page.items.length;
      if (offset >= total) break;
      if (offset > 20000) break; // 保险丝
    }
    return all;
  }

  Future<void> addWord(String word, {String bookId = 'default'}) async {
    final params = {'word': word, 'bookId': bookId};
    try {
      await _getJson('/wordbook/webapi/add', params);
    } on ApiException {
      // 老接口兜底
      final resp = await http
          .get(_uri('/wordbook/ajax', {
            'action': 'addword',
            'q': word,
            'date': _gmtNow(),
            'le': 'eng',
          }), headers: _headers)
          .timeout(_timeout);
      if (resp.statusCode != 200) rethrow;
    }
  }

  Future<void> deleteWord(String itemId) async {
    await _getJson('/wordbook/webapi/delete', {'itemId': itemId});
  }

  Future<void> moveWord(String itemId, String bookId) async {
    await _getJson('/wordbook/webapi/modify', {'itemId': itemId, 'bookId': bookId});
  }

  String _gmtNow() {
    final now = DateTime.now().toUtc();
    const week = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    const month = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];
    String two(int v) => v.toString().padLeft(2, '0');
    return '${week[now.weekday - 1]} ${month[now.month - 1]} ${two(now.day)} '
        '${now.year} ${two(now.hour)}:${two(now.minute)}:${two(now.second)} GMT';
  }
}
