/// 三组书签的款式数据：文案、角色与插画资源路径。
library;

enum BookmarkCardGroup { night, finish, company }

extension BookmarkCardGroupLabel on BookmarkCardGroup {
  String get label => switch (this) {
    BookmarkCardGroup.night => '深夜',
    BookmarkCardGroup.finish => '读完',
    BookmarkCardGroup.company => '陪伴',
  };
}

class BookmarkCard {
  const BookmarkCard({
    required this.id,
    required this.group,
    required this.title,
    required this.line,
    required this.subline,
    required this.character,
    required this.asset,
  });

  /// 编号，例如 N-01、F-07、W-03。
  final String id;
  final BookmarkCardGroup group;

  /// 造型名。
  final String title;

  /// 主文案。
  final String line;

  /// 副文案。
  final String subline;

  /// 原创角色：A、B 或 C。
  final String character;

  /// 插画资源路径，例如 assets/bookmarks/night-01.jpg。
  final String asset;
}

const List<BookmarkCard> bookmarkCards = <BookmarkCard>[
  BookmarkCard(
    id: 'N-01',
    group: BookmarkCardGroup.night,
    title: '夜灯',
    line: '灯给你留一盏，但别熬太晚。',
    subline: '夜深了，书先替你收着',
    character: 'A',
    asset: 'assets/bookmarks/night-01.jpg',
  ),
  BookmarkCard(
    id: 'N-02',
    group: BookmarkCardGroup.night,
    title: '月光被窝',
    line: '被窝比书页暖和，先去躺好。',
    subline: '书明天还在原处等你',
    character: 'B',
    asset: 'assets/bookmarks/night-02.jpg',
  ),
  BookmarkCard(
    id: 'N-03',
    group: BookmarkCardGroup.night,
    title: '抱着书睡',
    line: '两点了，羊都睡了，你也睡吧。',
    subline: '她已经打呼了',
    character: 'C',
    asset: 'assets/bookmarks/night-03.jpg',
  ),
  BookmarkCard(
    id: 'N-04',
    group: BookmarkCardGroup.night,
    title: '便利贴',
    line: '再看一页就睡——这话你今晚说了几次？',
    subline: '我替你数着呢',
    character: 'C',
    asset: 'assets/bookmarks/night-04.jpg',
  ),
  BookmarkCard(
    id: 'N-05',
    group: BookmarkCardGroup.night,
    title: '晚安卡',
    line: '今天的故事读到这儿，明天它还在原地等你。',
    subline: '不会跑掉的',
    character: 'A',
    asset: 'assets/bookmarks/night-05.jpg',
  ),
  BookmarkCard(
    id: 'N-06',
    group: BookmarkCardGroup.night,
    title: '茶凉了',
    line: '茶凉了可以再泡，觉可补不回来。',
    subline: '趁热睡吧',
    character: 'B',
    asset: 'assets/bookmarks/night-06.jpg',
  ),
  BookmarkCard(
    id: 'N-07',
    group: BookmarkCardGroup.night,
    title: '星星瓶',
    line: '没读完的星星，先装进瓶子明天打开。',
    subline: '替你收着，一颗不少',
    character: 'C',
    asset: 'assets/bookmarks/night-07.jpg',
  ),
  BookmarkCard(
    id: 'N-08',
    group: BookmarkCardGroup.night,
    title: '眼睛也睡',
    line: '眼睛也要睡觉，它今天陪你看了好多字。',
    subline: '让它歇一歇',
    character: 'A',
    asset: 'assets/bookmarks/night-08.jpg',
  ),
  BookmarkCard(
    id: 'F-01',
    group: BookmarkCardGroup.finish,
    title: '经典书签',
    line: '又读完了一个世界。',
    subline: '《春日来信》· 示例作者',
    character: 'A',
    asset: 'assets/bookmarks/finish-01.jpg',
  ),
  BookmarkCard(
    id: 'F-02',
    group: BookmarkCardGroup.finish,
    title: '票根',
    line: '这一本，你陪它走完了全程。',
    subline: '《春日来信》· 示例作者',
    character: 'C',
    asset: 'assets/bookmarks/finish-02.jpg',
  ),
  BookmarkCard(
    id: 'F-03',
    group: BookmarkCardGroup.finish,
    title: '藏书票',
    line: '读完不是结束，是把它放进了自己里。',
    subline: '《春日来信》· 示例作者',
    character: 'B',
    asset: 'assets/bookmarks/finish-03.jpg',
  ),
  BookmarkCard(
    id: 'F-04',
    group: BookmarkCardGroup.finish,
    title: '明信片',
    line: '一本书的尽头，是另一本书的门口。',
    subline: '《春日来信》· 示例作者',
    character: 'B',
    asset: 'assets/bookmarks/finish-04.jpg',
  ),
  BookmarkCard(
    id: 'F-05',
    group: BookmarkCardGroup.finish,
    title: '火漆信',
    line: '字句会散，故事不会。',
    subline: '《春日来信》· 示例作者',
    character: 'A',
    asset: 'assets/bookmarks/finish-05.jpg',
  ),
  BookmarkCard(
    id: 'F-06',
    group: BookmarkCardGroup.finish,
    title: '登机牌',
    line: '你刚度过一段不属于你的时间——这是阅读的特权。',
    subline: '《春日来信》· 示例作者',
    character: 'B',
    asset: 'assets/bookmarks/finish-06.jpg',
  ),
  BookmarkCard(
    id: 'F-07',
    group: BookmarkCardGroup.finish,
    title: '便利贴',
    line: '为这一本，敬你一杯茶。',
    subline: '《春日来信》· 示例作者',
    character: 'B',
    asset: 'assets/bookmarks/finish-07.jpg',
  ),
  BookmarkCard(
    id: 'F-08',
    group: BookmarkCardGroup.finish,
    title: '灯下便签',
    line: '从第一页到最后一页，都是你的脚印。',
    subline: '《春日来信》· 示例作者',
    character: 'A',
    asset: 'assets/bookmarks/finish-08.jpg',
  ),
  BookmarkCard(
    id: 'F-09',
    group: BookmarkCardGroup.finish,
    title: '撒花',
    line: '完结撒花，羊给你鼓掌。',
    subline: '《春日来信》· 示例作者',
    character: 'C',
    asset: 'assets/bookmarks/finish-09.jpg',
  ),
  BookmarkCard(
    id: 'F-10',
    group: BookmarkCardGroup.finish,
    title: '杯垫',
    line: '合上书，故事还在心里亮着。',
    subline: '《春日来信》',
    character: 'C',
    asset: 'assets/bookmarks/finish-10.jpg',
  ),
  BookmarkCard(
    id: 'W-01',
    group: BookmarkCardGroup.company,
    title: '并肩',
    line: '这一页，有人陪你一起看。',
    subline: '夜里有伴',
    character: 'A+B',
    asset: 'assets/bookmarks/warm-01.jpg',
  ),
  BookmarkCard(
    id: 'W-02',
    group: BookmarkCardGroup.company,
    title: '热牛奶',
    line: '夜深了，先喝口热的。',
    subline: '给你留了一杯',
    character: 'C',
    asset: 'assets/bookmarks/warm-02.jpg',
  ),
  BookmarkCard(
    id: 'W-03',
    group: BookmarkCardGroup.company,
    title: '猫',
    line: '有猫，有书，就不算一个人。',
    subline: '猫已经睡了',
    character: 'B',
    asset: 'assets/bookmarks/warm-03.jpg',
  ),
  BookmarkCard(
    id: 'W-04',
    group: BookmarkCardGroup.company,
    title: '留灯',
    line: '灯我留着，你什么时候回来都行。',
    subline: '门口那盏一直亮着',
    character: 'A',
    asset: 'assets/bookmarks/warm-04.jpg',
  ),
  BookmarkCard(
    id: 'W-05',
    group: BookmarkCardGroup.company,
    title: '庆祝',
    line: '读完这一本，我们一起庆祝。',
    subline: '三个人，一本书',
    character: 'A+B+C',
    asset: 'assets/bookmarks/warm-05.jpg',
  ),
  BookmarkCard(
    id: 'W-06',
    group: BookmarkCardGroup.company,
    title: '靠肩',
    line: '靠着念书，比一个人念更暖。',
    subline: '茶还冒着热气',
    character: 'B+C',
    asset: 'assets/bookmarks/warm-06.jpg',
  ),
];

List<BookmarkCard> bookmarkCardsOf(BookmarkCardGroup group) =>
    bookmarkCards.where((card) => card.group == group).toList();
