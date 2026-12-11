/// 书签卡片：展示与导出成图片。
library;

import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import 'app_interactions.dart';
import 'app_ui.dart';
import 'bookmark_cards.dart';
import 'local_platform.dart';
import 'reading_bookmarks.dart';

/// 一张书签卡：插画铺底，文案压在下方，落款在右下角。
class BookmarkCardView extends StatelessWidget {
  const BookmarkCardView({
    super.key,
    required this.card,
    required this.signature,
    this.customLine = '',
    this.width = 300,
  });

  final BookmarkCard card;
  final String signature;
  final String customLine;
  final double width;

  @override
  Widget build(BuildContext context) {
    final line = customLine.trim().isEmpty ? card.line : customLine.trim();
    return SizedBox(
      width: width,
      child: AspectRatio(
        aspectRatio: 3 / 4,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(14),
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
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0x00000000), Color(0x99000000)],
                    stops: [0.45, 1],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      card.group.label,
                      style: const TextStyle(
                        fontSize: 11,
                        letterSpacing: 2,
                        color: Color(0xCCFFFFFF),
                      ),
                    ),
                    const Spacer(),
                    Text(
                      line,
                      style: const TextStyle(
                        fontSize: 19,
                        height: 1.45,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFFFFFFFF),
                      ),
                    ),
                    if (card.subline.trim().isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(
                        card.subline,
                        style: const TextStyle(
                          fontSize: 13,
                          height: 1.5,
                          color: Color(0xE6FFFFFF),
                        ),
                      ),
                    ],
                    const SizedBox(height: 14),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFB03A2E),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            signature,
                            style: const TextStyle(
                              fontSize: 12,
                              color: Color(0xFFFFFFFF),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 把当前渲染好的卡片截成 PNG。
Future<Uint8List?> captureBookmarkCard(GlobalKey key) async {
  final boundary =
      key.currentContext?.findRenderObject() as RenderRepaintBoundary?;
  if (boundary == null) return null;
  final image = await boundary.toImage(pixelRatio: 3);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  return data?.buffer.asUint8List();
}

/// 展示一张抽到的书签，可保存到相册或分享。
Future<void> showBookmarkCardSheet(
  BuildContext context, {
  required EarnedBookmarkCard earned,
  required String customLine,
  bool reduceMotion = false,
}) {
  final card = earned.card;
  if (card == null) return Future.value();
  final key = GlobalKey();
  return showJellySheet<void>(
    context: context,
    reduceMotion: reduceMotion || MediaQuery.disableAnimationsOf(context),
    heightFactor: .78,
    builder: (sheet) => Padding(
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
      child: Column(
        children: [
          Expanded(
            child: Center(
              child: RepaintBoundary(
                key: key,
                child: BookmarkCardView(
                  card: card,
                  signature: earned.signature,
                  customLine: customLine,
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            '墨读 · ${card.id}',
            style: TextStyle(
              fontSize: 12,
              color: Theme.of(sheet).colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: GlassTextButton(
                  key: const ValueKey('bookmark-card-save'),
                  onPressed: () async {
                    final bytes = await captureBookmarkCard(key);
                    if (bytes == null) return;
                    try {
                      await LocalPlatform.saveImageToGallery(
                        bytes,
                        '墨读书签-${card.id}.png',
                      );
                      if (sheet.mounted) {
                        showNovelFeedback(sheet, '书签已保存到相册');
                      }
                    } catch (_) {
                      if (sheet.mounted) {
                        showNovelFeedback(sheet, '书签没能保存，请重试');
                      }
                    }
                  },
                  child: const AppText('保存成图片'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: GlassTextButton(
                  key: const ValueKey('bookmark-card-share'),
                  onPressed: () async {
                    final bytes = await captureBookmarkCard(key);
                    if (bytes == null) return;
                    try {
                      await LocalPlatform.shareImage(
                        bytes,
                        '墨读书签-${card.id}.png',
                      );
                    } catch (_) {
                      if (sheet.mounted) {
                        showNovelFeedback(sheet, '书签没能分享，请重试');
                      }
                    }
                  },
                  child: const AppText('分享'),
                ),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}
