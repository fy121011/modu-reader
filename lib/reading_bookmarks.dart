/// 三组书签的触发、收藏与设置。
///
/// 抽卡规则（已定）：
/// - 深夜：每晚最多一次，时间可调，默认 23 点后到次日凌晨 5 点前都算同一晚。
/// - 读完：读完一本书时抽一张，与现有「读完留念」并存，由调用方随机二选一。
/// - 陪伴：每天首次打开 App 或连续阅读满 60 分钟时抽一张，每天最多一次。
/// 落款每次随机「阜羊」或「肥羊」；自写文案替换主文案，默认文案保留。
library;

import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import 'bookmark_cards.dart';

const List<String> bookmarkSignatures = <String>['阜羊', '肥羊'];

/// 凌晨 5 点前算作前一晚，深夜书签不会跨零点再抽一次。
const int bookmarkNightEndHour = 5;

/// 连续阅读满 60 分钟可以触发陪伴书签。
const int bookmarkCompanySeconds = 3600;

@immutable
class ReadingBookmarkPreferences {
  const ReadingBookmarkPreferences({
    this.enabled = true,
    this.night = true,
    this.finish = true,
    this.company = true,
    this.nightHour = 23,
    this.customLine = '',
  });

  final bool enabled, night, finish, company;

  /// 深夜时段开始的小时，0–23。
  final int nightHour;

  /// 自写文案；为空时用款式自带的主文案。
  final String customLine;

  bool allows(BookmarkCardGroup group) => enabled && switch (group) {
    BookmarkCardGroup.night => night,
    BookmarkCardGroup.finish => finish,
    BookmarkCardGroup.company => company,
  };

  ReadingBookmarkPreferences copyWith({
    bool? enabled,
    bool? night,
    bool? finish,
    bool? company,
    int? nightHour,
    String? customLine,
  }) => ReadingBookmarkPreferences(
    enabled: enabled ?? this.enabled,
    night: night ?? this.night,
    finish: finish ?? this.finish,
    company: company ?? this.company,
    nightHour: nightHour ?? this.nightHour,
    customLine: customLine ?? this.customLine,
  );

  Map<String, Object> toJson() => {
    'enabled': enabled,
    'night': night,
    'finish': finish,
    'company': company,
    'nightHour': nightHour,
    'customLine': customLine,
  };

  factory ReadingBookmarkPreferences.fromJson(Object? raw) {
    if (raw == null) return const ReadingBookmarkPreferences();
    if (raw is! Map<String, dynamic> ||
        raw['enabled'] is! bool ||
        raw['night'] is! bool ||
        raw['finish'] is! bool ||
        raw['company'] is! bool ||
        raw['nightHour'] is! int ||
        raw['nightHour'] < 0 ||
        raw['nightHour'] > 23 ||
        raw['customLine'] is! String ||
        (raw['customLine'] as String).length > 60) {
      throw const FormatException('书签设置格式有误');
    }
    return ReadingBookmarkPreferences(
      enabled: raw['enabled'] as bool,
      night: raw['night'] as bool,
      finish: raw['finish'] as bool,
      company: raw['company'] as bool,
      nightHour: raw['nightHour'] as int,
      customLine: raw['customLine'] as String,
    );
  }
}

@immutable
class EarnedBookmarkCard {
  const EarnedBookmarkCard({
    required this.id,
    required this.earnedAt,
    required this.signature,
    this.bookTitle = '',
  });

  final String id;
  final DateTime earnedAt;
  final String signature;
  final String bookTitle;

  BookmarkCard? get card => bookmarkCardById(id);

  Map<String, Object> toJson() => {
    'id': id,
    'at': earnedAt.millisecondsSinceEpoch,
    'signature': signature,
    if (bookTitle.isNotEmpty) 'book': bookTitle,
  };

  factory EarnedBookmarkCard.fromJson(Map<String, dynamic> json) {
    final id = json['id'], at = json['at'], signature = json['signature'];
    final book = json['book'];
    if (id is! String ||
        bookmarkCardById(id) == null ||
        at is! int ||
        at <= 0 ||
        signature is! String ||
        !bookmarkSignatures.contains(signature) ||
        (book != null && book is! String)) {
      throw const FormatException('书签记录格式有误');
    }
    return EarnedBookmarkCard(
      id: id,
      earnedAt: DateTime.fromMillisecondsSinceEpoch(at),
      signature: signature,
      bookTitle: book is String ? book : '',
    );
  }
}

BookmarkCard? bookmarkCardById(String id) {
  for (final card in bookmarkCards) {
    if (card.id == id) return card;
  }
  return null;
}

class ReadingBookmarkStore extends ChangeNotifier {
  ReadingBookmarkStore({String? record, Future<void> Function()? persist})
    : _persist = persist {
    if (record != null) _decodeInto(record);
  }

  static const preferenceKey = 'reading_bookmarks_v1';

  final Future<void> Function()? _persist;
  final math.Random _random = math.Random();
  final List<EarnedBookmarkCard> _earned = [];
  ReadingBookmarkPreferences _preferences = const ReadingBookmarkPreferences();
  String? _lastNightDay;
  String? _lastCompanyDay;
  bool _disposed = false;

  ReadingBookmarkPreferences get preferences => _preferences;

  List<EarnedBookmarkCard> get earned => List.unmodifiable(
    _earned.toList()..sort((a, b) => b.earnedAt.compareTo(a.earnedAt)),
  );

  /// 图鉴里点亮的款式。
  Set<String> get collected => {for (final card in _earned) card.id};

  bool get empty => _earned.isEmpty;

  Future<void> setPreferences(ReadingBookmarkPreferences value) async {
    final before = _preferences;
    _preferences = value;
    try {
      await _save();
    } catch (_) {
      _preferences = before;
      rethrow;
    }
  }

