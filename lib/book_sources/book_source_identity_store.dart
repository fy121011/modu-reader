import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show compute;
import 'package:path_provider/path_provider.dart';

import '../book_identity.dart';
import 'book_source.dart';
import 'book_source_reference.dart';

/// Keeps the source's string URL identity out of the app's integer book keys.
class BookSourceIdentityStore {
  BookSourceIdentityStore(this.directory);

  static const version = 1;
  static const maxBooks = 200000;
  // 200000 条书源坐标的 JSON 约 50 MB，16 MB 的上限会让索引稍大就直接
  // 无法启动书源，因此按 maxBooks 的规模留出余量。
  static const maxBytes = 64 * 1024 * 1024;
  final Directory directory;
  final Map<String, BookSourceRef> _byKey = {};
  final Map<int, BookSourceRef> _byId = {};
  final Map<String, int> _idByKey = {};
  int _nextId = bookSourceIdStart;
  Future<void>? _loading;
  Future<void> _writes = Future.value();
  Future<void>? _pendingSave;
  final _dirtyRemovals = <int>{};
  final _dirtyPuts = <int, BookSourceRef>{};

  /// 增量日志超过 8 MB 才在后台合并进主快照；平时只追加本批变化的条目。
  static const journalCompactBytes = 8 * 1024 * 1024;

  static Future<BookSourceIdentityStore> forApp() async {
    final support = await getApplicationSupportDirectory();
    return BookSourceIdentityStore(
      Directory('${support.path}/wenku8-book-sources-v1'),
    );
  }

  BookSourceRef? byId(int id) => _byId[id];
  Iterable<MapEntry<int, BookSourceRef>> get entries => _byId.entries;

  BookSourceRef? bySource(String sourceKey, String bookUrl) =>
      _byKey[_key(sourceKey, bookUrl)];

  int? idFor(String sourceKey, String bookUrl) =>
      _idByKey[_key(sourceKey, bookUrl)];

  void _markDirty({
    Iterable<int> removed = const [],
    int? putId,
    BookSourceRef? putRef,
  }) {
    for (final id in removed) {
      _dirtyPuts.remove(id);
      _dirtyRemovals.add(id);
    }
    if (putId != null && putRef != null) {
      _dirtyRemovals.remove(putId);
      _dirtyPuts[putId] = putRef;
    }
  }

  Future<void> remember(
    int id,
    BookSourceRef ref, {
    bool waitForSave = true,
  }) async {
    if (id < bookSourceIdStart || id >= bookSourceIdEnd) return;
    final key = _key(ref.sourceKey, ref.bookUrl);
    if (identical(_byId[id], ref) && _idByKey[key] == id) return;
    final previous = _idByKey[key];
    if (previous != null && previous != id) {
      _byId.remove(previous);
      _markDirty(removed: [previous]);
    }
    _byId[id] = ref;
    _byKey[key] = ref;
    _idByKey[key] = id;
    _markDirty(putId: id, putRef: ref);
    if (_nextId <= id) _nextId = id + 1;
    if (waitForSave) {
      await _save();
    } else {
      unawaited(_saveQuietly());
    }
  }

  /// Reassigns an existing app book id to a new source coordinate.
  Future<void> replace(int id, BookSourceRef ref) async {
    if (id < bookSourceIdStart || id >= bookSourceIdEnd) return;
    final previous = _byId[id];
    if (previous != null) {
      final previousKey = _key(previous.sourceKey, previous.bookUrl);
      if (_idByKey[previousKey] == id) {
        _idByKey.remove(previousKey);
        _byKey.remove(previousKey);
      }
    }
    final key = _key(ref.sourceKey, ref.bookUrl);
    final previousId = _idByKey[key];
    if (previousId != null && previousId != id) {
      _byId.remove(previousId);
      _markDirty(removed: [previousId]);
    }
    _byId[id] = ref;
    _byKey[key] = ref;
    _idByKey[key] = id;
    _markDirty(putId: id, putRef: ref);
    if (_nextId <= id) _nextId = id + 1;
    await _save();
  }

