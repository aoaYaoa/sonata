import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:solara_flutter/app/theme.dart';
import 'package:solara_flutter/domain/models/lyric_line.dart';
import 'package:solara_flutter/domain/models/song.dart';
import 'package:solara_flutter/domain/state/player_state.dart';
import 'package:solara_flutter/domain/state/queue_state.dart';
import 'package:solara_flutter/presentation/now_playing/now_playing_artwork.dart';
import 'package:solara_flutter/presentation/now_playing/now_playing_screen.dart';
import 'package:solara_flutter/presentation/player/player_bar.dart';
import 'package:solara_flutter/presentation/queue/queue_panel.dart';
import 'package:solara_flutter/presentation/widgets/playing_indicator.dart';
import 'package:solara_flutter/presentation/widgets/song_artwork.dart';
import 'package:solara_flutter/presentation/widgets/song_row.dart';
import 'package:solara_flutter/services/persistent_state_service.dart';
import 'package:solara_flutter/services/player_controller.dart';
import 'package:solara_flutter/services/providers.dart';
import 'package:solara_flutter/services/storage_service.dart';
import 'package:solara_flutter/services/theme_controller.dart';

const _currentSong = Song(
  id: 'current',
  name: '晴空下的风',
  artist: '洛天依',
  album: '',
  picId: '',
  urlId: '',
  lyricId: '',
  source: 'netease',
);
const _nextSong = Song(
  id: 'next',
  name: '星海与你',
  artist: '初音未来',
  album: '',
  picId: '',
  urlId: '',
  lyricId: '',
  source: 'netease',
);
const _lyric = LyricLine(time: Duration(seconds: 31), text: '风吹过的地方');

class _TestPlayer extends StateNotifier<PlayerState>
    implements PlayerController {
  _TestPlayer()
    : super(
        PlayerState.initial().copyWith(
          currentSong: _currentSong,
          duration: const Duration(minutes: 4, seconds: 28),
          position: const Duration(minutes: 1, seconds: 32),
          lyrics: const [_lyric],
          currentLyricIndex: 0,
          actualQuality: 'flac',
        ),
      );

  Duration? lastSeek;
  Song? requestedSong;
  bool skippedPrevious = false;

  void setArtwork(String? url) {
    state = state.copyWith(artworkUrl: url, clearArtworkUrl: url == null);
  }

  void setPlayback(Song song, {required bool isPlaying}) {
    state = state.copyWith(currentSong: song, isPlaying: isPlaying);
  }

  @override
  Song? get currentSong => state.currentSong;

  @override
  Future<void> seekTo(Duration position) async => lastSeek = position;

  @override
  Future<void> skipPrevious({
    required List<Song> queue,
    required int currentIndex,
    required PlayMode playMode,
    required String quality,
  }) async {
    skippedPrevious = true;
  }

  @override
  Future<void> playSong(
    Song song, {
    required String quality,
    Duration? seekTo,
  }) async {
    requestedSong = song;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _TestArtworkTheme extends ThemeController {
  void setPalette(String url, Color color) {
    state = ThemeState(seedColor: color, artworkUrl: url);
  }
}

Future<_TestPlayer> _openPlayer(
  WidgetTester tester,
  Size size, {
  double textScale = 1,
  double bottomInset = 0,
  Map<String, Object> preferences = const {},
  _TestArtworkTheme? artworkTheme,
  Widget home = const NowPlayingScreen(),
  bool disableAnimations = false,
}) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  SharedPreferences.setMockInitialValues(preferences);
  final persistence = PersistentStateService(storage: StorageService());
  final player = _TestPlayer();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        persistentStateProvider.overrideWithValue(persistence),
        playerControllerProvider.overrideWith((ref) => player),
        if (artworkTheme != null)
          themeControllerProvider.overrideWith((ref) => artworkTheme),
        queueStateProvider.overrideWith(
          (ref) =>
              QueueStateNotifier(persistence: persistence)
                ..addSongs(const [_currentSong, _nextSong]),
        ),
      ],
      child: MaterialApp(
        theme: solaraTheme(brightness: Brightness.dark),
        builder:
            (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: TextScaler.linear(textScale),
                padding: EdgeInsets.only(bottom: bottomInset),
                viewPadding: EdgeInsets.only(bottom: bottomInset),
                disableAnimations: disableAnimations,
              ),
              child: child!,
            ),
        home: home,
      ),
    ),
  );
  await tester.pumpAndSettle();
  return player;
}

