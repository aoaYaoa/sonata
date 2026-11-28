import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/models/lyric_line.dart';
import '../../domain/models/song.dart';
import '../../domain/state/favorites_state.dart';
import '../../domain/state/queue_state.dart';
import '../../domain/state/settings_state.dart';
import '../../services/eq_service.dart';
import '../../services/image_headers.dart' show proxyImageUrl;
import '../../services/player_controller.dart';
import '../../services/sleep_timer_service.dart';
import '../playlist/add_to_playlist_sheet.dart';
import 'now_playing_artwork.dart';
import 'now_playing_sheets.dart';

const _muted = Color(0xFFC1BDCD);
const _pink = Color(0xFFFF407D);
const _white = Color(0xFFF9F7FF);
const _sideInset = 22.0;

enum _PlayerOption { quality, speed, timer, info }

class NowPlayingScreen extends ConsumerStatefulWidget {
  const NowPlayingScreen({super.key});

  @override
  ConsumerState<NowPlayingScreen> createState() => _NowPlayingScreenState();
}

class _NowPlayingScreenState extends ConsumerState<NowPlayingScreen> {
  final _pages = PageController();
  final _lyricsScroll = ScrollController();
  int _page = 0;
  DateTime? _lyricTouchAt;

  @override
  void initState() {
    super.initState();
    ref.listenManual(
      playerControllerProvider.select((state) => state.currentLyricIndex),
      (_, index) => _followLyric(index),
    );
    ref.listenManual(
      playerControllerProvider.select((state) => state.currentSong),
      (_, __) => _lyricTouchAt = null,
    );
  }

  @override
  void dispose() {
    _lyricsScroll.dispose();
    _pages.dispose();
    super.dispose();
  }

  double get _lyricHeight =>
      math.max(44, MediaQuery.textScalerOf(context).scale(18) * 1.6);

