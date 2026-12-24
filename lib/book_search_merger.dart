import 'catalog.dart';
import 'official_books.dart';
import 'search_media_category.dart';

/// 将同一本书在不同书源中的结果合并为一行，并保持 Legado 的搜索排序语义。
class NovelSearchMerger {
  NovelSearchMerger(String query)
    : _query = _normalize(query.trim().replaceFirst(RegExp(r'^#'), ''));

  static const maxRetainedResults = 1000;

  final String _query;
  final Map<String, _MergedSearchBook> _books = {};
  final Map<String, String> _urlIndex = {};
  final Set<String> _pinned = {};
  final Map<String, int> _pinnedOrder = {};
  final Set<String> _seenKeys = {};
  var _nextOrder = 0;
  var _resultLimitReached = false;
  var _totalFound = 0;
  List<Novel>? _cache;
  var _dirty = true;

  int get count => _books.length;

  /// 合并去重后累计发现的不同书籍数量（截断保留前仍累计），用于和进度行保持同一口径。
  int get totalFound => _totalFound;
  bool get resultLimitReached => _resultLimitReached;

  List<Novel> merge(
    Iterable<Novel> incoming, {
    Iterable<Novel> pinned = const [],
  }) {
    for (final book in pinned) {
      _mergeBook(book, pin: true);
    }
    for (final book in incoming) {
      _mergeBook(
        book,
        pin: _officialRank(book) < OfficialBookService.searchSites.length,
      );
    }
    final cached = _cache;
    if (!_dirty && cached != null) return cached;
    _dirty = false;
    return _cache = _sortedItems();
  }

  void _mergeBook(Novel book, {required bool pin}) {
    final urlKey = _bookUrlKey(book);
    final existingKey = urlKey == null ? null : _urlIndex[urlKey];
    final key = existingKey ?? _bookKey(book);
    final current = _books[key];
    if (current == null) {
      // 超出上限被截掉的普通结果已经计入 totalFound，不再重新加入，避免每次进度
      // 回调都重新排序、反复进出前 1000 条；官网置顶结果允许重新进入。
      final firstSeen = _seenKeys.add(key);
      if (!firstSeen && !pin) return;
      if (firstSeen) _totalFound++;
      _books[key] = _MergedSearchBook(book, _nextOrder++, _query);
      _dirty = true;
    } else if (pin &&
        (!_pinned.contains(key) ||
            _officialRank(book) <= _officialRank(current.novel))) {
      if (!identical(current.novel, book)) {
        // 官网结果与书源命中同一本书时，保留官网的书籍信息作为展示行。
        current.updateNovel(book, _query);
        _dirty = true;
      }
    }
    final merged = _books[key]!;
    final addedOrigin = merged.origins.add(_origin(book));
    if (addedOrigin && merged.origins.length > 1 && merged.matchBucket != 3) {
      // 来源数只在精确、标签、包含三组参与排序，其余结果保持发现顺序。
      _dirty = true;
    }
    if (urlKey != null && _urlIndex[urlKey] != key) {
      _urlIndex[urlKey] = key;
      _dirty = true;
    }
    if (pin) {
      if (_pinned.add(key)) {
        _pinnedOrder[key] = _pinnedOrder.length;
        _dirty = true;
      }
    }
  }

  List<Novel> _sortedItems() {
    final pinnedRows = <MapEntry<String, _MergedSearchBook>>[];
    final rows = <MapEntry<String, _MergedSearchBook>>[];
    for (final entry in _books.entries) {
      if (_pinned.contains(entry.key)) {
        pinnedRows.add(entry);
      } else {
        rows.add(entry);
      }
    }
    pinnedRows.sort((left, right) {
      final leftRank = _officialRank(left.value.novel);
      final rightRank = _officialRank(right.value.novel);
      final count = OfficialBookService.searchSites.length;
      if (leftRank < count && rightRank < count) {
        final match = left.value.matchBucket.compareTo(right.value.matchBucket);
        if (match != 0) return match;
      }
      final site = leftRank.compareTo(rightRank);
      return site != 0
          ? site
          : (_pinnedOrder[left.key] ?? 0).compareTo(
              _pinnedOrder[right.key] ?? 0,
            );
    });
    rows.sort((a, b) {
      final left = a.value;
      final right = b.value;
      final leftBucket = left.matchBucket;
      final bucket = leftBucket.compareTo(right.matchBucket);
      if (bucket != 0) return bucket;
      // Legado 只对精确、标签、包含三组按来源数排序，其余结果保持发现顺序。
      if (leftBucket != 3) {
        final origins = right.origins.length.compareTo(left.origins.length);
        if (origins != 0) return origins;
      }
      return left.order.compareTo(right.order);
    });
    final sortedRows = [...pinnedRows, ...rows];
    if (sortedRows.length > maxRetainedResults) {
      _resultLimitReached = true;
      final retained = sortedRows
          .take(maxRetainedResults)
          .toList(growable: false);
      final retainedKeys = {for (final row in retained) row.key};
      _books.removeWhere((key, _) => !retainedKeys.contains(key));
      _urlIndex.removeWhere((_, key) => !retainedKeys.contains(key));
      _pinned.removeWhere((key) => !retainedKeys.contains(key));
      _pinnedOrder.removeWhere((key, _) => !retainedKeys.contains(key));
      return List.unmodifiable(retained.map((row) => row.value.novel));
    }
    return List.unmodifiable(sortedRows.map((row) => row.value.novel));
  }

  static String _bookKey(Novel book) =>
      '${classifySearchBook(book).name}\u0000'
      '${_normalize(book.title)}\u0000${_normalize(book.author)}';

  static String? _bookUrlKey(Novel book) {
    final source = book.source;
    if (source == null || source.bookUrl.trim().isEmpty) return null;
    return '${source.sourceKey}\u0000${source.bookUrl}';
  }

  static String _origin(Novel book) => book.source?.sourceKey ?? 'unknown';

  static int _officialRank(Novel book) {
    final sites = OfficialBookService.searchSites;
    final sourceKey = book.source?.sourceKey;
    for (var index = 0; index < sites.length; index++) {
      if (sourceKey == OfficialBookService.sourceKey(sites[index])) {
        return index;
      }
    }
    return sites.length;
  }

  static final _spacing = RegExp(r'[\s\u3000·・_\-—–，,。.:：()（）\[\]【】「」『』《》]');

  static String _normalize(String value) =>
      value.toLowerCase().replaceAll(_spacing, '');
}

class _MergedSearchBook {
  _MergedSearchBook(this.novel, this.order, String query) {
    _computeDerived(query);
  }

  Novel novel;
  final int order;
  final Set<String> origins = {};
  late int matchBucket;
  late String _titleKey;
  late String _authorKey;
  late String _tagsKey;

  void updateNovel(Novel value, String query) {
    novel = value;
    _computeDerived(query);
  }

  /// 归一化和分桶只在书目入表或替换时计算一次。排序比较器里直接比整数，
  /// 不再对每一对比较重复跑标题/作者/标签的正则清洗。
  void _computeDerived(String query) {
    _titleKey = NovelSearchMerger._normalize(novel.title);
    _authorKey = NovelSearchMerger._normalize(novel.author);
    _tagsKey = NovelSearchMerger._normalize(novel.genre);
    matchBucket = _matchBucket(query);
  }

  int _matchBucket(String query) {
    if (query.isEmpty) return 3;
    if (_titleKey == query || _authorKey == query) return 0;
    if (_tagsKey.contains(query)) return 1;
    if (_titleKey.contains(query) || _authorKey.contains(query)) return 2;
    return 3;
  }
}
