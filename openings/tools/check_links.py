"""Engine check of every move that can be clicked in the text of the guides, and
of the main lines. Prints the ones that lose a pawn or more, with their sentence:
either the text says so ("the natural 6.Bc3 loses"), or the link plays the move
in the wrong position. Takes about an hour on two cores.
Usage: python3 tools/check_links.py path/to/stockfish [pawns]"""
import gzip
import json
import sys

import chess
import chess.engine

book = json.load(gzip.open("data/book.json.gz"))
engine = chess.engine.SimpleEngine.popen_uci(sys.argv[1])
engine.configure({"Hash": 256, "Threads": 2})
least = float(sys.argv[2]) if len(sys.argv) > 2 else 1.0
known = {}


def value(board):
    key = board.epd()
    if key not in known:
        score = engine.analyse(board, chess.engine.Limit(nodes=350000))["score"].white()
        known[key] = max(-10, min(10, score.score(mate_score=1000) / 100))
    return known[key]


def paragraphs(guide):
    yield guide["summary"]
    for section in guide["sections"]:
        yield from section["paragraphs"]
    for question in guide["faq"]:
        yield question["a"]


def check(line, where, last=True):
    """The moves of a line that lose too much, or only its last one."""
    moves = line.split()
    board = chess.Board()
    for n, move in enumerate(moves):
        if last and n < len(moves) - 1:
            board.push_uci(move)
            continue
        side = 1 if board.turn else -1
        before = value(board)
        text = board.variation_san([chess.Move.from_uci(move)])
        board.push_uci(move)
        loss = side * (before - value(board))
        if loss >= least:
            print(f"{where[0]}  {text}  -{loss:.1f}  {where[1]}", flush=True)


for name, guide in book["guides"].items():
    for parts in paragraphs(guide):
        words = [p if isinstance(p, str) else p["t"] for p in parts]
        for n, part in enumerate(parts):
            if isinstance(part, dict) and "u" in part:
                text = "".join(words[:n])[-70:] + f"[{words[n]}]" + "".join(words[n + 1:])[:60]
                check(part["u"], (name, text))
    for line in guide["main"]:
        check(line["u"], (name, f"main line {line['label']}: {line['note']}"), last=False)
engine.quit()
