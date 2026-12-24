import 'dart:async';
import 'dart:math' as math;

import '../book_search.dart';
import '../book_identity.dart';
import '../catalog.dart';
import '../online_component.dart';
import '../official_books.dart';
import '../tag_catalogue.dart';
import 'book_source_repository.dart';

/// Routes the app's existing library contract to the official catalogue and the
/// optional Legado book-source engine.
///
/// Search merges official-site results with book-source results; importing a
/// book source never changes the home catalogue or its paging.
class LibrarySourcesRepository extends NovelRepository
    implements ProgressiveTagCatalogue, ProgressiveNovelSearch {
  LibrarySourcesRepository({
    required this.library,
    required this.bookSources,
    this.officialSearch = OfficialBookService.search,
  });

  final NovelRepository library;
  final BookSourceRepository bookSources;
  final Future<OfficialRankingPage> Function(OfficialSite, String, int)
  officialSearch;
  final Map<String, _SourceSearchSession> _sourceSearches = {};
  String? _scopeSignature;
  int _searchGeneration = 0;

  bool _isSource(int id, [Novel? novel]) =>
      novel?.source != null || isBookSourceBook(id);

  @override
  Future<List<Novel>> list() => library.list();

  @override
  Future<NovelPage> browse({
    NovelSort sort = NovelSort.lastUpdate,
    int page = 1,
    bool refresh = false,
  }) => library.browse(sort: sort, page: page, refresh: refresh);

  @override
  Future<List<Novel>> search(String query) async =>
      (await searchPage(query)).items;

  @override
  Future<NovelPage> searchPage(
    String query, {
    int page = 1,
    bool refresh = false,
  }) => searchFilteredPageProgressively(query, page: page, refresh: refresh);

  @override
  Future<void> cancelSearch() async {
    _searchGeneration++;
    _sourceSearches.clear();
    try {
      await Future.wait([bookSources.cancelSearch(), library.cancelSearch()]);
    } on Object {
      // 取消是尽力而为，任一来源失败都不应冒泡到页面生命周期。
    }
  }

  @override
  Future<NovelPage> searchFilteredPage(
    String query, {
    BookSearchField field = BookSearchField.all,
    int page = 1,
    bool refresh = false,
  }) => searchFilteredPageProgressively(
    query,
    field: field,
    page: page,
    refresh: refresh,
  );

  @override
  Future<NovelPage> searchFilteredPageProgressively(
    String query, {
    BookSearchField field = BookSearchField.all,
    int page = 1,
    bool refresh = false,
    bool Function()? current,
    NovelSearchProgressCallback? onProgress,
  }) {
    final prefix = '$query\u0000';
    if (refresh || _sourceSearches.keys.any((key) => !key.startsWith(prefix))) {
      _sourceSearches.clear();
    }
    NovelPage? primaryResult;
    var completedSources = 0;
    var totalSources = 0;
    final sourceItems = <Novel>[];
    final sourceDeltaBuffer = <Novel>[];
    final seenSourceIds = <int>{};
    final publishedOfficialIds = <int>{};
    final matchCache = <int, bool>{};
    final pattern = field == BookSearchField.all
        ? null
        : BookSearch(query, field: field);
    final generation = _searchGeneration;

    bool matches(Novel book) {
      final matcher = pattern;
      if (matcher == null) return true;
      return matchCache.putIfAbsent(
        book.id,
        () => matcher.matches(
          title: book.title,
          author: book.author,
          tags: book.genre,
          summary: book.summary,
          id: '${book.id}',
        ),
      );
    }

    void publish() {
      final callback = onProgress;
      if (callback == null ||
          generation != _searchGeneration ||
          current?.call() == false) {
        sourceDeltaBuffer.clear();
        return;
      }
      final officialNow = primaryResult?.items ?? const <Novel>[];
      final delta = <Novel>[
        for (final book in officialNow)
          if (publishedOfficialIds.add(book.id)) book,
        ...sourceDeltaBuffer,
      ];
      sourceDeltaBuffer.clear();
      callback(
        NovelSearchProgress(
          items: _officialFirst(officialNow, sourceItems),
          completedSources: completedSources,
          totalSources: totalSources,
          officialItems: officialNow,
          deltaItems: List<Novel>.unmodifiable(delta),
        ),
      );
    }

    void acceptPrimary(NovelPage result) {
      primaryResult = result;
      publish();
    }

    void progress(NovelSearchProgress value) {
      completedSources = value.completedSources;
      totalSources = value.totalSources;
      // 只对新出现的源内 ID 做字段过滤（按 query+field 缓存匹配结果），
      // 不再每次进度都对累计结果全集跑一遍正则归一化。
      for (final book in value.deltaItems ?? value.items) {
        if (!seenSourceIds.add(book.id)) continue;
        if (!matches(book)) continue;
        sourceItems.add(book);
        sourceDeltaBuffer.add(book);
      }
      publish();
    }

    Future<NovelPage> filteredSourcePage() async {
      final result = await _sourceSearchPage(
        query,
        page,
        refresh: refresh,
        onProgress: progress,
      );
      final items = pattern == null
          ? result.items
          : List<Novel>.unmodifiable(
              result.items.where(matches).toList(growable: false),
            );
      return NovelPage(
        items: items,
        page: result.page,
        totalPages: result.totalPages,
        totalItems: items.length,
        searchFailures: result.searchFailures,
        sourceFailures: result.sourceFailures,
      );
    }

    return _searchPrimaryThenSources(
      () => _searchOfficial(query, field, page, acceptPrimary),
      filteredSourcePage,
      page,
      current: current,
    );
  }

  Future<NovelPage> _searchOfficial(
    String query,
    BookSearchField field,
    int page,
    void Function(NovelPage) publish,
  ) async {
    if (!bookSources.searchScope.isAll || query.trim().isEmpty) {
      return NovelPage(items: const [], page: page, totalPages: page);
    }
    final sites = OfficialBookService.searchSites;
    final pages = <OfficialSite, NovelPage>{};
    final failures = <String, Object>{};
    final pattern = BookSearch(query, field: field);
    NovelPage snapshot() {
      final available = [for (final site in sites) ?pages[site]];
      return NovelPage(
        items: [for (final result in available) ...result.items],
        page: page,
        totalPages: available.fold<int>(
          page,
          (highest, result) => math.max(
            highest,
            result.totalPages ?? (result.hasMore ? page + 1 : page),
          ),
        ),
        sourceFailures: Map.of(failures),
      );
    }

    Future<void> loadSite(OfficialSite site) async {
      try {
        final result = await officialSearch(
          site,
          query.trim(),
          page,
        ).timeout(const Duration(seconds: 8));
        pages[site] = NovelPage(
          page: page,
          totalPages: result.hasMore ? page + 1 : page,
          items: [
            for (final book in result.books)
              if (field == BookSearchField.all ||
                  pattern.matches(
                    title: book.title,
                    author: book.author,
                    tags: book.kind,
                  ))
                book.toNovel(),
          ],
        );
      } on Object catch (error) {
        failures['${site.label}官方'] = error;
      }
      publish(snapshot());
    }

    await Future.wait([
      if (field != BookSearchField.tags &&
          field != BookSearchField.id &&
          !query.trimLeft().startsWith('#'))
        for (final site in sites) loadSite(site),
    ]);
    return snapshot();
  }

  @override
  Future<NovelPage> authorPage(
    String author, {
    int page = 1,
    bool refresh = false,
  }) =>
      // 作者页与搜索页共用同一入口：官方站点与书源一起按“作者”字段检索。
      searchFilteredPageProgressively(
        author,
        field: BookSearchField.author,
        page: page,
        refresh: refresh,
      );

  Future<NovelPage> _sourceSearchPage(
    String query,
    int page, {
    bool refresh = false,
    NovelSearchProgressCallback? onProgress,
  }) {
    final signature = bookSources.searchScope.signature;
    if (_scopeSignature != signature) {
      _scopeSignature = signature;
      _sourceSearches.clear();
    }
    // 强制刷新时把这条会话标记成一次新的搜索，不复用 2 分钟内已完成的
    // 会话，也不复用书源层的结果缓存。
    final key = '$query\u0000$page\u0000$signature\u0000$refresh';
    if (refresh) _sourceSearches.remove(key);
    final session = _sourceSearches[key] ??= _startSourceSearch(
      key,
      query,
      page,
      refresh: refresh,
    );
    if (onProgress != null) {
      session.addListener(onProgress);
      session.future.then<void>(
        (_) => session.removeListener(onProgress),
        onError: (Object _, StackTrace _) => session.removeListener(onProgress),
      );
    }
    return session.future;
  }

  _SourceSearchSession _startSourceSearch(
    String key,
    String query,
    int page, {
    bool refresh = false,
  }) {
    final session = _SourceSearchSession();
    bookSources
        .searchPageProgressively(
          query,
          page: page,
          refresh: refresh,
          onProgress: session.publish,
        )
        .then<void>(
          (result) {
            session.complete(result);
            Timer(const Duration(minutes: 2), () {
              if (identical(_sourceSearches[key], session)) {
                _sourceSearches.remove(key);
              }
            });
          },
          onError: (Object error, StackTrace stack) {
            session.fail(error, stack);
            if (identical(_sourceSearches[key], session)) {
              _sourceSearches.remove(key);
            }
          },
        );
    return session;
  }

  Future<NovelPage> _searchPrimaryThenSources(
    Future<NovelPage> Function() libraryPage,
    Future<NovelPage> Function() sourcePage,
    int page, {
    bool Function()? current,
  }) async {
    final generation = _searchGeneration;
    bool cancelled() =>
        generation != _searchGeneration || current?.call() == false;

    NovelPage? primary;
    Object? primaryError;
    NovelPage? external;
    Object? externalError;
    Future<void> loadPrimary() async {
      try {
        final result = await libraryPage();
        if (cancelled()) return;
        primary = result;
      } on Object catch (error) {
        primaryError = error;
        return;
      }
    }

    Future<void> loadSources() async {
      try {
        final result = await sourcePage();
        if (cancelled()) return;
        external = result;
      } on Object catch (error) {
        externalError = error;
      }
    }

    await Future.wait([loadPrimary(), loadSources()]);
    if (cancelled()) {
      return NovelPage(items: const [], page: page, totalPages: page);
    }
    return _mergePages(primary, external, primaryError, externalError, page);
  }

  static List<Novel> _officialFirst(
    List<Novel>? official,
    List<Novel> sources,
  ) {
    if (official == null || official.isEmpty) {
      return List<Novel>.unmodifiable(sources);
    }
    final byId = <int, Novel>{for (final book in official) book.id: book};
    for (final book in sources) {
      byId.putIfAbsent(book.id, () => book);
    }
    return List<Novel>.unmodifiable(byId.values);
  }

  NovelPage _mergePages(
    NovelPage? primary,
    NovelPage? external,
    Object? primaryError,
    Object? externalError,
    int page,
  ) {
    final primaryFailure = primaryError is OnlineComponentUnavailable
        ? null
        : primaryError;
    if (primary == null && external == null) {
      Error.throwWithStackTrace(
        primaryFailure ?? externalError ?? StateError('搜索失败'),
        StackTrace.current,
      );
    }
    final byId = <int, Novel>{};
    for (final book in primary?.items ?? const <Novel>[]) {
      byId[book.id] = book;
    }
    for (final book in external?.items ?? const <Novel>[]) {
      byId.putIfAbsent(book.id, () => book);
    }
    final failures = <String, Object>{
      ...?primary?.sourceFailures,
      ...?external?.sourceFailures,
      '书源': ?externalError,
    };
    return NovelPage(
      items: List<Novel>.unmodifiable(byId.values),
      page: page,
      totalPages: _mergedTotalPages(primary, external, page),
      totalItems:
          (primary?.totalItems ?? primary?.items.length ?? 0) +
          (external?.totalItems ?? external?.items.length ?? 0),
      searchFailures: {
        ...?primary?.searchFailures,
        ...?external?.searchFailures,
      },
      sourceFailures: failures,
    );
  }

  static int _mergedTotalPages(
    NovelPage? primary,
    NovelPage? external,
    int page,
  ) {
    final primaryPages = primary?.totalPages ?? page;
    final externalPages = external?.totalPages ?? page;
    return math.max(math.max(primaryPages, externalPages), page);
  }

  @override
  Future<Novel?> find(int id) =>
      isBookSourceBook(id) ? bookSources.find(id) : library.find(id);

  @override
  Future<Novel> detail(Novel novel) => _isSource(novel.id, novel)
      ? bookSources.detail(novel)
      : library.detail(novel);

  @override
  Future<List<NovelChapter>> chapters(int id) =>
      isBookSourceBook(id) ? bookSources.chapters(id) : library.chapters(id);

  @override
  Future<String> chapterContent(int novelId, NovelChapter chapter) =>
      isBookSourceBook(novelId)
      ? bookSources.chapterContent(novelId, chapter)
      : library.chapterContent(novelId, chapter);

  @override
  Future<NovelPage> tagPage(
    String tag, {
    int page = 1,
    bool refresh = false,
    bool Function()? current,
    TagProgressCallback? onProgress,
  }) =>
      // 标签页复用搜索链路，按关键词检索官方站点与书源，不再依赖旧文库
      // 的分类接口；标签仅作为入口，检索结果与书籍搜索保持一致。
      searchFilteredPageProgressively(
        tag,
        page: page,
        refresh: refresh,
        current: current,
      );
}

