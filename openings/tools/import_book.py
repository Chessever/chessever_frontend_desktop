"""Compile ChessEver editorial records, legal moves and legacy web routes.

Run with python-chess (chess==1.11.2). Does not run any input scripts or
require the original private PGNs. Only the verified excerpts are used.
"""

import gzip
import json
import re
import sys
from collections import Counter, defaultdict
from functools import lru_cache
from hashlib import sha256
from pathlib import Path

import chess

ROOT = Path(__file__).resolve().parents[1]
SOURCE = Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT.parents[1] / "chessever-openings-handoff"
DESKTOP = Path(sys.argv[2]) if len(sys.argv) > 2 else ROOT.parent


def read(name):
    return [
        json.loads(row)
        for row in (SOURCE / "data" / (name + ".jsonl")).read_text().splitlines()
        if row.strip()
    ]


openings = {o["id"]: o for o in read("openings")}
articles = {a["opening_id"]: a for a in read("articles")}
games = {(g["opening_id"], g["game_id"], g["why"]): g for g in read("games.verified")}
codes = json.loads((SOURCE / "board/dist/codes.json").read_text())
sources = json.loads((SOURCE / "data/sources.json").read_text())
counts = Counter()

# Same contiguous block rule and exceptions as scripts/common.py in the handoff.
LABELS = {
    "queens-gambit-declined": "D30 to D69",
    "van-geet-opening": "A00",
    "modern-defense": "B06",
    "benoni-defense": "A56 to A79",
    "grunfeld-defense": "D80 to D99",
    "dutch-defense/classical-variation": "A90 to A99",
    "four-knights-game": "C47 to C49",
    "italian-game/giuoco-piano": "C50 to C54",
}


