// Gamebase never stops a count and has no time limit for one. A reader who
// steps through positions with a year or a rating set would leave one running
// at every stop, up to minutes each. These limits hold per Worker instance.
const SLOTS = 2;
// A count whose end nobody heard keeps its place this long.
const HELD = 180000;
// The Worker itself waits this long for a count with a filter.
const LONGEST = 95000;
// After this an unfiltered read may be lost with the visitor who asked it.
const JOINED = 20000;
const REMEMBERED = 60000;
// An unfiltered read is quick, and the page offers to try it again.
const REMEMBERED_PLAIN = 5000;

// What the reader has set. The lists of strong players have a rating of their
// own, which the Worker adds.
export const isFiltered = (params) => params.has('yearFrom') || params.has('minRating');

const refused = (retry) => Object.assign(Error('Too many filtered reads'), { code: 429, retry });
// Whether Gamebase itself has answered, so that nothing is running there: not
// after a timeout (its code is below 100), nor when a gateway between us gave up.
const isAnswered = (error) => error?.code >= 400 && error.code <= 503 && error.code !== 502;

function within(answer, ms, lost) {
  let timer;
  const late = new Promise((done) => {
    timer = setTimeout(done, ms, lost);
  });
  return Promise.race([answer, late]).finally(() => clearTimeout(timer));
}

export function createGuard(now = Date.now) {
  const running = new Map();
  const failed = new Map();

  const forget = () => {
    for (const [key, read] of running) if (now() - read.since >= HELD) running.delete(key);
    for (const [key, { until }] of failed) if (until <= now()) failed.delete(key);
  };
  const slotsTaken = () => [...running.values()].filter((read) => read.filtered).length;

  function start(key, filtered, ask, keep) {
    const read = { since: now(), filtered };
    const end = () => {
      if (running.get(key) === read) running.delete(key);
    };
    read.answer = ask().then(
      (result) => {
        end();
        return result;
      },
      (error) => {
        if (!filtered || isAnswered(error)) end();
        const longest = filtered ? REMEMBERED : REMEMBERED_PLAIN;
        const wait = Math.min(longest, error?.retry * 1000 || longest);
        failed.set(key, { error, until: now() + wait });
        throw error;
      },
    );
    running.set(key, read);
    // The answer is worth keeping when the visitor has moved on.
    keep(read.answer.catch(() => {}));
    return read.answer;
  }

  // One upstream read for everybody who asks [key] at the same time. [admit]
  // says whether this visitor may start one more filtered read.
  return async function read(key, { filtered, admit, keep }, ask) {
    const lost = Symbol('lost');
    let admitted = !filtered;
    for (;;) {
      forget();
      const failure = failed.get(key);
      if (failure) throw failure.error;
      const other = running.get(key);
      const left = other ? (filtered ? LONGEST : JOINED) - (now() - other.since) : 0;
      if (left > 0) {
        const result = await within(other.answer, left, lost);
        if (result !== lost) return result;
        continue;
      }
      if (filtered && (running.has(key) || slotsTaken() >= SLOTS)) throw refused('30');
      if (admitted) return start(key, filtered, ask, keep);
      if (!(await admit())) throw refused('60');
      admitted = true;
    }
  };
}
