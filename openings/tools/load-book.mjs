import { readFileSync as read } from 'node:fs';
import { gunzipSync } from 'node:zlib';

export function loadBook() {
  const book = JSON.parse(gunzipSync(read('data/book.json.gz')));
  // "Covered" in the source includes related move orders. Only collapse
  // a name into a guide when the board AND its notation are identical.
  for (const item of Object.values(book.entries)) {
    // Small slips in the names of the source: "with .. d6", "4. Bg5", "System3".
    item.title = item.title
      .replace(/\.\. (?=\w)/g, '...')
      .replace(/(\d\.) (?=[A-Z])/g, '$1')
      .replace(/(?<=[a-z]{4})\d$/, '');
    if (item.covered && item.lines[0].u !== book.entries[item.covered].lines[0].u)
      delete item.covered;
  }
  return book;
}
