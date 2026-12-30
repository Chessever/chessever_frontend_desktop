"""Uses the pages like somebody who wants to break them: everything twice, no
connection halfway, two tabs, damaged storage, a whole book in the search field.
Every check here broke once.

    npm run build && python3 tools/break_test.py [part of a name]

Needs Playwright for Python with Chromium. Starts its own server and answers the
database itself, so it needs no key and no connection."""
import json
import os
import re
import socket
import subprocess
import sys
import time
import traceback
from pathlib import Path

from playwright.sync_api import expect, sync_playwright

here = Path(__file__).resolve().parent.parent
expect.set_options(timeout=6000)
GUIDE = "/openings/sicilian-defense/najdorf-variation"
TRAPS = "/openings/italian-game/blackburne-kostic-gambit#traps"
BEFORE = "/openings/caro-kann-defense"
GAME = (
    "e2e4 c7c5 g1f3 d7d6 d2d4 c5d4 f3d4 g8f6 b1c3 a7a6 c1g5 e7e6 f2f4 f8e7 d1f3 d8c7 e1c1 b8d7"
)
PGN = """[Event "Club, evening"]
[Site "?"]
[White "Somebody, A"]
[Black "Else, B"]
[Result "1-0"]

1. e4 {best by test (Fischer)} c5 2. Nf3 $1 d6 (2... Nc6 3. d4 (3. Bb5) cxd4)
3. d4 cxd4 4. Nxd4 Nf6 5. Nc3 a6 ; the Najdorf
6. Bg5 e6 7. f4 Be7 8. Qf3 Qc7 9. O-O-O Nbd7 10. g4 b5 11. Bxf6 Nxf6 12. g5 Nd7
13. f5 Nc5 14. f6 gxf6 15. gxf6 Bf8 16. Rg1 Bd7 17. Rg7 b4 18. Nd5 exd5 19. exd5
O-O-O 20. Rxf7 Kb8 21. Rg7 Bxg7 22. fxg7 Rhg8 23. Qf6 Qb6 24. Qxd6+ Qxd6 25. Ne6
Nxe6 26. dxe6 Qxe6 27. Bh3 Qe3+ 28. Kb1 Bxh3 29. Rxd8+ Rxd8 1-0"""
NOVEL = "It was a dark night and nobody knew <b>1.e4</b> “yet”. 😀\n" * 20000


def api(route):
    """A small database: one game, a few replies, nothing past them."""
    url = route.request.url
    if "/api/account" in url:
        return route.fulfill(json={"signedIn": False})
    side = lambda name, elo: {"name": name, "elo": elo, "title": "", "fed": ""}
    game = {
        "id": "ce728e4c-02c7-5513-be97-ac95a5d6a645",
        "date": "1972-07-11",
        "event": "A Championship",
        "w": side("White, A", 2500),
        "b": side("Black, B", 2500),
        "result": "W",
    }
    if "/api/game?" in url:
        game["id"] = url.split("id=")[1]
        return route.fulfill(json={"game": {**game, "round": "1", "u": GAME}})
    if "/api/games?" in url:
        return route.fulfill(json={"games": [game] * 10, "more": True})
    row = lambda u, s: {"u": u, "s": s, "w": 5, "d": 3, "b": 2, "n": 10, "last": None}
    played = re.search(r"line=([^&]*)", url)[1].split(".")
    rows = [row("e7e6", "e6"), row("b8d7", "Nbd7")] if played[-1] == "c1g5" else []
    return route.fulfill(json={"rows": rows, "retrievedAt": "2026-01-01T00:00:00Z"})


