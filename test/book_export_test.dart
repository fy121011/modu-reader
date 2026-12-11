import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wenku8_flutter/book_export.dart';
import 'package:wenku8_flutter/catalog.dart';

NovelChapter _chapter(int id, String title) => NovelChapter(title, '', id: id);

Future<BookExportResult> _build({
  BookExportOptions options = const BookExportOptions(),
  String notes = '',
}) => buildBookExport(
  BookExportRequest(
    title: '测试书',
    author: '某作者',
    chapters: [
      BookExportChapter(_chapter(1, '第一章 起点'), '第一段\n\n第二段'),
      BookExportChapter(
        _chapter(2, '第二章 继续'),
        '<!--image-->https://example.com/a.jpg<!--image-->\n\n第三段',
      ),
    ],
    cover: Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 1, 2, 3]),
    notesMarkdown: notes,
    options: options,
    exportedAt: DateTime.utc(2026, 12, 12),
    identifier: 'fixed-identifier',
  ),
  loadImage: (url) async =>
      Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 1, 2, 3, 4]),
);

String _entry(Archive archive, String name) {
  final file = archive.files.firstWhere((file) => file.name == name);
  return utf8.decode(file.content as List<int>);
}

void main() {
  group('整书导出：TXT', () {
    test('写出书名、作者、目录、正文与插图占位', () async {
      final result = await _build(
        options: const BookExportOptions(format: BookExportFormat.txt),
        notes: '# 阅读批注\n\n- 「第一段」',
      );
      final text = utf8.decode(result.bytes);
      expect(result.fileName, '测试书 - 某作者.txt');
      expect(result.mime, 'text/plain');
      expect(result.chapters, 2);
      expect(text, contains('《测试书》'));
      expect(text, contains('作者：某作者'));
      expect(text, contains('目录'));
      expect(text, contains('第一章 起点'));
      expect(text, contains('第二段'));
      expect(text, contains('[插图]'));
      expect(text, contains('附录 · 阅读批注'));
      expect(text, contains('「第一段」'));
    });

    test('关掉目录与附录后不写这两段', () async {
      final result = await _build(
        options: const BookExportOptions(
          format: BookExportFormat.txt,
          includeToc: false,
          includeNotes: false,
        ),
        notes: '# 阅读批注',
      );
      final text = utf8.decode(result.bytes);
      expect(text, isNot(contains('目录')));
      expect(text, isNot(contains('附录 · 阅读批注')));
    });
  });

  group('整书导出：EPUB', () {
    test('包结构、章节、插图与封面都在', () async {
      final result = await _build(notes: '# 阅读批注\n\n- 「第一段」');
      expect(result.fileName, '测试书 - 某作者.epub');
      expect(result.mime, 'application/epub+zip');
      expect(result.illustrations, 1);
      final archive = ZipDecoder().decodeBytes(result.bytes);
      expect(archive.files.first.name, 'mimetype');
      expect(_entry(archive, 'mimetype'), 'application/epub+zip');
      expect(
        _entry(archive, 'META-INF/container.xml'),
        contains('OEBPS/content.opf'),
      );
      final opf = _entry(archive, 'OEBPS/content.opf');
      expect(opf, contains('<dc:title>测试书</dc:title>'));
      expect(opf, contains('<dc:creator>某作者</dc:creator>'));
      expect(opf, contains('urn:uuid:fixed-identifier'));
      expect(opf, contains('properties="cover-image"'));
      expect(
        _entry(archive, 'OEBPS/text/chapter-0001.xhtml'),
        contains('<h1>第一章 起点</h1>'),
      );
      final second = _entry(archive, 'OEBPS/text/chapter-0002.xhtml');
      expect(second, contains('<p class="image"><img src="../images/img1.png"'));
      expect(second, contains('<p>第三段</p>'));
      expect(
        _entry(archive, 'OEBPS/nav.xhtml'),
        contains('<a href="text/chapter-0002.xhtml">第二章 继续</a>'),
      );
      expect(_entry(archive, 'OEBPS/text/appendix.xhtml'), contains('阅读批注'));
      expect(
        archive.files.any((file) => file.name == 'OEBPS/images/cover.jpg'),
        isTrue,
      );
    });

    test('关掉插图与封面后不写图片条目', () async {
      final result = await _build(
        options: const BookExportOptions(
          includeIllustrations: false,
          includeCover: false,
        ),
      );
      final archive = ZipDecoder().decodeBytes(result.bytes);
      expect(result.illustrations, 0);
      expect(
        archive.files.any((file) => file.name.startsWith('OEBPS/images/')),
        isFalse,
      );
      expect(
        _entry(archive, 'OEBPS/text/chapter-0002.xhtml'),
        isNot(contains('<img')),
      );
    });

    test('正文里的尖括号与引号会被转义', () async {
      final result = await buildBookExport(
        BookExportRequest(
          title: '书',
          author: '',
          chapters: [
            BookExportChapter(_chapter(1, '第一章'), 'a < b & "c"'),
          ],
          options: const BookExportOptions(format: BookExportFormat.epub),
          identifier: 'fixed-identifier',
        ),
        loadImage: (url) async => null,
      );
      final archive = ZipDecoder().decodeBytes(result.bytes);
      expect(
        _entry(archive, 'OEBPS/text/chapter-0001.xhtml'),
        contains('a &lt; b &amp; &quot;c&quot;'),
      );
    });
  });

  group('整书导出：边界', () {
    test('文件名剔除保留字符', () {
      expect(
        bookExportFileName('a/b:c', 'x', BookExportFormat.epub),
        'a b c - x.epub',
      );
      expect(bookExportFileName('  ', '', BookExportFormat.txt), '导出书籍.txt');
    });

    test('没有章节时直接报错', () {
      expect(
        () => buildBookExport(
          const BookExportRequest(title: '书', author: '', chapters: []),
          loadImage: (url) async => null,
        ),
        throwsA(isA<FormatException>()),
      );
    });

    test('取消后抛出 BookExportCancelled', () {
      expect(
        () => buildBookExport(
          BookExportRequest(
            title: '书',
            author: '',
            chapters: [BookExportChapter(_chapter(1, '第一章'), '正文')],
          ),
          loadImage: (url) async => null,
          cancelled: () => true,
        ),
        throwsA(isA<BookExportCancelled>()),
      );
    });
  });
}
