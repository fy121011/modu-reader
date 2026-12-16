import 'release_notices.dart';

class ReleaseSection {
  const ReleaseSection(this.title, this.items);
  final String title;
  final List<String> items;
}

const releaseFreeNotice = '**本项目完全免费，请勿购买所谓付费版、激活码或解锁服务。**';
const releaseProjectNotice =
    '墨读由「阅读」（Legado）与「轻小说文库」融合而来，作者：阜羊、九弦。它是第三方阅读客户端，不运营在线书库、不自行发布小说资源。在线内容来自你启用的书源，本地书籍由你自行导入，安装包不附带小说文件或书源。';
const releaseRightsNotice =
    '小说、封面和插图归各自权利人所有。请仅使用有权访问的内容，遵守来源网站规则，不得绕过访问限制、破解 DRM，或未经许可传播、出售内容。';
const releaseMaintenanceNotice =
    '后续版本通过当前仓库的 GitHub Release 发布，可在「关于墨读」中检查更新。';
const _shelfSelection = '书架、发现、本地与阅读器沿用原有 Flutter 界面与动效，保持一致的视觉与交互。';
const _discoveryShelf =
    '发现页恢复立体书架：榜单前三本以上方档案架呈现，可左右翻阅；下方「更多书籍」保留完整榜单，支持列表或宫格两种排布。';
const _bookOverrides = '书籍详情可直接修改书名、作者、简介、备注、自定义标签与正文地址，并可置顶与标记已读。';
const _readerConversion = '阅读设置支持简繁显示与标点挤压，正文、章名和目录同步生效。';
const _readerEffects = '正文可加阴影与下划线，标题字号支持跟随正文或固定磅值，夜间可对插图降亮度或反色。';
const _headerFooter = '页眉页脚六个槽位可自定义，替换净化按 Legado 正则语义执行。';
const _listening = '听书支持对白单独指定音色，阅读页出现迷你控制条，支持自动预下载与电子墨水模式。';
const _sources = '内置 27 个经过联网校验的 Legado 文字书源，可直接搜索、换源、看目录与正文；仍可在「我的 - 书源」里导入、从链接导入、从剪贴板导入或导出你自己的书源 JSON。';
const _autoPrune = '书源搜索会自动记录每个来源的连续失败次数，整轮搜索跑完后达到阈值的失效书源自动移除并提示；开关与阈值在「我的 - 书源 - 书源操作 - 失效书源自动清理」里，默认开启、连续失败 3 次。';
const _sourceImport = '书源与订阅源都支持从链接导入、从剪贴板读取，兼容阅读的 yuedu:// 分享链接；下载失败时会自动更换 UA 与超时重试。';
const _fasterSearch = '搜索按书源真实响应时间排期并并发发起，首屏结果明显更快；订阅源抓取补上了浏览器 UA 与重定向跟随。';
const _codeAudit = '全量代码审查修复：换源搜索不再误判书源失效、并发上限按书源数正确生效、正文脚本内容不再混入图片、GBK 编码的订阅源可以正常解析、阅读偏好与备份恢复遇到脏数据不再整份失效。';
const _engineHardening =
    '书源引擎加固：规则脚本死循环会在超时后自动中止，不再卡住整轮搜索；网页登录用的 WebView 在超时或渲染进程崩溃后会彻底释放；解密字体、远端 JS 规则与规则缓存都设了上限，长时间阅读不再持续吃内存。';
const _webBrowser =
    '新增应用内网页浏览器：订阅页右上角菜单可以「在应用内浏览订阅页面」「在系统浏览器打开订阅页面」，文章也默认在应用内打开；网页里的脚本、视频、登录与跳转都能正常走，只拦 intent:// 这类外部 scheme。';
const _singleUrl =
    '网页型订阅源（Legado 的 singleUrl）现在能真正打开了：这类源没有文章规则，只有一个整页，以前会被当成 RSS 解析而报「加载失败」，现在直接按单页呈现并可用内置浏览器阅读。';
