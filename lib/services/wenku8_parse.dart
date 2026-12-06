import 'package:html/parser.dart' as html_parser;

/// 轻小说文库的纯解析层：不联网、不依赖 Flutter，
/// 这样可以用抓下来的真实页面样本直接验证。
///
/// 页面编码与入口：
/// * WAP（`/wap/…`）为 UTF-8，公开可读；
/// * 桌面版（`/book`、`/novel`）为 GBK，公开可读，正文含插图。
class Wenku8BookRef {
  const Wenku8BookRef({
    required this.id,
    required this.title,
    this.author = '',
  });

  final String id;
  final String title;
  final String author;
}

class Wenku8ChapterRef {
  const Wenku8ChapterRef({
    required this.cid,
    required this.title,
    this.volume = '',
  });

  final String cid;
  final String title;
  final String volume;

  /// 官方目录不分组，这里把卷名并进章节标题，避免同名章节（如各卷「插图」）混淆。
  String get displayTitle => volume.isEmpty ? title : '$volume · $title';
}

class Wenku8DetailInfo {
  const Wenku8DetailInfo({
    required this.title,
    required this.author,
    required this.intro,
    required this.kind,
    required this.coverUrl,
    required this.status,
    required this.isComplete,
    required this.tocPath,
    this.wordCount,
    this.updateTime,
  });

  final String title;
  final String author;
  final String intro;
  final String kind;
  final String coverUrl;
  final String status;
  final bool isComplete;

  /// 桌面目录页路径，形如 `/novel/1/1973/index.htm`；WAP 兜底时为空。
  final String tocPath;
  final int? wordCount;
  final String? updateTime;
}

class Wenku8Parse {
  /// 封面地址可由 aid 直接推出：`/image/{aid~/1000}/{aid}/{aid}s.jpg`。
  static String coverFor(String aid) {
    final id = int.tryParse(aid);
    if (id == null || id <= 0) return '';
    return 'https://img.wenku8.com/image/${id ~/ 1000}/$aid/${aid}s.jpg';
  }

  /// 站点页面上写的是 `http://img.wenku8.com/...`，实测 https 同样可取，统一升级。
  static String normalizeCover(String url) =>
      url.startsWith('http://img.wenku8.com/')
      ? 'https://${url.substring('http://'.length)}'
      : url;

  /// WAP 详情页的更新时间是 `26-11-22`，补成四位年份与桌面版一致。
  static String? normalizeDate(String? value) {
    final text = value?.trim() ?? '';
    if (text.isEmpty) return null;
    if (RegExp(r'^\d{2}-\d{2}-\d{2}$').hasMatch(text)) return '20$text';
    return text;
  }

  /// 详情页里的「小说目录」链接；目录分卷号不能假定为 1。
  static String? tocPath(String html, String aid) => RegExp(
        'href="(/novel/(\\d+)/$aid/index\\.htm)"',
      ).firstMatch(html)?.group(1) ??
      RegExp('(/novel/(\\d+)/$aid/index\\.htm)').firstMatch(html)?.group(1);

  // ───────────────────────── 列表 ─────────────────────────

  /// WAP 首页的免登录板块，标题形如 `【今日热榜】`。
  static List<Wenku8BookRef> homeBoard(String html, String name) {
    final marker = '【$name】';
    final start = html.indexOf(marker);
    if (start < 0) return const [];
    final from = start + marker.length;
    var end = html.indexOf('【', from);
    if (end < 0) end = html.length;
    return listBooks(html.substring(from, end));
  }

  /// 任意列表页里的书籍链接，兼容 WAP 与桌面两种地址写法。
  static List<Wenku8BookRef> listBooks(String html) {
    final books = <Wenku8BookRef>[];
    final seen = <String>{};
    void add(String id, String rawTitle) {
      final title = clean(rawTitle);
      if (id.isEmpty || title.isEmpty || !seen.add(id)) return;
      if (_isNoiseTitle(title)) return;
      books.add(Wenku8BookRef(id: id, title: title));
    }

    for (final match in RegExp(
      r'articleinfo\.php\?id=(\d+)"[^>]*>([^<]*)</a>',
    ).allMatches(html)) {
      add(match.group(1)!, match.group(2)!);
    }
    for (final match in RegExp(
      r'/book/(\d+)\.htm"[^>]*>([^<]*)</a>',
    ).allMatches(html)) {
      add(match.group(1)!, match.group(2)!);
    }
    return books;
  }

