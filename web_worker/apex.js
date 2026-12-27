// Only the public Worker owns match storage. Compatibility deployments
// keep the same request handler without exporting an unbound object class.
export { default } from './index.js';
export { RankingsMatch } from './rankings_match.js';