  /// 深夜书签：每晚最多一张。
  Future<EarnedBookmarkCard?> drawForNight(DateTime now) async {
    if (!_preferences.allows(BookmarkCardGroup.night)) return null;
    final local = now.toLocal();
    final inWindow =
        local.hour >= _preferences.nightHour ||
        local.hour < bookmarkNightEndHour;
    if (!inWindow) return null;
    final evening = local.hour < bookmarkNightEndHour
        ? local.subtract(const Duration(days: 1))
        : local;
    final key = _dayKey(evening);
    if (_lastNightDay == key) return null;
    return _draw(BookmarkCardGroup.night, at: now, nightKey: key);
  }

  /// 陪伴书签：每天最多一张。
  Future<EarnedBookmarkCard?> drawForCompany(DateTime now) async {
    if (!_preferences.allows(BookmarkCardGroup.company)) return null;
    final key = _dayKey(now.toLocal());
    if (_lastCompanyDay == key) return null;
    return _draw(BookmarkCardGroup.company, at: now, companyKey: key);
  }

  /// 读完书签：与现有「读完留念」并存，由调用方决定这次展示哪一种。
  Future<EarnedBookmarkCard?> drawForFinish({
    required String bookTitle,
    DateTime? at,
  }) async {
    if (!_preferences.allows(BookmarkCardGroup.finish)) return null;
    return _draw(
      BookmarkCardGroup.finish,
      at: at ?? DateTime.now(),
      bookTitle: bookTitle,
    );
  }

  Future<EarnedBookmarkCard?> _draw(
    BookmarkCardGroup group, {
    required DateTime at,
    String bookTitle = '',
    String? nightKey,
    String? companyKey,
  }) async {
    final pool = bookmarkCardsOf(group);
    if (pool.isEmpty) return null;
    // 优先补齐图鉴里还没点亮的款式，抽完一轮后回到纯随机。
    final fresh = pool.where((card) => !collected.contains(card.id)).toList();
    final source = fresh.isEmpty ? pool : fresh;
    final card = source[_random.nextInt(source.length)];
    final earned = EarnedBookmarkCard(
      id: card.id,
      earnedAt: at,
      signature: bookmarkSignatures[_random.nextInt(bookmarkSignatures.length)],
      bookTitle: bookTitle,
    );
    final previousNight = _lastNightDay;
    final previousCompany = _lastCompanyDay;
    _earned.add(earned);
    if (nightKey != null) _lastNightDay = nightKey;
    if (companyKey != null) _lastCompanyDay = companyKey;
    try {
      await _save();
    } catch (_) {
      _earned.remove(earned);
      _lastNightDay = previousNight;
      _lastCompanyDay = previousCompany;
      rethrow;
    }
    return earned;
  }

  String encode() => jsonEncode({
    'version': 1,
    'preferences': _preferences.toJson(),
    'earned': _earned.map((card) => card.toJson()).toList(),
    if (_lastNightDay != null) 'lastNightDay': _lastNightDay,
    if (_lastCompanyDay != null) 'lastCompanyDay': _lastCompanyDay,
  });

  static String validateRecord(String record) {
    final store = ReadingBookmarkStore(record: record);
    try {
      return store.encode();
    } finally {
      store.dispose();
    }
  }

  String mergedRecord(String incoming, {bool importPreferences = false}) {
    final copy = ReadingBookmarkStore(record: encode());
    try {
      copy._merge(incoming, importPreferences: importPreferences);
      return copy.encode();
    } finally {
      copy.dispose();
    }
  }

  Future<void> mergeRecord(
    String incoming, {
    bool persist = true,
    bool importPreferences = false,
  }) async {
    _merge(incoming, importPreferences: importPreferences);
    if (persist) {
      await _save();
    } else {
      _notify();
    }
  }

  void _merge(String incoming, {bool importPreferences = false}) {
    final other = ReadingBookmarkStore(record: incoming);
    try {
      for (final card in other._earned) {
        final known = _earned.any(
          (existing) =>
              existing.id == card.id &&
              existing.earnedAt == card.earnedAt,
        );
        if (!known) _earned.add(card);
      }
      final night = other._lastNightDay;
      if (night != null && (night.compareTo(_lastNightDay ?? '') > 0)) {
        _lastNightDay = night;
      }
      final company = other._lastCompanyDay;
      if (company != null && (company.compareTo(_lastCompanyDay ?? '') > 0)) {
        _lastCompanyDay = company;
      }
      if (importPreferences) _preferences = other._preferences;
    } finally {
      other.dispose();
    }
  }

  void _decodeInto(String record) {
    final raw = jsonDecode(record);
    if (raw is! Map<String, dynamic> ||
        raw['version'] != 1 ||
        raw['earned'] is! List) {
      throw const FormatException('书签记录格式有误');
    }
    for (final item in raw['earned'] as List) {
      if (item is! Map<String, dynamic>) {
        throw const FormatException('书签记录格式有误');
      }
      _earned.add(EarnedBookmarkCard.fromJson(item));
    }
    _preferences = ReadingBookmarkPreferences.fromJson(raw['preferences']);
    final night = raw['lastNightDay'];
    if (night is String && _isDayKey(night)) _lastNightDay = night;
    final company = raw['lastCompanyDay'];
    if (company is String && _isDayKey(company)) _lastCompanyDay = company;
  }

  static bool _isDayKey(String value) =>
      RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value);

  static String _dayKey(DateTime local) =>
      '${local.year.toString().padLeft(4, '0')}-'
      '${local.month.toString().padLeft(2, '0')}-'
      '${local.day.toString().padLeft(2, '0')}';

  Future<void> _save() async {
    await _persist?.call();
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