class Visitor:
    """One browser. `tab` opens another tab in it."""

    def __init__(self, browser, base, width=1366, height=768, store=None, member=False, **kind):
        self.base = base
        self.context = browser.new_context(
            viewport={"width": width, "height": height},
            permissions=["clipboard-read", "clipboard-write"],
            **kind,
        )
        self.context.set_default_timeout(6000)
        self.context.route("**/openings/api/**", api)
        self.context.route(re.compile("^https://"), lambda r: r.abort())
        if member:
            self.context.add_cookies([{"name": "chessever-app-session", "value": "1x", "url": base}])
        store = {"engine": False, **(store or {})}
        self.context.add_init_script(
            "try{if(!sessionStorage.seeded){sessionStorage.seeded=1;for(const [k,v] of Object.entries(%s))"
            "if(localStorage.getItem('chess.openings.'+k)===null)localStorage.setItem('chess.openings.'+k,v)}}catch{}"
            % json.dumps({k: v if isinstance(v, str) else json.dumps(v) for k, v in store.items()})
        )
        self.context.add_init_script(
            "addEventListener('click',e=>{try{const at=performance.timeOrigin+e.timeStamp;"
            "sessionStorage.gap=at-(sessionStorage.at||0);sessionStorage.at=at}catch{}},true)"
        )
        self.errors = []
        self.page = self.tab()

    def tab(self, path=""):
        page = self.context.new_page()
        page.on("pageerror", lambda e: self.errors.append(str(e)))
        if path:
            self.open(path, page)
        return page

    def open(self, path, page=None):
        page = page or self.page
        page.goto(self.base + path)
        if page.locator("#board").count():
            page.wait_for_selector("#notation", state="attached")
        page.wait_for_timeout(400)
        return page

    def offline(self, off=True):
        self.context.set_offline(off)
        # Requests that are answered here do not notice that by themselves.
        if off:
            self.context.route("**/*", lambda r: r.abort("internetdisconnected"))
        else:
            self.context.unroute("**/*")


def moves(page):
    return re.sub(r"\s+", " ", page.locator("#notation").inner_text()).strip()


def move(page, *steps):
    for step in steps:
        page.locator(f'[data-sq="{step[:2]}"]').click()
        page.locator(f'[data-sq="{step[2:4]}"]').click()


def at(page):
    return page.url.split("/openings", 1)[1] if "/openings" in page.url else page.url


def equal(found, wanted):
    assert found == wanted, f"{found!r} instead of {wanted!r}"


class Slow(Exception):
    """This computer was too busy for a double click. The check starts again."""


def twice(page, selector, delay=25):
    """A quick double click that stays where it is, whatever comes up below it."""
    page.locator(selector).first.scroll_into_view_if_needed()
    box = page.locator(selector).first.bounding_box()
    x, y = box["x"] + min(box["width"] / 2, 60), box["y"] + box["height"] / 2
    page.mouse.move(x, y)
    page.mouse.dblclick(x, y, delay=delay)
    page.wait_for_timeout(600)
    if float(page.evaluate("sessionStorage.gap || 0")) > 330:
        raise Slow


checks = []


def check(name, phone=False, **options):
    def add(run):
        checks.append((name, run, options))
        if phone:
            checks.append((name + ", on a phone", run, {**options, "width": 390, "height": 844}))
        return run

    return add


# ---------- Everything twice
@check("A double click on the way back from a trap stays in the guide", phone=True)
def back_from_trap(v):
    page = v.open(BEFORE)
    v.open(TRAPS)
    for delay in (0, 25):
        page.locator("[data-story]:visible").first.click()
        expect(page.locator("#trap-view h2")).to_be_visible()
        page.wait_for_timeout(400)
        twice(page, "[data-traps-back]", delay)
        equal(at(page), TRAPS.removeprefix("/openings"))


@check("A double click on the way back from a game stays in the guide", phone=True)
def back_from_game(v):
    page = v.open(BEFORE)
    v.open(GUIDE + "#games")
    for delay in (0, 25):
        page.locator("[data-open-game]:visible").first.click()
        expect(page.locator("#game-view .game-facts").first).to_be_visible()
        page.wait_for_timeout(400)
        twice(page, "[data-games-back]", delay)
        equal(at(page), GUIDE.removeprefix("/openings") + "#games")


@check("Two presses of R close a game once")
def reset_twice(v):
    page = v.open(BEFORE)
    v.open(GUIDE)
    page.locator("[data-open-game]:visible").first.click()
    expect(page.locator("#game-view .game-facts").first).to_be_visible()
    page.evaluate("for (const _ of 'rrr') document.dispatchEvent(new KeyboardEvent('keydown', {key: 'r', bubbles: true}))")
    page.wait_for_timeout(700)
    equal(at(page), GUIDE.removeprefix("/openings"))