const _errorDetail = '订阅源加载失败时会带上具体原因（HTTP 状态、解析报错或网络异常摘要），不再是笼统的「请检查网络后重试」。';
const _recall =
    '阅读时选中任意词句，工具条新增「前文回溯」：软件会从你读到的位置往前逐章检索这个词句，弹出窗口列出所有更早的出现位置并显示上下文，只看前文、绝不显示后文，避免剧透；点任意一条直接跳回原处。默认只查已缓存章节，可随时点「联网检索未缓存的章节」。整句在前面没有原样重复时，可一键改用句内片段重查。';
const _perfConcurrency =
    '低性能档（省电 / 电子墨水）下，书源搜索的并发上限从固定 24 降到 8，发热与掉帧明显缓解；'
    '默认档仍为 24，搜索行为与上一版完全一致。';
const _testHarness =
    '新增单元测试基建：章节标题解析与预下载章序两个纯函数模块共 30 个用例，'
    '覆盖空输入、越界、重复标题等边界；产品代码零改动。';
const _docsAndChangelog =
    '补齐工程文档：内置书源「逻辑源 + 镜像列表」数据草案（27 条入口归并为 18 个逻辑源）、'
    '离线缓存配额与回溯索引两份设计方案（均未实装）、两个巨型文件的拆分盘点，'
    '以及 CHANGELOG 缺失的 1.0.x 说明。';
const _cacheQuota =
    '离线缓存新增总量上限与自动淘汰：默认 512 MB，低性能档 256 MB，超过就按「最久未写」'
    '整本清理。书架收藏与有阅读记录的书永不自动清理；受保护内容本身超限时改为停写新缓存，'
    '不会删掉你正在读的书。';
const _recallIndex =
    '前文回溯新增章节候选索引：缓存正文时顺手记下每章的词句指纹，查询时直接跳过'
    '必然不含该词句的章节，读得越深省得越多。索引只缩小范围，命中仍由原文判定，'
    '所以结果与以前完全一致；老缓存章节照旧全扫，不会漏。';
const _artCleanup =
    '清理了 16 个已无任何界面、脚本与小组件引用的历史插画素材（约 22 MB）。这些素材'
    '本来就不进安装包，删掉不影响 App 体积与显示，只是让每次 clone / fork 少背 22 MB；'
    '当前在用的那一套插画完全不动。';
const _wenku8Site =
    '发现页「晋江」之后新增「轻小说文库」官方站点，榜单、搜索、书籍详情、目录与正文全部打通。'
    '首页四个板块（今日热榜、最近更新、新书风云榜、每周书单）以及搜索、详情、目录、正文'
    '无需登录即可直接阅读。';
const _wenku8Ranking =
    '文库共 16 个榜单，其中 12 个需要登录才能查看。可在发现页「轻小说文库」Tab 内用文库账号密码登录，'
    '登录状态会被记住；未登录时该 Tab 会明确提示「需要登录轻小说文库」并给出登录入口，'
    '不会一直停在加载骨架屏。';
const _wenku8Stability =
    '文库通道只走网页接口，并去掉了会触发站点拒绝的编码参数；正文优先取带插图的桌面版页面，'
    '取不到时回退到手机版。';
const _wenku8OwnSearch =
    '发现页「轻小说文库」Tab 内新增独立的文库搜索框：只查文库站内（先按书名，无结果再按作者），'
    '与书源搜索分开，搜索结果点开直接走文库直读。';
const _searchConcurrency =
    '书源搜索提速：并发上限默认从 24 提到 48（原生线程池同步放宽），单源搜索超时从 15 秒缩到 8 秒，'
    '卡死的书源不再占着名额等满超时，1000 个书源整轮搜索约快一倍。'
    '提高并发不改变结果集；超时缩短后，单次响应超过 8 秒的书源这一轮会被跳过，下一轮自动排到最后重试。'
    '并发档位可在「我的 - 书源 - 书源操作 - 搜索并发」里选 24 / 48 / 96。';
