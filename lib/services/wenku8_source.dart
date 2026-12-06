import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:charset/charset.dart' show gbk;
import 'package:shared_preferences/shared_preferences.dart';

import '../book_sources/book_source_reference.dart';
import '../official_books.dart';
import 'wenku8_parse.dart';

/// 轻小说文库（wenku8）内置源。
///
/// 原版轻小说文库 App「登录也打不开」的根因：它在每个请求上追加 `charset=gbk`，
/// 而站点 nginx 对任何带 `charset=` 查询参数的请求一律 403。这里所有请求都
/// **不带**该参数，响应按页面各自的编码解码：
///
/// * WAP（`/wap/…`）为 UTF-8，公开可读，是免登录的主通道；
/// * 桌面版（`/book`、`/novel`）为 GBK，公开可读，且正文含插图。
///
/// 榜单（`toplist.php`）与分类列表（`sortlist.php`）在两个版本上都要求登录，
/// 未登录时抛出 [Wenku8Exception.needsLogin]，由界面给出明确的登录入口，
/// 绝不留下无限骨架屏。解析逻辑全部在 [Wenku8Parse]，便于用真实样本验证。
class Wenku8Exception implements Exception {
  const Wenku8Exception(this.message, {this.needsLogin = false});

  final String message;
  final bool needsLogin;

  @override
  String toString() => message;
}

/// 轻小说文库的登录态：账号名 + Cookie，持久化到 SharedPreferences。
class Wenku8Session {
  static const _prefsKey = 'wenku8.session.v1';

  static final Map<String, String> _cookies = {};
  static String _username = '';
  static bool _loaded = false;

  static String get username => _username;

  static bool get isLoggedIn => _username.isNotEmpty && _cookies.isNotEmpty;

  static String get cookieHeader => _cookies.entries
      .map((entry) => '${entry.key}=${entry.value}')
      .join('; ');

  static Future<void> ensureLoaded() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefsKey);
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return;
      _username = '${decoded['username'] ?? ''}'.trim();
      final cookies = decoded['cookies'];
      if (cookies is Map) {
        for (final entry in cookies.entries) {
          final name = '${entry.key}'.trim();
          if (name.isEmpty) continue;
          _cookies[name] = '${entry.value}';
        }
      }
    } on Object {
      // 读取失败按未登录处理，不影响免登录内容。
    }
  }

  static Future<void> save() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _prefsKey,
        jsonEncode({'username': _username, 'cookies': _cookies}),
      );
    } on Object {
      // 持久化失败只影响下次启动的登录态。
    }
  }

  static void setUsername(String value) => _username = value.trim();

  static void clearCookies() => _cookies.clear();

  static Future<void> clear() async {
    _cookies.clear();
    _username = '';
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_prefsKey);
    } on Object {
      // 忽略。
    }
  }

  /// 吸收一条 `Set-Cookie` 响应头，只保留 `name=value`。
  static void absorbCookie(String raw) {
    final head = raw.split(';').first.trim();
    final index = head.indexOf('=');
    if (index <= 0) return;
    final name = head.substring(0, index).trim();
    final value = head.substring(index + 1).trim();
    if (name.isEmpty || value.isEmpty) return;
    _cookies[name] = value;
  }
}

class _Wenku8Response {
  const _Wenku8Response({
    required this.statusCode,
    required this.finalUri,
    required this.bytes,
  });

  final int statusCode;
  final Uri finalUri;
  final Uint8List bytes;
}

class Wenku8Source {
  /// `.cc` 优先，`.net` 备用；两者内容一致，只是网络可达性不同。
  static const _hosts = <String>['www.wenku8.cc', 'www.wenku8.net'];

  static const _desktopUa =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/120 Safari/537.36';

  static final Map<String, List<OfficialChapter>> _tocCache = {};

  static String get host => _hosts.first;

  static String bookUrlFor(String aid) => 'https://$host/book/$aid.htm';

  static String coverFor(String aid) => Wenku8Parse.coverFor(aid);

  // ───────────────────────── HTTP ─────────────────────────

