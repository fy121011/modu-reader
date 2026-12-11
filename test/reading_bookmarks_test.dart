import 'package:flutter_test/flutter_test.dart';
import 'package:wenku8_flutter/bookmark_cards.dart';
import 'package:wenku8_flutter/reading_bookmarks.dart';

void main() {
  group('书签触发', () {
    test('深夜：时段内每晚只抽一张', () async {
      final store = ReadingBookmarkStore();
      final first = await store.drawForNight(DateTime(2026, 12, 12, 23, 30));
      expect(first, isNotNull);
      expect(first!.card!.group, BookmarkCardGroup.night);
      expect(await store.drawForNight(DateTime(2026, 12, 12, 23, 50)), isNull);
      // 凌晨 4 点仍算同一晚。
      expect(await store.drawForNight(DateTime(2026, 12, 13, 4)), isNull);
      // 第二天晚上可以再抽。
      expect(
        await store.drawForNight(DateTime(2026, 12, 13, 23, 10)),
        isNotNull,
      );
    });

    test('深夜：时段外不抽，开始时间可调', () async {
      final store = ReadingBookmarkStore();
      expect(await store.drawForNight(DateTime(2026, 12, 12, 21)), isNull);
      await store.setPreferences(
        const ReadingBookmarkPreferences(nightHour: 20),
      );
      expect(await store.drawForNight(DateTime(2026, 12, 12, 21)), isNotNull);
    });

    test('陪伴：每天最多一张', () async {
      final store = ReadingBookmarkStore();
      final first = await store.drawForCompany(DateTime(2026, 12, 12, 9));
      expect(first!.card!.group, BookmarkCardGroup.company);
      expect(await store.drawForCompany(DateTime(2026, 12, 12, 22)), isNull);
      expect(
        await store.drawForCompany(DateTime(2026, 12, 13, 9)),
        isNotNull,
      );
    });

    test('读完：记录书名，关闭后不再抽', () async {
      final store = ReadingBookmarkStore();
      final earned = await store.drawForFinish(bookTitle: '测试书');
      expect(earned!.bookTitle, '测试书');
      expect(earned.card!.group, BookmarkCardGroup.finish);
      await store.setPreferences(
        const ReadingBookmarkPreferences(finish: false),
      );
      expect(await store.drawForFinish(bookTitle: '测试书'), isNull);
    });

    test('总开关关闭时三组都不抽', () async {
      final store = ReadingBookmarkStore();
      await store.setPreferences(const ReadingBookmarkPreferences(enabled: false));
      expect(await store.drawForNight(DateTime(2026, 12, 12, 23)), isNull);
      expect(await store.drawForCompany(DateTime(2026, 12, 12, 9)), isNull);
      expect(await store.drawForFinish(bookTitle: '书'), isNull);
    });

    test('优先补齐图鉴里还没点亮的款式', () async {
      final store = ReadingBookmarkStore();
      final total = bookmarkCardsOf(BookmarkCardGroup.company).length;
      final seen = <String>{};
      for (var index = 0; index < total; index++) {
        final earned = await store.drawForCompany(DateTime(2026, 12, 1 + index));
        seen.add(earned!.id);
      }
      expect(seen.length, total);
    });

    test('落款只会是阜羊或肥羊', () async {
      final store = ReadingBookmarkStore();
      final earned = await store.drawForFinish(bookTitle: '书');
      expect(bookmarkSignatures, contains(earned!.signature));
    });
  });

  group('书签记录', () {
    test('编码后可还原，合并不会丢记录', () async {
      final store = ReadingBookmarkStore();
      await store.drawForCompany(DateTime(2026, 12, 12, 9));
      final restored = ReadingBookmarkStore(record: store.encode());
      expect(restored.earned.length, 1);
      final other = ReadingBookmarkStore();
      await other.drawForCompany(DateTime(2026, 12, 13, 9));
      final merged = restored.mergedRecord(other.encode());
      expect(ReadingBookmarkStore(record: merged).earned.length, 2);
    });

    test('图鉴收藏来自抽到的款式', () async {
      final store = ReadingBookmarkStore();
      expect(store.collected, isEmpty);
      final earned = await store.drawForFinish(bookTitle: '书');
      expect(store.collected, {earned!.id});
    });

    test('损坏的记录会被拒绝', () {
      expect(
        () => ReadingBookmarkStore(record: '{"version":2}'),
        throwsA(isA<FormatException>()),
      );
    });

    test('自写文案会随设置保存', () async {
      final store = ReadingBookmarkStore();
      await store.setPreferences(
        const ReadingBookmarkPreferences(customLine: '今天也读完了'),
      );
      final restored = ReadingBookmarkStore(record: store.encode());
      expect(restored.preferences.customLine, '今天也读完了');
    });
  });
}