const _bookExport =
    '书籍详情页右上角菜单新增「导出整书」（在线且已有目录的书可见）：可选 EPUB 或 TXT，'
    '章节范围自选（起始章 / 结束章），未缓存的章节会先联网补抓再导出；导出过程显示进度，可随时取消。';
const _bookExportContent =
    '导出内容可按需开关：插图（EPUB 嵌图，TXT 只写「[插图]」占位）、封面、文件开头的目录，'
    '以及把这本书在所选章节里的书签、划线与摘录附在文件末尾。';
const _bookExportDestination =
    '导出有两个落点：「保存到文件」走系统文件选择器，自己挑位置；'
    '「加入本地书库」直接写进本地书籍，回书架就能打开。';
const _bookmarkCards =
    '新增书签卡，共 24 款，分「深夜」8 款、「读完」10 款、「陪伴」6 款。'
    '深夜款每晚最多一张，开始时间可在 18–23 点间调（默认 23 点，到次日凌晨 5 点前都算同一晚）；'
    '读完款在读完一本书时抽取，与现有「读完留念」随机二选一；'
    '陪伴款在每天首次打开 App 或连续阅读满 60 分钟时抽取，每天最多一张。';
const _bookmarkCollection =
    '抽卡优先补齐图鉴里还没点亮的款式，抽完一轮后回到随机；落款每次随机「阜羊」或「肥羊」。'
    '可自写一句文案（最多 30 字）替换主文案，款式自带文案保留。';
const _bookmarkSettings =
    '书签卡可保存成图片或分享；「我的 - 设置 - 书签」里可总开关、分组开关、调深夜时间、写自写文案，'
    '并查看款式图鉴（抽到的点亮，没抽到的留白）。书签数据随备份一起保存与恢复。';
const _videoPlayback =
    '阅读器支持视频章节：正文里只有一条视频直链（m3u8 / mp4 / webm 等）时，章节页直接变成播放器，'
    '支持播放/暂停、进度拖动、静音、上一章下一章；播放失败会给出原因，并可一键用外部播放器打开。';
const _videoSources =
    '书源分类改为只按 bookSourceType 判断：4 是视频源，2 是漫画源，1/3 是小说源；'
    '未填类型时统一按小说处理，不再按书源名称或正文猜类型。之前「番茄」等书源被误判为视频源并置顶的问题一并修复。';
const _sourceHealthNow =
    '书源健康统计改为每个源跑完就地记账（成功、失败、耗时、是否超时），不用等整轮搜索结束，'
    '中途停止也不会丢掉已跑完的结果；单源搜索超时从 8 秒缩到 5 秒。'
    '连续失败或连续超时达到阈值自动移除，平均耗时超过 4 秒且 0 命中的慢源同样按次数清理，'
    '「失效书源自动清理」面板会同时列出失败与慢源计数。';
const _sourceProbe =
    '「我的 - 书源 - 书源操作」里的校验入口改为「书源体检」：逐源发一次搜索探测（单源超时 3 秒），'
    '结果分成「失效 / 超时 / 慢源 / 正常」四组，支持一键删除问题源。';
const _mergeIncremental =
    '搜索结果的去重合并改为增量处理：每完成一个书源只合并它新增的结果，不再把全部结果重新排一遍；'
    '刷新节流只控制通知频率，不重复计算，首屏和收尾都更轻快。';
const _countUnified =
    '搜索进度里的「已找到」与结果标题改为同一口径（去重后的总数），超过保留上限时提示'
    '「搜索结果较多，已先保留最相关的前 1000 条」，不再出现进度说几千本、标题说 1000 个结果。';
