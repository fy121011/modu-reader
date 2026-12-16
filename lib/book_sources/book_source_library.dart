import 'package:flutter/foundation.dart';

import '../catalog.dart';
import 'book_source.dart';
import 'book_source_search_scope.dart';
import 'book_source_store.dart';

class BookSourceCandidateSearchResult {
  const BookSourceCandidateSearchResult({
    required this.items,
    required this.failedSources,
    required this.totalSources,
  });

  final List<Novel> items;
  final int failedSources;
  final int totalSources;
}

/// 书源体检（单源探测）的结论。
enum BookSourceProbeStatus {
  /// 搜索在阈值内返回且命中结果。
  ok,

  /// 搜索成功但响应很慢（超过体检的慢源阈值）。
  slow,

  /// 请求超过探测超时（默认 3 秒）。
  timeout,

  /// 规则报错、未配置搜索地址、或搜索没有结果。
  failed,
}

/// 单个书源的探测结果。[label] 直接给界面展示「正常 / 慢源 / 超时 / 失效」。
class BookSourceProbeResult {
  const BookSourceProbeResult({
    required this.status,
    required this.millis,
    this.message = '',
  });

  final BookSourceProbeStatus status;
  final int millis;
  final String message;

  bool get healthy => status == BookSourceProbeStatus.ok;

  String get label => switch (status) {
    BookSourceProbeStatus.ok => '正常',
    BookSourceProbeStatus.slow => '慢源',
    BookSourceProbeStatus.timeout => '超时',
    BookSourceProbeStatus.failed => '失效',
  };

  /// 界面分类排序：失效 → 超时 → 慢源 → 正常。
  int get order => switch (status) {
    BookSourceProbeStatus.failed => 0,
    BookSourceProbeStatus.timeout => 1,
    BookSourceProbeStatus.slow => 2,
    BookSourceProbeStatus.ok => 3,
  };
}

/// UI-facing contract for the app-owned book source library.
///
/// Keeping this separate from the repository lets the existing pages discover
/// source management through [OfflineNovelRepository] without depending on the
/// Android transport.
abstract interface class BookSourceLibrary {
  Listenable get changes;
  bool get engineAvailable;
  Object? get prepareError;
  int get enabledCount;
  List<BookSource> get sources;
  BookSourceSearchScope get searchScope;
  String get searchScopeLabel;
  BookSourceSearchScope get changeSourceScope;
  bool get changeSourceCheckAuthor;

  Future<void> prepare({bool force = false});
  Future<String?> checkTextSource(
    BookSource source,
    String keyword, {
    required bool Function() cancelled,
    required void Function(String) onStage,
  });

  /// 书源体检：只做一次搜索探测（默认 3 秒超时），不改书源状态、不记健康账。
  ///
  /// 用于「书源体检」面板逐源探测并按「失效 / 超时 / 慢源 / 正常」分类。
  Future<BookSourceProbeResult> probeTextSource(
    BookSource source,
    String keyword, {
    Duration timeout,
    bool Function()? cancelled,
    void Function(String)? onStage,
  });
  Future<BookSourceImportResult> importSources(String text);
  Future<BookSourceImportResult> importFromUrl(String url);
  Future<void> updateSource(BookSource source);
  Future<void> setSourceEnabled(String key, bool enabled);
  Future<void> setSourcesEnabled(Iterable<String> keys, bool enabled);
  Future<void> removeSource(String key);
  Future<void> removeSources(Iterable<String> keys);
  Future<void> updateSourceGroups(
    Iterable<String> keys, {
    String? addGroup,
    String? removeGroup,
  });
  Future<void> setSearchScope(BookSourceSearchScope scope);
  Future<void> setChangeSourceScope(BookSourceSearchScope scope);
  Future<void> setChangeSourceCheckAuthor(bool value);

  /// 搜索失败达到阈值的书源会被自动从书源库移除。开关与阈值持久化保存。
  bool get autoPruneFailures;
  int get autoPruneStrikes;
  int strikesFor(String key);

  /// 连续慢源（响应慢且 0 命中）的轮数，与连续失败共用自动移除阈值。
  int slowStrikesFor(String key);

  /// 最近一次自动移除的书源名；界面读完应调用 [acknowledgeAutoPruned]。
  ValueListenable<List<String>> get autoPrunedSources;
  void acknowledgeAutoPruned();
  Future<void> setAutoPruneFailures(bool value);
  Future<void> setAutoPruneStrikes(int value);

  /// 书源搜索的并发上限（书源操作里可调）。
  int get searchConcurrency;
  Future<void> setSearchConcurrency(int value);
  Future<void> cancelSearch();
  String exportSources({Set<String>? keys});
  Future<Novel> switchSource(Novel current, Novel candidate);
  List<Novel> cachedCoverCandidates(
    Novel book,
    BookSourceSearchScope scope, {
    String? keyword,
    bool checkAuthor = true,
  });
  Future<BookSourceCandidateSearchResult> searchSourceCandidates(
    Novel book, {
    required bool checkAuthor,
    String? keyword,
    BookSourceSearchScope scope = const BookSourceSearchScope.all(),
    bool refresh = false,
    bool Function()? current,
    NovelSearchProgressCallback? onProgress,
  });
  Future<void> cancelSourceCandidateSearch();
  Future<List<BookSourceExploreKind>> exploreKinds(
    BookSource source, {
    Map<String, String> values = const {},
  });
  Future<NovelPage> explore(
    BookSource source,
    String url, {
    int page = 1,
    String keyword = '',
    Map<String, String> values = const {},
  });
  Future<BookSourceExploreAction> exploreAction(
    BookSource source,
    String action, {
    Map<String, String> values = const {},
  });
  Future<BookSourceLoginState> loginInfo(BookSource source);
  Future<BookSourceLoginState> login(
    BookSource source,
    Map<String, String> values,
  );
  Future<BookSourceLoginState> logout(BookSource source);
  Future<BookSourceLoginState?> webLogin(BookSource source, {String url = ''});
  Future<BookSourceLoginState> checkLogin(BookSource source);
  Future<BookSourceLoginAction> loginAction(
    BookSource source,
    String action, {
    Map<String, String> values = const {},
  });
  Future<NovelPage> searchInSource(
    BookSource source,
    String query, {
    int page = 1,
  });

  /// Creates or finds the app identity for a Legado book URL. Imported
  /// bookshelf JSON can use this without spending a search request.
  Future<Novel?> importBookReference({
    required String sourceKey,
    String sourceName = '',
    required String bookUrl,
    String title = '',
    String author = '',
    String intro = '',
    String coverUrl = '',
    String customCoverUrl = '',
  });
}

/// 换源候选按书源库顺序排序（`customOrder`，其次书源名），与原书源列表
/// 保持一致，也对应 Legado 换源结果按书源评分配置与 `originOrder` 排序。
void sortSourceCandidates(List<Novel> items, Iterable<BookSource> sources) {
  final byKey = {for (final source in sources) source.key: source};
  items.sort((a, b) {
    final left = byKey[a.source?.sourceKey];
    final right = byKey[b.source?.sourceKey];
    final order = (left?.customOrder ?? 0).compareTo(right?.customOrder ?? 0);
    if (order != 0) return order;
    final names = (left?.name ?? a.source?.sourceName ?? '').compareTo(
      right?.name ?? b.source?.sourceName ?? '',
    );
    if (names != 0) return names;
    return a.title.compareTo(b.title);
  });
}