class _SourceSearchSession {
  final _done = Completer<NovelPage>();
  final _listeners = <NovelSearchProgressCallback>{};
  NovelSearchProgress? _latest;

  Future<NovelPage> get future => _done.future;

  void addListener(NovelSearchProgressCallback listener) {
    final latest = _latest;
    if (latest != null) {
      // 新监听者只回放它尚未见过的全量快照，不能把上一个批次的 delta 当成它的增量。
      listener(
        NovelSearchProgress(
          items: latest.items,
          completedSources: latest.completedSources,
          totalSources: latest.totalSources,
          officialItems: latest.officialItems,
        ),
      );
    }
    if (!_done.isCompleted) _listeners.add(listener);
  }

  void removeListener(NovelSearchProgressCallback listener) {
    _listeners.remove(listener);
  }

  void publish(NovelSearchProgress progress) {
    if (_done.isCompleted) return;
    _latest = progress;
    for (final listener in List<NovelSearchProgressCallback>.of(_listeners)) {
      listener(progress);
    }
  }

  void complete(NovelPage result) {
    if (_done.isCompleted) return;
    final latest = _latest;
    publish(
      NovelSearchProgress(
        items: result.items,
        completedSources: latest?.totalSources ?? 0,
        totalSources: latest?.totalSources ?? 0,
      ),
    );
    _done.complete(result);
    _listeners.clear();
  }

  void fail(Object error, StackTrace stack) {
    if (_done.isCompleted) return;
    _done.completeError(error, stack);
    _listeners.clear();
  }
}
