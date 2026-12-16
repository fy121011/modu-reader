import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:wenku8_flutter/book_sources/book_source_repository.dart';
import 'package:wenku8_flutter/book_sources/book_source_store.dart';

Map<String, Object> _sourceJson(String url, String name) => {
  'bookSourceUrl': url,
  'bookSourceName': name,
  'bookSourceType': 1,
};

String _sourcesText(List<Map<String, Object>> rows) => jsonEncode(rows);

void main() {
  late Directory dir;
  late BookSourceStore store;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('book-source-seed');
    store = BookSourceStore(dir);
  });

  tearDown(() {
    store.dispose();
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  test('空内置资源会清掉旧版写入的内置书源，保留用户书源', () async {
    const builtinUrl = 'https://builtin.example';
    const userUrl = 'https://user.example';
    await store.seedBuiltinSources(
      _sourcesText([_sourceJson(builtinUrl, '旧内置源')]),
      version: 5,
    );
    await store.importText(_sourcesText([_sourceJson(userUrl, '用户源')]));
    expect(store.sources.length, 2);

    await store.seedBuiltinSources('[]\n', version: BookSourceRepository.builtinSourcesVersion);

    expect(store.sources.map((s) => s.key), [userUrl]);
    expect(store.sources.single.name, '用户源');
  });

  test('空内置资源版本标记后不会重复清理，也不会复活', () async {
    const builtinUrl = 'https://builtin.example';
    await store.seedBuiltinSources(
      _sourcesText([_sourceJson(builtinUrl, '旧内置源')]),
      version: 5,
    );
    await store.seedBuiltinSources('[]\n', version: 6);
    expect(store.sources, isEmpty);

    // 重新加载后，再次用同版本 seed 不会写回任何东西
    final reloaded = BookSourceStore(dir);
    addTearDown(reloaded.dispose);
    await reloaded.load();
    await reloaded.seedBuiltinSources('[]\n', version: 6);
    expect(reloaded.sources, isEmpty);
    expect(
      jsonDecode(
        File('${dir.path}/builtin-sources.json').readAsStringSync(),
      )['version'],
      6,
    );
  });

  test('用户自行维护的同址书源在升级时被保留', () async {
    const url = 'https://same.example';
    await store.importText(_sourcesText([_sourceJson(url, '我的同址源')]));
    // 模拟旧标记把该 key 记为内置来源，但用户后来自己改过
    await store.seedBuiltinSources(
      _sourcesText([_sourceJson(url, '内置版本')]),
      version: 5,
    );
    // 用户改回自己的名字
    await store.updateSource(
      store.sources.single.withEdits(name: '用户改名'),
    );

    await store.seedBuiltinSources('[]\n', version: 6);
    final source = store.sources.single;
    expect(source.key, url);
    expect(source.name, '用户改名');
  });
}