  /// 搜索结果形如 `《书名》作者`。
  static List<Wenku8BookRef> searchBooks(String html) {
    final books = <Wenku8BookRef>[];
    final seen = <String>{};
    for (final match in RegExp(
      r'articleinfo\.php\?id=(\d+)"[^>]*>([^<]*)</a>',
    ).allMatches(html)) {
      final id = match.group(1)!;
      if (!seen.add(id)) continue;
      final (title, author) = splitTitleAuthor(clean(match.group(2)!));
      if (title.isEmpty) continue;
      books.add(Wenku8BookRef(id: id, title: title, author: author));
    }
    return books;
  }

  static (String, String) splitTitleAuthor(String text) {
    final match = RegExp(r'^《(.*?)》\s*(.*)$').firstMatch(text);
    if (match == null) return (text, '');
    return (match.group(1)!.trim(), match.group(2)!.trim());
  }

  static bool _isNoiseTitle(String title) => const <String>[
    '登录',
    '注册',
    '首页',
    '书架',
    '消息',
    '分类',
    '排行',
    '全本',
    '新书',
    '搜书',
    '更多',
    '返回书页',
    '返回书目',
  ].contains(title);

  // ───────────────────────── 详情 ─────────────────────────

  static Wenku8DetailInfo deskDetail(String html, String aid) {
    String field(String label) =>
        RegExp('$label：([^<]*)').firstMatch(html)?.group(1)?.trim() ?? '';

    var title = RegExp(
      r'<span style="font-size:16px;[^"]*">\s*<b>([^<]+)</b>',
    ).firstMatch(html)?.group(1)?.trim() ?? '';
    if (title.isEmpty) {
      final pageTitle =
          RegExp(r'<title>([^<]*)</title>').firstMatch(html)?.group(1) ?? '';
      title = pageTitle.split(' - ').first.trim();
    }
    final cover =
        RegExp(
          r'<img src="(https?://img\.wenku8\.com[^"]+)"',
        ).firstMatch(html)?.group(1) ??
        coverFor(aid);
    final intro = plainText(
      RegExp(
            r'内容简介：</span>\s*<br\s*/?>\s*<span[^>]*>([\s\S]*?)</span>',
          ).firstMatch(html)?.group(1) ??
          '',
    );
    final status = field('文章状态');
    final words = RegExp(r'(\d+)').firstMatch(field('全文长度'))?.group(1);
    final category = field('文库分类');
    final tags = field('作品Tags');
    final updated = field('最后更新');

    return Wenku8DetailInfo(
      title: clean(title),
      author: clean(field('小说作者')),
      intro: intro,
      kind: [category, tags].where((value) => value.isNotEmpty).join(' · '),
      coverUrl: normalizeCover(cover),
      status: status.isEmpty ? '连载中' : status,
      isComplete: status.contains('完') && !status.contains('连载'),
      tocPath: tocPath(html, aid) ?? '',
      wordCount: int.tryParse(words ?? ''),
      updateTime: normalizeDate(updated),
    );
  }

  static Wenku8DetailInfo wapDetail(String html, String aid) {
    final title = clean(
      RegExp(r'<b>([^<]+)</b>').firstMatch(html)?.group(1) ?? '',
    );
    final author = clean(
      RegExp(r'作者:<anchor>([^<]*)<go').firstMatch(html)?.group(1) ?? '',
    );
    final category = clean(
      RegExp(r'类别:<a[^>]*>([^<]*)</a>').firstMatch(html)?.group(1) ?? '',
    );
    final status = clean(
      RegExp(r'状态:([^<]*)<br').firstMatch(html)?.group(1) ?? '',
    );
    final words = RegExp(r'字数:(\d+)字').firstMatch(html)?.group(1);
    final update = RegExp(r'更新:([\d-]+)').firstMatch(html)?.group(1);
    final cover =
        RegExp(r'<img src="(https?://img\.wenku8\.com[^"]+)"')
            .firstMatch(html)
            ?.group(1) ??
        coverFor(aid);
    final introStart = html.indexOf('[作品简介]');
    final introEnd = html.indexOf('<p align="center">', introStart + 1);
    final intro = introStart < 0
        ? ''
        : plainText(
            html.substring(
              introStart + '[作品简介]'.length,
              introEnd < 0 ? html.length : introEnd,
            ),
          );

    return Wenku8DetailInfo(
      title: title,
      author: author,
      intro: intro,
      kind: category,
      coverUrl: normalizeCover(cover),
      status: status.isEmpty ? '连载中' : status,
      isComplete: status.contains('完') && !status.contains('连载'),
      tocPath: '',
      wordCount: int.tryParse(words ?? ''),
      updateTime: normalizeDate(update),
    );
  }

