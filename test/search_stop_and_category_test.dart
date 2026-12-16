import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wenku8_flutter/book_search.dart';
import 'package:wenku8_flutter/book_search_merger.dart';
import 'package:wenku8_flutter/book_sources/book_source_reference.dart';
import 'package:wenku8_flutter/catalog.dart';
import 'package:wenku8_flutter/novel_feed_controller.dart';
import 'package:wenku8_flutter/search_media_category.dart';
import 'package:wenku8_flutter/subscription_import.dart';

Novel _book(
  int id,
  String title, {
  String author = '作者',
  int resourceType = 0,
  String genre = '',
  String sourceKey = 'https://s1.example',
  String sourceName = '示例源',
  String bookUrl = 'https://s1.example/book/1',
}) => Novel(
  id: id,
  title: title,
  author: author,
  genre: genre,
  summary: '',
  colors: const [Color(0xFF000000), Color(0xFFFFFFFF)],
  source: BookSourceRef(
    sourceKey: sourceKey,
    sourceName: sourceName,
    bookUrl: bookUrl,
    resourceType: resourceType,
  ),
);

class _DelayedSearchRepository extends NovelRepository
    implements ProgressiveNovelSearch {
  int calls = 0;
  int cancelCalls = 0;
  final completer = Completer<NovelPage>();
  final progressItems = <Novel>[];

  @override
  Future<void> cancelSearch() async {
    cancelCalls++;
  }

  @override
  Future<List<Novel>> list() async => const [];

  @override
  Future<Novel?> find(int id) async => null;

  @override
  Future<List<Novel>> search(String query) async => const [];

  @override
  Future<Novel> detail(Novel novel) async => novel;

  @override
  Future<List<NovelChapter>> chapters(int id) async => const [];

  @override
  Future<String> chapterContent(int novelId, NovelChapter chapter) async => '';

  @override
  Future<NovelPage> searchFilteredPageProgressively(
    String query, {
    BookSearchField field = BookSearchField.all,
    int page = 1,
    bool refresh = false,
    bool Function()? current,
    NovelSearchProgressCallback? onProgress,
  }) {
    calls++;
    if (calls == 1) {
      onProgress?.call(
        NovelSearchProgress(
          items: progressItems,
          completedSources: 1,
          totalSources: 3,
        ),
      );
      return completer.future;
    }
    return Future.value(
      NovelPage(items: progressItems, page: 1, totalPages: 1, totalItems: 1),
    );
  }
}

void main() {
  group('搜索结果分类', () {
    test('resourceType 优先：4 视频、2 漫画、1/3 小说', () {
      expect(classifySearchBook(_book(1, '海贼王', resourceType: 4)),
          SearchMediaCategory.video);
      expect(classifySearchBook(_book(2, '海贼王', resourceType: 2)),
          SearchMediaCategory.comic);
      expect(classifySearchBook(_book(3, '海贼王', resourceType: 1)),
          SearchMediaCategory.novel);
      expect(classifySearchBook(_book(4, '海贼王', resourceType: 3)),
          SearchMediaCategory.novel);
    });

    test('缺少类型时一律按小说处理，不再按文本猜测', () {
      expect(classifySearchBook(_book(1, '海贼王', genre: '漫画')),
          SearchMediaCategory.novel);
      expect(classifySearchBook(_book(2, '海贼王', sourceName: '短剧视频源')),
          SearchMediaCategory.novel);
      expect(classifySearchBook(_book(3, '海贼王')), SearchMediaCategory.novel);
    });

    test('分类标签文案', () {
      expect(SearchMediaCategory.video.label, '视频');
      expect(SearchMediaCategory.comic.label, '漫画');
      expect(SearchMediaCategory.novel.label, '小说');
    });

    test('BookSourceRef 保留 resourceType 2', () {
      final ref = BookSourceRef.fromJson({
        'sourceKey': 'https://s.example',
        'sourceName': '漫画源',
        'bookUrl': 'https://s.example/b',
        'resourceType': 2,
      });
      expect(ref.resourceType, 2);
      expect(ref.toJson()['resourceType'], 2);
    });
  });

  group('跨源合并保留分类', () {
    test('同名小说与漫画不会被合并', () {
      final merger = NovelSearchMerger('海贼王');
      final rows = merger.merge([
        _book(1, '海贼王', resourceType: 1),
        _book(2, '海贼王', resourceType: 2, sourceKey: 'https://s2.example',
            bookUrl: 'https://s2.example/book/1'),
        _book(3, '海贼王', resourceType: 4, sourceKey: 'https://s3.example',
            bookUrl: 'https://s3.example/book/1'),
      ]);
      expect(rows.length, 3);
      expect(
        rows.map(classifySearchBook).toSet(),
        {SearchMediaCategory.novel, SearchMediaCategory.comic, SearchMediaCategory.video},
      );
    });

    test('同分类同书名作者跨源合并为一行', () {
      final merger = NovelSearchMerger('海贼王');
      final rows = merger.merge([
        _book(1, '海贼王', author: '尾田', resourceType: 1),
        _book(2, '海贼王', author: '尾田', resourceType: 1,
            sourceKey: 'https://s2.example', bookUrl: 'https://s2.example/book/2'),
      ]);
      expect(rows.length, 1);
    });
  });

  group('停止搜索', () {
    test('停止后保留已出现结果，继续搜索恢复', () async {
      final repo = _DelayedSearchRepository();
      repo.progressItems.add(_book(1, '海贼王'));
      final feed = NovelFeedController(repo, search: true, mergeSourceResults: true);
      final running = feed.searchFor('海贼王');
      await Future<void>.delayed(Duration.zero);
      expect(feed.loading, isTrue);
      expect(feed.items.length, 1);

      feed.stopSearch();
      expect(feed.searchStopped, isTrue);
      expect(feed.loading, isFalse);
      expect(feed.items.length, 1);
      expect(repo.cancelCalls, greaterThanOrEqualTo(1));

      // 晚到的结果不覆盖已保留的行
      repo.completer.complete(
        NovelPage(items: [_book(2, '另一本')], page: 1, totalPages: 1),
      );
      await running;
      expect(feed.items.length, 1);
      expect(feed.items.first.title, '海贼王');

      // 停止期间不自动加载更多
      await feed.loadMore();
      expect(repo.calls, 1);

      await feed.retry();
      expect(feed.searchStopped, isFalse);
      expect(repo.calls, 2);
      expect(feed.items.first.title, '海贼王');
      feed.dispose();
    });

    test('停止后同词 searchFor 会重新发起', () async {
      final repo = _DelayedSearchRepository();
      final feed = NovelFeedController(repo, search: true);
      final first = feed.searchFor('x');
      await Future<void>.delayed(Duration.zero);
      feed.stopSearch();
      repo.completer.complete(const NovelPage(items: [], page: 1, totalPages: 1));
      await first;
      expect(feed.searchStopped, isTrue);
      final again = feed.searchFor('x');
      await Future<void>.delayed(Duration.zero);
      expect(repo.calls, 2);
      expect(feed.searchStopped, isFalse);
      await again;
      feed.dispose();
    });
  });

  test('默认订阅配置指向 RSS 193 且为网页型来源', () {
    expect(defaultLegadoSubscription193['singleUrl'], isTrue);
    expect(defaultLegadoSubscription193['sourceUrl'], 'http://yckceo.vip');
    expect(defaultLegadoSubscription193['sourceName'], isNotEmpty);
  });
}