  Future<void> load() {
    if (_loading != null) return _loading!;
    final pending = _load();
    _loading = pending;
    return pending.catchError((Object error, StackTrace stack) {
      _loading = null;
      Error.throwWithStackTrace(error, stack);
    });
  }

  void _storeLoaded(int id, BookSourceRef ref) {
    final old = _byId[id];
    if (old != null) {
      final oldKey = _key(old.sourceKey, old.bookUrl);
      if (_idByKey[oldKey] == id) {
        _idByKey.remove(oldKey);
        _byKey.remove(oldKey);
      }
    }
    final key = _key(ref.sourceKey, ref.bookUrl);
    final otherId = _idByKey[key];
    if (otherId != null && otherId != id) _byId.remove(otherId);
    _byId[id] = ref;
    _byKey[key] = ref;
    _idByKey[key] = id;
  }

  void _removeLoaded(int id) {
    final ref = _byId.remove(id);
    if (ref == null) return;
    final key = _key(ref.sourceKey, ref.bookUrl);
    if (_idByKey[key] == id) {
      _idByKey.remove(key);
      _byKey.remove(key);
    }
  }

  Future<void> _load() async {
    final file = _file;
    if (await file.exists()) {
      if (await file.length() > maxBytes) {
        throw const FormatException('书源书籍索引超过 64 MB');
      }
      final Object? decoded;
      try {
        decoded = jsonDecode(await file.readAsString());
      } on FormatException {
        throw const FormatException('书源书籍索引不是有效的 JSON');
      }
      if (decoded is! Map || decoded['version'] != version) {
        throw const FormatException('书源书籍索引版本不受支持');
      }
      final nextId = decoded['nextId'];
      if (nextId is int &&
          nextId >= bookSourceIdStart &&
          nextId < bookSourceIdEnd) {
        _nextId = nextId;
      }
      final values = decoded['books'];
      if (values is List) {
        final ids = <int>{};
        var highestId = 0;
        for (final value in values) {
          if (value is! Map) continue;
          final id = value['id'];
          if (id is! int || id < bookSourceIdStart || id >= bookSourceIdEnd) {
            continue;
          }
          try {
            final ref = BookSourceRef.fromJson(value);
            if (!ids.add(id)) continue;
            _storeLoaded(id, ref);
            if (id > highestId) highestId = id;
          } on FormatException {
            continue;
          }
        }
        if (highestId >= _nextId) _nextId = highestId + 1;
      }
    }

    final journal = _journalFile;
    if (await journal.exists() && await journal.length() > 0) {
      if (await journal.length() > maxBytes * 4) {
        throw const FormatException('书源书籍增量日志过大');
      }
      final lines = (await journal.readAsString()).split('\n');
      var highestId = _nextId - 1;
      for (final line in lines) {
        if (line.trim().isEmpty) continue;
        try {
          final row = jsonDecode(line);
          if (row is! Map) continue;
          final next = row['nextId'];
          if (next is int &&
              next >= bookSourceIdStart &&
              next < bookSourceIdEnd &&
              next > _nextId) {
            _nextId = next;
          }
          final removes = row['remove'];
          if (removes is List) {
            for (final item in removes) {
              if (item is int) _removeLoaded(item);
            }
          }
          final puts = row['put'];
          if (puts is List) {
            for (final item in puts) {
              if (item is! Map || item['ref'] is! Map) continue;
              final id = item['id'];
              if (id is! int ||
                  id < bookSourceIdStart ||
                  id >= bookSourceIdEnd) {
                continue;
              }
              final ref = BookSourceRef.fromJson(
                (item['ref'] as Map).cast<String, Object?>(),
              );
              _storeLoaded(id, ref);
              if (id > highestId) highestId = id;
            }
          }
        } on FormatException {
          // 掉电时最后一行可能只写了一半；忽略残行，后续压缩会重建干净快照。
          continue;
        }
      }
      if (highestId >= _nextId) _nextId = highestId + 1;
      _enqueueCompaction();
    }
  }

