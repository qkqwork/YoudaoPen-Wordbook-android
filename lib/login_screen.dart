import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import 'books_screen.dart';
import 'core.dart';

/// 登录页：内嵌有道网页，用户用任意方式（手机号验证码 / 微信扫码）登录，
/// 登录成功后自动抓取 Cookie 并保存。
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  /// 单词本页（登录后回落的目标）
  static const String _wordbookUrl =
      'https://dict.youdao.com/wordbook/wordlist';

  /// 有道真正的登录页：c.youdao.com 的通用登录组件。
  /// redirect_url 决定登录成功后跳回哪里，这里指向单词本。
  late final String _loginUrl;

  /// 关键：手机 UA 下 dict.youdao.com 会跳到手机版首页，那里根本没有登录入口。
  /// 用桌面 UA 才能拿到完整站点（和电脑浏览器里看到的一致）。
  static const String _ua =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/125.0.0.0 Safari/537.36';

  InAppWebViewController? _web;
  double _progress = 0;
  bool _busy = false;
  DateTime _lastTry = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  void initState() {
    super.initState();
    final redirect = Uri.encodeComponent(_wordbookUrl);
    final t = DateTime.now().millisecondsSinceEpoch;
    _loginUrl = 'https://c.youdao.com/common-login-web/index.html'
        '?redirect_url=$redirect&t=$t';
  }

  Future<void> _tryCapture({bool manual = false}) async {
    if (_busy) return;
    final now = DateTime.now();
    // 自动尝试做节流，避免每个页面都打一次接口
    if (!manual && now.difference(_lastTry).inSeconds < 3) return;
    _lastTry = now;

    setState(() => _busy = true);
    try {
      final cookies = await CookieManager.instance()
          .getCookies(url: WebUri('https://dict.youdao.com'));
      final cookieStr =
          cookies.map((c) => '${c.name}=${c.value}').join('; ');
      if (cookieStr.isEmpty) {
        if (manual) _toast('还没读到 Cookie，请先在页面里完成登录');
        return;
      }
      final api = YoudaoApi(cookie: cookieStr);
      final nick = await api.nickname();
      await SessionStore.save(cookieStr, nick: nick);
      if (!mounted) return;
      _toast('登录成功：$nick');
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (_) => const BooksScreen()),
      );
    } on ApiException catch (e) {
      if (manual) _toast('还没登录成功：${e.message}');
    } catch (e) {
      if (manual) _toast('网络异常：$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  void _open(String url) {
    _web?.loadUrl(urlRequest: URLRequest(url: WebUri(url)));
  }

  Future<void> _pasteCookie() async {
    final ctrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('手动粘贴 Cookie'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              '在电脑浏览器登录 dict.youdao.com 后，F12 → Network → 任意请求 → '
              '复制 Cookie 整串粘贴到这里。',
              style: TextStyle(fontSize: 12, color: Colors.grey),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: ctrl,
              maxLines: 5,
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                hintText: 'OUTFOX_SEARCH_USER_ID=...; DICT_UGC=...',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('校验并保存')),
        ],
      ),
    );
    if (ok != true) return;
    final value = ctrl.text.trim();
    if (value.isEmpty) return;
    setState(() => _busy = true);
    try {
      final api = YoudaoApi(cookie: value);
      final nick = await api.nickname();
      await SessionStore.save(value, nick: nick);
      if (!mounted) return;
      _toast('登录成功：$nick');
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (_) => const BooksScreen()),
      );
    } catch (e) {
      _toast('Cookie 无效：$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('登录有道账号'),
        actions: [
          PopupMenuButton<String>(
            tooltip: '页面不对？',
            onSelected: (v) {
              if (v == 'login') _open(_loginUrl);
              if (v == 'wordbook') _open(_wordbookUrl);
              if (v == 'reload') _web?.reload();
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'login', child: Text('打开登录页')),
              PopupMenuItem(value: 'wordbook', child: Text('打开单词本')),
              PopupMenuItem(value: 'reload', child: Text('刷新页面')),
            ],
          ),
        ],
        bottom: _progress < 1
            ? PreferredSize(
                preferredSize: const Size.fromHeight(2),
                child: LinearProgressIndicator(value: _progress, minHeight: 2),
              )
            : null,
      ),
      body: Column(
        children: [
          Container(
            width: double.infinity,
            color: const Color(0xFFFFF7E6),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            child: const Text(
              '如果页面是首页、找不到登录入口，点右上角 ⋮ 选「打开登录页」',
              style: TextStyle(fontSize: 12, color: Color(0xFF8A6D3B)),
            ),
          ),
          Expanded(
            child: InAppWebView(
              initialUrlRequest: URLRequest(url: WebUri(_loginUrl)),
              initialSettings: InAppWebViewSettings(
                javaScriptEnabled: true,
                domStorageEnabled: true,
                thirdPartyCookiesEnabled: true,
                sharedCookiesEnabled: true,
                userAgent: _ua,
                supportZoom: true,
                useWideViewPort: true,
                loadWithOverviewMode: true,
              ),
              onWebViewCreated: (c) => _web = c,
              onProgressChanged: (c, p) {
                if (mounted) setState(() => _progress = p / 100);
              },
              onLoadStop: (c, url) {
                final host = url?.host ?? '';
                if (host.endsWith('youdao.com')) {
                  _tryCapture();
                }
              },
            ),
          ),
          SafeArea(
            top: false,
            child: Container(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
              decoration: const BoxDecoration(
                color: Colors.white,
                border: Border(top: BorderSide(color: Color(0xFFE6E6E6))),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: double.infinity,
                    height: 46,
                    child: FilledButton(
                      onPressed: _busy ? null : () => _tryCapture(manual: true),
                      child: _busy
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                  strokeWidth: 2, color: Colors.white),
                            )
                          : const Text('我已登录，进入单词本'),
                    ),
                  ),
                  TextButton(
                    onPressed: _busy ? null : _pasteCookie,
                    child: const Text('登录不上？手动粘贴 Cookie'),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
