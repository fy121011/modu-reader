/// 整书导出：把已缓存的正文与插图写成 TXT 或 EPUB 字节。
///
/// 纯数据层：不依赖 Flutter UI，也不直接读磁盘。正文、插图、封面和书签附录
/// 都由调用方传入，方便单元测试；取数与落盘在 book_export_service.dart。
library;

import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:archive/archive.dart';

import 'catalog.dart';
import 'reader_content.dart';
import 'reader_rich_content.dart';

enum BookExportFormat { txt, epub }

extension BookExportFormatLabel on BookExportFormat {
  String get extension => this == BookExportFormat.txt ? 'txt' : 'epub';
  String get mime =>
      this == BookExportFormat.txt ? 'text/plain' : 'application/epub+zip';
  String get label => this == BookExportFormat.txt ? 'TXT' : 'EPUB';
}

/// 导出内容开关。章节范围由调用方通过 [BookExportRequest.chapters] 决定。
class BookExportOptions {
  const BookExportOptions({
    this.format = BookExportFormat.epub,
    this.includeIllustrations = true,
    this.includeCover = true,
    this.includeToc = true,
    this.includeNotes = true,
  });

  final BookExportFormat format;

  /// EPUB 才嵌图；TXT 始终只写「[插图]」占位。
  final bool includeIllustrations;
  final bool includeCover;
  final bool includeToc;

  /// 是否附带书签、划线与摘录附录。
  final bool includeNotes;

  BookExportOptions copyWith({
    BookExportFormat? format,
    bool? includeIllustrations,
    bool? includeCover,
    bool? includeToc,
    bool? includeNotes,
  }) => BookExportOptions(
    format: format ?? this.format,
    includeIllustrations: includeIllustrations ?? this.includeIllustrations,
    includeCover: includeCover ?? this.includeCover,
    includeToc: includeToc ?? this.includeToc,
    includeNotes: includeNotes ?? this.includeNotes,
  );
}

/// 一章已取到的正文。[body] 是离线缓存里的原始文本，未解析。
class BookExportChapter {
  const BookExportChapter(this.chapter, this.body);
  final NovelChapter chapter;
  final String body;
}

class BookExportRequest {
  const BookExportRequest({
    required this.title,
    required this.author,
    required this.chapters,
    this.cover,
    this.notesMarkdown = '',
    this.options = const BookExportOptions(),
    this.exportedAt,
    this.identifier,
  });

  final String title;
  final String author;
  final List<BookExportChapter> chapters;

  /// 封面字节；为空或取不到时不写封面。
  final Uint8List? cover;

  /// 书签与划线的 Markdown 附录；为空则不写附录。
  final String notesMarkdown;

  final BookExportOptions options;
  final DateTime? exportedAt;

  /// EPUB 唯一标识；为空时随机生成。
  final String? identifier;
}

class BookExportResult {
  const BookExportResult({
    required this.bytes,
    required this.fileName,
    required this.mime,
    required this.chapters,
    required this.illustrations,
  });

  final Uint8List bytes;
  final String fileName;
  final String mime;
  final int chapters;
  final int illustrations;
}

/// 用户在导出过程中取消。
class BookExportCancelled implements Exception {
  const BookExportCancelled();
  @override
  String toString() => '导出已取消';
}

typedef BookExportImageLoader = Future<Uint8List?> Function(String url);
typedef BookExportProgress = void Function(int completed, int total);

/// 单个导出文件上限，与三端原生导出通道一致。
const int bookExportMaxBytes = 128 * 1024 * 1024;

String bookExportMime(BookExportFormat format) => format.mime;

