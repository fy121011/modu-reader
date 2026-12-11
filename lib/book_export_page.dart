/// 整书导出页：选格式、章节范围与内容开关，再决定落到系统文件还是本地书库。
library;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import 'app_interactions.dart';
import 'app_ui.dart';
import 'book_export.dart';
import 'book_export_service.dart';
import 'catalog.dart';
import 'feature_pages.dart';
import 'library_state.dart';
import 'local_books.dart';
import 'offline_repository.dart';
import 'reader_tools.dart' show ReaderValueSlider;

class BookExportPage extends StatefulWidget {
  const BookExportPage({
    super.key,
    required this.repository,
    required this.novel,
    this.state,
    this.localBooks,
    this.reduceMotion = false,
  });

  final OfflineNovelRepository repository;
  final Novel novel;
  final LibraryState? state;
  final LocalBookStore? localBooks;
  final bool reduceMotion;

  @override
  State<BookExportPage> createState() => _BookExportPageState();
}

class _BookExportPageState extends State<BookExportPage> {
  late final List<NovelChapter> _chapters = widget.novel.chapters;
  late final BookExportService _service = BookExportService(
    repository: widget.repository,
    state: widget.state,
    localBooks: widget.localBooks,
  );
  int _start = 0;
  int _end = 0;
  BookExportOptions _options = const BookExportOptions();
  bool _running = false;
  bool _cancel = false;
  String _status = '';

  @override
  void initState() {
    super.initState();
    _end = _chapters.isEmpty ? 0 : _chapters.length - 1;
  }

  List<NovelChapter> get _selected => _chapters.isEmpty
      ? const <NovelChapter>[]
      : _chapters.sublist(_start, _end + 1);

