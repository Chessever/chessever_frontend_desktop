/**
 * chessground's DOM, drawn without chessground.
 *
 * Every board on this site is `@lichess-org/chessground`, the same library the
 * desktop and phone apps use (flutter-chessground is its port). chessground is
 * imperative and reads `window` the moment it is constructed, so it can only
 * start inside an effect. Until then — the server render, the frames before
 * hydration, a wall card still waiting its turn in `mount-queue.ts` — the board
 * is this string: the exact elements chessground itself would have produced
 * (`cg-container > cg-board > square + piece`, `coords > coord`), with the same
 * class names, so ONE stylesheet paints both and the hand-over is invisible.
 *
 * Content is visible by default. A board is never an empty box waiting for a
 * script: if chessground never starts, this is still the right position.
 *
 * Positions use percentage translates of the element's own size (a piece is
 * 12.5% of the board, so `translate(400%, 700%)` is file e, rank 1 from White's
 * side). chessground uses pixels from its measured bounds; the geometry is the
 * same.
 */

export type BoardColor = 'white' | 'black';

export type Role = 'pawn' | 'knight' | 'bishop' | 'rook' | 'queen' | 'king';

/** chessground's own key type: `a1` … `h8`. */
export type Key = `${'a' | 'b' | 'c' | 'd' | 'e' | 'f' | 'g' | 'h'}${'1' | '2' | '3' | '4' | '5' | '6' | '7' | '8'}`;

export interface StaticPiece {
  readonly key: Key;
  readonly color: BoardColor;
  readonly role: Role;
}

const FILES = 'abcdefgh';

const ROLE_OF: Readonly<Record<string, Role>> = {
  p: 'pawn',
  n: 'knight',
  b: 'bishop',
  r: 'rook',
  q: 'queen',
  k: 'king',
};

export function isKey(value: string | null | undefined): value is Key {
  return (
    typeof value === 'string' &&
    value.length === 2 &&
    value.charCodeAt(0) >= 97 &&
    value.charCodeAt(0) <= 104 &&
    value.charCodeAt(1) >= 49 &&
    value.charCodeAt(1) <= 56
  );
}

/**
 * The placement field of a FEN, as chessground's pieces.
 *
 * Tolerant, like `fen.ts`: a truncated placement yields the squares that parsed
 * rather than throwing, because a render crash blanks the whole wall while one
 * frame of a slightly wrong board is recovered by the next update.
 */
export function readPieces(fen: string | null | undefined): StaticPiece[] {
  if (!fen) return [];
  const placement = fen.trim().split(/\s+/)[0];
  if (!placement) return [];
  const out: StaticPiece[] = [];
  let rank = 7;
  let file = 0;
  for (const c of placement) {
    if (c === '/') {
      rank -= 1;
      file = 0;
      if (rank < 0) break;
      continue;
    }
    const skip = c.charCodeAt(0) - 48;
    if (skip >= 1 && skip <= 8) {
      file += skip;
      continue;
    }
    const role = ROLE_OF[c.toLowerCase()];
    if (role && file <= 7 && rank >= 0) {
      out.push({
        key: `${FILES[file]}${rank + 1}` as Key,
        color: c === c.toLowerCase() ? 'black' : 'white',
        role,
      });
      file += 1;
    }
  }
  return out;
}

/** `e2e4` / `e7e8q` → chessground's `lastMove` pair. Undefined when absent. */
export function uciToKeys(uci: string | null | undefined): [Key, Key] | undefined {
  if (!uci || uci.length < 4) return undefined;
  const from = uci.slice(0, 2);
  const to = uci.slice(2, 4);
  return isKey(from) && isKey(to) ? [from, to] : undefined;
}

/** Side to move from a FEN; White when the field is missing. */
export function fenTurn(fen: string | null | undefined): BoardColor {
  const field = fen?.trim().split(/\s+/)[1];
  return field === 'b' ? 'black' : 'white';
}

/** Placement field only — the part chessground compares when it diffs. */
export function placementOf(fen: string | null | undefined): string {
  return fen?.trim().split(/\s+/)[0] ?? '';
}

/** Where a square sits, in units of one square from the board's top-left. */
export function squareCell(key: Key, orientation: BoardColor): { x: number; y: number } {
  const file = key.charCodeAt(0) - 97;
  const rank = key.charCodeAt(1) - 49;
  return orientation === 'white' ? { x: file, y: 7 - rank } : { x: 7 - file, y: rank };
}

function translate(key: Key, orientation: BoardColor): string {
  const { x, y } = squareCell(key, orientation);
  return `transform:translate(${x * 100}%,${y * 100}%)`;
}

export interface StaticBoardInput {
  readonly fen: string | null | undefined;
  readonly orientation: BoardColor;
  readonly lastMove?: readonly Key[] | null;
  /** The king's square, when the side to move is in check. */
  readonly check?: Key | null;
  readonly coordinates?: boolean;
  /** chessground's `highlight.custom`: extra classes on extra squares. */
  readonly custom?: ReadonlyMap<Key, string> | null;
}

/**
 * chessground's coordinate strips, element for element (`wrap.ts`
 * `renderCoords`), including which label is "light" — CSS colours them by it.
 */
function coordsHtml(orientation: BoardColor): string {
  const black = orientation === 'black' ? ' black' : '';
  const strip = (labels: readonly string[], cls: string, first: BoardColor) =>
    `<coords class="${cls}">${labels
      .map((label, i) => {
        const light = i % 2 === (first === 'white' ? 0 : 1);
        return `<coord class="coord-${light ? 'light' : 'dark'}">${label}</coord>`;
      })
      .join('')}</coords>`;
  // Ranks on the right (chessground's default `ranksPosition`), so the first
  // label is light exactly when the board is seen from White's side.
  const ranks = strip(['1', '2', '3', '4', '5', '6', '7', '8'], `ranks${black}`, orientation === 'white' ? 'white' : 'black');
  const files = strip(['a', 'b', 'c', 'd', 'e', 'f', 'g', 'h'], `files${black}`, orientation === 'white' ? 'black' : 'white');
  return ranks + files;
}

/**
 * The board as chessground would draw it, as a string for
 * `dangerouslySetInnerHTML` (chessground's element names are not React's to
 * render, and a string keeps a wall of them cheap).
 *
 * Squares come before pieces, as chessground inserts them.
 */
export function staticBoardHtml(input: StaticBoardInput): string {
  const { orientation } = input;
  const squares = new Map<Key, string>();
  const mark = (key: Key, cls: string) => {
    const prev = squares.get(key);
    squares.set(key, prev ? `${prev} ${cls}` : cls);
  };
  for (const key of input.lastMove ?? []) mark(key, 'last-move');
  if (input.check) mark(input.check, 'check');
  for (const [key, cls] of input.custom ?? []) mark(key, cls);

  let board = '';
  for (const [key, cls] of squares) {
    board += `<square class="${cls}" style="${translate(key, orientation)}"></square>`;
  }
  for (const piece of readPieces(input.fen)) {
    board += `<piece class="${piece.color} ${piece.role}" style="${translate(piece.key, orientation)}"></piece>`;
  }
  return `<cg-container><cg-board>${board}</cg-board>${input.coordinates ? coordsHtml(orientation) : ''}</cg-container>`;
}