@check("A double click on a link stays on the page that it opens")
def next_page(v):
    page = v.page
    for _ in range(5):
        v.open("/openings")
        link = page.locator("a[href='/openings/explore']:visible").first
        link.scroll_into_view_if_needed()
        box = link.bounding_box()
        spot = box["x"] + min(box["width"] / 2, 40), box["y"] + box["height"] / 2
        page.mouse.click(*spot)
        page.wait_for_url("**/openings/explore", wait_until="load")
        # Slower than this it is another click, not the second half of one.
        quick = page.evaluate("performance.now()") < 250
        page.mouse.click(*spot)
        page.wait_for_timeout(500)
        if quick:
            equal(at(page), "/explore")


@check("A double click opens a window and leaves it open", phone=True)
def windows(v):
    page = v.open(GUIDE)
    selectors = ["[data-search]", "[data-share]", "[data-contents]", "[data-settings]"]
    if page.viewport_size["width"] > 860:
        selectors.append("[data-add-video]")
    for selector in selectors:
        twice(page, selector + ":visible")
        assert page.locator("dialog[open]").count(), selector + " closed again"
        page.keyboard.press("Escape")


@check("A double click in a window does nothing on the page below it")
def through(v):
    page = v.open("/openings?show=all")
    page.locator("[data-lib-filters]").click()
    twice(page, "dialog [data-clear-filters]")
    assert not page.locator("dialog[open]").count()
    equal(at(page), "?show=all")


@check("Moves can still be played fast")
def fast(v):
    page = v.open("/openings/explore")
    move(page, "e2e4", "e7e5", "g1f3", "b8c6", "f1c4")
    assert moves(page).endswith("3. Bc4"), moves(page)
    for _ in range(4):
        page.locator("[data-action=prev]").first.click()
    equal(page.locator("#notation [aria-current]").inner_text(), "e4")


# ---------- Keyboard
@check("Arrow keys step through the moves after a piece was moved with clicks")
def arrows(v):
    page = v.open(GUIDE)
    move(page, "c1g5", "e7e6")
    page.keyboard.press("ArrowLeft")
    page.keyboard.press("ArrowLeft")
    move(page, "f1c4")
    assert "6. Bg5 e6 6. Bc4" in moves(page) and page.locator(".try").count() == 1, moves(page)
    # With Tab the arrows still walk over the squares.
    page.locator("[data-settings]").focus()
    page.keyboard.press("Shift+Tab")
    while not page.evaluate("document.activeElement.matches('.square')"):
        page.keyboard.press("Shift+Tab")
    square = page.evaluate("document.activeElement.dataset.sq")
    page.keyboard.press("ArrowUp" if square[1] == "1" else "ArrowDown")
    assert page.evaluate("document.activeElement.dataset.sq") != square


@check("A key that is held down flips the board once")
def held(v):
    page = v.open(GUIDE)
    for key in ("f", "e"):
        for _ in range(9 if key == "f" else 8):
            page.keyboard.down(key)
        page.keyboard.up(key)
    assert page.locator(".stage.flipped").count()
    equal(page.locator("[data-engine]").get_attribute("aria-checked"), "true")


# ---------- Two tabs
@check("Two tabs keep each other's moves")
def two_boards(v):
    a = v.open(GUIDE)
    b = v.tab(GUIDE)
    move(a, "c1g5", "e7e6")
    move(b, "f1c4")
    expect(b.locator("#notation")).to_contain_text("Bg5")
    expect(a.locator("#notation")).to_contain_text("Bc4")
    a.reload()
    a.wait_for_selector(".try")
    assert "Bg5" in moves(a) and "Bc4" in moves(a), moves(a)
    # Clearing them in one tab does not bring them back from the other.
    a.bring_to_front()
    a.wait_for_timeout(400)
    a.locator("[data-board-tools]").click()
    a.locator("dialog button", has_text="Clear my moves").click()
    b.bring_to_front()
    b.keyboard.press("ArrowLeft")
    move(b, "f1e2")
    a.reload()
    a.wait_for_selector("#notation button")
    a.wait_for_timeout(300)
    assert "Bg5" not in moves(a), moves(a)


