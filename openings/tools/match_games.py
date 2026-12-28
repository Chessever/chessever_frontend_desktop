"""Match an authorized local ChessEver game export to the opening excerpts.

Each line of the input is a JSON object with id (ChessEver UUID),
whiteSurname, blackSurname, year, result, first_moves_uci and optional date.
Only certain, unique matches are published. No database connection is used.
"""

from pathlib import Path
from collections import defaultdict
from datetime import date
from uuid import UUID
import argparse
import gzip
import json
import unicodedata

ROOT = Path(__file__).resolve().parents[1]


def normalize(name):
    return "".join(c for c in unicodedata.normalize("NFKD", name.casefold()) if c.isalnum())


def name(player):
    if "," in player:
        return normalize(player.split(",")[0])
    # The source also gives Ding Liren and Wei Yi in family-name-first order.
    return normalize(player.split()[0])


def match(source, output, review):
    book = json.loads(gzip.decompress((ROOT / "data/book.json.gz").read_bytes()))
    models = {g["record"]: g for guide in book["guides"].values() for g in guide["games"]}
    index = defaultdict(list)
    for key, g in models.items():
        index[(name(g["white"]), name(g["black"]), int(g["year"]))].append(key)
    found = defaultdict(set)
    conflicts = defaultdict(set)
    results = {"W": "1-0", "D": "1/2-1/2", "B": "0-1"}
    with source.open(encoding="utf-8") as lines:
        for n, text in enumerate(lines, 1):
            if not text.strip():
                continue
            row = json.loads(text)
            key = (normalize(row["whiteSurname"]), normalize(row["blackSurname"]), int(row["year"]))
            if key not in index:
                continue
            uid = str(UUID(row["id"]))
            moves = row["first_moves_uci"]
            if isinstance(moves, str):
                moves = moves.split()
            result = results.get(row["result"], row["result"])
            played = row.get("date", "") or ""
            played = played[:10].replace(".", "-")
            if played and not "?" in played:
                try:
                    date.fromisoformat(played)
                except ValueError:
                    raise ValueError(f"Bad date on line {n}") from None
            for k in index[key]:
                g = models[k]
                prefix = g["u"].split()
                if moves[: len(prefix)] != prefix:
                    continue
                if result != g["result"]:
                    conflicts[k].add("different result")
                if played and "?" not in played:
                    parts = g["date"].split(".")
                    if any("?" not in a and a != b for a, b in zip(parts, played.split("-"))):
                        conflicts[k].add("different date")
                found[k].add(uid)
    links = {}
    pending = []
    for key, g in models.items():
        ids = found[key]
        if len(ids) > 1:
            conflicts[key].add("multiple candidates")
        if len(ids) == 1 and not conflicts[key]:
            links[key] = next(iter(ids))
        else:
            pending.append(
                {
                    "record": key,
                    "sourceId": g["sourceId"],
                    "why": sorted(conflicts[key]) or ["no unique match"],
                    "candidateIds": sorted(ids),
                }
            )
    output.write_text(json.dumps(links, sort_keys=True, indent=2) + "\n")
    review.write_text("".join(json.dumps(r) + "\n" for r in pending))
    print(f"{len(links)} verified links. {len(pending)} records left as excerpts.")


if __name__ == "__main__":
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("source", type=Path)
    cli.add_argument(
        "--output",
        type=Path,
        required=True,
        help="New ID mapping. Review before copying into data/game-links.json.",
    )
    cli.add_argument(
        "--review", type=Path, required=True, help="Private list of unresolved records."
    )
    options = cli.parse_args()
    if len({f.resolve() for f in [options.source, options.output, options.review]}) != 3:
        cli.error("Use separate input and output files")
    match(options.source, options.output, options.review)
