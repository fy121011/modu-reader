import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wenku8_flutter/book_collection_layout.dart';
import 'package:wenku8_flutter/book_identity.dart';
import 'package:wenku8_flutter/book_search.dart';
import 'package:wenku8_flutter/book_search_merger.dart';
import 'package:wenku8_flutter/book_sources/book_source_identity_store.dart';
import 'package:wenku8_flutter/book_sources/book_source_reference.dart';
import 'package:wenku8_flutter/catalog.dart';
import 'package:wenku8_flutter/novel_feed_controller.dart';

Novel _book(
  int id,
  String title, {
  String author = '作者',
  String genre = '',
  String sourceKey = 'https://s1.example',
  String bookUrl = '/book/1',
}) => Novel(
  id: id,
  title: title,
  author: author,
  genre: genre,
  summary: '',
  colors: const [Color(0xFF000000), Color(0xFFFFFFFF)],
  source: BookSourceRef(
    sourceKey: sourceKey,
    sourceName: sourceKey,
    bookUrl: bookUrl,
  ),
);

BookSourceRef _ref(String sourceKey, String bookUrl, {String title = ''}) =>
    BookSourceRef(
      sourceKey: sourceKey,
      sourceName: '测试源',
      bookUrl: bookUrl,
      title: title,
    );

Future<void> _waitUntil(
  bool Function() condition, {
  Duration timeout = const Duration(seconds: 5),
}) async {
  final end = DateTime.now().add(timeout);
  while (!condition()) {
    if (DateTime.now().isAfter(end)) {
      throw StateError('Timed out waiting for condition');
    }
    await Future<void>.delayed(const Duration(milliseconds: 40));
  }
}

class _DeltaSearchRepository extends NovelRepository
    implements ProgressiveNovelSearch {
  final completer = Completer<NovelPage>();
  NovelSearchProgressCallback? onProgress;

  @override
  Future<void> cancelSearch() async {}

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
    this.onProgress = onProgress;
    return completer.future;
  }
}