@check("Two tabs keep each other's board settings")
def two_settings(v):
    a = v.open(GUIDE)
    b = v.tab(GUIDE)
    a.bring_to_front()
    a.locator("[data-settings]").click()
    a.locator('[data-theme="Brown"]').click()
    b.bring_to_front()
    b.locator("[data-settings]").click()
    expect(b.locator('[data-theme="Brown"]')).to_have_attribute("aria-pressed", "true")
    b.locator("dialog [name=coords]").uncheck()
    stored = json.loads(a.evaluate("localStorage.getItem('chess.openings.board')"))
    equal((stored["theme"], stored["coords"]), ("Brown", False))
    expect(a.locator(".stage.no-coords")).to_be_visible()


# ---------- Without a connection
@check("The search works again when the connection is back")
def search_offline(v):
    page = v.page
    page.route("**/catalog*.json", lambda r: r.abort())
    v.open(GUIDE)
    page.keyboard.press("/")
    expect(page.locator("#results button", has_text="Try again")).to_be_visible()
    page.keyboard.type("caro")
    page.unroute("**/catalog*.json")
    page.evaluate("dispatchEvent(new Event('online'))")
    expect(page.locator("#results [data-result]").first).to_contain_text("Caro-Kann")


@check("Every list that could not load can be tried again")
def lists_offline(v):
    page = v.page
    page.route("**/catalog*.json", lambda r: r.abort())
    v.open("/openings?show=all")
    expect(page.locator(".library-body [data-again]")).to_be_visible()
    page.locator("[data-save]:visible, .saved-trigger:visible").last.click()
    if not page.locator("dialog[open]").count():
        page.evaluate("document.querySelector('.saved-trigger').click()")
    expect(page.locator("#saved-list [data-again]")).to_be_visible()
    page.keyboard.press("Escape")
    page.unroute("**/catalog*.json")
    page.locator(".library-body [data-again]").click()
    expect(page.locator("#lib-total")).to_contain_text("guides")


@check("A game that could not be opened opens when the connection is back")
def game_offline(v):
    page = v.open(GUIDE)
    v.offline()
    page.locator("[data-open-game]:visible").first.click()
    expect(page.locator("#game-view [data-again]")).to_be_visible()
    v.offline(False)
    expect(page.locator("#game-view .game-facts").first).to_be_visible()


@check("The engine starts when the connection is back")
def engine_offline(v):
    page = v.open(GUIDE)
    v.offline()
    page.locator("[data-engine]").click()
    page.wait_for_timeout(900)
    v.offline(False)
    equal(page.locator("[data-engine]").get_attribute("aria-checked"), "true")
    expect(page.locator("#engine-lines")).to_contain_text(re.compile(r"[+-]?\d\.\d\d"), timeout=30000)


# ---------- A whole novel
@check("The search takes a whole game, with everything a file has in it")
def pasted_game(v):
    page = v.open(GUIDE)
    page.keyboard.press("/")
    expect(page.locator("#results [data-result]").first).to_be_visible()
    page.evaluate("text => navigator.clipboard.writeText(text)", PGN)
    page.locator("#finder-input").focus()
    page.keyboard.press("Control+V")
    expect(page.locator("#results [data-result]").first).to_contain_text("Najdorf")
    page.keyboard.press("Enter")
    page.wait_for_url(re.compile("najdorf"))


@check("The search takes a novel and says that nothing was found")
def pasted_novel(v):
    page = v.open(GUIDE)
    page.keyboard.press("/")
    expect(page.locator("#results [data-result]").first).to_be_visible()
    for text in (NOVEL, "((((([[[[[***\\\\\\", "😀😀😀"):
        page.evaluate("text => navigator.clipboard.writeText(text)", text)
        page.locator("#finder-input").select_text()
        start = time.time()
        page.keyboard.press("Control+V")
        expect(page.locator("#results")).to_contain_text("No openings found")
        assert time.time() - start < 2, "The page stood still"


