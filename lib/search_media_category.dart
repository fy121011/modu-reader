import 'catalog.dart';

/// Display classification used by the unified search page.
///
/// Legado's bookSourceType is authoritative: 4 = video, 2 = image/comic,
/// 1 and 3 = novel. Unknown or legacy rows (resourceType 0) are novels — we do
/// not guess from genres or source names, because official catalogue genres
/// such as 动漫 would otherwise misclassify novels as video.
enum SearchMediaCategory { video, comic, novel }

extension SearchMediaCategoryLabel on SearchMediaCategory {
  String get label => switch (this) {
    SearchMediaCategory.video => '视频',
    SearchMediaCategory.comic => '漫画',
    SearchMediaCategory.novel => '小说',
  };
}

SearchMediaCategory classifySearchBook(Novel book) {
  final resourceType = book.source?.resourceType ?? 0;
  switch (resourceType) {
    case 4:
      return SearchMediaCategory.video;
    case 2:
      return SearchMediaCategory.comic;
    default:
      return SearchMediaCategory.novel;
  }
}
