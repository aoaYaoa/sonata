import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:solara_flutter/app/theme.dart';
import 'package:solara_flutter/domain/models/lyric_line.dart';
import 'package:solara_flutter/domain/models/song.dart';
import 'package:solara_flutter/domain/state/player_state.dart';
import 'package:solara_flutter/domain/state/queue_state.dart';
import 'package:solara_flutter/presentation/now_playing/now_playing_screen.dart';
import 'package:solara_flutter/presentation/queue/queue_panel.dart';
import 'package:solara_flutter/services/persistent_state_service.dart';
import 'package:solara_flutter/services/player_controller.dart';
import 'package:solara_flutter/services/providers.dart';
import 'package:solara_flutter/services/storage_service.dart';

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

  @override
  Future<void> seekTo(Duration position) async => lastSeek = position;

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

Future<_TestPlayer> _openPlayer(
  WidgetTester tester,
  Size size, {
  double textScale = 1,
}) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  SharedPreferences.setMockInitialValues({});
  final persistence = PersistentStateService(storage: StorageService());
  final player = _TestPlayer();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        persistentStateProvider.overrideWithValue(persistence),
        playerControllerProvider.overrideWith((ref) => player),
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
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(textScale)),
              child: child!,
            ),
        home: const NowPlayingScreen(),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return player;
}

void main() {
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
    await tester.tap(find.text(_nextSong.name));
    expect(player.requestedSong, _nextSong);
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
