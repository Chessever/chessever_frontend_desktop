import 'package:flutter/widgets.dart';

import 'frame_stats.dart';

/// The example's palette: the app's near-black ground, white ink at a few
/// opacities, and one tonal aqua for state.
abstract final class Ink {
  static const Color ground = Color(0xFF0C0C0E);
  static const Color text = Color(0xEBFFFFFF);
  static const Color dim = Color(0x8AFFFFFF);
  static const Color faint = Color(0x80FFFFFF);
  static const Color accent = Color(0xFFA8E4F0);
}

/// Text that shifts tone on hover; nothing moves.
class Pressable extends StatefulWidget {
  const Pressable({super.key, required this.onTap, required this.builder});

  final VoidCallback onTap;
  final Widget Function(bool hovered) builder;

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: widget.builder(_hover),
      ),
    );
  }
}

/// A set of mutually exclusive options set as plain words; the chosen one
/// is full ink and bold.
class Choice<T> extends StatelessWidget {
  const Choice({
    super.key,
    required this.value,
    required this.options,
    required this.onChanged,
  });

  final T value;
  final Map<T, String> options;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (i, entry) in options.entries.indexed) ...[
          if (i > 0) const SizedBox(width: 16),
          Pressable(
            onTap: () => onChanged(entry.key),
            builder: (hover) {
              final on = entry.key == value;
              return Text(
                entry.value,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: on ? FontWeight.w600 : FontWeight.w400,
                  color: on || hover ? Ink.text : Ink.dim,
                ),
              );
            },
          ),
        ],
      ],
    );
  }
}

/// A switch written as words: the label, then its state in the accent tone.
class Toggle extends StatelessWidget {
  const Toggle({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: () => onChanged(!value),
      builder:
          (hover) => Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: '$label ',
                  style: TextStyle(color: hover ? Ink.text : Ink.dim),
                ),
                TextSpan(
                  text: value ? 'on' : 'off',
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: value ? Ink.accent : Ink.faint,
                  ),
                ),
              ],
            ),
            style: const TextStyle(fontSize: 14),
          ),
    );
  }
}

/// Live frame numbers in tabular figures, so they don't jitter.
class FrameReadout extends StatelessWidget {
  const FrameReadout({
    super.key,
    required this.stats,
    this.interactive = false,
  });

  final FrameStats stats;

  /// A page that moves in bursts (a game being played). Its pauses between
  /// moves would read as slow frames in a frame rate, so it shows what a
  /// frame costs and how many arrived late instead.
  final bool interactive;

  @override
  Widget build(BuildContext context) {
    const figures = [FontFeature.tabularFigures()];
    return ListenableBuilder(
      listenable: stats,
      builder: (context, _) {
        // No frames means nothing is moving: say so instead of showing zeros.
        if (stats.idle) {
          return const Text(
            'idle: no frames drawn',
            style: TextStyle(fontSize: 12.5, color: Ink.faint),
          );
        }
        String ms(double v) => v.toStringAsFixed(1);
        if (interactive) {
          return Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: stats.capacityFps.toStringAsFixed(0).padLeft(3),
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: Ink.text,
                  ),
                ),
                const TextSpan(text: ' fps capable     '),
                TextSpan(
                  text:
                      'frame ${ms(stats.costP50)}/${ms(stats.costP99)} ms     ',
                ),
                TextSpan(text: 'worst ${ms(stats.costMax)} ms     '),
                TextSpan(text: '${stats.late(8.34)} late'),
              ],
            ),
            style: const TextStyle(
              fontSize: 12.5,
              color: Ink.dim,
              fontFeatures: figures,
            ),
          );
        }
        // The drawn rate leads: it is what the screen shows. The requested
        // rate can sit at the display's refresh while the GPU falls behind.
        return Text.rich(
          TextSpan(
            children: [
              TextSpan(
                text: stats.drawnFps.toStringAsFixed(0).padLeft(3),
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: Ink.text,
                ),
              ),
              const TextSpan(text: ' fps drawn     '),
              TextSpan(
                text:
                    'raster ${ms(stats.rasterP50)}/${ms(stats.rasterP95)} ms     ',
              ),
              TextSpan(
                text:
                    'build ${ms(stats.buildP50)}/${ms(stats.buildP95)} ms     ',
              ),
              TextSpan(text: '${stats.fps.toStringAsFixed(0)} requested'),
            ],
          ),
          style: const TextStyle(
            fontSize: 12.5,
            color: Ink.dim,
            fontFeatures: figures,
          ),
        );
      },
    );
  }
}