  // ───────────────────────── 目录 ─────────────────────────

  /// 桌面目录页：单个 `table.css`，`td.vcss` 为卷名，`td.ccss` 内是章节链接。
  static List<Wenku8ChapterRef> toc(String html) {
    final document = html_parser.parse(html);
    final table = document.querySelector('table.css');
    if (table == null) return const [];
    final chapters = <Wenku8ChapterRef>[];
    final seen = <String>{};
    var volume = '';
    for (final row in table.querySelectorAll('tr')) {
      for (final cell in row.children) {
        if (cell.classes.contains('vcss')) {
          volume = clean(cell.text);
          continue;
        }
        final link = cell.querySelector('a[href]');
        if (link == null) continue;
        final href = (link.attributes['href'] ?? '').trim();
        final cid = RegExp(r'^(\d+)\.htm').firstMatch(href)?.group(1);
        if (cid == null || !seen.add(cid)) continue;
        final title = clean(link.text);
        if (title.isEmpty) continue;
        chapters.add(
          Wenku8ChapterRef(cid: cid, title: title, volume: volume),
        );
      }
    }
    return chapters;
  }

  /// WAP 目录页：卷名用 `〖…〗`，章节链接指向 `readchapter.php`。
  static List<Wenku8ChapterRef> wapToc(String html) {
    final chapters = <Wenku8ChapterRef>[];
    final seen = <String>{};
    var volume = '';
    for (final match in RegExp(
      r'〖([^〗]*)〗'
      r'|<a href="readchapter\.php\?aid=\d+&(?:amp;)?cid=(\d+)"[^>]*>([^<]*)</a>',
    ).allMatches(html)) {
      if (match.group(1) != null) {
        volume = clean(match.group(1)!);
        continue;
      }
      final cid = match.group(2)!;
      if (!seen.add(cid)) continue;
      final title = clean(match.group(3)!);
      if (title.isEmpty) continue;
      chapters.add(
        Wenku8ChapterRef(cid: cid, title: title, volume: volume),
      );
    }
    return chapters;
  }

  /// 列表页脚的分页标记 `[当前/总页]`。
  static int? totalPages(String html) => int.tryParse(
    RegExp(r'\[(\d+)/(\d+)\]').firstMatch(html)?.group(2) ?? '',
  );

  // ───────────────────────── 正文 ─────────────────────────

  /// 桌面正文容器 `#content`，去掉首尾两段站点声明。
  static String deskContent(String html) {
    final document = html_parser.parse(html);
    final body = document.querySelector('#content');
    if (body == null) return '';
    for (final node in body.querySelectorAll('ul#contentdp, script, style')) {
      node.remove();
    }
    return body.innerHtml.trim();
  }

  /// WAP 正文夹在两个分页跳转条之间。
  static String wapContentSegment(String html) {
    final marks = RegExp(
      r'\[\d+/\d+\]\s*<input[^>]*>\s*<anchor[\s\S]*?</anchor>',
    ).allMatches(html).toList();
    if (marks.length < 2) return '';
    return html.substring(marks.first.end, marks[1].start).trim();
  }

  /// WAP 对纯图片章节只给一句提示，插图要走桌面版。
  static bool isImageOnlyChapter(String html) =>
      html.contains('本章节是纯图片内容');

  // ───────────────────────── 文本工具 ─────────────────────────

  static String clean(String value) =>
      decodeEntities(value).replaceAll(RegExp(r'\s+'), ' ').trim();

  static String plainText(String value) {
    if (value.isEmpty) return '';
    final withBreaks = value.replaceAll(
      RegExp(r'<br\s*/?>', caseSensitive: false),
      '\n',
    );
    final text = decodeEntities(withBreaks.replaceAll(RegExp(r'<[^>]+>'), ''));
    return text
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n')
        .replaceAll(RegExp(r'\n{3,}'), '\n\n')
        .trim();
  }

  static String decodeEntities(String value) {
    if (!value.contains('&')) return value;
    var text = value;
    const entities = <String, String>{
      '&nbsp;': ' ',
      '&amp;': '&',
      '&lt;': '<',
      '&gt;': '>',
      '&quot;': '"',
      '&#39;': "'",
      '&#x27;': "'",
    };
    entities.forEach((key, replacement) {
      text = text.replaceAll(key, replacement);
    });
    return text.replaceAllMapped(
      RegExp(r'&#(\d+);'),
      (match) {
        final code = int.tryParse(match.group(1)!);
        return code == null ? match.group(0)! : String.fromCharCode(code);
      },
    );
  }
}