  /// 取（必要时新建）一本书的书源坐标。
  ///
  /// **不是纯读**：命中后会写回 `_byKey` / `_byId`，未命中会 `_nextId++`。
  /// 之所以能安全地被并发调用（`book_source_repository.worker()` 里用
  /// `Future.wait` 整源并发解析），是因为 Dart 是单 isolate 事件循环，
  /// 而「读 `_byKey[key]` → 写三张表」这整段临界区**没有 await**：
  /// 只有一个异步点在函数开头的 `load()`，它由 `_loading` 做单飞。
  /// 因此并发调用不会交错、不会分配重复 id、不会丢条目。
  ///
  /// 维护注意：往临界区里插 `await`（例如 `await _save()`）会立刻破坏这个
  /// 不变量，必须同时加锁。落盘请继续用 `unawaited(_saveQuietly())`。
  Future<BookSourceRef> refFor(
    BookSource source,
    String bookUrl, {
    String? tocUrl,
    String? title,
    String? author,
    String? coverUrl,
    String? customCoverUrl,
  }) async {
    await load();
    final key = _key(source.key, bookUrl);
    final current = _byKey[key];
    if (current != null) {
      final resolvedToc = tocUrl == null || tocUrl.isEmpty
          ? current.tocUrl
          : tocUrl;
      final next = current.copyWith(
        resourceType: source.resourceType,
        sourceName: source.name,
        tocUrl: resolvedToc,
        title: title?.trim().isNotEmpty == true ? title : null,
        author: author?.trim().isNotEmpty == true ? author : null,
        coverUrl: coverUrl?.trim().isNotEmpty == true ? coverUrl : null,
        customCoverUrl: customCoverUrl,
      );
      if (next.sourceName != current.sourceName ||
          next.tocUrl != current.tocUrl ||
          next.title != current.title ||
          next.author != current.author ||
          next.coverUrl != current.coverUrl ||
          next.customCoverUrl != current.customCoverUrl ||
          next.resourceType != current.resourceType) {
        _byKey[key] = next;
        final id = _idByKey[key];
        if (id != null) {
          _byId[id] = next;
          _markDirty(putId: id, putRef: next);
        }
        unawaited(_saveQuietly());
      }
      return next;
    }
    if (_byId.length >= maxBooks) {
      throw const FormatException('书源书籍数量超过本机限制');
    }
    if (_nextId >= bookSourceIdEnd) {
      throw const FormatException('书源书籍标识已用尽');
    }
    final ref = BookSourceRef(
      resourceType: source.resourceType,
      sourceKey: source.key,
      sourceName: source.name,
      bookUrl: bookUrl,
      tocUrl: tocUrl,
      title: title ?? '',
      author: author ?? '',
      coverUrl: coverUrl ?? '',
      customCoverUrl: customCoverUrl ?? '',
    );
    final id = _nextId++;
    _byKey[key] = ref;
    _byId[id] = ref;
    _idByKey[key] = id;
    _markDirty(putId: id, putRef: ref);
    // Search can use the in-memory id immediately; the debounced writer
    // persists this batch without stalling result processing.
    unawaited(_saveQuietly());
    return ref;
  }

  Future<BookSourceRef> updateMeta(
    BookSourceRef ref, {
    String? tocUrl,
    String? title,
    String? author,
    String? coverUrl,
    bool waitForSave = true,
  }) async {
    final next = ref.copyWith(
      tocUrl: tocUrl == null || tocUrl.isEmpty ? null : tocUrl,
      title: title?.trim().isNotEmpty == true ? title : null,
      author: author?.trim().isNotEmpty == true ? author : null,
      coverUrl: coverUrl?.trim().isNotEmpty == true ? coverUrl : null,
    );
    if (next.tocUrl == ref.tocUrl &&
        next.title == ref.title &&
        next.author == ref.author &&
        next.coverUrl == ref.coverUrl) {
      return ref;
    }
    final key = _key(ref.sourceKey, ref.bookUrl);
    _byKey[key] = next;
    final id = _idByKey[key];
    if (id != null) {
      _byId[id] = next;
      _markDirty(putId: id, putRef: next);
    }
    if (waitForSave) {
      await _save();
    } else {
      unawaited(_saveQuietly());
    }
    return next;
  }