void main() {
  const miniPlayer = Scaffold(
    body: Align(alignment: Alignment.bottomCenter, child: PlayerBar()),
  );

  testWidgets('the compact player has previous, play and next in order', (
    tester,
  ) async {
    final player = await _openPlayer(
      tester,
      const Size(320, 568),
      textScale: 2,
      home: miniPlayer,
    );
    final previous = find.byIcon(Icons.skip_previous_rounded);
    final play = find.byIcon(Icons.play_arrow_rounded);
    final next = find.byIcon(Icons.skip_next_rounded);

    expect(previous.hitTestable(), findsOneWidget);
    expect(tester.getCenter(previous).dx, lessThan(tester.getCenter(play).dx));
    expect(tester.getCenter(play).dx, lessThan(tester.getCenter(next).dx));
    await tester.tap(previous);
    expect(player.skippedPrevious, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the compact player artwork rotates only during playback', (
    tester,
  ) async {
    final player = await _openPlayer(
      tester,
      const Size(390, 844),
      home: miniPlayer,
    );
    final artwork = find.widgetWithIcon(
      RotationTransition,
      Icons.graphic_eq_rounded,
    );
    double angle() => tester.widget<RotationTransition>(artwork).turns.value;

    expect(artwork, findsOneWidget);
    player.setPlayback(_currentSong, isPlaying: true);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    final playing = angle();
    expect(playing, greaterThan(0));

    player.setPlayback(_currentSong, isPlaying: false);
    await tester.pump();
    await tester.pumpAndSettle();
    expect(angle(), playing);

    player.setPlayback(_currentSong, isPlaying: true);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(angle(), greaterThan(playing));
  });

  testWidgets('the compact player artwork respects reduced motion', (
    tester,
  ) async {
    final player = await _openPlayer(
      tester,
      const Size(390, 844),
      home: miniPlayer,
      disableAnimations: true,
    );
    player.setPlayback(_currentSong, isPlaying: true);
    await tester.pumpAndSettle();

    final artwork = find.widgetWithIcon(
      RotationTransition,
      Icons.graphic_eq_rounded,
    );
    expect(tester.widget<RotationTransition>(artwork).turns.value, 0);
  });

  testWidgets('open playback sheets follow changes to the cover palette', (
    tester,
  ) async {
    final theme = _TestArtworkTheme();
    final player = await _openPlayer(
      tester,
      const Size(430, 932),
      artworkTheme: theme,
    );
    const firstCover = 'https://example.invalid/popup-first.png';
    const secondCover = 'https://example.invalid/popup-second.png';
    for (final (button, content) in [
      (find.text('更多'), find.text('播放选项')),
      (find.text('音质'), find.text('音质选择')),
      (find.byTooltip('播放列表'), find.byType(QueuePanel)),
      (find.text('歌单'), find.text('添加到歌单')),
    ]) {
      player.setArtwork(firstCover);
      theme.setPalette(firstCover, const Color(0xFFD04629));
      await tester.pumpAndSettle();
      await tester.tap(button);
      await tester.pumpAndSettle();
      final first = Theme.of(tester.element(content)).colorScheme;

      player.setArtwork(secondCover);
      theme.setPalette(secondCover, const Color(0xFF226FD9));
      await tester.pumpAndSettle();
      final second = Theme.of(tester.element(content)).colorScheme;
      expect(second.surface, isNot(first.surface));
      expect(second.primary, isNot(first.primary));
      expect(
        find.ancestor(
          of: content,
          matching: find.byWidgetPredicate(
            (widget) => widget is Material && widget.color == second.surface,
          ),
        ),
        findsOneWidget,
      );
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
    }

    await tester.tap(find.text('歌单'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('新建歌单'));
    await tester.pumpAndSettle();
    final dialog = find.byType(AlertDialog);
    final previousTheme = Theme.of(tester.element(dialog)).colorScheme;
    player.setArtwork(firstCover);
    theme.setPalette(firstCover, const Color(0xFFD04629));
    await tester.pumpAndSettle();
    expect(
      Theme.of(tester.element(dialog)).colorScheme.surfaceContainerHigh,
      isNot(previousTheme.surfaceContainerHigh),
    );
  });

  for (final (name, coverColor, background) in const [
    ('blue', Color(0xFF2068D8), null),
    ('teal-on-gray', Color(0xFF209898), Color(0xFF383838)),
    ('warm', Color(0xFFA06840), null),
    ('monochrome', Color(0xFF606060), null),
  ]) {
    testWidgets('extracts the $name palette from the cached cover', (
      tester,
    ) async {
      final url = 'https://example.invalid/cached-palette-$name.png';
      final controller = ThemeController();
      addTearDown(controller.dispose);
      final cache = PaintingBinding.instance.imageCache;

      await tester.runAsync(() async {
        final provider = ResizeImage(
          NetworkImage(url),
          width: artworkCacheWidth,
        );
        final key = await provider.obtainKey(ImageConfiguration.empty);
        final picture = ui.PictureRecorder();
        final canvas = Canvas(picture);
        canvas.drawPaint(Paint()..color = background ?? coverColor);
        if (background != null) {
          canvas.drawRect(
            const Rect.fromLTWH(0, 0, 4, 16),
            Paint()..color = coverColor,
          );
        }
        final image = picture.endRecording();
        final pixels = image.toImageSync(16, 16);
        image.dispose();
        cache.putIfAbsent(
          key,
          () => OneFrameImageStreamCompleter(
            Future.value(ImageInfo(image: pixels)),
          ),
        );
        addTearDown(() => cache.evict(key));
        await controller.updateFromArtwork(url);
      });

      expect(controller.state.artworkUrl, url);
      expect(controller.state.seedColor, coverColor);
    });
  }

  for (final layout in ['horizontal', 'vinyl']) {
    testWidgets('$layout cycles all playback modes from the transport row', (
      tester,
    ) async {
      await _openPlayer(
        tester,
        const Size(430, 932),
        preferences: {'nowPlayingLayout': '"$layout"'},
      );
      final context = tester.element(find.byType(NowPlayingScreen));
      final container = ProviderScope.containerOf(context, listen: false);
      final previous = tester.getCenter(find.byTooltip('上一首'));
      for (final (mode, tooltip, icon) in const [
        (PlayMode.list, '列表循环', Icons.repeat_rounded),
        (PlayMode.single, '单曲循环', Icons.repeat_one_rounded),
        (PlayMode.random, '随机播放', Icons.shuffle_rounded),
      ]) {
        final button = find.byTooltip(tooltip);
        expect(button, findsOneWidget);
        expect(
          find.descendant(of: button, matching: find.byIcon(icon)),
          findsOneWidget,
        );
        expect(tester.getCenter(button).dx, lessThan(previous.dx));
        expect(tester.getCenter(button).dy, previous.dy);
        expect(container.read(queueStateProvider).playMode, mode);
        await tester.tap(button);
        await tester.pumpAndSettle();
      }
      expect(container.read(queueStateProvider).playMode, PlayMode.list);
      expect(find.text('单曲循环'), findsNothing);
    });

    testWidgets('$layout follows the active cover palette', (tester) async {
      final theme = _TestArtworkTheme();
      final player = await _openPlayer(
        tester,
        const Size(430, 932),
        preferences: {'nowPlayingLayout': '"$layout"'},
        artworkTheme: theme,
      );
      const firstCover = 'https://example.invalid/first.png';
      const nextCover = 'https://example.invalid/next.png';
      const warm = Color(0xFFD04629);
      const cool = Color(0xFF226FD9);

      Color backgroundGlow() =>
          tester
              .widgetList<DecoratedBox>(
                find.descendant(
                  of: find.byType(NowPlayingBackdrop),
                  matching: find.byType(DecoratedBox),
                ),
              )
              .map((box) => (box.decoration as BoxDecoration).gradient)
              .whereType<RadialGradient>()
              .single
              .colors
              .first;

      final fallback = backgroundGlow();
      player.setArtwork(firstCover);
      theme.setPalette(firstCover, warm);
      await tester.pumpAndSettle();
      expect(backgroundGlow().withValues(alpha: 1), SolaraColors.vivid(warm));

      player.setArtwork(nextCover);
      await tester.pumpAndSettle();
      expect(backgroundGlow(), fallback);
      theme.setPalette(nextCover, cool);
      await tester.pumpAndSettle();
      expect(backgroundGlow().withValues(alpha: 1), SolaraColors.vivid(cool));

      const grayscale = Color(0xFF606060);
      theme.setPalette(nextCover, grayscale);
      await tester.pumpAndSettle();
      expect(backgroundGlow().withValues(alpha: 1), grayscale);

      player.setArtwork(null);
      await tester.pumpAndSettle();
      expect(backgroundGlow(), fallback);
    });
  }

  testWidgets('missing and failed covers show a neutral music note', (
    tester,
  ) async {
    for (final url in [null, 'https://example.invalid/cover.png']) {
      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: SizedBox.square(
              dimension: 180,
              child: NowPlayingCover(url: url, radius: 12),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.music_note_rounded), findsOneWidget);
      expect(
        find.byWidgetPredicate(
          (widget) => widget is Image && widget.image is AssetImage,
        ),
        findsNothing,
      );
    }
  });

  testWidgets('puts the horizontal player directly above the home indicator', (
    tester,
  ) async {
    await _openPlayer(tester, const Size(430, 932), bottomInset: 34);
    final transport = tester.getRect(find.byTooltip('播放音乐'));
    expect(898 - transport.bottom, inInclusiveRange(6.0, 20.0));
    expect(tester.getRect(find.byType(Slider)).bottom, lessThan(transport.top));
  });

  testWidgets('switches to vinyl and opens its queue on demand', (
    tester,
  ) async {
    final player = await _openPlayer(
      tester,
      const Size(430, 932),
      bottomInset: 34,
    );
    await tester.tap(find.byTooltip('更多播放设置'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('播放页样式'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('黑胶唱片'));
    await tester.pumpAndSettle();

    final cover = find.byKey(const ValueKey('vinyl-cover'));
    final title = find.descendant(
      of: find.byType(PageView),
      matching: find.text(_currentSong.name),
    );
    final nextSong = find.text(_nextSong.name);
    expect(
      tester.getRect(title).top,
      greaterThan(tester.getRect(cover).bottom),
    );
    expect(nextSong, findsNothing);
    expect(find.byType(QueuePanel), findsNothing);
    final queue = find.byTooltip('播放列表');
    expect(
      tester.getCenter(queue).dx,
      greaterThan(tester.getCenter(find.byTooltip('下一首')).dx),
    );
    await tester.tap(queue);
    await tester.pumpAndSettle();
    expect(find.byType(QueuePanel), findsOneWidget);
    expect(find.byType(SongArtwork), findsNWidgets(2));
    await tester.tap(nextSong);
    expect(player.requestedSong, _nextSong);
    expect(await StorageService().getJson<String>('nowPlayingLayout'), 'vinyl');
  });

  testWidgets('restores the vinyl layout from local preferences', (
    tester,
  ) async {
    await _openPlayer(
      tester,
      const Size(430, 932),
      preferences: {'nowPlayingLayout': '"vinyl"'},
    );
    expect(find.byKey(const ValueKey('vinyl-cover')), findsOneWidget);
    expect(find.text(_nextSong.name), findsNothing);
  });

  testWidgets('horizontal spectrum can be toggled from the layout sheet', (
    tester,
  ) async {
    await _openPlayer(tester, const Size(390, 844));
    final spectrum = find.byKey(const ValueKey('horizontal-audio-spectrum'));
    expect(spectrum, findsNothing);

    await tester.tap(find.byTooltip('更多播放设置'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('播放页样式'));
    await tester.pumpAndSettle();

    final toggle = find.widgetWithText(SwitchListTile, '音乐频谱');
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(toggle).value, isTrue);
    expect(await StorageService().getJson<bool>('nowPlayingSpectrum'), isTrue);

    Navigator.of(tester.element(toggle)).pop();
    await tester.pumpAndSettle();
    expect(spectrum, findsOneWidget);
    await tester.tap(find.text('歌词'));
    await tester.pumpAndSettle();
    expect(spectrum, findsNothing);
  }, variant: const TargetPlatformVariant({TargetPlatform.iOS}));

  testWidgets('the vinyl record spins under the tonearm during playback', (
    tester,
  ) async {
    final player = await _openPlayer(
      tester,
      const Size(390, 844),
      preferences: {'nowPlayingLayout': '"vinyl"'},
    );
    final scene = find.byType(NowPlayingVinyl);
    final record = find.byKey(const ValueKey('vinyl-record'));
    final tonearm = find.descendant(
      of: scene,
      matching: find.byType(AnimatedRotation),
    );
    final cover = find.byKey(const ValueKey('vinyl-cover'));
    double recordTurns() =>
        tester.widget<RotationTransition>(record).turns.value;
    double armTarget() => tester.widget<AnimatedRotation>(tonearm).turns;

    expect(record, findsOneWidget);
    expect(tonearm, findsOneWidget);
    final parked = armTarget();
    final coverBounds = tester.getRect(cover);
    expect(tester.getRect(tonearm).center.dx, greaterThan(coverBounds.right));
    expect(recordTurns(), 0);

    player.setPlayback(_currentSong, isPlaying: true);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    final playing = recordTurns();
    expect(playing, greaterThan(0));
    expect(armTarget(), isNot(parked));
    expect(tester.getRect(cover), coverBounds);

    player.setPlayback(_currentSong, isPlaying: false);
    await tester.pump();
    await tester.pumpAndSettle();
    expect(recordTurns(), playing);
    expect(armTarget(), parked);
  });

  for (final layout in ['horizontal', 'vinyl']) {
    testWidgets('$layout centers both header tabs at large text sizes', (
      tester,
    ) async {
      await _openPlayer(
        tester,
        const Size(320, 568),
        textScale: 2,
        preferences: {'nowPlayingLayout': '"$layout"'},
      );
      final song = find.text(layout == 'vinyl' ? '歌曲' : '播放');
      final lyrics = find.text('歌词');
      Rect button(Finder label) => tester.getRect(
        find.ancestor(of: label, matching: find.byType(TextButton)).first,
      );
      final songTab = button(song);
      final lyricsTab = button(lyrics);
      expect(songTab.width, lyricsTab.width);
      expect((songTab.left + lyricsTab.right) / 2, 160);
      expect(tester.getCenter(song), songTab.center);
      expect(tester.getCenter(lyrics), lyricsTab.center);
      if (layout == 'vinyl') {
        final capsule = tester.getRect(
          find.byKey(const ValueKey('vinyl-tabs')),
        );
        expect(songTab.left - capsule.left, 4);
        expect(capsule.right - lyricsTab.right, 4);
        expect(songTab.top - capsule.top, 4);
        expect(capsule.bottom - lyricsTab.bottom, 4);
      }
      await tester.tap(lyrics);
      await tester.pumpAndSettle();
      expect(button(lyrics), lyricsTab);
      expect(
        find.ancestor(
          of: lyrics,
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is Semantics && widget.properties.selected == true,
          ),
        ),
        findsOneWidget,
      );
    });

    testWidgets(
      '$layout keeps audio quality visible and utilities inside More',
      (tester) async {
        await _openPlayer(
          tester,
          const Size(430, 932),
          preferences: {'nowPlayingLayout': '"$layout"'},
        );
        expect(find.text('歌曲信息'), findsNothing);
        expect(find.text('复制歌名'), findsNothing);
        expect(find.byTooltip('音量'), findsNothing);
        await tester.tap(find.text('音质'));
        await tester.pumpAndSettle();
        expect(find.text('音质选择'), findsOneWidget);
        expect(find.text('无损 FLAC'), findsOneWidget);
        final qualitySurface = tester.getRect(find.byType(BottomSheet));

        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        await tester.tap(find.text('更多'));
        await tester.pumpAndSettle();
        expect(find.text('播放选项'), findsOneWidget);
        expect(find.text('1.0×'), findsOneWidget);
        for (final label in ['音量', '倍速', '睡眠定时', '歌曲信息', '复制歌名']) {
          expect(find.text(label), findsOneWidget);
        }
        expect(
          tester.getCenter(find.text('音量')).dy,
          lessThan(tester.getCenter(find.text('倍速')).dy),
        );
        expect(
          tester.getRect(find.byType(BottomSheet)).width,
          qualitySurface.width,
        );
        expect(find.text('单曲循环'), findsNothing);
      },
    );
  }

  testWidgets('shows current lyrics and tabs open a seekable lyrics page', (
    tester,
  ) async {
    final player = await _openPlayer(tester, const Size(390, 844));
    expect(find.text('播放'), findsOneWidget);
    expect(find.text(_lyric.text), findsOneWidget);
    expect(tester.getCenter(find.text(_currentSong.name)).dx, greaterThan(195));
    await tester.tap(find.text('歌词'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(PageView),
        matching: find.text(_lyric.text),
      ),
    );
    expect(player.lastSeek, _lyric.time);
    await tester.drag(find.byType(PageView), const Offset(330, 0));
    await tester.pumpAndSettle();
    expect(find.text(_currentSong.name).hitTestable(), findsOneWidget);
  });

  testWidgets('seeks when tapping the playback timeline', (tester) async {
    final player = await _openPlayer(tester, const Size(390, 844));
    await tester.tap(find.byType(Slider));
    expect(player.lastSeek, const Duration(minutes: 2, seconds: 14));
  });

  testWidgets('opens the full queue from the transport controls', (
    tester,
  ) async {
    final player = await _openPlayer(tester, const Size(390, 844));
    expect(find.text(_nextSong.name), findsNothing);
    final queue = find.byTooltip('播放列表');
    await tester.ensureVisible(queue);
    await tester.tap(queue);
    await tester.pumpAndSettle();
    expect(find.byType(QueuePanel), findsOneWidget);
    expect(find.byType(SongArtwork), findsNWidgets(2));
    await tester.tap(find.text(_nextSong.name));
    expect(player.requestedSong, _nextSong);
  });

  testWidgets('the queue indicator animates on the playing song', (
    tester,
  ) async {
    final player = await _openPlayer(tester, const Size(390, 844));
    await tester.tap(find.byTooltip('播放列表'));
    await tester.pumpAndSettle();

    Finder indicatorFor(Song song) => find.descendant(
      of: find.widgetWithText(SongRow, song.name),
      matching: find.byType(PlayingIndicator),
    );

    final current = indicatorFor(_currentSong);
    final next = indicatorFor(_nextSong);
    player.setPlayback(_currentSong, isPlaying: true);
    await tester.pump();

    expect(current, findsOneWidget);
    expect(next, findsNothing);
    expect(
      tester.widget<PlayingIndicator>(current).color,
      Theme.of(tester.element(current)).colorScheme.primary,
    );
    final firstBar =
        find.descendant(of: current, matching: find.byType(Container)).first;
    final initialHeight = tester.getSize(firstBar).height;
    await tester.pump(const Duration(milliseconds: 200));
    expect(tester.getSize(firstBar).height, greaterThan(initialHeight));

    player.setPlayback(_nextSong, isPlaying: true);
    await tester.pump();
    expect(current, findsNothing);
    expect(tester.widget<PlayingIndicator>(next).isPlaying, isTrue);

    player.setPlayback(_nextSong, isPlaying: false);
    await tester.pumpAndSettle();
    expect(tester.widget<PlayingIndicator>(next).isPlaying, isFalse);
  });

  testWidgets('keeps the queue reachable with large text on a compact screen', (
    tester,
  ) async {
    await _openPlayer(tester, const Size(320, 568), textScale: 2);
    final queue = find.byTooltip('播放列表');
    expect(queue, findsOneWidget);
    await tester.ensureVisible(queue);
    await tester.tap(queue);
    await tester.pumpAndSettle();
    expect(find.byType(QueuePanel), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