  static Future<_Wenku8Response> _send(
    Uri uri, {
    String method = 'GET',
    String? body,
    String? referer,
  }) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15);
    try {
      final request = method == 'POST'
          ? await client.postUrl(uri)
          : await client.getUrl(uri);
      request.followRedirects = true;
      request.maxRedirects = 5;
      request.headers.set(HttpHeaders.userAgentHeader, _desktopUa);
      request.headers.set(
        HttpHeaders.acceptHeader,
        'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
      );
      request.headers.set(HttpHeaders.acceptLanguageHeader, 'zh-CN,zh;q=0.9');
      request.headers.set(
        HttpHeaders.refererHeader,
        referer ?? 'https://${uri.host}/',
      );
      final cookie = Wenku8Session.cookieHeader;
      if (cookie.isNotEmpty) {
        request.headers.set(HttpHeaders.cookieHeader, cookie);
      }
      if (body != null) {
        final bytes = utf8.encode(body);
        request.headers.contentType = ContentType(
          'application',
          'x-www-form-urlencoded',
          charset: 'utf-8',
        );
        request.contentLength = bytes.length;
        request.add(bytes);
      }
      final response = await request.close().timeout(
        const Duration(seconds: 25),
      );
      for (final raw
          in response.headers[HttpHeaders.setCookieHeader] ?? const <String>[]) {
        Wenku8Session.absorbCookie(raw);
      }
      final bytes = await response
          .fold<List<int>>(<int>[], (buffer, chunk) => buffer..addAll(chunk))
          .timeout(const Duration(seconds: 25));
      final redirects = response.redirects;
      return _Wenku8Response(
        statusCode: response.statusCode,
        finalUri: redirects.isEmpty ? uri : redirects.last.location,
        bytes: Uint8List.fromList(bytes),
      );
    } finally {
      client.close(force: true);
    }
  }

  /// 取一个页面；[wap] 为 true 时按 UTF-8 解码，否则按 GBK。
  /// 任何一步失败都会抛出带中文原因的 [Wenku8Exception]。
  static Future<String> _fetch(
    String path, {
    required bool wap,
    String method = 'GET',
    String? body,
  }) async {
    await Wenku8Session.ensureLoaded();
    Object? last;
    for (final host in _hosts) {
      final uri = Uri.parse('https://$host$path');
      try {
        final response = await _send(
          uri,
          method: method,
          body: body,
          referer: 'https://$host${wap ? '/wap/' : '/'}',
        );
        if (response.statusCode == 403) {
          throw const Wenku8Exception('轻小说文库拒绝了本次请求（HTTP 403）。');
        }
        if (response.statusCode < 200 || response.statusCode >= 300) {
          throw Wenku8Exception(
            '轻小说文库返回 HTTP ${response.statusCode}。',
          );
        }
        if (response.finalUri.path.contains('login.php')) {
          throw const Wenku8Exception(
            '该内容需要登录轻小说文库账号后才能查看。',
            needsLogin: true,
          );
        }
        return wap
            ? utf8.decode(response.bytes, allowMalformed: true)
            : _decodeGbk(response.bytes);
      } on Wenku8Exception catch (error) {
        if (error.needsLogin) rethrow;
        last = error;
      } on Object catch (error) {
        last = error;
      }
    }
    throw Wenku8Exception('无法连接轻小说文库（$last）。');
  }

  static String _decodeGbk(List<int> bytes) {
    try {
      return gbk.decode(bytes, allowMalformed: true);
    } on Object {
      return utf8.decode(bytes, allowMalformed: true);
    }
  }

  // ───────────────────────── 登录 ─────────────────────────

  /// WAP 登录页没有验证码，可直接用账号密码登录。
  static Future<void> login(String username, String password) async {
    final name = username.trim();
    if (name.isEmpty || password.isEmpty) {
      throw const Wenku8Exception('请输入轻小说文库账号和密码。');
    }
    await Wenku8Session.ensureLoaded();
    Wenku8Session.clearCookies();
    final body =
        'action=login&jumpurl=&username=${Uri.encodeQueryComponent(name)}'
        '&password=${Uri.encodeQueryComponent(password)}';
    final host = _hosts.first;
    final response = await _send(
      Uri.parse('https://$host/wap/login.php'),
      method: 'POST',
      body: body,
      referer: 'https://$host/wap/login.php',
    );
    if (response.statusCode >= 400) {
      throw Wenku8Exception('登录请求失败（HTTP ${response.statusCode}）。');
    }
    final home = await _fetch('/wap/', wap: true);
    if (_isGuest(home)) {
      Wenku8Session.clearCookies();
      throw const Wenku8Exception(
        '登录失败：账号或密码不正确，或该账号已被限制。',
      );
    }
    Wenku8Session.setUsername(name);
    await Wenku8Session.save();
  }

  static Future<void> logout() async {
    await Wenku8Session.clear();
    _tocCache.clear();
  }

  /// 回到首页确认当前 Cookie 是否仍然有效。
  static Future<bool> checkLoggedIn() async {
    try {
      final home = await _fetch('/wap/', wap: true);
      return !_isGuest(home);
    } on Object {
      return false;
    }
  }

  /// 只认游客问候语与登录表单；登录后的首页仍可能带 `/wap/login.php`
  /// 链接（例如退出入口），不能拿它当未登录的判据。
  static bool _isGuest(String wapHtml) =>
      wapHtml.contains('您好!游客') ||
      (wapHtml.contains('name="username"') &&
          wapHtml.contains('name="password"'));

  // ───────────────────────── 榜单 ─────────────────────────

  static Future<OfficialRankingPage> ranking(
    OfficialRanking ranking,
    int page,
  ) async {
    if (page > 1) {
      return OfficialRankingPage(books: const [], hasMore: false, page: page);
    }
    final kind = ranking.kind;
    if (kind.startsWith('home:')) {
      final name = kind.substring(5);
      final html = await _fetch('/wap/', wap: true);
      final books = _toBooks(Wenku8Parse.homeBoard(html, name));
      if (books.isEmpty) {
        throw Wenku8Exception('轻小说文库首页未找到「$name」板块。');
      }
      return OfficialRankingPage(books: books, hasMore: false, page: page);
    }
    if (kind.startsWith('toplist:')) {
      final sort = kind.substring(8);
      final html = await _fetch(
        '/wap/article/toplist.php?sort=$sort',
        wap: true,
      );
      final books = _toBooks(Wenku8Parse.listBooks(html));
      if (books.isEmpty) {
        throw Wenku8Exception(
          '轻小说文库榜单（$sort）页面结构无法识别，请稍后再试。',
        );
      }
      return OfficialRankingPage(books: books, hasMore: false, page: page);
    }
    throw Wenku8Exception('未知的轻小说文库榜单：$kind');
  }

  static List<OfficialBook> _toBooks(List<Wenku8BookRef> refs) => [
    for (final ref in refs)
      OfficialBook(
        site: OfficialSite.wenku8,
        bookId: ref.id,
        title: ref.title,
        author: ref.author,
        kind: '',
        summary: '',
        coverUrl: coverFor(ref.id),
        bookUrl: bookUrlFor(ref.id),
      ),
  ];

  // ───────────────────────── 搜索 ─────────────────────────

  /// WAP 搜索只接受 POST；先按书名，无结果再按作者。
  static Future<OfficialRankingPage> search(String query, int page) async {
    final keyword = query.trim();
    if (keyword.isEmpty || page > 1) {
      return OfficialRankingPage(books: const [], hasMore: false, page: page);
    }
    var books = await _searchOnce(keyword, 'articlename');
    if (books.isEmpty) books = await _searchOnce(keyword, 'author');
    return OfficialRankingPage(books: books, hasMore: false, page: page);
  }

  static Future<List<OfficialBook>> _searchOnce(
    String keyword,
    String searchType,
  ) async {
    final body =
        'action=search&searchtype=$searchType'
        '&searchkey=${Uri.encodeQueryComponent(keyword)}';
    final html = await _fetch(
      '/wap/article/search.php',
      wap: true,
      method: 'POST',
      body: body,
    );
    return _toBooks(Wenku8Parse.searchBooks(html));
  }

  // ───────────────────────── 详情 ─────────────────────────

  static Future<OfficialBookData> detail(BookSourceRef ref) async {
    final aid = _aidFrom(ref.bookUrl);
    if (aid.isEmpty) throw const Wenku8Exception('轻小说文库书籍地址无效。');
    Wenku8DetailInfo info;
    try {
      info = Wenku8Parse.deskDetail(
        await _fetch('/book/$aid.htm', wap: false),
        aid,
      );
    } on Wenku8Exception catch (error) {
      if (error.needsLogin) rethrow;
      info = Wenku8Parse.wapDetail(
        await _fetch('/wap/article/articleinfo.php?id=$aid', wap: true),
        aid,
      );
    } on Object {
      info = Wenku8Parse.wapDetail(
        await _fetch('/wap/article/articleinfo.php?id=$aid', wap: true),
        aid,
      );
    }
    if (info.title.isEmpty) {
      throw const Wenku8Exception('轻小说文库详情页结构已变化。');
    }

    var chapterCount = 0;
    if (info.tocPath.isNotEmpty) {
      try {
        chapterCount = (await _loadToc(aid, info.tocPath)).length;
      } on Object {
        // 目录读取失败不影响详情展示。
      }
    }

    return OfficialBookData(
      title: info.title,
      author: info.author,
      intro: info.intro,
      kind: info.kind,
      coverUrl: info.coverUrl,
      tocUrl: info.tocPath.isEmpty
          ? 'https://$host/wap/article/readbook.php?aid=$aid'
          : 'https://$host${info.tocPath}',
      status: info.status,
      isComplete: info.isComplete,
      chapterCount: chapterCount,
      wordCount: info.wordCount,
      updateTime: info.updateTime,
    );
  }

  // ───────────────────────── 目录 ─────────────────────────

  static Future<List<OfficialChapter>> chapters(BookSourceRef ref) async {
    final aid = _aidFrom(ref.bookUrl);
    if (aid.isEmpty) throw const Wenku8Exception('轻小说文库书籍地址无效。');
    final cached = _tocCache[aid];
    if (cached != null) return cached;
    try {
      return await _loadToc(aid, _tocPathOf(ref.tocUrl, aid));
    } on Wenku8Exception catch (error) {
      if (error.needsLogin) rethrow;
    } on Object {
      // 桌面目录不可用时回退到 WAP 目录。
    }
    return _wapChapters(aid);
  }

  static String? _tocPathOf(String? tocUrl, String aid) {
    if (tocUrl == null || tocUrl.isEmpty) return null;
    final match = RegExp(
      '(/novel/(\\d+)/$aid/index\\.htm)',
    ).firstMatch(tocUrl);
    return match?.group(1);
  }

  /// 桌面目录页；[knownPath] 为空时回到详情页取 `小说目录` 链接，
  /// 不能假定目录分卷号恒为 1。
  static Future<List<OfficialChapter>> _loadToc(
    String aid,
    String? knownPath,
  ) async {
    final cached = _tocCache[aid];
    if (cached != null) return cached;
    var path = knownPath;
    if (path == null || path.isEmpty) {
      final book = await _fetch('/book/$aid.htm', wap: false);
      path = Wenku8Parse.tocPath(book, aid);
    }
    if (path == null || path.isEmpty) {
      throw const Wenku8Exception('轻小说文库详情页未提供目录地址。');
    }
    final html = await _fetch(path, wap: false);
    final refs = Wenku8Parse.toc(html);
    if (refs.isEmpty) {
      throw const Wenku8Exception('轻小说文库目录为空。');
    }
    final base = path.substring(0, path.lastIndexOf('/') + 1);
    final chapters = [
      for (final ref in refs)
        OfficialChapter(
          title: ref.displayTitle,
          url: 'https://$host$base${ref.cid}.htm',
        ),
    ];
    _tocCache[aid] = chapters;
    return chapters;
  }

  /// WAP 目录兜底：`readbook.php` 按页返回，页码在 `[当前/总页]` 里。
  static Future<List<OfficialChapter>> _wapChapters(String aid) async {
    final refs = <Wenku8ChapterRef>[];
    final seen = <String>{};
    for (var page = 1; page <= 80; page++) {
      final path = page == 1
          ? '/wap/article/readbook.php?aid=$aid'
          : '/wap/article/readbook.php?aid=$aid&page=$page';
      final html = await _fetch(path, wap: true);
      var added = 0;
      for (final ref in Wenku8Parse.wapToc(html)) {
        if (!seen.add(ref.cid)) continue;
        refs.add(ref);
        added++;
      }
      final total = Wenku8Parse.totalPages(html);
      if (total == null || page >= total || added == 0) break;
    }
    if (refs.isEmpty) {
      throw const Wenku8Exception('轻小说文库目录为空。');
    }
    return [
      for (final ref in refs)
        OfficialChapter(
          title: ref.displayTitle,
          url: 'https://$host/wap/article/readchapter.php'
              '?aid=$aid&cid=${ref.cid}',
        ),
    ];
  }

  // ───────────────────────── 正文 ─────────────────────────

  static Future<String> content(String chapterUrl) async {
    final uri = Uri.tryParse(chapterUrl);
    if (uri == null || uri.path.isEmpty) {
      throw const Wenku8Exception('轻小说文库章节地址无效。');
    }
    if (uri.path.contains('/novel/')) return _deskContent(uri);
    if (uri.path.contains('readchapter.php')) return _wapContent(uri);
    throw const Wenku8Exception('无法识别的轻小说文库章节地址。');
  }

  static Future<String> _deskContent(Uri uri) async {
    final path = uri.hasQuery ? '${uri.path}?${uri.query}' : uri.path;
    final inner = Wenku8Parse.deskContent(await _fetch(path, wap: false));
    if (inner.isEmpty) {
      throw const Wenku8Exception('轻小说文库正文为空。');
    }
    return inner;
  }

  static Future<String> _wapContent(Uri uri) async {
    final aid = uri.queryParameters['aid'] ?? '';
    final cid = uri.queryParameters['cid'] ?? '';
    final pages = <String>[];
    var total = 1;
    for (var page = 1; page <= 60; page++) {
      final query = page == 1 ? uri.query : '${uri.query}&page=$page';
      final html = await _fetch('${uri.path}?$query', wap: true);
      if (Wenku8Parse.isImageOnlyChapter(html)) {
        return _deskContentFor(aid, cid);
      }
      total = Wenku8Parse.totalPages(html) ?? 1;
      final text = Wenku8Parse.wapContentSegment(html);
      if (text.isEmpty) break;
      pages.add(text);
      if (page >= total) break;
    }
    if (pages.isEmpty) {
      throw const Wenku8Exception('轻小说文库正文为空。');
    }
    return pages.join('\n');
  }

  /// WAP 纯图片章节：改走桌面版取插图。
  static Future<String> _deskContentFor(String aid, String cid) async {
    const fallback = '<p>本章节为纯图片内容，轻小说文库仅在电脑版提供。</p>';
    if (aid.isEmpty || cid.isEmpty) return fallback;
    try {
      for (final chapter in await _loadToc(aid, null)) {
        if (chapter.url.endsWith('/$cid.htm')) {
          return await _deskContent(Uri.parse(chapter.url));
        }
      }
    } on Object {
      // 落到下面的文字提示。
    }
    return fallback;
  }

  // ───────────────────────── 工具 ─────────────────────────

  static String _aidFrom(String url) {
    for (final pattern in <RegExp>[
      RegExp(r'/book/(\d+)\.htm'),
      RegExp(r'/novel/\d+/(\d+)/'),
      RegExp(r'articleinfo\.php\?id=(\d+)'),
      RegExp(r'readbook\.php\?aid=(\d+)'),
      RegExp(r'readchapter\.php\?aid=(\d+)'),
      RegExp(r'[?&]aid=(\d+)'),
      RegExp(r'[?&]id=(\d+)'),
    ]) {
      final match = pattern.firstMatch(url);
      if (match != null) return match.group(1)!;
    }
    return '';
  }
}