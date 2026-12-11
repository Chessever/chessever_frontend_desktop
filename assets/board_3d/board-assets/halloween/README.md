# ChessEver Halloween characters

Twelve original animated GLB assets, authored for ChessEver from the user's Halloween
chess reference. These are new procedural sculptures and textures, not downloaded
mesh packs or the geometric integration fixtures.

The output may be used, modified and redistributed commercially with ChessEver.
No reference-image pixels or third-party model/texture art are included. This
permission concerns the new generated art; existing library licenses remain intact.

Source: `scripts/generate-halloween-assets.mjs` in the repository.
Regenerate: `npm run generate:halloween-assets`.
Check reproducibility: `node scripts/generate-halloween-assets.mjs --check`.
Preview: `npm run preview:halloween-assets`.

`manifest.json` records provenance, SHA-256 hashes and animation/geometry budgets.
`contact-sheet.webp` and `turntable.webm` are rendered from these same GLBs.
The runtime downloads only the twelve GLBs when Halloween is selected; previews
and the manifest are not imported into page JavaScript.

Each file has two skinned meshes and three clips: `idle`, `move`, `capture`.
The base is anchored. Black models face the opposite side to White models.
The set is about 3.44 MiB and 72,612 starting-position piece triangles.

White king and queen robes, sleeves and shoulder details use the same ivory cloth
as the white bishop. Both queens wear witch hats matching their gowns. The black
bishop, knight, royal robes, rook and pawn body share a lighter slate-charcoal tint
for visibility, retaining their glowing details and the pawn's orange pumpkin head.
White pawn bodies also use the bishop’s ivory cloth, keeping orange pumpkin heads.
White rook masonry matches the bishop’s ivory tint while retaining its stone texture.
