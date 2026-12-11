/// 书签设置与款式图鉴。
library;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import 'app_interactions.dart';
import 'app_ui.dart';
import 'bookmark_cards.dart';
import 'feature_pages.dart';
import 'reading_bookmarks.dart';

class ReadingBookmarksSettingsPage extends StatefulWidget {
  const ReadingBookmarksSettingsPage({
    super.key,
    required this.store,
    this.reduceMotion = false,
  });

  final ReadingBookmarkStore store;
  final bool reduceMotion;

  @override
  State<ReadingBookmarksSettingsPage> createState() =>
      _ReadingBookmarksSettingsPageState();
}

class _ReadingBookmarksSettingsPageState
    extends State<ReadingBookmarksSettingsPage> {
  late final TextEditingController _custom = TextEditingController(
    text: widget.store.preferences.customLine,
  );

  @override
  void dispose() {
    _custom.dispose();
    super.dispose();
  }

  Future<void> _save(ReadingBookmarkPreferences value) async {
    try {
      await widget.store.setPreferences(value);
    } catch (_) {
      if (mounted) showNovelFeedback(context, '设置未能保存，请重试');
    }
  }

  @override
  Widget build(BuildContext context) {
    final prefs = widget.store.preferences;
    return ArchiveFeaturePage(
      title: '书签',
      code: 'READING / BOOKMARKS',
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 700),
          child: ListView(
            padding: featurePadding(context),
            children: [
              ContentPanel(
                child: _option(
                  context,
                  title: '书签卡',
                  subtitle: '在深夜、读完和陪伴时刻送上一张书签',
                  switchKey: 'reading-bookmarks-enabled',
                  value: prefs.enabled,
                  onChanged: (value) =>
                      _save(prefs.copyWith(enabled: value)),
                ),
              ),
              const SizedBox(height: 28),
              const ArchiveSection(title: '触发', code: 'BOOKMARKS / TRIGGERS'),
              const SizedBox(height: 14),
              ContentPanel(
                child: Column(
                  children: [
                    _option(
                      context,
                      title: '深夜',
                      subtitle: '每晚最多一张，默认 23 点后到凌晨 5 点前',
                      switchKey: 'reading-bookmarks-night',
                      value: prefs.night,
                      onChanged: prefs.enabled
                          ? (value) => _save(prefs.copyWith(night: value))
                          : null,
                    ),
                    const Divider(height: 28),
                    _option(
                      context,
                      title: '读完',
                      subtitle: '读完一本书时抽一张，与「读完留念」随机二选一',
                      switchKey: 'reading-bookmarks-finish',
                      value: prefs.finish,
                      onChanged: prefs.enabled
                          ? (value) => _save(prefs.copyWith(finish: value))
                          : null,
                    ),
                    const Divider(height: 28),
                    _option(
                      context,
                      title: '陪伴',
                      subtitle: '每天首次打开 App 或连续阅读满 60 分钟时抽一张，每天最多一次',
                      switchKey: 'reading-bookmarks-company',
                      value: prefs.company,
                      onChanged: prefs.enabled
                          ? (value) => _save(prefs.copyWith(company: value))
                          : null,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 28),
              const ArchiveSection(title: '深夜时间', code: 'BOOKMARKS / NIGHT'),
              const SizedBox(height: 14),
              ContentPanel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AppText(
                      '从 ${prefs.nightHour} 点开始算深夜',
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 10),
                    CupertinoSlider(
                      key: const ValueKey('reading-bookmarks-night-hour'),
                      value: prefs.nightHour.toDouble(),
                      min: 18,
                      max: 23,
                      divisions: 5,
                      onChanged: prefs.enabled && prefs.night
                          ? (value) =>
                                _save(prefs.copyWith(nightHour: value.round()))
                          : null,
                    ),
                    AppText(
                      '凌晨 5 点前都算同一晚，每晚只抽一张。',
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.45,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 28),
              const ArchiveSection(title: '自写文案', code: 'BOOKMARKS / LINE'),
              const SizedBox(height: 14),
              ContentPanel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextField(
                      key: const ValueKey('reading-bookmarks-custom-line'),
                      controller: _custom,
                      maxLength: 30,
                      decoration: const InputDecoration(
                        hintText: '留空则用款式自带的主文案',
                      ),
                    ),
                    const SizedBox(height: 8),
                    GlassTextButton(
                      key: const ValueKey('reading-bookmarks-custom-save'),
                      onPressed: () =>
                          _save(prefs.copyWith(customLine: _custom.text.trim())),
                      child: const AppText('保存文案'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 28),
              FeatureEntry(
                key: const ValueKey('reading-bookmarks-gallery'),
                title: '款式图鉴',
                subtitle:
                    '已点亮 ${widget.store.collected.length} / ${bookmarkCards.length} 款',
                icon: CupertinoIcons.square_grid_2x2,
                onTap: () => pushNovelPage<void>(
                  context,
                  ReadingBookmarkGalleryPage(store: widget.store),
                  reduceMotion: widget.reduceMotion,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _option(
    BuildContext context, {
    required String title,
    required String subtitle,
    required String switchKey,
    required bool value,
    required ValueChanged<bool>? onChanged,
  }) => Row(
    children: [
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AppText(
              title,
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            AppText(
              subtitle,
              style: TextStyle(
                fontSize: 13,
                height: 1.45,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
      const SizedBox(width: 12),
      Semantics(
        label: title,
        child: AppControls.toggle(
          context,
          key: ValueKey(switchKey),
          value: value,
          onChanged: onChanged,
        ),
      ),
    ],
  );
}

/// 24 款书签的收集册：抽到过的点亮，没抽到的只留剪影。
class ReadingBookmarkGalleryPage extends StatelessWidget {
  const ReadingBookmarkGalleryPage({super.key, required this.store});

  final ReadingBookmarkStore store;

  @override
  Widget build(BuildContext context) => ArchiveFeaturePage(
    title: '款式图鉴',
    code: 'BOOKMARKS / GALLERY',
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 700),
        child: ListenableBuilder(
          listenable: store,
          builder: (context, _) {
            final collected = store.collected;
            return ListView(
              padding: featurePadding(context),
              children: [
                for (final group in BookmarkCardGroup.values) ...[
                  ArchiveSection(
                    title: group.label,
                    code: 'BOOKMARKS / ${group.name.toUpperCase()}',
                    subtitle:
                        '已点亮 ${bookmarkCardsOf(group).where((card) => collected.contains(card.id)).length} / ${bookmarkCardsOf(group).length}',
                  ),
                  const SizedBox(height: 14),
                  GridView.count(
                    crossAxisCount: 2,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    mainAxisSpacing: 14,
                    crossAxisSpacing: 14,
                    childAspectRatio: 3 / 4.4,
                    children: [
                      for (final card in bookmarkCardsOf(group))
                        _GalleryTile(
                          card: card,
                          lit: collected.contains(card.id),
                        ),
                    ],
                  ),
                  const SizedBox(height: 28),
                ],
              ],
            );
          },
        ),
      ),
    ),
  );
}

class _GalleryTile extends StatelessWidget {
  const _GalleryTile({required this.card, required this.lit});

  final BookmarkCard card;
  final bool lit;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: Stack(
            fit: StackFit.expand,
            children: [
              Image.asset(
                card.asset,
                fit: BoxFit.cover,
                errorBuilder: (context, error, stack) => ColoredBox(
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                ),
              ),
              if (!lit)
                const ColoredBox(color: Color(0xE6000000)),
              if (!lit)
                const Center(
                  child: Icon(
                    CupertinoIcons.lock,
                    color: Color(0x99FFFFFF),
                    size: 26,
                  ),
                ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 6),
      AppText(
        '${card.id} · ${lit ? card.title : "还没抽到"}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 12),
      ),
    ],
  );
}