  Future<void> _run({required bool toLibrary}) async {
    if (_running || _selected.isEmpty) return;
    setState(() {
      _running = true;
      _cancel = false;
      _status = '正在准备正文…';
    });
    try {
      final result = await _service.build(
        widget.novel,
        _selected,
        _options,
        onProgress: (done, total) {
          if (mounted) {
            setState(() => _status = '正在准备正文 $done / $total 章');
          }
        },
        onBuilding: () {
          if (mounted) setState(() => _status = '正在生成文件…');
        },
        cancelled: () => _cancel,
      );
      if (!mounted) return;
      if (toLibrary) {
        setState(() => _status = '正在加入本地书库…');
        await _service.saveToLibrary(result);
        if (mounted) {
          showNovelFeedback(context, '已加入本地书库 · ${result.fileName}');
        }
      } else {
        setState(() => _status = '正在打开保存位置…');
        final saved = await _service.saveToPicker(result);
        if (mounted) {
          showNovelFeedback(
            context,
            saved ? '已保存 · ${result.fileName}' : '已取消保存',
          );
        }
      }
    } on BookExportCancelled {
      if (mounted) showNovelFeedback(context, '导出已取消');
    } catch (error) {
      if (mounted) {
        showNovelFeedback(
          context,
          '导出失败：${_describe(error)}',
          haptic: HapticCue.error,
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _running = false;
          _status = '';
        });
      }
    }
  }

  String _describe(Object error) => switch (error) {
    FormatException(:final message) => message,
    _ => '请稍后重试',
  };

  @override
  Widget build(BuildContext context) {
    final epub = _options.format == BookExportFormat.epub;
    final total = _chapters.length;
    return ArchiveFeaturePage(
      title: '导出整书',
      code: 'ARCHIVE / EXPORT',
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 700),
          child: ListView(
            padding: featurePadding(context),
            children: [
              ContentPanel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AppText(
                      widget.novel.title,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 8),
                    AppText(
                      '未缓存的章节会先联网补抓再导出。EPUB 可以带插图和封面，TXT 只保留「[插图]」占位。',
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.5,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 28),
              const ArchiveSection(title: '格式', code: 'EXPORT / FORMAT'),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: GlassTextButton(
                      key: const ValueKey('export-format-epub'),
                      selected: epub,
                      onPressed: _running
                          ? null
                          : () => setState(
                              () => _options = _options.copyWith(
                                format: BookExportFormat.epub,
                              ),
                            ),
                      child: const AppText('EPUB'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: GlassTextButton(
                      key: const ValueKey('export-format-txt'),
                      selected: !epub,
                      onPressed: _running
                          ? null
                          : () => setState(
                              () => _options = _options.copyWith(
                                format: BookExportFormat.txt,
                              ),
                            ),
                      child: const AppText('TXT'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 28),
              const ArchiveSection(title: '章节范围', code: 'EXPORT / RANGE'),
              const SizedBox(height: 14),
              ContentPanel(
                child: total <= 1
                    ? AppText(
                        total == 0 ? '这本书还没有目录' : '共 1 章，全部导出',
                        style: const TextStyle(fontSize: 13, height: 1.5),
                      )
                    : Column(
                        children: [
                          ReaderValueSlider(
                            sliderKey: const ValueKey('export-range-start'),
                            label: '起始章',
                            stepper: true,
                            value: _start.toDouble(),
                            min: 0,
                            max: (total - 1).toDouble(),
                            divisions: total - 1,
                            format: (value) => '第 ${value.round() + 1} 章',
                            onCommitted: (value) => setState(() {
                              _start = value.round();
                              if (_end < _start) _end = _start;
                            }),
                          ),
                          ReaderValueSlider(
                            sliderKey: const ValueKey('export-range-end'),
                            label: '结束章',
                            stepper: true,
                            value: _end.toDouble(),
                            min: _start.toDouble(),
                            max: (total - 1).toDouble(),
                            divisions: (total - 1 - _start).clamp(1, total),
                            format: (value) => '第 ${value.round() + 1} 章',
                            onCommitted: (value) =>
                                setState(() => _end = value.round()),
                          ),
                          const SizedBox(height: 6),
                          AppText(
                            '将导出 ${_selected.length} 章（共 $total 章）',
                            style: const TextStyle(fontSize: 12, height: 1.4),
                          ),
                        ],
                      ),
              ),
              const SizedBox(height: 28),
              const ArchiveSection(title: '内容', code: 'EXPORT / CONTENT'),
              const SizedBox(height: 14),
              ContentPanel(
                child: Column(
                  children: [
                    _option(
                      context,
                      title: '插图',
                      subtitle: epub ? '把正文插图嵌进 EPUB' : 'TXT 不嵌图，只写占位',
                      switchKey: 'export-illustrations',
                      value: _options.includeIllustrations,
                      onChanged: _running
                          ? null
                          : (value) => setState(
                              () => _options = _options.copyWith(
                                includeIllustrations: value,
                              ),
                            ),
                    ),
                    const Divider(height: 28),
                    _option(
                      context,
                      title: '封面',
                      subtitle: epub ? '把封面写进 EPUB' : 'TXT 不带封面',
                      switchKey: 'export-cover',
                      value: _options.includeCover,
                      onChanged: _running
                          ? null
                          : (value) => setState(
                              () => _options = _options.copyWith(
                                includeCover: value,
                              ),
                            ),
                    ),
                    const Divider(height: 28),
                    _option(
                      context,
                      title: '目录',
                      subtitle: '在文件开头列出章节标题',
                      switchKey: 'export-toc',
                      value: _options.includeToc,
                      onChanged: _running
                          ? null
                          : (value) => setState(
                              () => _options = _options.copyWith(
                                includeToc: value,
                              ),
                            ),
                    ),
                    const Divider(height: 28),
                    _option(
                      context,
                      title: '书签与划线附录',
                      subtitle: widget.state == null
                          ? '当前入口拿不到书签数据'
                          : '把这本书在所选章节里的书签、划线与摘录附在文件末尾',
                      switchKey: 'export-notes',
                      value: _options.includeNotes,
                      onChanged: _running || widget.state == null
                          ? null
                          : (value) => setState(
                              () => _options = _options.copyWith(
                                includeNotes: value,
                              ),
                            ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 28),
              const ArchiveSection(
                title: '保存到',
                code: 'EXPORT / DESTINATION',
              ),
              const SizedBox(height: 14),
              if (_running) ...[
                ContentPanel(
                  child: Row(
                    children: [
                      const CupertinoActivityIndicator(radius: 9),
                      const SizedBox(width: 12),
                      Expanded(child: AppText(_status)),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                GlassTextButton(
                  key: const ValueKey('export-cancel'),
                  onPressed: () => setState(() => _cancel = true),
                  child: const AppText('取消导出'),
                ),
              ] else ...[
                GlassTextButton(
                  key: const ValueKey('export-to-file'),
                  onPressed: _selected.isEmpty
                      ? null
                      : () => _run(toLibrary: false),
                  child: const AppText('保存到文件'),
                ),
                const SizedBox(height: 12),
                GlassTextButton(
                  key: const ValueKey('export-to-library'),
                  onPressed: _selected.isEmpty || !_service.canSaveToLibrary
                      ? null
                      : () => _run(toLibrary: true),
                  child: const AppText('加入本地书库'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _option(
    BuildContext context, {
    required String title,
    required String subtitle,
    required String switchKey,
    required bool value,
    required ValueChanged<bool>? onChanged,
  }) => Row(
    children: [
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AppText(
              title,
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            AppText(
              subtitle,
              style: TextStyle(
                fontSize: 13,
                height: 1.45,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
      const SizedBox(width: 12),
      Semantics(
        label: title,
        child: AppControls.toggle(
          context,
          key: ValueKey(switchKey),
          value: value,
          onChanged: onChanged,
        ),
      ),
    ],
  );
}
