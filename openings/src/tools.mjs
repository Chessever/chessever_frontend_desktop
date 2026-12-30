import { themes, themeOf, applyTheme } from './theme.mjs';
import { host, escape as h, icon, fileMode } from './format.mjs';
import { $, $$, on, page, read, save, modal, dialog, selector, copy, toast } from './ui.mjs';
import { branches, treePgn } from './own-lines.mjs';

// A position on ChessEver's own board, its explorer panel open.
export const boardLink = (u) =>
  host + (u ? '/explorer?moves=' + encodeURIComponent(u) : '/analysis?explorer=1');
// ChessEver's own Play from here: its dialog with bots and clocks, on its board.
// The link follows the board. The app reads up to 300 moves; a longer game
// starts from the position alone.
export function playFromHere(board) {
  const link = $('[data-play-here]');
  const update = () => {
    const moves = board.line.prefix;
    const from = moves.length > 300 ? '?fen=' + encodeURIComponent(board.fen) : moves.length ? '?moves=' + moves.join('.') : '';
    link.href = host + '/play' + from;
  };
  link.addEventListener('click', (e) => {
    if (!board.line.status.ended) return;
    e.preventDefault();
    board.note('The game is over here');
  });
  if (fileMode) link.target = '_blank';
  board.watch(update);
  update();
}
export function download(text, title) {
  const a = document.createElement('a');
  a.download = (title || 'chess-opening').replace(/[^a-z0-9]+/gi, '-').toLowerCase() + '.pgn';
  const url = URL.createObjectURL(
    new Blob([text], { type: 'application/x-chess-pgn;charset=utf-8' }),
  );
  a.href = url;
  document.body.append(a);
  a.click();
  a.remove();
  setTimeout(() => URL.revokeObjectURL(url), 3000);
}
export function positionUrl(board) {
  const url = new URL(location.href);
  url.search = '';
  if (board.manual.size)
    url.searchParams.set('marks', board.annotations.join('.'));
  if (board.studyGame) {
    url.hash = 'game=' + board.studyGame;
    return url.href;
  }
  if (/^#games(?:=|$)/.test(url.hash)) {
    url.hash =
      board.u === page.line.u
        ? 'games'
        : 'games=' + (board.u ? board.u.replaceAll(' ', '.') : 'start');
    return url.href;
  }
  if (/^#traps=/.test(url.hash)) return url.href;
  if (board.reference && board.u === board.reference.lines[0].u) {
    url.hash = 'ref=' + board.reference.id;
    return url.href;
  }
  if (board.u !== page.line.u)
    url.hash = board.u ? 'line=' + board.u.replaceAll(' ', '.') : 'start';
  else if (!document.getElementById(url.hash.slice(1))?.matches('[data-section],.tab-anchor'))
    url.hash = '';
  return url.href;
}
export function boardTools(board) {
  const prefs = board.prefs;
  const flags = [
    ['coords', 'Board coordinates'],
    ['targets', 'Legal moves'],
    ['last', 'Last move highlight'],
    ['symbols', 'Move symbols'],
    ['arrows', 'Teaching arrows and circles'],
    ['engineArrow', 'Show best move on the board'],
  ];
  function apply() {
    applyTheme(prefs.theme);
    for (const [key] of flags) board.stage.classList.toggle('no-' + key, !prefs[key]);
    document.body.classList.toggle('no-marks', !prefs.symbols);
    if (![550, 1050, 1550, 2200].includes(prefs.speed)) prefs.speed = 1050;
  }
  apply();
  const repaint = () => {
    apply();
    board.draw();
    board.paintSymbols();
  };
  // Changed in another tab. Saving here must not bring the old ones back.
  window.addEventListener('storage', (e) => {
    if (e.key !== 'chess.openings.board') return;
    Object.assign(prefs, read('board', {}));
    repaint();
  });
  on('[data-settings]', () => {
    const inner = `<h3>Board color</h3><div class="theme-options">${Object.entries(themes)
      .map(
        ([name, [a, b]]) =>
          `<button class="theme-choice" type="button" data-theme="${name}" aria-pressed="${name === themeOf(prefs.theme)}"><i style="--a:${a};--b:${b}"></i>${name}</button>`,
      )
      .join('')}</div>
      ${board.reading ? `<label class="option">Board follows the guide as you scroll<input type="checkbox" name="follow" ${board.reading.on ? 'checked' : ''}></label>` : ''}
      ${flags.map(([key, name]) => `<label class="option">${name}<input type="checkbox" name="${key}" ${prefs[key] ? 'checked' : ''}></label>`).join('')}
      ${selector(
        'speed',
        'Playback speed',
        [
          [550, 'Fast'],
          [1050, 'Normal'],
          [1550, 'Slow'],
          [2200, 'Study'],
        ],
        prefs.speed,
      )}
      <div class="dialog-actions"><button data-close class="primary">Done</button></div>`;
    const body = $('.dialog-body', modal('Board settings', inner));
    const update = () => {
      repaint();
      save('board', prefs);
    };
    on(
      '[data-theme]',
      (b) => {
        prefs.theme = b.dataset.theme;
        update();
        for (const c of $$('[data-theme]', body)) c.setAttribute('aria-pressed', String(c === b));
      },
      'click',
      body,
    );
    on(
      '[name]',
      (b) => {
        if (b.name === 'follow') {
          board.reading.follow(b.checked);
          return;
        }
        prefs[b.name] = b.name === 'speed' ? +b.value : b.checked;
        update();
      },
      'change',
      body,
    );
  });
  // With lines of their own the file has all of them, otherwise the moves on the
  // board.
  const pgn = () => {
    const tree = board.keeps && board.own.lines.length && board.tree;
    return tree && branches(tree)
      ? treePgn(tree, page.title)
      : board.line.export(page.title, board.annotations);
  };
  function share() {
    if (fileMode) {
      const body = modal(
        'Share position',
        `<p>Copy this position into a chess app or save your moves as a PGN file.</p>
      <div class="fen-block">${h(board.fen)}</div><div class="dialog-actions">
      <button data-copy-fen class="secondary">${icon('copy', 16)} Copy FEN</button>
      <button class="primary" data-file-pgn>${icon('download', 16)} Save PGN</button></div>`,
      );
      $('[data-copy-fen]', body).onclick = () => {
        dialog.close();
        copy(board.fen, 'FEN copied');
      };
      $('[data-file-pgn]', body).onclick = () => {
        dialog.close();
        download(pgn(), page.id || page.title);
      };
      return;
    }
    const link = positionUrl(board);
    const body = modal(
      'Share position',
      `<p>${board.manual.size ? 'This link includes your arrows and circles.' : 'Anyone with access to this site can open the position on the board.'}</p><input type="text" aria-label="Position link" class="field" readonly value="${h(link)}">
     <div class="dialog-actions">${navigator.share ? `<button data-native-share class="secondary">${icon('share-2', 16)} Share</button>` : ''}
     <button class="primary" data-copy-link>${icon('link', 17)} Copy link</button></div>`,
    );
    const input = $('input', body);
    input.onclick = () => input.select();
    $('[data-copy-link]', body).onclick = () => {
      dialog.close();
      copy(link, 'Position link copied');
    };
    if (navigator.share)
      $('[data-native-share]', body).onclick = async () => {
        try {
          await navigator.share({ url: link, title: page.title });
          dialog.close();
        } catch (err) {
          if (err.name !== 'AbortError') {
            dialog.close();
            copy(link, 'Position link copied');
          }
        }
      };
  }
  on('[data-share]', share);
  on('[data-board-tools]', () => {
    board.stop();
    const actions = [
      ['link', 'Share this position', share],
      ['copy', 'Copy FEN', () => copy(board.fen, 'FEN copied')],
      [
        'clipboard',
        'Copy PGN',
        () => copy(pgn(), 'PGN copied'),
      ],
      [
        'download',
        'Download PGN',
        () => download(pgn(), page.id || page.title),
      ],
    ];
    if (board.keeps && board.own.lines.length) {
      if (board.own.has(board.u) && !(board.seed + ' ').startsWith(board.u + ' ') && board.u)
        actions.push(['trash-2', 'Delete this move and what follows', () => board.removeMove()]);
      actions.push([
        'x',
        'Clear my moves',
        () => {
          board.clearOwn();
          toast('Your moves are cleared');
        },
      ]);
    }
    if (matchMedia('(max-width: 860px)').matches) {
      const collapsed = board.stage.classList.contains('compact');
      actions.push([
        collapsed ? 'panel-top-open' : 'panel-top-close',
        collapsed ? 'Show board' : 'Hide board while reading',
        () => board.stage.classList.toggle('compact'),
      ]);
      // The video line has no room of its own here until there is a video.
      const video = $('[data-add-video]');
      if (video) actions.unshift(['video', 'Add video', () => video.click()]);
    }
    const body = modal(
      'Position tools',
      actions
        .map(
          ([ico, text], i) =>
            `<button class="menu-link" data-tool="${i}">${icon(ico, 17)}${text}<span></span></button>`,
        )
        .join('') +
        `<a class="menu-link" href="${boardLink(board.u)}" target="_blank" rel="noopener">${icon('compass', 17)} Open on the analysis board ${icon('arrow-up-right', 16)}</a>
        <button type="button" class="menu-link only-keys" data-shortcuts>${icon('keyboard', 17)} Keyboard shortcuts <span></span></button>
        <a class="menu-link" href="/openings/credits">${icon('info', 17)} Sources &amp; licenses <span></span></a><div class="fen-block">${h(board.fen)}</div>`,
    );
    for (const b of $$('[data-tool]', body))
      b.onclick = () => {
        dialog.close();
        actions[+b.dataset.tool][2]();
      };
  });
}
