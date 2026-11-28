import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:palette_generator/palette_generator.dart';
import 'image_headers.dart' show proxyImageUrl;

const artworkCacheWidth = 640;

class ThemeState {
  final Color seedColor;
  final String? artworkUrl;

  const ThemeState({required this.seedColor, required this.artworkUrl});

  static ThemeState initial() {
    return const ThemeState(seedColor: Color(0xFF222222), artworkUrl: null);
  }
}

class ThemeController extends StateNotifier<ThemeState> {
  ThemeController() : super(ThemeState.initial());

  String? _requestedArtworkUrl;

  Future<void> updateFromArtwork(String? url) async {
    if (url == null || url.isEmpty) return;
    final artworkUrl = proxyImageUrl(url);
    if (artworkUrl == _requestedArtworkUrl) return;
    if (artworkUrl == state.artworkUrl) {
      _requestedArtworkUrl = null;
      return;
    }
    _requestedArtworkUrl = artworkUrl;

    try {
      final palette = await PaletteGenerator.fromImageProvider(
        ResizeImage(NetworkImage(artworkUrl), width: artworkCacheWidth),
        maximumColorCount: 12,
        filters: const [],
      );
      if (!mounted || _requestedArtworkUrl != artworkUrl) return;
      final dominant = palette.dominantColor;
      if (dominant == null) return;
      final accent =
          palette.paletteColors.where((swatch) {
            final hsl = HSLColor.fromColor(swatch.color);
            return swatch.population >= dominant.population * .08 &&
                hsl.saturation >= .22 &&
                hsl.lightness >= .10 &&
                hsl.lightness <= .90;
          }).firstOrNull;
      state = ThemeState(
        seedColor: (accent ?? dominant).color,
        artworkUrl: artworkUrl,
      );
    } catch (_) {
      return;
    } finally {
      if (_requestedArtworkUrl == artworkUrl) _requestedArtworkUrl = null;
    }
  }
}

final themeControllerProvider =
    StateNotifierProvider<ThemeController, ThemeState>(
      (ref) => ThemeController(),
    );
