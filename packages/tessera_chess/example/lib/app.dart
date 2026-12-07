import 'package:flutter/widgets.dart';
import 'package:tessera_chess/tessera_chess.dart';

import 'bench.dart';
import 'frame_stats.dart';
import 'playground.dart';
import 'ui.dart';

Future<void> runTesseraExample() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Load the surface and effect shaders before the first board paints.
  await TesseraShaders.load();
  runApp(TesseraExample(config: BenchConfig.fromUri(Uri.base)));
}

class TesseraExample extends StatelessWidget {
  const TesseraExample({super.key, required this.config});

  final BenchConfig config;

  @override
  Widget build(BuildContext context) {
    return WidgetsApp(
      title: 'Tessera',
      color: Ink.ground,
      debugShowCheckedModeBanner: false,
      textStyle: const TextStyle(fontFamily: 'Geist', color: Ink.text),
      builder: (context, _) => _Shell(config: config),
    );
  }
}

class _Shell extends StatefulWidget {
  const _Shell({required this.config});

  final BenchConfig config;

  @override
  State<_Shell> createState() => _ShellState();
}

class _ShellState extends State<_Shell> {
  final FrameStats _stats = FrameStats();
  late String _page = widget.config.page == 'board' ? 'board' : 'feed';

  @override
  void dispose() {
    _stats.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: Ink.ground,
      child: DefaultTextStyle(
        style: const TextStyle(fontFamily: 'Geist', color: Ink.text),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(28, 22, 28, 18),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  const Text(
                    'Tessera',
                    style: TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.2,
                    ),
                  ),
                  const SizedBox(width: 36),
                  Choice<String>(
                    value: _page,
                    options: const {'feed': 'Feed benchmark', 'board': 'Board'},
                    onChanged: (v) => setState(() => _page = v),
                  ),
                  const SizedBox(width: 56),
                  FrameReadout(stats: _stats, interactive: _page == 'board'),
                ],
              ),
            ),
            Expanded(
              child:
                  _page == 'feed'
                      ? FeedBench(config: widget.config, stats: _stats)
                      : Playground(stats: _stats),
            ),
          ],
        ),
      ),
    );
  }
}