  void _followLyric(int index) {
    if (_page != 1 || index < 0) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _page != 1 || !_lyricsScroll.hasClients) return;
      final touchedAt = _lyricTouchAt;
      if (touchedAt != null &&
          DateTime.now().difference(touchedAt).inSeconds < 4) {
        return;
      }
      _lyricsScroll.animateTo(
        (index * _lyricHeight).clamp(
          0.0,
          _lyricsScroll.position.maxScrollExtent,
        ),
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOutCubic,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final song = ref.watch(
      playerControllerProvider.select((state) => state.currentSong),
    );
    final artworkUrl = ref.watch(
      playerControllerProvider.select((state) => state.artworkUrl),
    );
    final lyrics = ref.watch(
      playerControllerProvider.select((state) => state.lyrics),
    );
    final lyricIndex = ref.watch(
      playerControllerProvider.select((state) => state.currentLyricIndex),
    );
    final quality = ref.watch(
      playerControllerProvider.select((state) => state.actualQuality),
    );
    final isPreview = ref.watch(
      playerControllerProvider.select((state) => state.isPreview),
    );
    final favorite = ref.watch(
      favoritesStateProvider.select(
        (state) => state.favorites.any(
          (item) => item.id == song?.id && item.source == song?.source,
        ),
      ),
    );
    final lyric =
        lyricIndex >= 0 && lyricIndex < lyrics.length
            ? lyrics
                .skip(lyricIndex)
                .take(2)
                .map((line) => line.text)
                .join('\n')
            : null;
    final coverUrl =
        artworkUrl == null || artworkUrl.isEmpty ? song?.picUrl : artworkUrl;
    final cover =
        coverUrl == null || coverUrl.isEmpty ? null : proxyImageUrl(coverUrl);
    final shortcuts = _buildShortcuts(song);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: const Color(0xFF1A1928),
        body: Stack(
          fit: StackFit.expand,
          children: [
            NowPlayingBackdrop(coverUrl: cover),
            SafeArea(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 640),
                  child: Column(
                    children: [
                      _buildHeader(song),
                      Expanded(
                        child: LayoutBuilder(
                          builder: (context, constraints) {
                            final coverSize = constraints.maxWidth * .405;
                            final heroHeight = math.max(
                              coverSize,
                              MediaQuery.textScalerOf(context).scale(18) * 7 +
                                  18,
                            );
                            return SingleChildScrollView(
                              child: ConstrainedBox(
                                constraints: BoxConstraints(
                                  minHeight: constraints.maxHeight,
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    _sideInset,
                                    10,
                                    _sideInset,
                                    18,
                                  ),
                                  child: Column(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceEvenly,
                                    children: [
                                      SizedBox(
                                        height:
                                            _page == 0
                                                ? heroHeight
                                                : math.max(
                                                  heroHeight,
                                                  constraints.maxHeight * .56,
                                                ),
                                        child: PageView(
                                          controller: _pages,
                                          onPageChanged: (page) {
                                            setState(() => _page = page);
                                            if (page == 1) {
                                              _lyricTouchAt = null;
                                              _followLyric(lyricIndex);
                                            }
                                          },
                                          children: [
                                            Row(
                                              children: [
                                                SizedBox.square(
                                                  dimension: coverSize,
                                                  child: NowPlayingCover(
                                                    url: cover,
                                                    radius: 15,
                                                  ),
                                                ),
                                                SizedBox(
                                                  width:
                                                      constraints.maxWidth *
                                                      .06,
                                                ),
                                                Expanded(
                                                  child: _buildTrackDetails(
                                                    song,
                                                    lyric,
                                                    quality,
                                                    isPreview,
                                                    favorite,
                                                  ),
                                                ),
                                              ],
                                            ),
                                            _buildLyrics(lyrics, lyricIndex),
                                          ],
                                        ),
                                      ),
                                      Padding(
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 14,
                                        ),
                                        child: shortcuts,
                                      ),
                                      const Column(
                                        children: [
                                          _ProgressBar(),
                                          SizedBox(height: 6),
                                          _TransportControls(),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _goToPage(int page) {
    _pages.animateToPage(
      page,
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOutCubic,
    );
  }

  Widget _buildHeader(Song? song) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 94),
            child: Container(
              constraints: const BoxConstraints(maxWidth: 136),
              child: Row(
                children: [
                  for (final (index, label) in ['播放', '歌词'].indexed)
                    Expanded(
                      child: Semantics(
                        selected: _page == index,
                        child: TextButton(
                          onPressed: () => _goToPage(index),
                          style: TextButton.styleFrom(
                            foregroundColor: _page == index ? _white : _muted,
                            padding: const EdgeInsets.symmetric(vertical: 6),
                            minimumSize: const Size(0, 32),
                            textStyle: TextStyle(
                              fontSize: 14,
                              fontWeight:
                                  _page == index
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                            ),
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(label),
                              ),
                              const SizedBox(height: 4),
                              Container(
                                width: 24,
                                height: 2,
                                decoration: BoxDecoration(
                                  color:
                                      _page == index
                                          ? _white
                                          : Colors.transparent,
                                  borderRadius: BorderRadius.circular(2),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: IconButton(
              tooltip: '返回',
              icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 21),
              color: _white,
              onPressed: () => Navigator.of(context).maybePop(),
            ),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: '音量',
                  icon: const Icon(Icons.volume_up_outlined, size: 22),
                  color: _white,
                  onPressed:
                      () => showVolumeSheet(
                        context,
                        settings: ref.read(settingsStateProvider),
                        settingsNotifier: ref.read(
                          settingsStateProvider.notifier,
                        ),
                      ),
                ),
                PopupMenuButton<_PlayerOption>(
                  tooltip: '更多播放设置',
                  icon: const Icon(Icons.more_vert_rounded, color: _white),
                  onSelected: (option) => _openOption(option, song),
                  itemBuilder:
                      (_) => [
                        const PopupMenuItem(
                          value: _PlayerOption.quality,
                          child: Text('音质'),
                        ),
                        const PopupMenuItem(
                          value: _PlayerOption.speed,
                          child: Text('倍速'),
                        ),
                        const PopupMenuItem(
                          value: _PlayerOption.timer,
                          child: Text('睡眠定时'),
                        ),
                        if (song != null)
                          const PopupMenuItem(
                            value: _PlayerOption.info,
                            child: Text('歌曲信息'),
                          ),
                      ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _openOption(_PlayerOption option, Song? song) {
    final controller = ref.read(playerControllerProvider.notifier);
    final settings = ref.read(settingsStateProvider);
    final notifier = ref.read(settingsStateProvider.notifier);
    switch (option) {
      case _PlayerOption.quality:
        showQualityPicker(
          context,
          current: settings.playbackQuality,
          controller: controller,
          settingsNotifier: notifier,
        );
      case _PlayerOption.speed:
        showSpeedPicker(
          context,
          currentSpeed: settings.playbackSpeed,
          controller: controller,
          settingsNotifier: notifier,
        );
      case _PlayerOption.timer:
        final timer = ref.read(sleepTimerProvider.notifier);
        timer.onExpired = () => controller.fadeOutAndPause();
        showSleepTimerSheet(context, ref.read(sleepTimerProvider), timer);
      case _PlayerOption.info:
        showSongInfo(context, song);
    }
  }

  Widget _buildLyrics(List<LyricLine> lyrics, int lyricIndex) {
    if (lyrics.isEmpty) {
      return const Center(child: Text('暂无歌词', style: TextStyle(color: _muted)));
    }
    final rowHeight = _lyricHeight;
    return LayoutBuilder(
      builder:
          (context, constraints) => NotificationListener<ScrollNotification>(
            onNotification: (notification) {
              if (notification is ScrollUpdateNotification &&
                  notification.dragDetails != null) {
                _lyricTouchAt = DateTime.now();
              }
              return false;
            },
            child: ListView.builder(
              controller: _lyricsScroll,
              primary: false,
              itemCount: lyrics.length,
              itemExtent: rowHeight,
              padding: EdgeInsets.symmetric(
                horizontal: _sideInset,
                vertical: math.max(0, (constraints.maxHeight - rowHeight) / 2),
              ),
              itemBuilder: (context, index) {
                final line = lyrics[index];
                final active = index == lyricIndex;
                return TextButton(
                  onPressed: () {
                    _lyricTouchAt = null;
                    ref
                        .read(playerControllerProvider.notifier)
                        .seekTo(line.time);
                  },
                  style: TextButton.styleFrom(
                    foregroundColor: active ? _white : _muted,
                    textStyle: TextStyle(
                      fontSize: active ? 18 : 15,
                      fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                    ),
                  ),
                  child: Text(
                    line.text,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                );
              },
            ),
          ),
    );
  }

  Widget _buildTrackDetails(
    Song? song,
    String? lyric,
    String quality,
    bool isPreview,
    bool favorite,
  ) {
    final badge =
        quality.isEmpty
            ? '音质'
            : quality == 'flac'
            ? 'FLAC'
            : '${quality}K';
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                song?.name ?? '未在播放',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: _white,
                  fontSize: 21,
                  height: 1.2,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            IconButton(
              tooltip: favorite ? '取消收藏' : '收藏',
              color: favorite ? _pink : _muted,
              disabledColor: Colors.white38,
              iconSize: 23,
              onPressed:
                  song == null
                      ? null
                      : () {
                        HapticFeedback.lightImpact();
                        ref
                            .read(favoritesStateProvider.notifier)
                            .toggleFavorite(song);
                      },
              icon: Icon(
                favorite
                    ? Icons.favorite_rounded
                    : Icons.favorite_border_rounded,
              ),
            ),
          ],
        ),
        if (song != null) ...[
          Row(
            children: [
              Flexible(
                child: _buildQualityBadge(
                  song,
                  isPreview ? '$badge 试听' : badge,
                ),
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  song.artist,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: _muted, fontSize: 14),
                ),
              ),
            ],
          ),
          if (song.source != 'local')
            TextButton.icon(
              onPressed: () => showAddToPlaylistSheet(context, song: song),
              icon: const Icon(Icons.add_rounded, size: 15),
              label: const Text(
                '歌单',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              style: TextButton.styleFrom(
                foregroundColor: _muted,
                backgroundColor: Colors.white.withValues(alpha: .10),
                minimumSize: const Size(0, 28),
                tapTargetSize: MaterialTapTargetSize.padded,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                textStyle: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
        ],
        if (lyric != null && lyric.isNotEmpty)
          InkWell(
            onTap: () => _goToPage(1),
            child: Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Text(
                lyric,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: _muted,
                  fontSize: 12,
                  height: 1.43,
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildQualityBadge(Song song, String label) {
    return TextButton(
      onPressed: () => _openOption(_PlayerOption.quality, song),
      style: TextButton.styleFrom(
        foregroundColor: const Color(0xFFFFB16C),
        minimumSize: const Size(0, 32),
        padding: EdgeInsets.zero,
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border.all(color: const Color(0xAAFFB16C)),
          borderRadius: BorderRadius.circular(4),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700),
          ),
        ),
      ),
    );
  }

  Widget _buildShortcuts(Song? song) {
    final eqPreset = ref.watch(
      settingsStateProvider.select((state) => state.eqPreset),
    );
    final timer = ref.watch(sleepTimerProvider.select((state) => state.active));
    final repeatOne = ref.watch(
      queueStateProvider.select((state) => state.playMode == PlayMode.single),
    );
    return Row(
      children: [
        _Shortcut(
          icon: Icons.repeat_one_rounded,
          label: '单曲循环',
          active: repeatOne,
          onTap:
              () => ref
                  .read(queueStateProvider.notifier)
                  .setPlayMode(repeatOne ? PlayMode.list : PlayMode.single),
        ),
        _Shortcut(
          icon: Icons.speaker_outlined,
          label:
              eqPreset == 'flat'
                  ? '音效'
                  : (EqService.findById(eqPreset)?.label ?? '音效'),
          active: eqPreset != 'flat',
          onTap:
              () => showEqPicker(
                context,
                currentPreset: eqPreset,
                settingsNotifier: ref.read(settingsStateProvider.notifier),
              ),
        ),
        _Shortcut(
          icon: Icons.info_outline_rounded,
          label: '歌曲信息',
          onTap: song == null ? null : () => showSongInfo(context, song),
        ),
        _Shortcut(
          icon: Icons.copy_rounded,
          label: '复制歌名',
          onTap: song == null ? null : () => _copySong(song),
        ),
        _Shortcut(
          icon: Icons.bedtime_outlined,
          label: '定时',
          active: timer,
          onTap: () => _openOption(_PlayerOption.timer, song),
        ),
      ],
    );
  }

  Future<void> _copySong(Song song) async {
    await Clipboard.setData(
      ClipboardData(text: '${song.name} · ${song.artist}'),
    );
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('已复制歌曲信息')));
  }
}

class _ProgressBar extends ConsumerStatefulWidget {
  const _ProgressBar();

  @override
  ConsumerState<_ProgressBar> createState() => _ProgressBarState();
}

class _ProgressBarState extends ConsumerState<_ProgressBar> {
  double? _dragValue;

  String _format(Duration duration) {
    final minutes = duration.inMinutes.toString().padLeft(2, '0');
    final seconds = duration.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  @override
  Widget build(BuildContext context) {
    final position = ref.watch(
      playerControllerProvider.select((state) => state.position),
    );
    final duration =
        ref.watch(playerControllerProvider.select((state) => state.duration)) ??
        Duration.zero;
    ref.listen(playerControllerProvider.select((state) => state.currentSong), (
      _,
      __,
    ) {
      if (_dragValue != null) setState(() => _dragValue = null);
    });
    final total = duration.inMilliseconds;
    final dragging = _dragValue;
    final progress =
        total > 0 ? (position.inMilliseconds / total).clamp(0.0, 1.0) : 0.0;
    const timeStyle = TextStyle(
      color: _muted,
      fontSize: 11,
      fontFeatures: [FontFeature.tabularFigures()],
    );
    return Column(
      children: [
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            trackShape: const RoundedRectSliderTrackShape(),
            trackHeight: 2.5,
            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 4.5),
            overlayShape: const RoundSliderOverlayShape(overlayRadius: 15),
            activeTrackColor: _white,
            inactiveTrackColor: const Color(0x55C1BDCD),
            disabledInactiveTrackColor: const Color(0x55C1BDCD),
            thumbColor: _white,
            overlayColor: const Color(0x29FFFFFF),
          ),
          child: Slider(
            padding: const EdgeInsets.symmetric(vertical: 9),
            value: total > 0 ? (dragging ?? progress) : 0,
            semanticFormatterCallback:
                (value) =>
                    _format(Duration(milliseconds: (value * total).round())),
            onChanged:
                total <= 0
                    ? null
                    : (value) => setState(() => _dragValue = value),
            onChangeEnd:
                total <= 0
                    ? null
                    : (value) {
                      if (_dragValue == null) return;
                      ref
                          .read(playerControllerProvider.notifier)
                          .seekTo(
                            Duration(milliseconds: (value * total).round()),
                          );
                      setState(() => _dragValue = null);
                    },
          ),
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              _format(
                dragging == null
                    ? position
                    : Duration(milliseconds: (dragging * total).round()),
              ),
              style: timeStyle,
            ),
            Text(_format(duration), style: timeStyle),
          ],
        ),
      ],
    );
  }
}

class _TransportControls extends ConsumerWidget {
  const _TransportControls();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final queue = ref.watch(queueStateProvider);
    final player = ref.read(playerControllerProvider.notifier);
    final notifier = ref.read(queueStateProvider.notifier);
    final playing = ref.watch(
      playerControllerProvider.select((state) => state.isPlaying),
    );
    final hasSong = ref.watch(
      playerControllerProvider.select((state) => state.currentSong != null),
    );
    final shuffle = queue.playMode == PlayMode.random;
    final canSkip = queue.songs.isNotEmpty;

    void skip({required bool forward}) {
      HapticFeedback.selectionClick();
      final action = forward ? player.skipNext : player.skipPrevious;
      action(
        queue: queue.songs,
        currentIndex: queue.currentIndex,
        playMode: queue.playMode,
        quality: ref.read(settingsStateProvider).playbackQuality,
      );
    }

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        IconButton(
          tooltip: shuffle ? '关闭随机播放' : '随机播放',
          onPressed:
              () => notifier.setPlayMode(
                shuffle ? PlayMode.list : PlayMode.random,
              ),
          color: shuffle ? _pink : _muted,
          icon: const Icon(Icons.shuffle_rounded, size: 24),
        ),
        IconButton(
          tooltip: '上一首',
          onPressed: canSkip ? () => skip(forward: false) : null,
          color: _white,
          disabledColor: Colors.white38,
          icon: const Icon(Icons.skip_previous_rounded, size: 32),
        ),
        IconButton.outlined(
          tooltip: playing ? '暂停' : '播放音乐',
          onPressed:
              hasSong
                  ? () {
                    HapticFeedback.mediumImpact();
                    player.toggle();
                  }
                  : null,
          style: IconButton.styleFrom(
            fixedSize: const Size.square(60),
            foregroundColor: _white,
            disabledForegroundColor: Colors.white38,
            side: const BorderSide(color: Color(0xB3C1BDCD), width: 1.4),
          ),
          icon: AnimatedSwitcher(
            duration: const Duration(milliseconds: 160),
            child: Icon(
              playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
              key: ValueKey(playing),
              size: 35,
            ),
          ),
        ),
        IconButton(
          tooltip: '下一首',
          onPressed: canSkip ? () => skip(forward: true) : null,
          color: _white,
          disabledColor: Colors.white38,
          icon: const Icon(Icons.skip_next_rounded, size: 32),
        ),
        IconButton(
          tooltip: '播放列表',
          onPressed: () => showQueueSheet(context),
          color: _muted,
          icon: const Icon(Icons.queue_music_rounded, size: 25),
        ),
      ],
    );
  }
}

class _Shortcut extends StatelessWidget {
  const _Shortcut({
    required this.icon,
    required this.label,
    this.active = false,
    this.onTap,
  });

  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: TextButton(
        onPressed: onTap,
        style: TextButton.styleFrom(
          foregroundColor: _muted,
          disabledForegroundColor: Colors.white38,
          padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
          minimumSize: const Size(0, 48),
          textStyle: const TextStyle(fontSize: 11, fontWeight: FontWeight.w500),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                Icon(icon, size: 22),
                if (active)
                  const Positioned(
                    right: -4,
                    top: 0,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: _pink,
                      ),
                      child: SizedBox.square(dimension: 6),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 3),
            Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
          ],
        ),
      ),
    );
  }
}
