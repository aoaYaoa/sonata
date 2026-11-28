import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/models/lyric_line.dart';
import '../../domain/models/song.dart';
import '../../domain/state/favorites_state.dart';
import '../../domain/state/queue_state.dart';
import '../../domain/state/settings_state.dart';
import '../../services/eq_service.dart';
import '../../services/player_controller.dart';
import '../../services/providers.dart';
import '../../services/sleep_timer_service.dart';
import '../playlist/add_to_playlist_sheet.dart';
import 'now_playing_artwork.dart';
import 'now_playing_sheets.dart';
import 'now_playing_spectrum.dart';
import 'now_playing_theme.dart';

const _muted = Color(0xFFC1BDCD);
const _pink = Color(0xFFFF407D);
const _white = Color(0xFFF9F7FF);
const _sideInset = 22.0;

enum _PlayerOption { layout, quality, volume, speed, timer, info, copy }

enum _PlayerLayout {
  horizontal('横向封面'),
  vinyl('黑胶唱片');

  const _PlayerLayout(this.label);

  final String label;
}

const _layoutStorageKey = 'nowPlayingLayout';
const _spectrumStorageKey = 'nowPlayingSpectrum';
bool get _supportsSpectrum =>
    !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

final _spectrumEnabledProvider = FutureProvider<bool>((ref) async {
  return await ref
          .watch(storageServiceProvider)
          .getJson<bool>(_spectrumStorageKey) ??
      false;
});

