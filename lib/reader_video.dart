import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:video_player/video_player.dart';

import 'app_language.dart';

/// 视频书源章节的播放区替换正文排版。视频源的 chapterContent 通常就是一条
/// m3u8/mp4 直链，这里用 video_player 播放并提供进度、暂停与上下章入口。
class ReaderVideoStage extends StatefulWidget {
  const ReaderVideoStage({
    super.key,
    required this.url,
    required this.title,
    required this.background,
    required this.foreground,
    this.bookTitle,
    this.onPrevious,
    this.onNext,
  });

  final String url;
  final String title;
  final String? bookTitle;
  final Color background;
  final Color foreground;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;

  @override
  State<ReaderVideoStage> createState() => _ReaderVideoStageState();
}

class _ReaderVideoStageState extends State<ReaderVideoStage>
    with WidgetsBindingObserver {
  VideoPlayerController? _controller;
  Object? _error;
  var _loading = true;
  var _muted = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_open());
  }

  @override
  void didUpdateWidget(covariant ReaderVideoStage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url) {
      unawaited(_open());
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    if (state == AppLifecycleState.resumed) {
      return;
    }
    if (controller.value.isPlaying) unawaited(controller.pause());
  }

  Future<void> _open() async {
    final previous = _controller;
    _controller = null;
    if (previous != null) {
      previous.removeListener(_onValue);
      unawaited(previous.dispose());
    }
    if (mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    final controller = VideoPlayerController.networkUrl(
      Uri.parse(widget.url),
      videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
    );
    _controller = controller;
    controller.addListener(_onValue);
    try {
      await controller.initialize();
      if (!mounted || !identical(controller, _controller)) return;
      setState(() => _loading = false);
      await controller.play();
    } on Object catch (error) {
      if (!mounted || !identical(controller, _controller)) return;
      setState(() {
        _loading = false;
        _error = error;
      });
    }
  }

  void _onValue() {
    final controller = _controller;
    if (!mounted || controller == null) return;
    final value = controller.value;
    if (value.hasError && _error == null) {
      setState(() => _error = value.errorDescription ?? '播放失败');
    }
  }

  Future<void> _togglePlay() async {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    if (controller.value.isPlaying) {
      await controller.pause();
    } else {
      await controller.play();
    }
  }

  Future<void> _openExternal() async {
    try {
      await launchUrl(
        Uri.parse(widget.url),
        mode: LaunchMode.externalApplication,
      );
    } on Object catch (error) {
      if (!mounted) return;
      setState(() => _error = error);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    final controller = _controller;
    _controller = null;
    if (controller != null) {
      controller.removeListener(_onValue);
      unawaited(controller.dispose());
    }
    super.dispose();
  }

  String _formatDuration(Duration value) {
    final hours = value.inHours;
    final minutes = value.inMinutes.remainder(60);
    final seconds = value.inSeconds.remainder(60);
    String two(int number) => number.toString().padLeft(2, '0');
    return hours > 0
        ? '$hours:${two(minutes)}:${two(seconds)}'
        : '${two(minutes)}:${two(seconds)}';
  }

  Widget _header(BuildContext context) {
    final style = Theme.of(context).textTheme.bodyMedium?.copyWith(
      color: widget.foreground.withAlpha(200),
      fontSize: 13,
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (widget.bookTitle case final book?)
            AppText(
              book,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: style,
            ),
          const SizedBox(height: 2),
          AppText(
            widget.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
              color: widget.foreground,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  Widget _message(BuildContext context, String message, {Widget? action}) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppText(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(color: widget.foreground, fontSize: 14, height: 1.6),
            ),
            if (action != null) ...[const SizedBox(height: 16), action],
          ],
        ),
      ),
    );
  }

  Widget _playerArea(BuildContext context) {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) {
      if (_error != null) {
        return _message(
          context,
          '无法播放该视频：$_error',
          action: Wrap(
            spacing: 8,
            alignment: WrapAlignment.center,
            children: [
              TextButton(
                onPressed: _open,
                child: AppText('重试', style: TextStyle(color: widget.foreground)),
              ),
              TextButton(
                onPressed: _openExternal,
                child: AppText(
                  '用外部播放器打开',
                  style: TextStyle(color: widget.foreground),
                ),
              ),
            ],
          ),
        );
      }
      return _message(
        context,
        _loading ? '正在加载视频…' : '视频尚未准备好',
        action: _loading
            ? SizedBox(
                width: 26,
                height: 26,
                child: CircularProgressIndicator(
                  strokeWidth: 2.4,
                  color: widget.foreground,
                ),
              )
            : null,
      );
    }
    return ValueListenableBuilder<VideoPlayerValue>(
      valueListenable: controller,
      builder: (context, value, child) {
        final aspect = value.aspectRatio > 0 ? value.aspectRatio : 16 / 9;
        final position = value.position;
        final duration = value.duration;
        final playing = value.isPlaying;
        return Column(
          children: [
            Expanded(
              child: Center(
                child: AspectRatio(
                  aspectRatio: aspect,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      VideoPlayer(controller),
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: _togglePlay,
                        child: AnimatedOpacity(
                          opacity: playing ? 0 : 1,
                          duration: const Duration(milliseconds: 180),
                          child: Container(
                            color: Colors.black38,
                            alignment: Alignment.center,
                            child: Icon(
                              Icons.play_arrow_rounded,
                              size: 64,
                              color: Colors.white.withAlpha(230),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
              child: Row(
                children: [
                  IconButton(
                    onPressed: _togglePlay,
                    color: widget.foreground,
                    tooltip: playing ? '暂停' : '播放',
                    icon: Icon(
                      playing
                          ? Icons.pause_rounded
                          : Icons.play_arrow_rounded,
                    ),
                  ),
                  Expanded(
                    child: VideoProgressIndicator(
                      controller,
                      allowScrubbing: true,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      colors: VideoProgressColors(
                        playedColor: widget.foreground,
                        bufferedColor: widget.foreground.withAlpha(70),
                        backgroundColor: widget.foreground.withAlpha(30),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  AppText(
                    '${_formatDuration(position)} / ${_formatDuration(duration)}',
                    style: TextStyle(
                      color: widget.foreground.withAlpha(200),
                      fontSize: 12,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  IconButton(
                    onPressed: () {
                      _muted = !_muted;
                      unawaited(controller.setVolume(_muted ? 0 : 1));
                      setState(() {});
                    },
                    color: widget.foreground,
                    tooltip: _muted ? '取消静音' : '静音',
                    icon: Icon(
                      _muted
                          ? Icons.volume_off_rounded
                          : Icons.volume_up_rounded,
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      color: widget.background,
      child: SafeArea(
        child: Column(
          children: [
            _header(context),
            Expanded(child: _playerArea(context)),
            if (widget.onPrevious != null || widget.onNext != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                child: Row(
                  children: [
                    if (widget.onPrevious != null)
                      TextButton.icon(
                        onPressed: widget.onPrevious,
                        icon: Icon(
                          Icons.skip_previous_rounded,
                          color: widget.foreground,
                        ),
                        label: AppText(
                          '上一章',
                          style: TextStyle(color: widget.foreground),
                        ),
                      ),
                    const Spacer(),
                    if (widget.onNext != null)
                      TextButton.icon(
                        onPressed: widget.onNext,
                        iconAlignment: IconAlignment.end,
                        icon: Icon(
                          Icons.skip_next_rounded,
                          color: widget.foreground,
                        ),
                        label: AppText(
                          '下一章',
                          style: TextStyle(color: widget.foreground),
                        ),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