/// 文件名：书名 + 作者，剔除文件系统保留字符，过长时截断。
String bookExportFileName(
  String title,
  String author,
  BookExportFormat format,
) {
  String clean(String value) => value
      .replaceAll(RegExp(r'[\\/:*?"<>|]'), ' ')
      .replaceAll(RegExp(r'[\u0000-\u001f]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  final name = clean(title);
  final by = clean(author);
  final stem = by.isEmpty ? name : '$name - $by';
  final safe = stem.isEmpty ? '导出书籍' : stem;
  final limited = safe.length > 80 ? safe.substring(0, 80).trim() : safe;
  return '$limited.${format.extension}';
}

/// 逐章解析、收集图片，最后按格式写出字节。
Future<BookExportResult> buildBookExport(
  BookExportRequest request, {
  required BookExportImageLoader loadImage,
  BookExportProgress? onProgress,
  bool Function()? cancelled,
}) async {
  final options = request.options;
  final total = request.chapters.length;
  if (total == 0) throw const FormatException('没有可导出的章节');
  final images = <String, _ExportImage>{};
  final chapters = <_ExportChapter>[];
  var illustrations = 0;
  for (var index = 0; index < total; index++) {
    if (cancelled?.call() == true) throw const BookExportCancelled();
    final source = request.chapters[index];
    final content = await ReaderContent.parse(source.body);
    final blocks = <_ExportBlock>[];
    for (final position in content.order) {
      final paragraph = content.paragraphs[position];
      final format = content.formats[position];
      for (final piece in _pieces(
        paragraph,
        format,
        withImages: options.includeIllustrations,
      )) {
        final url = piece.url;
        if (url == null) {
          blocks.add(_ExportBlock.text(piece.text));
          continue;
        }
        final image = options.includeIllustrations
            ? await _resolveImage(url, images, loadImage, cancelled)
            : null;
        if (image != null) illustrations++;
        blocks.add(_ExportBlock.image(image?.name ?? ''));
      }
    }
    final title = source.chapter.title.trim();
    chapters.add(
      _ExportChapter(title.isEmpty ? '第 ${index + 1} 章' : title, blocks),
    );
    onProgress?.call(index + 1, total);
  }
  if (cancelled?.call() == true) throw const BookExportCancelled();

  final at = request.exportedAt ?? DateTime.now();
  final notes = options.includeNotes ? request.notesMarkdown.trim() : '';
  final bytes = switch (options.format) {
    BookExportFormat.txt => _buildTxt(request, chapters, notes, at),
    BookExportFormat.epub => _buildEpub(
      request,
      chapters,
      images.values.where((image) => image.bytes != null).toList(),
      notes,
      at,
    ),
  };
  if (bytes.length > bookExportMaxBytes) {
    throw const FormatException('导出内容超过 128 MB，请减少章节或关闭插图后重试');
  }
  return BookExportResult(
    bytes: bytes,
    fileName: bookExportFileName(request.title, request.author, options.format),
    mime: options.format.mime,
    chapters: chapters.length,
    illustrations: illustrations,
  );
}

class _Piece {
  const _Piece.text(this.text) : url = null;
  const _Piece.image(this.url) : text = '';
  final String text;
  final String? url;
}

class _ExportBlock {
  const _ExportBlock.text(this.text) : image = null;
  const _ExportBlock.image(this.image) : text = '';

  final String text;

  /// null 表示文本段；空串表示图片没取到；非空是 EPUB 包内路径。
  final String? image;
  bool get isImage => image != null;
}

class _ExportChapter {
  const _ExportChapter(this.title, this.blocks);
  final String title;
  final List<_ExportBlock> blocks;
}

class _ExportImage {
  const _ExportImage(this.name, this.mime, this.bytes);
  final String name;
  final String mime;
  final Uint8List? bytes;
}

List<_Piece> _pieces(
  String paragraph,
  ReaderRichParagraph? format, {
  required bool withImages,
}) {
  final url = readerIllustrationUrl(paragraph);
  if (url != null) return [_Piece.image(url)];
  if (!withImages ||
      format == null ||
      format.inlineImages.isEmpty ||
      !paragraph.contains(readerInlineImagePlaceholder)) {
    return [_Piece.text(paragraph.trim())];
  }
  final inline = <int, String>{
    for (final image in format.inlineImages) image.offset: image.url,
  };
  final pieces = <_Piece>[];
  final buffer = StringBuffer();
  for (var index = 0; index < paragraph.length; index++) {
    final inlineUrl =
        paragraph.codeUnitAt(index) == 0xFFFC ? inline[index] : null;
    if (inlineUrl == null) {
      buffer.write(paragraph[index]);
      continue;
    }
    if (buffer.isNotEmpty) {
      pieces.add(_Piece.text(buffer.toString()));
      buffer.clear();
    }
    pieces.add(_Piece.image(inlineUrl));
  }
  if (buffer.isNotEmpty) pieces.add(_Piece.text(buffer.toString()));
  return pieces;
}

Future<_ExportImage?> _resolveImage(
  String url,
  Map<String, _ExportImage> known,
  BookExportImageLoader loadImage,
  bool Function()? cancelled,
) async {
  final cached = known[url];
  if (cached != null) return cached.bytes == null ? null : cached;
  if (cancelled?.call() == true) throw const BookExportCancelled();
  Uint8List? bytes;
  try {
    bytes = await loadImage(url);
  } catch (_) {
    bytes = null;
  }
  if (bytes == null || bytes.isEmpty) {
    known[url] = const _ExportImage('', '', null);
    return null;
  }
  final extension = _imageExtension(bytes, url);
  final image = _ExportImage(
    'images/img${known.length + 1}.$extension',
    _imageMime(extension),
    bytes,
  );
  known[url] = image;
  return image;
}

String _imageExtension(Uint8List bytes, String url) {
  if (bytes.length >= 3 &&
      bytes[0] == 0xFF &&
      bytes[1] == 0xD8 &&
      bytes[2] == 0xFF) {
    return 'jpg';
  }
  if (bytes.length >= 8 &&
      bytes[0] == 0x89 &&
      bytes[1] == 0x50 &&
      bytes[2] == 0x4E &&
      bytes[3] == 0x47) {
    return 'png';
  }
  if (bytes.length >= 3 &&
      bytes[0] == 0x47 &&
      bytes[1] == 0x49 &&
      bytes[2] == 0x46) {
    return 'gif';
  }
  if (bytes.length >= 12 &&
      bytes[0] == 0x52 &&
      bytes[1] == 0x49 &&
      bytes[2] == 0x46 &&
      bytes[8] == 0x57 &&
      bytes[9] == 0x45) {
    return 'webp';
  }
  final path = Uri.tryParse(url)?.path.toLowerCase() ?? '';
  for (final extension in ['jpg', 'jpeg', 'png', 'gif', 'webp']) {
    if (path.endsWith('.$extension')) {
      return extension == 'jpeg' ? 'jpg' : extension;
    }
  }
  return 'jpg';
}

String _imageMime(String extension) => switch (extension) {
  'png' => 'image/png',
  'gif' => 'image/gif',
  'webp' => 'image/webp',
  _ => 'image/jpeg',
};

String _escape(String value) => value
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&apos;');

String _two(int value) => value.toString().padLeft(2, '0');

String _stamp(DateTime at) =>
    '${at.year.toString().padLeft(4, '0')}-${_two(at.month)}-${_two(at.day)}';

String _utcStamp(DateTime at) {
  final utc = at.toUtc();
  return '${_stamp(utc)}T${_two(utc.hour)}:${_two(utc.minute)}:'
      '${_two(utc.second)}Z';
}

Uint8List _buildTxt(
  BookExportRequest request,
  List<_ExportChapter> chapters,
  String notes,
  DateTime at,
) {
  final author = request.author.trim();
  final buffer = StringBuffer()
    ..writeln('《${request.title.trim()}》')
    ..writeln('作者：${author.isEmpty ? '未知作者' : author}')
    ..writeln('导出时间：${_stamp(at)}')
    ..writeln('来源：墨读')
    ..writeln();
  if (request.options.includeToc) {
    buffer.writeln('目录');
    for (var index = 0; index < chapters.length; index++) {
      buffer.writeln('${index + 1}. ${chapters[index].title}');
    }
    buffer.writeln();
  }
  for (final chapter in chapters) {
    buffer
      ..writeln(chapter.title)
      ..writeln();
    for (final block in chapter.blocks) {
      if (block.isImage) {
        buffer.writeln('[插图]');
      } else if (block.text.isNotEmpty) {
        buffer.writeln(block.text);
      }
      buffer.writeln();
    }
  }
  if (notes.isNotEmpty) {
    buffer
      ..writeln('附录 · 阅读批注')
      ..writeln()
      ..writeln(notes)
      ..writeln();
  }
  return Uint8List.fromList(utf8.encode(buffer.toString()));
}

Uint8List _buildEpub(
  BookExportRequest request,
  List<_ExportChapter> chapters,
  List<_ExportImage> images,
  String notes,
  DateTime at,
) {
  final identifier = request.identifier ?? _uuid();
  final archive = Archive();
  // mimetype 必须是包内第一个条目，且不压缩。
  archive.add(
    ArchiveFile.string('mimetype', 'application/epub+zip')
      ..compression = CompressionType.none,
  );
  archive.add(ArchiveFile.string('META-INF/container.xml', _containerXml));

  final manifest = <String>[];
  final spine = <String>[];
  final entries = <(String, String)>[];

  for (var index = 0; index < chapters.length; index++) {
    final name = 'text/chapter-${(index + 1).toString().padLeft(4, '0')}.xhtml';
    archive.add(ArchiveFile.string('OEBPS/$name', _chapterXhtml(chapters[index])));
    final id = 'chapter${index + 1}';
    manifest.add(
      '<item id="$id" href="$name" media-type="application/xhtml+xml"/>',
    );
    spine.add('<itemref idref="$id"/>');
    entries.add((name, chapters[index].title));
  }

  if (notes.isNotEmpty) {
    const name = 'text/appendix.xhtml';
    archive.add(ArchiveFile.string('OEBPS/$name', _appendixXhtml(notes)));
    manifest.add(
      '<item id="appendix" href="$name" media-type="application/xhtml+xml"/>',
    );
    spine.add('<itemref idref="appendix"/>');
    entries.add((name, '附录 · 阅读批注'));
  }

  for (var index = 0; index < images.length; index++) {
    final image = images[index];
    archive.add(ArchiveFile.bytes('OEBPS/${image.name}', image.bytes!));
    manifest.add(
      '<item id="img${index + 1}" href="${image.name}" '
      'media-type="${image.mime}"/>',
    );
  }

  final cover = request.options.includeCover ? request.cover : null;
  String? coverId;
  if (cover != null && cover.isNotEmpty) {
    final extension = _imageExtension(cover, '');
    final name = 'images/cover.$extension';
    archive.add(ArchiveFile.bytes('OEBPS/$name', cover));
    coverId = 'cover-image';
    manifest.add(
      '<item id="$coverId" href="$name" media-type="${_imageMime(extension)}" '
      'properties="cover-image"/>',
    );
  }

  archive.add(ArchiveFile.string('OEBPS/styles/main.css', _mainCss));
  manifest.add('<item id="css" href="styles/main.css" media-type="text/css"/>');
  archive.add(
    ArchiveFile.string('OEBPS/nav.xhtml', _navXhtml(request, entries)),
  );
  manifest.add(
    '<item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" '
    'properties="nav"/>',
  );
  archive.add(
    ArchiveFile.string('OEBPS/toc.ncx', _tocNcx(request, entries, identifier)),
  );
  manifest.add(
    '<item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/>',
  );

  archive.add(
    ArchiveFile.string(
      'OEBPS/content.opf',
      _contentOpf(
        request: request,
        identifier: identifier,
        manifest: manifest,
        spine: spine,
        coverId: coverId,
        at: at,
      ),
    ),
  );
  return ZipEncoder().encodeBytes(archive);
}

const _containerXml =
    '<?xml version="1.0" encoding="UTF-8"?>\n'
    '<container version="1.0" '
    'xmlns="urn:oasis:names:tc:opendocument:xmlns:container">\n'
    '  <rootfiles>\n'
    '    <rootfile full-path="OEBPS/content.opf" '
    'media-type="application/oebps-package+xml"/>\n'
    '  </rootfiles>\n'
    '</container>\n';

const _mainCss =
    'body { margin: 0 6%; line-height: 1.7; }\n'
    'h1 { font-size: 1.4em; margin: 1.2em 0 0.8em; }\n'
    'h2 { font-size: 1.2em; margin: 1em 0 0.6em; }\n'
    'h3 { font-size: 1.05em; margin: 0.9em 0 0.5em; }\n'
    'p { margin: 0 0 0.8em; text-indent: 2em; }\n'
    'p.note { text-indent: 0; }\n'
    'p.image { text-indent: 0; text-align: center; }\n'
    'img { max-width: 100%; height: auto; }\n';

String _chapterXhtml(_ExportChapter chapter) {
  final buffer = StringBuffer()
    ..writeln('<?xml version="1.0" encoding="UTF-8"?>')
    ..writeln('<!DOCTYPE html>')
    ..writeln(
      '<html xmlns="http://www.w3.org/1999/xhtml" xml:lang="zh-CN" lang="zh-CN">',
    )
    ..writeln('<head>')
    ..writeln('<title>${_escape(chapter.title)}</title>')
    ..writeln(
      '<link rel="stylesheet" type="text/css" href="../styles/main.css"/>',
    )
    ..writeln('</head>')
    ..writeln('<body>')
    ..writeln('<h1>${_escape(chapter.title)}</h1>');
  for (final block in chapter.blocks) {
    final image = block.image;
    if (image != null) {
      if (image.isNotEmpty) {
        buffer.writeln('<p class="image"><img src="../$image" alt=""/></p>');
      }
    } else if (block.text.isNotEmpty) {
      buffer.writeln('<p>${_escape(block.text)}</p>');
    }
  }
  buffer
    ..writeln('</body>')
    ..writeln('</html>');
  return buffer.toString();
}

String _appendixXhtml(String notes) {
  final buffer = StringBuffer()
    ..writeln('<?xml version="1.0" encoding="UTF-8"?>')
    ..writeln('<!DOCTYPE html>')
    ..writeln(
      '<html xmlns="http://www.w3.org/1999/xhtml" xml:lang="zh-CN" lang="zh-CN">',
    )
    ..writeln('<head>')
    ..writeln('<title>附录 · 阅读批注</title>')
    ..writeln(
      '<link rel="stylesheet" type="text/css" href="../styles/main.css"/>',
    )
    ..writeln('</head>')
    ..writeln('<body>')
    ..writeln('<h1>附录 · 阅读批注</h1>');
  for (final raw in notes.split('\n')) {
    final line = raw.trimRight();
    if (line.trim().isEmpty) continue;
    if (line.startsWith('### ')) {
      buffer.writeln('<h3>${_escape(line.substring(4))}</h3>');
    } else if (line.startsWith('## ')) {
      buffer.writeln('<h2>${_escape(line.substring(3))}</h2>');
    } else if (line.startsWith('# ')) {
      buffer.writeln('<h1>${_escape(line.substring(2))}</h1>');
    } else if (line.startsWith('- ')) {
      buffer.writeln('<p class="note">${_escape(line.substring(2))}</p>');
    } else {
      buffer.writeln('<p class="note">${_escape(line)}</p>');
    }
  }
  buffer
    ..writeln('</body>')
    ..writeln('</html>');
  return buffer.toString();
}

String _navXhtml(BookExportRequest request, List<(String, String)> entries) {
  final title = _bookTitle(request);
  final buffer = StringBuffer()
    ..writeln('<?xml version="1.0" encoding="UTF-8"?>')
    ..writeln('<!DOCTYPE html>')
    ..writeln(
      '<html xmlns="http://www.w3.org/1999/xhtml" '
      'xmlns:epub="http://www.idpf.org/2007/ops" xml:lang="zh-CN" lang="zh-CN">',
    )
    ..writeln('<head><title>${_escape(title)}</title></head>')
    ..writeln('<body>')
    ..writeln('<nav epub:type="toc" id="toc">')
    ..writeln('<h1>目录</h1>')
    ..writeln('<ol>');
  if (request.options.includeToc) {
    for (final entry in entries) {
      buffer.writeln('<li><a href="${entry.$1}">${_escape(entry.$2)}</a></li>');
    }
  }
  buffer
    ..writeln('</ol>')
    ..writeln('</nav>')
    ..writeln('</body>')
    ..writeln('</html>');
  return buffer.toString();
}

String _tocNcx(
  BookExportRequest request,
  List<(String, String)> entries,
  String identifier,
) {
  final title = _bookTitle(request);
  final buffer = StringBuffer()
    ..writeln('<?xml version="1.0" encoding="UTF-8"?>')
    ..writeln(
      '<ncx xmlns="http://www.daisy.org/z3986/2005/ncx/" version="2005-1">',
    )
    ..writeln('<head>')
    ..writeln('<meta name="dtb:uid" content="${_escape(identifier)}"/>')
    ..writeln('<meta name="dtb:depth" content="1"/>')
    ..writeln('</head>')
    ..writeln('<docTitle><text>${_escape(title)}</text></docTitle>')
    ..writeln('<navMap>');
  if (request.options.includeToc) {
    for (var index = 0; index < entries.length; index++) {
      final entry = entries[index];
      final order = index + 1;
      buffer
        ..writeln('<navPoint id="np$order" playOrder="$order">')
        ..writeln('<navLabel><text>${_escape(entry.$2)}</text></navLabel>')
        ..writeln('<content src="${entry.$1}"/>')
        ..writeln('</navPoint>');
    }
  }
  buffer
    ..writeln('</navMap>')
    ..writeln('</ncx>');
  return buffer.toString();
}

String _bookTitle(BookExportRequest request) {
  final title = request.title.trim();
  return title.isEmpty ? '导出书籍' : title;
}

String _contentOpf({
  required BookExportRequest request,
  required String identifier,
  required List<String> manifest,
  required List<String> spine,
  required String? coverId,
  required DateTime at,
}) {
  final author = request.author.trim();
  final buffer = StringBuffer()
    ..writeln('<?xml version="1.0" encoding="UTF-8"?>')
    ..writeln(
      '<package xmlns="http://www.idpf.org/2007/opf" version="3.0" '
      'unique-identifier="bookid">',
    )
    ..writeln('<metadata xmlns:dc="http://purl.org/dc/elements/1.1/">')
    ..writeln(
      '<dc:identifier id="bookid">urn:uuid:${_escape(identifier)}</dc:identifier>',
    )
    ..writeln('<dc:title>${_escape(_bookTitle(request))}</dc:title>')
    ..writeln(
      '<dc:creator>${_escape(author.isEmpty ? '未知作者' : author)}</dc:creator>',
    )
    ..writeln('<dc:language>zh-CN</dc:language>')
    ..writeln('<dc:contributor>墨读</dc:contributor>')
    ..writeln('<meta property="dcterms:modified">${_utcStamp(at)}</meta>');
  if (coverId != null) {
    buffer.writeln('<meta name="cover" content="$coverId"/>');
  }
  buffer
    ..writeln('</metadata>')
    ..writeln('<manifest>');
  for (final item in manifest) {
    buffer.writeln(item);
  }
  buffer
    ..writeln('</manifest>')
    ..writeln('<spine toc="ncx">');
  for (final item in spine) {
    buffer.writeln(item);
  }
  buffer
    ..writeln('</spine>')
    ..writeln('</package>');
  return buffer.toString();
}

String _uuid() {
  final random = math.Random.secure();
  final bytes = List<int>.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  final hex = bytes
      .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
      .join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
      '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}