final _playerLayoutProvider = FutureProvider<_PlayerLayout>((ref) async {
  final saved = await ref
      .watch(storageServiceProvider)
      .getJson<String>(_layoutStorageKey);
  return saved == _PlayerLayout.vinyl.name
      ? _PlayerLayout.vinyl
      : _PlayerLayout.horizontal;
});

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
    final cover = ref.watch(playerArtworkUrlProvider);
    final vinyl =
        ref.watch(_playerLayoutProvider).valueOrNull == _PlayerLayout.vinyl;
    final showSpectrum =
        _supportsSpectrum &&
        !vinyl &&
        _page == 0 &&
        song != null &&
        ref.watch(_spectrumEnabledProvider).valueOrNull == true;
    final shortcuts = _buildShortcuts(song, vinyl: vinyl);
    final details = _buildTrackDetails(
      song,
      lyric,
      quality,
      isPreview,
      favorite,
      vinyl: vinyl,
    );

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: const Color(0xFF1A1928),
        body: Stack(
          fit: StackFit.expand,
          children: [
            const NowPlayingBackdrop(),
            SafeArea(
              bottom: false,
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 640),
                  child: Column(
                    children: [
                      _buildHeader(song, vinyl: vinyl),
                      Expanded(
                        child: LayoutBuilder(
                          builder: (context, constraints) {
                            final height = constraints.maxHeight;
                            final textScale =
                                MediaQuery.textScalerOf(context).scale(12) / 12;
                            final pages = PageView(
                              controller: _pages,
                              onPageChanged: (page) {
                                setState(() => _page = page);
                                if (page == 1) {
                                  _lyricTouchAt = null;
                                  _followLyric(lyricIndex);
                                }
                              },
                              children: [
                                _buildCoverPage(
                                  cover,
                                  details,
                                  vinyl: vinyl,
                                  showSpectrum: showSpectrum,
                                ),
                                _buildLyrics(lyrics, lyricIndex),
                              ],
                            );
                            final dock = Padding(
                              padding: const EdgeInsets.fromLTRB(
                                _sideInset,
                                4,
                                _sideInset,
                                10,
                              ),
                              child: Column(
                                children: [
                                  if (!vinyl) ...[
                                    shortcuts,
                                    SizedBox(
                                      height: (height * .066).clamp(12.0, 52.0),
                                    ),
                                  ],
                                  const _ProgressBar(),
                                  const SizedBox(height: 6),
                                  const _TransportControls(),
                                  if (vinyl) shortcuts,
                                ],
                              ),
                            );
                            final bottom = SafeArea(top: false, child: dock);
                            final minHeight = 270 + (textScale - 1) * 64;
                            if (height < minHeight) {
                              return SingleChildScrollView(
                                child: Column(
                                  children: [
                                    SizedBox(
                                      height: vinyl && _page == 0 ? 370 : 220,
                                      child: pages,
                                    ),
                                    bottom,
                                  ],
                                ),
                              );
                            }
                            return Column(
                              children: [Expanded(child: pages), bottom],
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

  Widget _buildCoverPage(
    String? cover,
    Widget details, {
    required bool vinyl,
    required bool showSpectrum,
  }) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final height = constraints.maxHeight;
        final artSize = math.min(width * .60, math.max(112.0, height - 134));
        final horizontalCover = Row(
          children: [
            SizedBox.square(
              dimension: width * .405,
              child: NowPlayingCover(url: cover, radius: 15),
            ),
            SizedBox(width: width * .055),
            Expanded(child: details),
          ],
        );
        return SingleChildScrollView(
          primary: false,
          padding: const EdgeInsets.symmetric(horizontal: _sideInset),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: height),
            child:
                vinyl
                    ? Column(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: NowPlayingVinyl(url: cover, size: artSize),
                        ),
                        details,
                      ],
                    )
                    : showSpectrum
                    ? Column(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        horizontalCover,
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 8),
                          child: NowPlayingSpectrum(
                            key: ValueKey('horizontal-audio-spectrum'),
                          ),
                        ),
                      ],
                    )
                    : Align(
                      alignment: const Alignment(0, -.38),
                      child: horizontalCover,
                    ),
          ),
        );
      },
    );
  }

  Widget _buildHeader(Song? song, {required bool vinyl}) {
    final labelSize = MediaQuery.textScalerOf(context).scale(14);
    final tabHeight = math.max(48.0, labelSize * 1.5 + 12);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 56),
            child: Container(
              key: vinyl ? const ValueKey('vinyl-tabs') : null,
              width: math.max(144, labelSize * 5 + 16),
              padding: vinyl ? const EdgeInsets.all(4) : EdgeInsets.zero,
              decoration:
                  vinyl
                      ? BoxDecoration(
                        color: Colors.black12,
                        borderRadius: BorderRadius.circular(28),
                      )
                      : null,
              child: SizedBox(
                height: tabHeight,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final (index, label)
                        in [vinyl ? '歌曲' : '播放', '歌词'].indexed)
                      Expanded(
                        child: Semantics(
                          selected: _page == index,
                          child: TextButton(
                            onPressed: () => _goToPage(index),
                            style: TextButton.styleFrom(
                              foregroundColor: _page == index ? _white : _muted,
                              backgroundColor:
                                  vinyl && _page == index
                                      ? const Color(0x38D9D4E7)
                                      : null,
                              shape: const StadiumBorder(),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 4,
                              ),
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              textStyle: TextStyle(
                                fontSize: 14,
                                fontWeight:
                                    _page == index
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                              ),
                            ),
                            child: Stack(
                              fit: StackFit.expand,
                              alignment: Alignment.center,
                              children: [
                                Center(
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(label, maxLines: 1),
                                  ),
                                ),
                                if (!vinyl && _page == index)
                                  Align(
                                    alignment: Alignment.bottomCenter,
                                    child: Container(
                                      width: 24,
                                      height: 2,
                                      margin: const EdgeInsets.only(bottom: 4),
                                      decoration: BoxDecoration(
                                        color: _white,
                                        borderRadius: BorderRadius.circular(2),
                                      ),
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
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: IconButton(
              tooltip: '返回',
              icon: Icon(
                vinyl
                    ? Icons.keyboard_arrow_down_rounded
                    : Icons.arrow_back_ios_new_rounded,
                size: vinyl ? 29 : 21,
              ),
              color: _white,
              onPressed: () => Navigator.of(context).maybePop(),
            ),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: IconButton(
              tooltip: '更多播放设置',
              icon: const Icon(Icons.more_vert_rounded, color: _white),
              onPressed: () => _showMore(song),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _showMore(Song? song) async {
    final layout =
        ref.read(_playerLayoutProvider).valueOrNull ?? _PlayerLayout.horizontal;
    final speed = ref.read(settingsStateProvider).playbackSpeed;
    final timerActive = ref.read(sleepTimerProvider).active;
    final items = <(_PlayerOption, IconData, String, String?)>[
      (
        _PlayerOption.layout,
        Icons.view_sidebar_outlined,
        '播放页样式',
        layout.label,
      ),
      (_PlayerOption.volume, Icons.volume_up_outlined, '音量', null),
      (_PlayerOption.speed, Icons.speed_rounded, '倍速', '$speed×'),
      (
        _PlayerOption.timer,
        Icons.bedtime_outlined,
        '睡眠定时',
        timerActive ? '已开启' : '未开启',
      ),
      if (song != null) ...[
        (_PlayerOption.info, Icons.info_outline_rounded, '歌曲信息', null),
        (_PlayerOption.copy, Icons.copy_rounded, '复制歌名', null),
      ],
    ];
    final option = await showPlayerSheet<_PlayerOption>(
      context: context,
      builder: (sheetContext) {
        final colors = Theme.of(sheetContext).colorScheme;
        return Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const PlayerSheetTitle('播放选项'),
              for (final (option, icon, label, detail) in items) ...[
                if (option == _PlayerOption.info)
                  Divider(
                    indent: 16,
                    endIndent: 16,
                    color: colors.outlineVariant,
                  ),
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                  minTileHeight: 46,
                  minLeadingWidth: 22,
                  horizontalTitleGap: 12,
                  leading: Icon(icon, size: 21, color: colors.onSurfaceVariant),
                  title: Row(
                    children: [
                      Expanded(flex: 3, child: Text(label)),
                      if (detail != null)
                        Expanded(
                          flex: 2,
                          child: Text(
                            detail,
                            textAlign: TextAlign.end,
                            style: TextStyle(
                              fontSize: 13,
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                        ),
                    ],
                  ),
                  titleTextStyle: TextStyle(
                    fontSize: 15,
                    color: colors.onSurface,
                  ),
                  trailing: SizedBox(
                    width: 16,
                    child:
                        option == _PlayerOption.copy
                            ? null
                            : Icon(
                              Icons.chevron_right_rounded,
                              size: 16,
                              color: colors.outline,
                            ),
                  ),
                  onTap: () => Navigator.pop(sheetContext, option),
                ),
              ],
            ],
          ),
        );
      },
    );
    if (mounted && option != null) _openOption(option, song);
  }

  Future<void> _chooseLayout() async {
    final current =
        ref.read(_playerLayoutProvider).valueOrNull ?? _PlayerLayout.horizontal;
    final selected = await showPlayerSheet<_PlayerLayout>(
      context: context,
      builder:
          (sheetContext) => Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const PlayerSheetTitle('播放页样式'),
              for (final layout in _PlayerLayout.values)
                ListTile(
                  leading: Icon(
                    layout == _PlayerLayout.vinyl
                        ? Icons.album_outlined
                        : Icons.view_sidebar_outlined,
                  ),
                  title: Text(layout.label),
                  selected: layout == current,
                  trailing:
                      layout == current
                          ? const Icon(Icons.check_rounded)
                          : null,
                  onTap: () => Navigator.pop(sheetContext, layout),
                ),
              if (_supportsSpectrum)
                Consumer(
                  builder: (context, ref, child) {
                    final enabled = ref.watch(_spectrumEnabledProvider);
                    return SwitchListTile(
                      secondary: const Icon(Icons.graphic_eq_rounded),
                      title: const Text('音乐频谱'),
                      subtitle: const Text('在横向封面样式中显示'),
                      value: enabled.valueOrNull ?? false,
                      onChanged: enabled.hasValue ? _setSpectrumEnabled : null,
                    );
                  },
                ),
            ],
          ),
    );
    if (!mounted || selected == null || selected == current) return;
    await ref
        .read(storageServiceProvider)
        .setJson(_layoutStorageKey, selected.name);
    if (mounted) ref.invalidate(_playerLayoutProvider);
  }

  Future<void> _setSpectrumEnabled(bool enabled) async {
    await ref
        .read(storageServiceProvider)
        .setJson(_spectrumStorageKey, enabled);
    if (mounted) ref.invalidate(_spectrumEnabledProvider);
  }

  void _openOption(_PlayerOption option, Song? song) {
    final controller = ref.read(playerControllerProvider.notifier);
    final settings = ref.read(settingsStateProvider);
    final notifier = ref.read(settingsStateProvider.notifier);
    switch (option) {
      case _PlayerOption.layout:
        _chooseLayout();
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
      case _PlayerOption.volume:
        showVolumeSheet(
          context,
          settings: settings,
          settingsNotifier: notifier,
        );
      case _PlayerOption.timer:
        final timer = ref.read(sleepTimerProvider.notifier);
        timer.onExpired = () => controller.fadeOutAndPause();
        showSleepTimerSheet(context, ref.read(sleepTimerProvider), timer);
      case _PlayerOption.info:
        showSongInfo(context, song);
      case _PlayerOption.copy:
        if (song != null) _copySong(song);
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
    bool favorite, {
    required bool vinyl,
  }) {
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
            if (vinyl && song != null)
              _buildQualityBadge(song, isPreview ? '$badge 试听' : badge),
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
        if (song != null && vinyl)
          Text(
            song.artist,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: _muted, fontSize: 14),
          ),
        if (song != null && !vinyl) ...[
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
              onPressed:
                  () => showAddToPlaylistSheet(
                    context,
                    song: song,
                    fromPlayer: true,
                  ),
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
                maxLines: vinyl ? 1 : 2,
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

  Widget _buildShortcuts(Song? song, {required bool vinyl}) {
    final eqPreset = ref.watch(
      settingsStateProvider.select((state) => state.eqPreset),
    );
    return Row(
      children: [
        _Shortcut(
          icon: Icons.high_quality_outlined,
          label: '音质',
          onTap: () => _openOption(_PlayerOption.quality, song),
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
        if (vinyl)
          _Shortcut(
            icon: Icons.playlist_add_rounded,
            label: '加到歌单',
            onTap:
                song == null || song.source == 'local'
                    ? null
                    : () => showAddToPlaylistSheet(
                      context,
                      song: song,
                      fromPlayer: true,
                    ),
          ),
        _Shortcut(
          icon: Icons.more_horiz_rounded,
          label: '更多',
          onTap: () => _showMore(song),
        ),
      ],
    );
  }

  Future<void> _copySong(Song song) async {
    await Clipboard.setData(
      ClipboardData(text: '${song.name} · ${song.artist}'),
    );
    if (!mounted) return;
    showPlaybackFeedback(context, '已复制歌曲信息', fromPlayer: true);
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
    final (modeLabel, modeIcon) = switch (queue.playMode) {
      PlayMode.list => ('列表循环', Icons.repeat_rounded),
      PlayMode.single => ('单曲循环', Icons.repeat_one_rounded),
      PlayMode.random => ('随机播放', Icons.shuffle_rounded),
    };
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
          tooltip: modeLabel,
          onPressed: () {
            HapticFeedback.selectionClick();
            notifier.cyclePlayMode();
          },
          color: queue.playMode == PlayMode.list ? _muted : _pink,
          icon: Icon(modeIcon, size: 24),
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
