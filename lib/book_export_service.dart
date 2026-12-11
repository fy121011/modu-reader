/// 整书导出的取数与落盘：正文、插图、封面来自离线仓库，书签附录来自书架状态。
library;

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'book_export.dart';
import 'catalog.dart';
import 'library_state.dart';
import 'local_books.dart';
import 'local_platform.dart';
import 'offline_repository.dart';
import 'reading_export.dart';

class BookExportService {
  const BookExportService({
    required this.repository,
    this.state,
    this.localBooks,
  });

  final OfflineNovelRepository repository;

  /// 书签、划线与摘录的来源；为空时不写附录。
  final LibraryState? state;

  /// 「加入本地书库」落点；为空时只能保存到文件。
  final LocalBookStore? localBooks;

  bool get canSaveToLibrary => localBooks != null;

  /// 取齐正文、插图、封面与附录，生成导出文件。
  ///
  /// 未缓存的章节会经 [OfflineNovelRepository.chapterContent] 联网补抓并写入
  /// 缓存，因此导出前不必先手动缓存。
  Future<BookExportResult> build(
    Novel novel,
    List<NovelChapter> chapters,
    BookExportOptions options, {
    BookExportProgress? onProgress,
    VoidCallback? onBuilding,
    bool Function()? cancelled,
  }) async {
    final loaded = <BookExportChapter>[];
    for (var index = 0; index < chapters.length; index++) {
      if (cancelled?.call() == true) throw const BookExportCancelled();
      final chapter = chapters[index];
      final body = await repository.chapterContent(novel.id, chapter);
      loaded.add(BookExportChapter(chapter, body));
      onProgress?.call(index + 1, chapters.length);
    }
    if (cancelled?.call() == true) throw const BookExportCancelled();
    onBuilding?.call();
    final coverUrl = novel.coverUrl?.trim() ?? '';
    final cover = options.includeCover && coverUrl.isNotEmpty
        ? await repository.imageForExport(coverUrl)
        : null;
    return buildBookExport(
      BookExportRequest(
        title: novel.title,
        author: novel.author,
        chapters: loaded,
        cover: cover,
        notesMarkdown: options.includeNotes ? notesFor(novel, chapters) : '',
        options: options,
      ),
      loadImage: repository.imageForExport,
      cancelled: cancelled,
    );
  }

  /// 这本书在所选章节范围内的书签与划线，导出成 Markdown 附录。
  String notesFor(Novel novel, List<NovelChapter> chapters) {
    final library = state;
    if (library == null || chapters.isEmpty) return '';
    final ids = <int>{for (final chapter in chapters) chapter.id};
    final marks = library.bookmarksFor(novel.id).where((mark) {
      final index = library.chapterForPosition(novel, mark.position);
      if (index == null || index < 0 || index >= novel.chapters.length) {
        return false;
      }
      return ids.contains(novel.chapters[index].id);
    }).toList();
    if (marks.isEmpty) return '';
    final text = exportBookmarksMarkdown([
      BookMarkExport(title: novel.title, author: novel.author, marks: marks),
    ]);
    return text.startsWith('还没有可导出的') ? '' : text;
  }

  /// 交给系统文件选择器保存；用户取消返回 false。
  Future<bool> saveToPicker(BookExportResult result) => LocalPlatform.exportFile(
    result.bytes,
    result.fileName,
    mime: result.mime,
  );

  /// 写进应用内目录并登记成本地书。
  Future<Novel> saveToLibrary(BookExportResult result) async {
    final store = localBooks;
    if (store == null) throw StateError('本地书库未就绪');
    final support = await getApplicationSupportDirectory();
    final folder = Directory('${support.path}/exports');
    await folder.create(recursive: true);
    final path = '${folder.path}/${result.fileName}';
    await File(path).writeAsBytes(result.bytes, flush: true);
    return store.importFile(result.fileName, path);
  }
}
