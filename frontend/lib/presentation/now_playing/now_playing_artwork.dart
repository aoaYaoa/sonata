import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/player_controller.dart';
import '../../services/theme_controller.dart';
import 'now_playing_theme.dart';

class NowPlayingBackdrop extends ConsumerWidget {
  const NowPlayingBackdrop({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final url = ref.watch(playerArtworkUrlProvider);
    final accent = ref.watch(playerAccentProvider);
    return RepaintBoundary(
      child: Stack(
        fit: StackFit.expand,
        children: [
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color(0xFF252530),
                  Color(0xFF1B1B24),
                  Color(0xFF111118),
                ],
              ),
            ),
          ),
          if (url != null)
            ClipRect(
              child: ImageFiltered(
                imageFilter: ui.ImageFilter.blur(
                  sigmaX: 42,
                  sigmaY: 42,
                  tileMode: TileMode.clamp,
                ),
                child: Image.network(
                  url,
                  cacheWidth: artworkCacheWidth,
                  fit: BoxFit.cover,
                  opacity: const AlwaysStoppedAnimation(.16),
                  errorBuilder: (_, __, ___) => const SizedBox.expand(),
                ),
              ),
            ),
          AnimatedContainer(
            duration:
                MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 300),
            curve: Curves.easeOut,
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: const Alignment(0, -.36),
                radius: .96,
                colors: [
                  accent.withValues(alpha: .58),
                  accent.withValues(alpha: .22),
                  Colors.transparent,
                ],
                stops: const [0, .48, 1],
              ),
            ),
          ),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Colors.transparent,
                  Color(0x34191922),
                  Color(0xA312121B),
                ],
                stops: [0, .64, 1],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class NowPlayingCover extends StatelessWidget {
  const NowPlayingCover({super.key, required this.url, required this.radius});

  final String? url;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final artwork = url;
    const placeholder = DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF383548), Color(0xFF272534)],
        ),
      ),
      child: Center(
        child: Icon(
          Icons.music_note_rounded,
          size: 40,
          color: Color(0xFF9893A8),
        ),
      ),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child:
          artwork == null
              ? placeholder
              : Image.network(
                artwork,
                fit: BoxFit.cover,
                cacheWidth: artworkCacheWidth,
                errorBuilder: (_, __, ___) => placeholder,
                frameBuilder:
                    (_, child, frame, synchronous) =>
                        synchronous || frame != null ? child : placeholder,
              ),
    );
  }
}

class NowPlayingVinyl extends ConsumerStatefulWidget {
  const NowPlayingVinyl({super.key, required this.url, required this.size});

  final String? url;
  final double size;

  @override
  ConsumerState<NowPlayingVinyl> createState() => _NowPlayingVinylState();
}

class _NowPlayingVinylState extends ConsumerState<NowPlayingVinyl>
    with SingleTickerProviderStateMixin {
  late final _rotation = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 10),
  );

  @override
  void dispose() {
    _rotation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isPlaying = ref.watch(
      playerControllerProvider.select(
        (state) => state.currentSong != null && state.isPlaying,
      ),
    );
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final shouldSpin = isPlaying && !reduceMotion;
    if (shouldSpin && !_rotation.isAnimating) {
      _rotation.repeat();
    } else if (!shouldSpin && _rotation.isAnimating) {
      _rotation.stop();
    }

    final size = widget.size;
    return SizedBox(
      width: size * 1.29,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Positioned(
            right: size * .06,
            child: RotationTransition(
              key: const ValueKey('vinyl-record'),
              turns: _rotation,
              child: RepaintBoundary(
                child: CustomPaint(
                  size: Size.square(size * .97),
                  painter: const _VinylGrooves(),
                ),
              ),
            ),
          ),
          Positioned(
            left: 0,
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(13),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x55080815),
                    blurRadius: 22,
                    offset: Offset(0, 8),
                  ),
                ],
              ),
              child: SizedBox.square(
                key: const ValueKey('vinyl-cover'),
                dimension: size,
                child: NowPlayingCover(url: widget.url, radius: 13),
              ),
            ),
          ),
          Positioned(
            top: size * .06,
            right: size * .085,
            child: AnimatedRotation(
              turns: isPlaying ? 0 : -.08,
              alignment: _VinylTonearm.pivot,
              duration:
                  reduceMotion
                      ? Duration.zero
                      : const Duration(milliseconds: 260),
              curve: Curves.easeInOut,
              child: CustomPaint(
                size: Size(size * .20, size * .48),
                painter: const _VinylTonearm(),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _VinylGrooves extends CustomPainter {
  const _VinylGrooves();

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final center = rect.center;
    final radius = rect.width / 2;
    final vinyl =
        Paint()
          ..shader = const SweepGradient(
            colors: [
              Color(0xFF08080D),
              Color(0xFF292831),
              Color(0xFF09090D),
              Color(0xFF24232C),
              Color(0xFF08080D),
            ],
            stops: [0, .24, .53, .80, 1],
          ).createShader(rect);
    canvas.drawCircle(center, radius, vinyl);
    final groove =
        Paint()
          ..style = PaintingStyle.stroke
          ..color = const Color(0x8A000000)
          ..strokeWidth = .65;
    for (var ring = 6; ring < 20; ring++) {
      canvas.drawCircle(center, radius * ring / 20, groove);
    }
    final highlight =
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..color = const Color(0x48BAB5CD)
          ..strokeWidth = 1.2;
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius * .9),
      -.65,
      .72,
      false,
      highlight,
    );
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius * .8),
      2.4,
      .98,
      false,
      highlight,
    );
  }

  @override
  bool shouldRepaint(covariant _VinylGrooves oldDelegate) => false;
}

class _VinylTonearm extends CustomPainter {
  const _VinylTonearm();

  static const pivot = Alignment(.50, -.76);

  @override
  void paint(Canvas canvas, Size size) {
    final hinge = pivot.alongSize(size);
    final end = Offset(size.width * .22, size.height * .90);
    final bend = Offset(size.width * .63, size.height * .69);
    final arm =
        Path()
          ..moveTo(hinge.dx, hinge.dy)
          ..quadraticBezierTo(bend.dx, bend.dy, end.dx, end.dy);
    final metal =
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = size.width * .115
          ..color = const Color(0xFF3A3746);
    canvas.drawPath(arm, metal);
    metal
      ..strokeWidth = size.width * .055
      ..color = const Color(0xFFD7D3E1);
    canvas.drawPath(arm, metal);

    final hardware = Paint()..color = const Color(0xFF373442);
    canvas.drawCircle(hinge, size.width * .16, hardware);
    hardware.color = const Color(0xFFD7D3E1);
    canvas.drawCircle(hinge, size.width * .105, hardware);
    hardware.color = const Color(0xFF797385);
    canvas.drawCircle(hinge, size.width * .045, hardware);

    metal
      ..strokeWidth = size.width * .16
      ..color = const Color(0xFFBEB8CC);
    canvas.drawLine(
      Offset(end.dx + size.width * .12, end.dy - size.width * .18),
      end,
      metal,
    );
  }

  @override
  bool shouldRepaint(covariant _VinylTonearm oldDelegate) => false;
}
