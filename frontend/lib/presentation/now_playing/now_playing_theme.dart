import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../services/image_headers.dart' show proxyImageUrl;
import '../../services/player_controller.dart';
import '../../services/theme_controller.dart';

final playerArtworkUrlProvider = Provider<String?>((ref) {
  final url = ref.watch(
    playerControllerProvider.select((state) {
      final artwork = state.artworkUrl;
      return artwork == null || artwork.isEmpty
          ? state.currentSong?.picUrl
          : artwork;
    }),
  );
  return url == null || url.isEmpty ? null : proxyImageUrl(url);
});

final playerAccentProvider = Provider<Color>((ref) {
  final url = ref.watch(playerArtworkUrlProvider);
  final seed = ref.watch(
    themeControllerProvider.select(
      (state) => state.artworkUrl == url ? state.seedColor : null,
    ),
  );
  if (url == null || seed == null) return const Color(0xFF5C465E);
  final shade = HSLColor.fromColor(seed);
  final muted = shade.withLightness(shade.lightness.clamp(.24, .55));
  return SolaraColors.vivid(seed, fallback: muted.toColor());
});

final _playerPopupThemeProvider = Provider<ThemeData>((ref) {
  final accent = ref.watch(playerAccentProvider);
  final scheme = ColorScheme.fromSeed(
    seedColor: accent,
    brightness: Brightness.dark,
  );
  Color tint(double opacity) => Color.alphaBlend(
    accent.withValues(alpha: opacity),
    const Color(0xFF17171D),
  );
  return ThemeData.from(
    colorScheme: scheme.copyWith(
      surface: tint(.24),
      surfaceContainer: tint(.28),
      surfaceContainerHigh: tint(.33),
      surfaceContainerHighest: tint(.38),
    ),
  );
});

class PlayerPopupTheme extends ConsumerWidget {
  const PlayerPopupTheme({super.key, required this.child});

  final Widget child;

  static bool appliesTo(BuildContext context) =>
      context.findAncestorWidgetOfExactType<PlayerPopupTheme>() != null;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return AnimatedTheme(
      data: ref.watch(_playerPopupThemeProvider),
      duration:
          MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 300),
      child: child,
    );
  }
}

Future<T?> showPlayerPopup<T>(
  BuildContext context,
  WidgetBuilder builder, {
  BoxConstraints? constraints,
}) {
  return showModalBottomSheet<T>(
    context: context,
    barrierColor: const Color(0x66000000),
    backgroundColor: Colors.transparent,
    elevation: 0,
    isScrollControlled: true,
    showDragHandle: false,
    useSafeArea: true,
    constraints: constraints,
    builder:
        (_) => PlayerPopupTheme(
          child: Builder(
            builder:
                (context) => Material(
                  color: Theme.of(context).colorScheme.surface,
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(24),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Builder(builder: builder),
                ),
          ),
        ),
  );
}

void showPlaybackFeedback(
  BuildContext context,
  String message, {
  bool fromPlayer = false,
}) {
  final messenger = ScaffoldMessenger.of(context);
  if (!fromPlayer && !PlayerPopupTheme.appliesTo(context)) {
    messenger.showSnackBar(SnackBar(content: Text(message)));
    return;
  }
  messenger.showSnackBar(
    SnackBar(
      backgroundColor: Colors.transparent,
      padding: EdgeInsets.zero,
      elevation: 0,
      content: PlayerPopupTheme(
        child: Builder(
          builder: (context) {
            final colors = Theme.of(context).colorScheme;
            return ColoredBox(
              color: colors.surfaceContainerHigh,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 14,
                ),
                child: Text(message, style: TextStyle(color: colors.onSurface)),
              ),
            );
          },
        ),
      ),
    ),
  );
}