void main() {
  group('身份索引增量日志', () {
    late Directory dir;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('modu-identity-test-');
    });

    tearDown(() async {
      // Windows 下刚写入的文件句柄（或杀毒扫描）可能短暂占用目录，重试几次再删。
      for (var attempt = 0; attempt < 15; attempt++) {
        try {
          if (await dir.exists()) await dir.delete(recursive: true);
          return;
        } on FileSystemException {
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
      }
      if (await dir.exists()) await dir.delete(recursive: true);
    });

    Future<void> waitForCompaction() => _waitUntil(() {
      try {
        final base = File('${dir.path}/identities.json');
        final journal = File('${dir.path}/identities.journal');
        return base.existsSync() &&
            journal.existsSync() &&
            journal.lengthSync() == 0;
      } on FileSystemException {
        return false;
      }
    });

    test('运行期只追加增量日志，重启回放并异步压缩后数据完整', () async {
      final baseId = bookSourceIdStart;
      final store = BookSourceIdentityStore(dir);
      await store.load();
      await store.remember(baseId, _ref('https://a', '/1', title: '第一版'));
      await store.remember(baseId + 1, _ref('https://b', '/2', title: '第二本'));

      final baseFile = File('${dir.path}/identities.json');
      final journalFile = File('${dir.path}/identities.journal');
      expect(await journalFile.exists(), isTrue);
      expect(await baseFile.exists(), isFalse);
      expect(
        (await journalFile.readAsLines()).where((l) => l.isNotEmpty).length,
        2,
      );

      final store2 = BookSourceIdentityStore(dir);
      await store2.load();
      expect(store2.idFor('https://a', '/1'), baseId);
      expect(store2.bySource('https://b', '/2')?.title, '第二本');
      await waitForCompaction();

      final store3 = BookSourceIdentityStore(dir);
      await store3.load();
      expect(store3.bySource('https://a', '/1')?.title, '第一版');
      expect(store3.bySource('https://b', '/2')?.title, '第二本');
    });

    test('同一坐标换 id 会记录旧 id 删除，断行日志不阻塞启动', () async {
      final baseId = bookSourceIdStart;
      final store = BookSourceIdentityStore(dir);
      await store.load();
      await store.remember(baseId, _ref('https://a', '/shared'));

      final store2 = BookSourceIdentityStore(dir);
      await store2.load();
      await waitForCompaction();

      // 同一书源坐标改绑到新 id，必须同时从旧 id 移除。
      await store2.remember(baseId + 9, _ref('https://a', '/shared'));
      final journal = File('${dir.path}/identities.journal');
      await journal.writeAsString(
        '{"nextId":',
        mode: FileMode.append,
        flush: true,
      );

      final store3 = BookSourceIdentityStore(dir);
      await store3.load();
      expect(store3.byId(baseId), isNull);
      expect(store3.idFor('https://a', '/shared'), baseId + 9);
      await waitForCompaction();

      final store4 = BookSourceIdentityStore(dir);
      await store4.load();
      expect(store4.byId(baseId), isNull);
      expect(store4.idFor('https://a', '/shared'), baseId + 9);
    });
  });

  test('合并器分桶排序与缓存保持一致', () {
    final merger = NovelSearchMerger('星海');
    merger.merge([
      _book(1, '星海', sourceKey: 's1', bookUrl: '/1'),
      _book(2, '别的书', genre: '星海 玄幻', sourceKey: 's1', bookUrl: '/2'),
      _book(3, '星海漫游', sourceKey: 's1', bookUrl: '/3'),
      _book(4, '完全无关', sourceKey: 's1', bookUrl: '/4'),
    ]);
    final first = merger.merge(const []);
    expect(first.map((b) => b.id), [1, 2, 3, 4]);
    expect(identical(first, merger.merge(const [])), isTrue);

    merger.merge([_book(5, '星海', sourceKey: 's2', bookUrl: '/1-other')]);
    expect(first.length, 4);
    // 跨来源命中同一本书合并为一行，不重复计入不同书籍数量。
    expect(merger.totalFound, 4);
  });

  test('搜索增量回调按 deltaItems 合并，不受累计快照顺序变化影响', () async {
    final repo = _DeltaSearchRepository();
    final feed = NovelFeedController(
      repo,
      search: true,
      mergeSourceResults: true,
    );
    final running = feed.searchFor('星海');
    await Future<void>.delayed(Duration.zero);

    final a = _book(10, '星海', sourceKey: 's1', bookUrl: '/a');
    final aOther = _book(11, '星海', sourceKey: 's2', bookUrl: '/a2');
    final b = _book(12, '星海外传', sourceKey: 's3', bookUrl: '/b');

    repo.onProgress!(
      NovelSearchProgress(
        items: [a],
        deltaItems: [a],
        completedSources: 1,
        totalSources: 10,
      ),
    );
    expect(feed.items.length, 1);
    expect(feed.searchProgressLabel, contains('已完成 1/10'));

    repo.onProgress!(
      NovelSearchProgress(
        items: [b, a],
        deltaItems: [aOther, b],
        completedSources: 3,
        totalSources: 10,
      ),
    );
    expect(feed.items.length, 2);
    final cachedRows = feed.items;

    // 空增量但书源进度变化：保留列表对象引用，不触发合并器重排或新列表。
    repo.onProgress!(
      NovelSearchProgress(
        items: [a, b],
        deltaItems: const [],
        completedSources: 4,
        totalSources: 10,
      ),
    );
    expect(identical(feed.items, cachedRows), isTrue);
    expect(feed.searchProgressLabel, contains('已完成 4/10'));

    repo.completer.complete(
      const NovelPage(items: [], page: 1, totalPages: 1, totalItems: 2),
    );
    await running;
    feed.dispose();
  });

  testWidgets('BookCollectionSliver 数量不变时不因父组件刷新重建可见行', (tester) async {
    var builds = 0;
    var revision = 0;
    var itemCount = 8;

    Widget host() => MaterialApp(
      home: Scaffold(
        body: CustomScrollView(
          slivers: [
            BookCollectionSliver(
              itemCount: itemCount,
              itemBuilder: (context, index) {
                builds++;
                return SizedBox(
                  height: 40,
                  child: Text('row-$revision-$index'),
                );
              },
            ),
          ],
        ),
      ),
    );

    await tester.pumpWidget(host());
    await tester.pump(const Duration(milliseconds: 500));
    final settledBuilds = builds;

    // 父组件状态变化但行数不变，闭包也是新的实例。
    revision = 1;
    await tester.pumpWidget(host());
    await tester.pump();
    expect(builds, settledBuilds);

    itemCount = 20;
    await tester.pumpWidget(host());
    await tester.pump();
    expect(builds, greaterThan(settledBuilds));
  });
}