  Future<void> _save() {
    final pending = _pendingSave;
    if (pending != null) return pending;
    final completer = Completer<void>();
    _pendingSave = completer.future;
    // 只把本批新增/修改的坐标追加到增量日志，不再每 300ms 复制并跨 isolate
    // 序列化整张身份索引（索引上限 20 万条，全量快照曾造成周期性主线程尖峰）。
    Timer(const Duration(milliseconds: 250), () {
      _pendingSave = null;
      final puts = Map<int, BookSourceRef>.of(_dirtyPuts);
      final removals = List<int>.of(_dirtyRemovals);
      _dirtyPuts.clear();
      _dirtyRemovals.clear();
      if (puts.isEmpty && removals.isEmpty) {
        completer.complete();
        return;
      }
      final nextId = _nextId;
      final result = _writes.then((_) async {
        await directory.create(recursive: true);
        final line =
            '${jsonEncode({
              'nextId': nextId,
              'remove': removals,
              'put': [
                for (final entry in puts.entries) {'id': entry.key, 'ref': entry.value.toJson()},
              ],
            })}\n';
        await _journalFile.writeAsString(
          line,
          mode: FileMode.append,
          flush: true,
        );
        if (await _journalFile.length() >= journalCompactBytes) {
          await _compactJournalNow();
        }
      });
      _writes = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
      result.then<void>(
        (_) => completer.complete(),
        onError: (Object error, StackTrace stack) {
          // 落盘失败时把本批变化放回未持久化集合，下次保存可以补写。
          for (final id in removals) {
            if (!_dirtyPuts.containsKey(id)) _dirtyRemovals.add(id);
          }
          puts.forEach((id, ref) {
            if (!_dirtyPuts.containsKey(id) && !_dirtyRemovals.contains(id)) {
              _dirtyPuts[id] = ref;
            }
          });
          completer.completeError(error, stack);
        },
      );
    });
    return completer.future;
  }

  void _enqueueCompaction() {
    _writes = _writes
        .then((_) => _compactJournalNow())
        .catchError((Object _, StackTrace _) {});
  }

  Future<void> _compactJournalNow() async {
    final journal = _journalFile;
    if (!await journal.exists()) return;
    final snapshot = (
      nextId: _nextId,
      books: Map<int, BookSourceRef>.of(_byId),
    );
    if (snapshot.books.isEmpty) return;
    final document = await compute(_encodeIdentitySnapshot, snapshot);
    await _atomicWrite(document);
    await journal.writeAsString('', mode: FileMode.write, flush: true);
  }

  Future<void> _saveQuietly() => _save().catchError((Object _) {});

  Future<void> _atomicWrite(String document) async {
    await directory.create(recursive: true);
    final temporary = File('${_file.path}.part');
    try {
      await temporary.writeAsString(document, flush: true);
      await temporary.rename(_file.path);
    } finally {
      if (await temporary.exists()) await temporary.delete();
    }
  }

  File get _file => File('${directory.path}/identities.json');
  File get _journalFile => File('${directory.path}/identities.journal');

  static String _key(String sourceKey, String bookUrl) =>
      '$sourceKey\u0000$bookUrl';
}

String _encodeIdentitySnapshot(
  ({int nextId, Map<int, BookSourceRef> books}) snapshot,
) => jsonEncode({
  'version': BookSourceIdentityStore.version,
  'nextId': snapshot.nextId,
  'books': [
    for (final entry in snapshot.books.entries)
      {'id': entry.key, ...entry.value.toJson()},
  ],
});