const _release114Changes = [
  _videoPlayback,
  _videoSources,
  _sourceHealthNow,
  _sourceProbe,
  _mergeIncremental,
  _countUnified,
];
const _release113Changes = [
  _bookExport,
  _bookExportContent,
  _bookExportDestination,
  _bookmarkCards,
  _bookmarkCollection,
  _bookmarkSettings,
];
const _release112Changes = [
  _wenku8Site,
  _wenku8Ranking,
  _wenku8OwnSearch,
  _wenku8Stability,
  _searchConcurrency,
];
const _release111Changes = [
  _cacheQuota,
  _recallIndex,
  _artCleanup,
];

const _maintenanceChanges = [
  _perfConcurrency,
  _testHarness,
  _docsAndChangelog,
];

const _changes = [
  _recall,
  _discoveryShelf,
  _webBrowser,
  _singleUrl,
  _errorDetail,
  _engineHardening,
  _codeAudit,
  _autoPrune,
  _sourceImport,
  _fasterSearch,
  _sources,
  _shelfSelection,
  _bookOverrides,
  _readerConversion,
  _readerEffects,
  _headerFooter,
  _listening,
];
const _androidInstall =
    '**Android**：本构建包含 arm64-v8a、armeabi-v7a 与 x86_64 三种 ABI，包名为 legado.wenku。';
const _iosInstall = '**iOS**：本次发布未提供 IPA。';
const _harmonyInstall = '**HarmonyOS**：本次发布未提供 HAP。';
const _backup = '升级、整理存储或同步前，请先备份重要书籍和阅读记录。';
const publicReleaseNotes =
    '''
### 免费使用

$releaseFreeNotice

$releaseProjectNotice

$releaseRightsNotice

### 支持范围

**$currentReleaseSourcePolicy**

### 本次更新（1.1.4）

- $_videoPlayback
- $_videoSources
- $_sourceHealthNow
- $_sourceProbe
- $_mergeIncremental
- $_countUnified

### 上一版（1.1.3）

- $_bookExport
- $_bookExportContent
- $_bookExportDestination
- $_bookmarkCards
- $_bookmarkCollection
- $_bookmarkSettings

### 更早（1.1.2）

- $_wenku8Site
- $_wenku8Ranking
- $_wenku8OwnSearch
- $_wenku8Stability
- $_searchConcurrency

### 更早（1.1.1）

- $_cacheQuota
- $_recallIndex
- $_artCleanup

### 功能一览（沿用 1.0.8）

- $_shelfSelection
- $_bookOverrides
- $_readerConversion
- $_readerEffects
- $_headerFooter
- $_listening

### 后续维护

$releaseMaintenanceNotice

### 安装说明

- $_androidInstall
- $_iosInstall
- $_harmonyInstall

$_backup
''';
const currentReleaseNotes = publicReleaseNotes;
const currentReleaseSummary = [
  releaseFreeNotice,
  currentReleaseSourcePolicy,
  ..._release114Changes,
  ..._release113Changes,
  ..._release112Changes,
  ..._release111Changes,
  ..._maintenanceChanges,
  ..._changes,
  releaseMaintenanceNotice,
];
const currentReleaseSections = [
  ReleaseSection('1.1.4 本次更新', [
    ..._release114Changes,
    releaseMaintenanceNotice,
    _androidInstall,
    _iosInstall,
    _harmonyInstall,
    _backup,
  ]),
  ReleaseSection('1.1.3 上一版', [
    ..._release113Changes,
    releaseMaintenanceNotice,
    _androidInstall,
    _iosInstall,
    _harmonyInstall,
    _backup,
  ]),
  ReleaseSection('1.1.2 更早', [
    ..._release112Changes,
    releaseMaintenanceNotice,
    _androidInstall,
    _iosInstall,
    _harmonyInstall,
    _backup,
  ]),
  ReleaseSection('1.1.1 更早', [
    ..._release111Changes,
    releaseMaintenanceNotice,
    _androidInstall,
    _iosInstall,
    _harmonyInstall,
    _backup,
  ]),
  ReleaseSection('1.1.0 维护更新', [..._maintenanceChanges]),
  ReleaseSection('1.0.8 功能（本版沿用）', [..._changes]),
];
