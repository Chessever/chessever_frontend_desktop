import { resource, moveText } from './format.mjs';
import { sanFrom } from './chess.mjs';
import { analysisLine, barFor } from './evaluation.mjs';
import { $, on, read, save, toast, isTyping, dialog, label } from './ui.mjs';
import { verdict } from './verdict.mjs';
import { isTheory } from './explorer.mjs';

// Stockfish in the browser: the bar beside the board and the lines under it.
export function engine(board) {
  const toggle = $('[data-engine]');
  const output = $('#engine-lines');
  const depth = $('#depth');
  const bar = $('#bar');
  const badge = $('b', bar);
  const rows = [...output.querySelectorAll('[data-pv]')];
  let enabled = read('engine', true),
    paused = false,
    ready = false,
    failed = false,
    lines = [];
  let timer, renderTimer, bootTimer, worker, job, queued;
  const memo = new Map();
  // Finished looks at positions, by path, to compare a move with what was there
  // before it.
  const looks = new Map();
  let shown = '';
  const active = () => enabled && !paused && !failed;
  function fail() {
    if (failed) return;
    failed = true;
    enabled = false;
    shutdown();
    paintState();
    toast(
      navigator.onLine
        ? 'Stockfish couldn’t start in this browser.'
        : 'No connection. The engine starts when you are back online.',
    );
  }
  function shutdown() {
    for (const id of [timer, bootTimer, renderTimer]) clearTimeout(id);
    renderTimer = null;
    worker?.terminate();
    worker = null;
    ready = false;
    job = null;
    queued = null;
  }
  function paintState() {
    const visible = enabled;
    toggle.setAttribute('aria-checked', String(visible));
    label(toggle, enabled ? 'Turn the engine off (E)' : 'Turn the engine on (E)');
    board.stage.classList.toggle('no-eval', !visible);
    output.hidden = !visible;
    if (!visible) board.preview();
  }
  // Fill the bar to a share of white and put the score where the colors meet.
  function paintBar(share, text, name) {
    bar.style.setProperty('--white', share + '%');
    badge.textContent = text;
    badge.classList.toggle('long', text.length > 4);
    // The halfway mark gives way to the score when the two would touch.
    bar.classList.toggle('level', (Math.abs(share - 50) / 100) * bar.offsetHeight < 13);
    bar.setAttribute('aria-label', name);
  }
  function clear() {
    lines = [];
    board.bestMove('');
    depth.textContent = '';
    renderLines();
  }
  let holding = false;
  function renderLines(message = '') {
    clearTimeout(renderTimer);
    renderTimer = null;
    // An update between a press and its release must not change the line.
    if (holding && lines.length) {
      renderTimer = setTimeout(renderLines, 120);
      return;
    }
    for (const [i, b] of rows.entries()) {
      const l = lines[i];
      let text = '';
      try {
        if (l) text = moveText(sanFrom(board.fen, l.moves), board.line.ply);
      } catch {
        // A line for the position before this one.
      }
      b.disabled = !text;
      b.title = text && 'Play ' + text;
      b.dataset.moves = text ? l.moves.join(' ') : '';
      $('b', b).textContent = text ? l.display : i || message ? '' : '…';
      $('span', b).textContent = text || (i ? '' : message);
    }
  }
  function render() {
    const line = lines[0];
    if (line) {
      if (line.depth >= 9) board.bestMove(line.moves[0]);
      depth.textContent = 'depth ' + line.depth;
      paintBar(
        line.height,
        line.badge,
        'Evaluation for White ' + line.display + ', depth ' + line.depth,
      );
    }
    if (!renderTimer) renderTimer = setTimeout(renderLines, 100);
  }
  function send(message) {
    worker?.postMessage(message);
  }
  function stop() {
    if (job && !job.cancel) {
      job.cancel = true;
      send('stop');
    }
  }
  function keep(path, found) {
    if (!found[0] || found[0].depth < 12) return;
    if (looks.size > 300) looks.delete(looks.keys().next().value);
    looks.set(path, found.map(({ moves, cp, mate }) => ({ m: moves, cp, mate })));
  }
  // Give the move on the board its symbol. When the position before it was not
  // looked at yet, the engine does that next, out of sight.
  async function judge() {
    const { line, u: path } = board;
    const { ply } = line;
    if (!ply || !board.prefs.symbols || board.verdicts.has(path)) return;
    const at = (n) => {
      const lines = looks.get(line.moves.slice(0, n).join(' '));
      return lines && { fen: line.states[n], lines };
    };
    const after = at(ply),
      before = at(ply - 1);
    if (!after) return;
    if (!before) {
      if (!active() || job || queued) return;
      queued = {
        path: line.moves.slice(0, ply - 1).join(' '),
        turn: ply % 2 ? 'w' : 'b',
        lines: [],
        quiet: true,
        for: path,
      };
      pump();
      return;
    }
    const code = verdict({
      before,
      after,
      u: line.last,
      pre: ply > 1 ? at(ply - 2) : null,
      last: line.moves[ply - 2],
      error: board.verdicts.get(line.moves.slice(0, ply - 1).join(' ')),
      ply: ply - 1,
    });
    // Everyone plays the known opening moves. Only a real mistake is marked.
    const theory = !'mb'.includes(code || '-') && (await isTheory(line).catch(() => true));
    board.setVerdict(path, theory ? '' : code);
  }
  function pump() {
    if (!ready || job || !queued || !active()) return;
    job = queued;
    queued = null;
    // The full prefix matters for repetitions. A FEN alone loses them.
    send('position startpos' + (job.path ? ' moves ' + job.path : ''));
    send(job.quiet ? 'go depth 14 movetime 3000' : 'go depth 16 movetime 8500');
  }
  function receive(event) {
    for (const line of String(event.data).split(/[\r\n]+/)) {
      if (line === 'uciok') {
        send('setoption name Hash value 16');
        send('setoption name MultiPV value 3');
        send('isready');
      } else if (line === 'readyok') {
        clearTimeout(bootTimer);
        ready = true;
        pump();
      } else if (line.startsWith('bestmove')) {
        const done = job;
        job = null;
        if (done && !done.cancel && done.quiet) {
          keep(done.path, done.lines);
          if (done.for === board.u) judge();
        } else if (done && !done.cancel && done.path === board.u && lines[0]) {
          if (memo.size > 48) memo.delete(memo.keys().next().value);
          memo.set(done.path, lines.slice());
          keep(done.path, lines);
          judge();
        }
        pump();
      } else if (job?.quiet) {
        const parsed = analysisLine(line, job.turn);
        if (parsed && parsed.index < 3) job.lines[parsed.index] = parsed;
      } else if (job && !job.cancel && job.path === board.u && active()) {
        const parsed = analysisLine(line, board.line.turn);
        if (!parsed || parsed.index > 2) continue;
        lines[parsed.index] = parsed;
        render();
      }
    }
  }
  function initialize() {
    try {
      worker = new Worker(resource('stockfish/stockfish-19-lite-single.js'));
      worker.onmessage = receive;
      worker.onerror = fail;
      bootTimer = setTimeout(fail, 25000);
      send('uci');
    } catch {
      fail();
    }
  }
  function analyze() {
    clearTimeout(timer);
    queued = null;
    if (!active() || (board.playing && !board.pace)) {
      stop();
      clear();
      return;
    }
    const path = board.u;
    if (job?.path === path && !job.cancel && !job.quiet) return;
    stop();
    keep(shown, lines);
    shown = path;
    clear();
    const { ended, mate, text } = board.line.status;
    if (ended) {
      const white = board.line.turn === 'b';
      paintBar(barFor(mate ? (white ? 10 : -10) : 0), mate ? '#' : '0.0', text);
      renderLines(mate ? 'Checkmate' : 'Draw');
      looks.set(path, [mate ? { m: [], mate: white ? 1 : -1 } : { m: [], cp: 0 }]);
      judge();
      return;
    }
    if (memo.has(path)) {
      lines = memo.get(path).slice();
      render();
      renderLines();
      judge();
      return;
    }
    badge.textContent = '…';
    timer = setTimeout(() => {
      if (path !== board.u || !active() || (board.playing && !board.pace)) return;
      queued = { path, cancel: false };
      if (!worker) initialize();
      else pump();
    }, 145);
  }
  function toggleEngine() {
    failed = false;
    enabled = !enabled;
    save('engine', enabled);
    if (!enabled) shutdown();
    paintState();
    analyze();
  }
  on('[data-engine]', toggleEngine);
  window.addEventListener('online', () => {
    if (!failed && !(worker && !ready)) return;
    shutdown();
    failed = false;
    enabled = true;
    paintState();
    analyze();
  });
  output.addEventListener('pointerdown', () => {
    holding = true;
  });
  for (const event of ['pointerup', 'pointercancel', 'blur']) {
    window.addEventListener(event, () => {
      holding = false;
    });
  }
  on('[data-pv]', (b) => {
    if (!b.dataset.moves) return;
    const start = board.line.ply;
    board.load(board.line.prefix.concat(b.dataset.moves.split(' ')), start + 1, '', true);
  });
  on('[data-pv]', (b) => board.preview(b.dataset.moves?.slice(0, 4)), 'pointerover');
  on('[data-pv]', (b) => board.preview(b.dataset.moves?.slice(0, 4)), 'focusin');
  on('[data-pv]', () => board.preview(), 'focusout');
  output.addEventListener('pointerleave', () => board.preview());
  document.addEventListener('keydown', (e) => {
    if (dialog.open || e.ctrlKey || e.altKey || e.metaKey || isTyping(e.target)) return;
    if (e.key.toLowerCase() === 'e') {
      e.preventDefault();
      if (!e.repeat) toggleEngine();
    }
  });
  document.addEventListener('visibilitychange', () => {
    paused = document.hidden;
    analyze();
  });
  window.addEventListener('pagehide', shutdown);
  window.addEventListener('pageshow', (e) => {
    if (e.persisted) analyze();
  });
  board.watch(analyze);
  board.onPlay = analyze;
  paintState();
  analyze();
}
