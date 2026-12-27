// Writes one JSON line per Node test, then a `done` line, for run_tests.py.
export default async function* report(source) {
  for await (const { type, data } of source) {
    if (type !== 'test:pass' && type !== 'test:fail') continue;
    const skipped = data.skip !== undefined || data.todo !== undefined;
    const error = data.details?.error;
    yield `${JSON.stringify({
      type: 'test',
      file: data.file ?? data.name,
      name: data.name,
      result: skipped ? 'skip' : type === 'test:fail' ? 'fail' : 'pass',
      ms: Math.round(data.details?.duration_ms ?? 0),
      error: error ? String(error.cause?.stack ?? error.stack ?? error) : '',
    })}\n`;
  }
  yield `${JSON.stringify({ type: 'done' })}\n`;
}
