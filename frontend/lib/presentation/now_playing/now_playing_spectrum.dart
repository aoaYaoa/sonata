import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';

import '../../main.dart' show sharedPlayer;
import 'now_playing_theme.dart';

const _spectrumChannel = MethodChannel('com.uonoe.solara/audio_spectrum');
const _bandCount = 16;
const _framesPerSecond = 20;
int _jobCount = 0;
(Uri, Uint8List)? _lastSpectrum;

final _sourceProvider = StreamProvider.autoDispose<Uri?>((ref) {
  return sharedPlayer.sequenceStateStream.map((sequence) {
    final source = sequence?.currentSource;
    final audio = source is ClippingAudioSource ? source.child : source;
    return audio is UriAudioSource ? audio.uri : null;
  }).distinct();
});

final _spectrumProvider = FutureProvider.autoDispose.family<Uint8List?, Uri>((
  ref,
  source,
) async {
  final cached = _lastSpectrum;
  if (cached != null && cached.$1 == source) return cached.$2;

  final job = ++_jobCount;
  var running = true;
  var disposed = false;
  ref.onDispose(() {
    disposed = true;
    if (running) unawaited(_cancelAnalysis(job));
  });
  try {
    final data = await _spectrumChannel.invokeMethod<Uint8List>('analyze', {
      'id': job,
      'url': source.toString(),
    });
    if (data == null || data.isEmpty || data.length % _bandCount != 0) {
      return null;
    }
    if (!disposed) _lastSpectrum = (source, data);
    return data;
  } on PlatformException {
    return null;
  } on MissingPluginException {
    return null;
  } finally {
    running = false;
  }
});

Future<void> _cancelAnalysis(int job) async {
  try {
    await _spectrumChannel.invokeMethod<void>('cancel', job);
  } on PlatformException {
    return;
  } on MissingPluginException {
    return;
  }
}

final _positionProvider = StreamProvider.autoDispose<Duration>((ref) {
  const interval = Duration(milliseconds: 1000 ~/ _framesPerSecond);
  final player = sharedPlayer;
  return Stream.periodic(interval, (_) => player.position).distinct();
});

class NowPlayingSpectrum extends ConsumerWidget {
  const NowPlayingSpectrum({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final source = reduceMotion ? null : ref.watch(_sourceProvider).valueOrNull;
    final analysis =
        source == null ? null : ref.watch(_spectrumProvider(source));
    final data = analysis?.valueOrNull;
    final position =
        data == null
            ? Duration.zero
            : ref.watch(_positionProvider).valueOrNull ?? sharedPlayer.position;
    final accent =
        Color.lerp(ref.watch(playerAccentProvider), Colors.white, .28)!;

    return SizedBox(
      height: 64,
      width: double.infinity,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Positioned.fill(
            child: RepaintBoundary(
              child: CustomPaint(
                painter: _SpectrumPainter(accent, data, position),
              ),
            ),
          ),
          if (analysis?.isLoading == true)
            const Text('正在分析音频', style: TextStyle(color: Colors.white70)),
          if (analysis?.hasValue == true && data == null)
            const Text('音频频谱暂不可用', style: TextStyle(color: Colors.white70)),
        ],
      ),
    );
  }
}

class _SpectrumPainter extends CustomPainter {
  const _SpectrumPainter(this.accent, this.data, this.position);

  final Color accent;
  final Uint8List? data;
  final Duration position;

  @override
  void paint(Canvas canvas, Size size) {
    final data = this.data;
    final frame = position.inMilliseconds * _framesPerSecond / 1000;
    final lastFrame = (data?.length ?? 0) ~/ _bandCount - 1;
    final index = frame.floor();
    final fraction = frame - index;
    final spacing = math.min(size.width * .88 / _bandCount, 24.0);
    final width = spacing * .53;
    final left = (size.width - _bandCount * spacing + spacing - width) / 2;
    final center = size.height / 2;
    final paint =
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              accent.withValues(alpha: .48),
              accent,
              accent.withValues(alpha: .48),
            ],
          ).createShader(Offset.zero & size);

    for (var band = 0; band < _bandCount; band++) {
      var level = 0.0;
      if (data != null && index >= 0 && index <= lastFrame) {
        final current = data[index * _bandCount + band];
        final next = data[math.min(index + 1, lastFrame) * _bandCount + band];
        level = (current + (next - current) * fraction) / 255;
      }
      final height = 2 + (size.height - 12) * level;
      final bar = Rect.fromLTWH(
        left + band * spacing,
        center - height / 2,
        width,
        height,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(bar, Radius.circular(width / 2)),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _SpectrumPainter oldDelegate) =>
      accent != oldDelegate.accent ||
      data != oldDelegate.data ||
      position != oldDelegate.position;
}