def eco_label(o):
    if o["id"] in LABELS:
        return LABELS[o["id"]]

    def num(c):
        return "ABCDE".index(c[0]) * 100 + int(c[1:])

    def txt(n):
        return "ABCDE"[n // 100] + f"{n % 100:02d}"

    main = num((o.get("eco") or o["eco_span"])[0])
    runs = []
    for n in sorted({num(c) for c in o["eco_span"]} | {main}):
        if runs and n - runs[-1][-1] <= 3 and n // 100 == runs[-1][-1] // 100:
            runs[-1].append(n)
        else:
            runs.append([n])
    block = max(runs, key=lambda r: (len(r), main in r))
    return txt(block[0]) if len(block) == 1 else f"{txt(block[0])} to {txt(block[-1])}"


@lru_cache(None)
def replay(uci):
    b = chess.Board()
    san = []
    for t in uci.split():
        m = b.parse_uci(t)
        san.append(b.san(m))
        b.push(m)
    return b, " ".join(san)


def pack(uci, eco=""):
    b, san = replay(uci)
    return {"u": uci, "s": san, "e": eco, "k": b.epd()}


def san_to_uci(text):
    b = chess.Board()
    return " ".join(b.push_san(t).uci() for t in re.sub(r"\d+\.(?:\.\.)?", " ", text).split())


# Replace two placeholder boards and a historical namesake with
# positions taught by the guides. Keep the 1...Nh6 secondary lookup.
STUDY_BOARDS = {
    "kings-gambit-declined": [
        ("e4 e5 f4 Bc5", "C30"),
        ("e4 e5 f4 d5", "C31"),
        ("e4 e5 f4 d6", "C30"),
    ],
    "rat-defense": [
        ("d4 d6 c4 e5", "A41"),
        ("d4 d6 Nf3 Bg4", "A41"),
        ("e4 d6 d4 f5", "B07"),
    ],
    "hippopotamus-defense": [
        ("e4 g6 d4 Bg7 Nc3 d6 Nf3 a6 Be2 e6", "B06"),
        ("e4 g6 d4 Bg7 Nc3 d6 Be3 a6 Qd2 b6", "B06"),
    ],
}


def representative(i):
    o = openings[i]
    if i in STUDY_BOARDS:
        return san_to_uci(STUDY_BOARDS[i][0][0])
    if i in articles:
        return articles[i]["uci"]
    if o["lines"]:
        return o["lines"][0]["uci"]
    # An organizational heading can have no line of its own. Show an actual
    # example below that heading and label it as such, never as its definition.
    return min((representative(c) for c in o["children"]), key=len)


by_epd = defaultdict(list)


def entry(o):
    i = o["id"]
    a = articles.get(i)
    u = representative(i)
    label = eco_label(o).replace(" to ", "–")
    lines = {line["uci"]: line["eco"] for line in o["lines"]}
    if i in STUDY_BOARDS:
        lines = {san_to_uci(s): code for s, code in STUDY_BOARDS[i]} | lines
    if i == "hippopotamus-defense":
        label = "B06"
    if i == "kings-pawn-game":
        # The guide covers 1.e4 e5. The separate B00 route stops at 1.e4.
        label = lines[u]
    primary = pack(u, lines.get(u) or next((e for e in o["eco"] if e in label), None) or label[:3])
    variants = [primary] + [pack(line, code) for line, code in lines.items() if line != u]
    group = not a and not o["lines"]
    if not group:
        for item in variants:
            by_epd[item["k"]].append(i)
    names = list(
        dict.fromkeys([o["title"], o["name"], *o["spelling_variants"], *o["alternative_names"]])
    )
    title = a["title"] if a else o["name"]
    guide = next((b["id"] for b in reversed(o["breadcrumbs"]) if b["id"] in articles), None)
    return {
        "id": i,
        "title": title,
        "alias": [n for n in names if n != title],
        "eco": label,
        "parent": o["parent_id"],
        "family": o["family_id"],
        "guide": o.get("covered_by") or guide,
        "covered": o.get("covered_by"),
        "group": group,
        "lines": variants,
        "article": bool(a),
    }


entries = {k: entry(o) for k, o in openings.items()}
for o in entries.values():
    if o["guide"]:
        continue
    # Keep references useful even for families without a standalone article.
    us = o["lines"][0]["u"].split()
    for n in range(len(us), 0, -1):
        at = replay(" ".join(us[:n]))[0].epd()
        related = next((j for j in by_epd[at] if j in articles), None)
        if related:
            o["guide"] = related
            break


def legacy_routes():
    path = DESKTOP / "lib/utils/eco_opening_catalog_data.g.dart"
    data = path.read_text()
    rows = re.findall(
        r'EcoOpeningRecord\(\s*code: "([A-E]\d{2})",\s*name:\s*"(.*?)",\s*moves:\s*"(.*?)"', data
    )
    # Desktop's canonicalRecordForCode: shallowest, shortest name, first in file.
    selected = {}
    for code, name, moves in rows:
        rank = (len(re.sub(r"\d+\.(?:\.\.)?", " ", moves).split()), len(name))
        if code not in selected or rank < selected[code][0]:
            selected[code] = (rank, moves)
    assert len(selected) == 500, "Check the desktop catalog format"
    routes = {}
    for row in codes:
        code = row["c"]
        old = pack(san_to_uci(selected[code][1]), code)
        alt = pack(san_to_uci(row["m"]), code)
        i = row["i"]
        if old["k"] != alt["k"]:
            counts["different ECO boards"] += 1
            i = next((j for j in by_epd[old["k"]] if j in articles), None) or next(
                iter(by_epd[old["k"]]), i
            )
        # Eight catalog positions land between two named positions in the book.
        # Tie them to the actual opening family, not to a different continuation.
        family = {
            "B07": "pirc-defense",
            "B54": "sicilian-defense",
            "B56": "sicilian-defense",
            "C70": "ruy-lopez",
            "C77": "ruy-lopez",
            "E00": "indian-defense",
            "E02": "catalan-opening",
            "E24": "nimzo-indian-defense",
        }.get(code)
        if family:
            i = family
        routes[code] = {
            "id": i,
            "line": old,
            "alternate": alt if old["u"] != alt["u"] else None,
            "altId": row["i"],
            "context": bool(family),
        }
    return routes


# A move in prose is actionable only when a legal line reaches it. We never
# invent a null move, change the side to move, or slide through blockers.
SAN = r"(?:O-O-O|O-O|[KQRBN][a-h]?[1-8]?x?[a-h][1-8]|[a-h]x[a-h][1-8](?:=[QRBN])?|[a-h][1-8](?:=[QRBN])?)[+#]?"
MENTION = re.compile(
    r"(?<![\w.])(?:(?P<num>\d+)\.(?P<black>\.\.)?\s?|(?P<dot>\.\.\.|…))?(?P<san>" + SAN + r")(?!\w)"
)
SQUARE = re.compile("[a-h][1-8]")


def animate_text(a):
    base = a["uci"].split()
    lines = [base] + [x["uci"].split() for x in a["main_lines"] + a["mistakes"]]
    continuations = []
    for path in lines:
        if path[: len(base)] == base:
            for n in range(len(base), len(path)):
                continuations.append((" ".join(path[:n]), path[n]))
    continuations.sort(key=lambda p: len(p[0]))

    def legal(prefix, move):
        try:
            b = replay(prefix)[0]
            m = b.parse_san(move)
            san = b.san(m)
            if ("x" in san) != ("x" in move) or ("+" in move and not b.gives_check(m)):
                return None
            return (prefix + " " + m.uci()).strip()
        except ValueError:
            return None

    def linkify(text):
        items = []
        start = 0
        previous = None
        prior_end = None
        for m in MENTION.finditer(text):
            num, black, dots, move = m.groups()
            numbered = bool(num)
            contiguous = (
                previous and prior_end is not None and text[prior_end : m.start()].isspace()
            )
            target = None
            is_sq = bool(SQUARE.fullmatch(move))
            if num:
                ply = 2 * (int(num) - 1) + int(bool(black))
                for line in ([previous.split()] if previous else []) + lines:
                    if len(line) >= ply:
                        target = legal(" ".join(line[:ply]), move)
                        if target:
                            break
            elif contiguous and not dots:
                target = legal(previous, move)
            if not target and not numbered and (dots or not is_sq):
                white = not bool(dots)
                tests = []
                if previous:
                    tests.append(previous)
                tests.append(a["uci"])
                for prefix in tests:
                    if replay(prefix)[0].turn == white:
                        target = legal(prefix, move)
                        if target:
                            break
                if not target:
                    # For a plan requiring preparation, use an actual occurrence
                    # in a checked continuation, not an arbitrary legal move.
                    for prefix, u in continuations:
                        board = replay(prefix)[0]
                        if board.turn == white and board.san(chess.Move.from_uci(u)).rstrip(
                            "+#"
                        ) == move.rstrip("+#"):
                            target = (prefix + " " + u).strip()
                            break
                if not target and dots:
                    for n in range(len(base) - 1, -1, -1):
                        board = replay(" ".join(base[:n]))[0]
                        if not board.turn and board.san(chess.Move.from_uci(base[n])).rstrip(
                            "+#"
                        ) == move.rstrip("+#"):
                            target = " ".join(base[: n + 1])
                            break
            square = SQUARE.search(move)
            if not target and not square:
                continue
            if m.start() > start:
                items.append(text[start : m.start()])
            if target:
                items.append({"t": m.group(), "u": target})
                counts["linked SAN"] += 1
                previous = target
                prior_end = m.end()
            else:
                items.append({"t": m.group(), "sq": square[0]})
                counts["square annotations"] += 1
            start = m.end()
        if start < len(text):
            items.append(text[start:])
        return items

    return linkify


def game(i, g):
    score = games[(i, g["game_id"], g["why"])]
    assert all(g[k] == score[k] for k in ["event", "result", "year", "white", "black"])
    why = score["why"]
    if score["game_id"] == "g_291f420aab0d":
        # The source identifies the rapid game; the accompanying caption
        # incorrectly calls it a world championship game.
        why = "Short plays 6.Bc4 and brings the queen to g3. Kasparov pushes the b-pawn to drive the knight away."
    line = pack(score["first_moves_uci"])
    counts["model game appearances"] += 1
    fingerprint = "\n".join(str(score[k]) for k in ["white", "black", "year", "first_moves_uci"])
    return {
        **{
            k: score[k].strip() if isinstance(score[k], str) else score[k]
            for k in ["white", "black", "year", "date", "event", "site", "round", "result"]
        },
        "record": sha256(fingerprint.encode()).hexdigest()[:20],
        "sourceId": score["game_id"],
        "why": why,
        "match": score["position_reached_at_ply"],
        "via": score["matched_on"],
        "u": line["u"],
        "s": line["s"],
    }


def article(i, a):
    linkify = animate_text(a)
    sections = [
        {
            "heading": s["heading"],
            "kind": s["kind"],
            "paragraphs": [linkify(t) for t in s["paragraphs"]],
        }
        for s in a["sections"]
    ]
    main = [
        {
            "label": l["label"],
            "status": l["status"],
            "note": l["note"],
            "u": l["uci"],
            "s": replay(l["uci"])[1],
            "id": l.get("opening_id"),
        }
        for l in a["main_lines"]
    ]
    return {
        **{
            k: a[k]
            for k in [
                "level",
                "character",
                "seo",
                "depth",
                "alternative_names",
                "history",
                "see_also",
                "words",
            ]
        },
        "summary": linkify(a["summary"]),
        "sections": sections,
        "main": main,
        "players": [{k: p[k] for k in ["name", "color"]} for p in a["practitioners"]],
        "games": [game(i, g) for g in a["games"]],
        "faq": [{"q": f["question"], "a": linkify(f["answer"])} for f in a["faq"]],
    }


if __name__ == "__main__":
    positions = {}
    for row in read("positions"):
        epd = row["epd"]
        u = san_to_uci(row["example_moves"])
        assert epd == replay(u)[0].epd()
        assert row["position_id"] == "p_" + sha256(epd.encode()).hexdigest()[:16]
        positions[epd] = [
            row["position_id"],
            u,
            row["opening_id"],
            row["distinct_move_orders"],
            row["zobrist"],
        ]
    assert len(positions) == 7983
    position_bytes = json.dumps(positions, ensure_ascii=False, separators=(",", ":")).encode()
    (ROOT / "data/positions.json.gz").write_bytes(
        gzip.compress(position_bytes, compresslevel=9, mtime=0)
    )
    routes = legacy_routes()
    guides = {i: article(i, a) for i, a in articles.items()}
    relations = defaultdict(list)
    for r in read("relations"):
        if r["type"] == "transposes_to":
            u = san_to_uci(r["from_moves"] + " " + r["via"])
            relations[r["source_id"]].append({"to": r["target_id"], "u": u, "s": replay(u)[1]})
    result = {
        "entries": entries,
        "guides": guides,
        "codes": routes,
        "relations": relations,
        "sources": {
            i: {"title": s["title"], "publisher": s.get("publisher"), "url": s["url"]}
            for i, s in sources.items()
        },
    }
    assert len(guides) == 412 and len(routes) == 500 and len(entries) == 3230
    assert counts["model game appearances"] == 1083
    raw = json.dumps(result, ensure_ascii=False, separators=(",", ":")).encode()
    (ROOT / "data/book.json.gz").write_bytes(gzip.compress(raw, compresslevel=9, mtime=0))
    print("Compiled", len(raw), "bytes.", dict(counts))
