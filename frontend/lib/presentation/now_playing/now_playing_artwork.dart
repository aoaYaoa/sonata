import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../widgets/brand_placeholder.dart';

const _artworkCacheWidth = 640;

class NowPlayingBackdrop extends StatelessWidget {
  const NowPlayingBackdrop({super.key, required this.coverUrl});

  final String? coverUrl;

  @override
  Widget build(BuildContext context) {
    final url = coverUrl;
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
                  Color(0xFF30334D),
                  Color(0xFF232131),
                  Color(0xFF12121E),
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
                  cacheWidth: _artworkCacheWidth,
                  fit: BoxFit.cover,
                  opacity: const AlwaysStoppedAnimation(.28),
                  errorBuilder: (_, __, ___) => const SizedBox.expand(),
                ),
              ),
            ),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: Alignment(-.85, .25),
                radius: .92,
                colors: [
                  Color(0x635C465E),
                  Color(0x2D574259),
                  Colors.transparent,
                ],
                stops: [0, .54, 1],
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
    const placeholder = ColoredBox(
      color: Color(0xFF282538),
      child: BrandPlaceholder(),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child:
          artwork == null
              ? placeholder
              : Image.network(
                artwork,
                fit: BoxFit.cover,
                cacheWidth: _artworkCacheWidth,
                errorBuilder: (_, __, ___) => placeholder,
                frameBuilder:
                    (_, child, frame, synchronous) =>
                        synchronous || frame != null ? child : placeholder,
              ),
    );
  }
}