@check("The offer under an empty search leads somewhere")
def empty_search(v):
    page = v.open(GUIDE)
    page.keyboard.press("/")
    expect(page.locator("#results [data-result]").first).to_be_visible()
    page.keyboard.type("zzzzzz")
    offer = page.locator("#results .empty a, #results .empty button")
    expect(offer).to_be_visible()
    equal(offer.get_attribute("href"), "https://chessever.com/search")


@check("Enter before the list is there opens the first match")
def early_enter(v):
    page = v.page
    waiting = []
    page.route("**/catalog*.json", lambda r: waiting.append(r))
    v.open("/openings")
    page.keyboard.press("/")
    page.keyboard.type("najdorf")
    page.keyboard.press("Enter")
    for request in waiting:
        request.continue_()
    page.wait_for_url(re.compile("najdorf"))


@check("A video can be added before the first move")
def video_at_start(v):
    page = v.open("/openings/explore")
    page.locator("[data-add-video]:visible").click()
    expect(page.locator("dialog [data-destination]").first).to_be_visible()
    v.open("/openings/explore#videos")


# ---------- Addresses, names and storage
@check("A link from a newsletter shows the same front page")
def tracked(v):
    page = v.open("/openings")
    wanted = page.locator(".library").get_attribute("data-showing")
    for query in ("?utm_source=mail&utm_medium=x", "?fbclid=abc", "?x"):
        v.open("/openings" + query)
        equal(page.locator(".library").get_attribute("data-showing"), wanted)


@check("A long opening name stays inside the page when a game is open")
def long_name(v):
    page = v.open(TRAPS)
    for width in (1366, 1200):
        page.set_viewport_size({"width": width, "height": 768})
        page.locator("[data-open-game]:visible").first.click()
        expect(page.locator("#game-view .game-facts").first).to_be_visible()
        equal(page.evaluate("document.documentElement.scrollWidth - innerWidth"), 0)
        assert page.locator(".game-bar a").bounding_box()["width"] > 90


def damaged(value):
    def run(v):
        page = v.open(GUIDE)
        move(page, "c1g5")
        assert moves(page).endswith("6. Bg5"), moves(page)
        page.locator("[data-save]:visible").first.click()
        page.locator("[data-settings]").click()
        expect(page.locator("dialog [data-theme]").first).to_be_visible()

    return run


for value in ("5", "true", '"x"', "[]", "{broken", '{"signedIn":true,"name":null}'):
    check(
        "Damaged storage does not stop the board: " + value,
        member=True,
        store=dict.fromkeys(("saved", "board", "own-lines", "sidebar", "follow-board", "account"), value),
    )(damaged(value))


def main():
    wanted = " ".join(sys.argv[1:]).lower()
    with socket.socket() as free:
        free.bind(("127.0.0.1", 0))
        port = free.getsockname()[1]
    server = subprocess.Popen(
        ["node", "serve.mjs"],
        cwd=here,
        env={**os.environ, "PORT": str(port), "HOST": "127.0.0.1"},
        stdout=subprocess.PIPE,
        text=True,
    )
    server.stdout.readline()
    failed = 0
    try:
        with sync_playwright() as p:
            browser = p.chromium.launch()
            for name, run, options in checks:
                if wanted not in name.lower():
                    continue
                for attempt in range(6):
                    visitor = Visitor(browser, f"http://localhost:{port}", **options)
                    try:
                        run(visitor)
                        assert not visitor.errors, visitor.errors[0]
                        print("  ok    ", name, flush=True)
                        break
                    except Slow:
                        if attempt == 5:
                            failed += 1
                            print(f"  BROKEN {name} · too slow for a double click", flush=True)
                    except Exception as error:
                        failed += 1
                        where = traceback.extract_tb(error.__traceback__)
                        line = next((f.lineno for f in reversed(where) if f.filename == __file__), "")
                        text = str(error).strip().split("\n")[0][:200]
                        print(f"  BROKEN {name} · line {line} · {text}", flush=True)
                        break
                    finally:
                        visitor.context.close()
            browser.close()
    finally:
        server.terminate()
    print(f"{failed} broken." if failed else "Nothing broke.")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
