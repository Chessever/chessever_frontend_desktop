# ChessEver Diwali characters

Twelve original animated GLB assets, authored for ChessEver from the user's Diwali
chess reference: diya pawns, lit palace-tower rooks, caparisoned horse knights,
lantern bishops, a queen in a lehenga and dupatta, and a king in a sherwani
with a sceptre. White is ivory, saffron and gold; Black is plum, magenta and gold.

These are new procedural sculptures and a procedurally painted texture atlas, not
downloaded mesh packs. No reference-image pixels or third-party model/texture art
are included. The output may be used, modified and redistributed commercially
with ChessEver; existing library licenses remain intact.

Source: `scripts/generate-diwali-assets.mjs` in the repository.
Regenerate: `npm run generate:diwali-assets`.
Check reproducibility: `node scripts/generate-diwali-assets.mjs --check`.
Preview: `npm run preview:diwali-assets -- --still-only` (add `--royals` for close-ups).

`manifest.json` records provenance, SHA-256 hashes and animation/geometry budgets.
`contact-sheet.webp` and `royal-closeups.webp` are rendered from these same GLBs.
The runtime downloads only the twelve GLBs when Diwali is selected; previews
and the manifest are not imported into page JavaScript.

Each file has two skinned meshes (glazed sculpt and festival light) and three
clips: `idle`, `move`, `capture`. The base is anchored. Black models face the
opposite side to White models. All twelve share one 1024² atlas of 128 KB-class
tiles (faces, brocade, borders, lotus friezes, metal, gems).
