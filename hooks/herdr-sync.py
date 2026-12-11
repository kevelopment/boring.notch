#!/usr/bin/env python3
"""Optional Herdr bridge plugin for boring.notch Agents tab.

Polls `hc ls --json` + `hc get <addr>` and syncs live agent terminals
(claude-code, pi, codex, etc.) to boring.notch's localhost inbox
(http://127.0.0.1:47821/agents), matching Menagerie's exact pet rolls and
seen/unread status.
"""

import argparse
import http.server
import json
import os
import pathlib
import re
import subprocess
import sys
import threading
import time
import urllib.error
import urllib.parse
import urllib.request

PORT = int(os.environ.get("BORING_NOTCH_AGENTS_PORT", "47821"))
FOCUS_PORT = int(os.environ.get("BORING_NOTCH_HERDR_FOCUS_PORT", "47822"))
BASE = f"http://127.0.0.1:{PORT}/agents"
IGNORED_AGENTS = {"zsh", "bash", "fish", "sh", "nu", "tmux"}
NAMES_FILE = pathlib.Path.home() / ".local" / "share" / "menagerie" / "names.json"

SPECIES = [
    "duck", "goose", "blob", "cat", "dragon", "octopus", "owl", "penguin",
    "turtle", "snail", "ghost", "axolotl", "capybara", "cactus", "robot",
    "rabbit", "mushroom", "chonk",
]
RARITIES = [
    ("common", 50, 5),
    ("uncommon", 27, 15),
    ("rare", 14, 25),
    ("epic", 6, 35),
    ("legendary", 3, 50),
]
HAT_IDS = ["crown", "tophat", "propeller", "halo", "wizard", "beanie", "tinyduck"]
EYE_IDS = ["dot", "star", "cross", "ring", "swirl", "round"]
NAMES = [
    "Biscuit", "Pixel", "Tofu", "Mochi", "Pepper", "Nugget", "Bolt", "Comet",
    "Rusty", "Sage", "Pumpkin", "Blueberry", "Meatball", "Button", "Storm", "Noodle",
    "Pistachio", "Caramel", "Sprocket", "Sparky", "Rosemary", "Gnocchi", "Ember", "Brass",
]
STOP_WORDS = set(
    "a an the and or for to of in on at by with from fix add make update remove use "
    "when is are be not into via bug issue task todo please should can grafana app "
    "session agent claude pr new our my we it this that".split()
)


def _imul(a: int, b: int) -> int:
    return ((a * b) & 0xFFFFFFFF)


def hash_of(s: str) -> int:
    h = 2166136261
    for ch in s:
        h = _imul(h ^ ord(ch), 16777619)
    return h & 0xFFFFFFFF


def mulberry32(seed: int):
    a = seed & 0xFFFFFFFF

    def rnd() -> float:
        nonlocal a
        a = (a + 0x6D2B79F5) & 0xFFFFFFFF
        t = a
        t = _imul(t ^ (t >> 15), t | 1)
        t ^= (t + _imul(t ^ (t >> 7), t | 61)) & 0xFFFFFFFF
        return ((t ^ (t >> 14)) & 0xFFFFFFFF) / 4294967296.0

    return rnd


def roll_pet(address: str) -> dict:
    rnd = mulberry32(hash_of(address))
    species = SPECIES[int(rnd() * len(SPECIES))]

    r = rnd() * 100.0
    rar_id, rar_floor = RARITIES[0][0], RARITIES[0][2]
    for rid, weight, floor in RARITIES:
        r -= weight
        if r < 0:
            rar_id, rar_floor = rid, floor
            break

    # Advance RNG identically to roll.js (stats)
    peak = int(rnd() * 5)
    dump = int(rnd() * 5)
    if dump == peak:
        dump = (dump + 2) % 5
    _top = min(100, rar_floor + 40 + int(rnd() * (61 - rar_floor)))
    for i in range(5):
        if i == peak:
            pass
        elif i == dump:
            rnd()
        else:
            rnd()

    eyes = EYE_IDS[int(rnd() * len(EYE_IDS))]
    hat = "none" if rar_id == "common" else HAT_IDS[int(rnd() * len(HAT_IDS))]
    shiny = rnd() < 0.02
    rolled_name = NAMES[int(rnd() * len(NAMES))]
    return {
        "species": species,
        "rarity": rar_id,
        "eyes": eyes,
        "hat": hat,
        "shiny": shiny,
        "rolled_name": rolled_name,
    }


def pet_name_from_title(title: str | None) -> str:
    tokens = re.split(r"[^A-Za-z0-9]+", title or "")
    for tok in tokens:
        if len(tok) > 2 and tok.lower() not in STOP_WORDS and not tok.isdigit():
            return tok[0].upper() + tok[1:10].lower()
    return "Pip"


def load_custom_names() -> dict[str, str]:
    try:
        return json.loads(NAMES_FILE.read_text())
    except Exception:
        return {}


def map_status(detail: dict, fallback_raw: str | None) -> str:
    st_obj = detail.get("status")
    raw = (st_obj.get("state") if isinstance(st_obj, dict) else st_obj) or fallback_raw or ""
    s = str(raw).strip().lower()
    # If any child/subagent record is still working, keep the parent as working (no premature unread flash)
    records = detail.get("records")
    if isinstance(records, dict) and s in ("done", "finished", "unread"):
        if any(isinstance(r, dict) and str(r.get("state") or "").lower() == "working" for r in records.values()):
            return "working"
    if s in ("needs-you", "asking", "permission", "blocked"):
        return "asking"
    if s in ("working", "running", "busy"):
        return "working"
    if s in ("parked", "paused"):
        return "parked"
    if s in ("done", "finished", "unread"):
        turn = detail.get("turn") or 0
        labels = detail.get("labels") or {}
        try:
            seen = int(labels.get("herdr.seen", 0))
        except Exception:
            seen = 0
        return "unread" if int(turn) > seen else "sleeping"
    return "sleeping"


def http_req(method: str, url: str, payload: dict | None = None) -> None:
    data = json.dumps(payload).encode("utf-8") if payload is not None else None
    headers = {"Content-Type": "application/json"} if data is not None else {}
    req = urllib.request.Request(url, data=data, headers=headers, method=method)
    try:
        with urllib.request.urlopen(req, timeout=2):
            pass
    except Exception:
        pass


def fetch_terminals() -> list[dict]:
    try:
        out = subprocess.check_output(["hc", "ls", "--json"], stderr=subprocess.DEVNULL, timeout=5)
        return json.loads(out.decode("utf-8")).get("terminals", [])
    except Exception:
        return []


def fetch_detail(addr: str) -> dict:
    try:
        out = subprocess.check_output(["hc", "get", addr], stderr=subprocess.DEVNULL, timeout=3)
        return json.loads(out.decode("utf-8"))
    except Exception:
        return {}


def sync_once(seen_ids: set[str], prev_meta: dict[str, tuple[str, int, int]]) -> set[str]:
    terms = fetch_terminals()
    custom_names = load_custom_names()
    current_ids: set[str] = set()

    for t in terms:
        if t.get("state") != "live":
            continue
        agent = (t.get("agent") or "").lower()
        if agent in IGNORED_AGENTS or not t.get("status"):
            continue

        addr = t.get("address") or ""
        if not addr:
            continue

        detail = fetch_detail(addr)
        # Only top-level main sessions; skip child/subagent terminals
        if detail.get("parent"):
            continue
        aid = f"hc-{addr}"
        current_ids.add(aid)

        pet = roll_pet(addr)
        title = (detail.get("title") or "").strip()
        st_obj = detail.get("status") if isinstance(detail.get("status"), dict) else {}
        raw_state = str((st_obj.get("state") if isinstance(st_obj, dict) else st_obj) or t.get("status") or "").lower()
        msg = (st_obj.get("msg") or "").strip()
        where = (t.get("where") or "").split("/")[0].strip()

        turn = int(detail.get("turn") or 0)
        labels = detail.get("labels") or {}
        try:
            seen_turn = int(labels.get("herdr.seen", 0))
        except Exception:
            seen_turn = 0

        display_name = custom_names.get(addr) or pet_name_from_title(title) or where or agent
        summary = msg or (title if title and title != display_name else where or agent)
        computed_status = map_status(detail, t.get("status"))

        prev = prev_meta.get(aid)
        prev_meta[aid] = (raw_state, turn, seen_turn)

        # Avoid clobbering hook-driven asking/unread states when hc's snapshot hasn't changed.
        include_status = True
        if prev is not None:
            prev_state, prev_turn, prev_seen = prev
            if computed_status == "sleeping" and prev_state == raw_state and seen_turn == prev_seen and turn == prev_turn:
                include_status = False

        payload: dict = {
            "name": display_name,
            "summary": summary,
            "cwd": detail.get("cwd") or t.get("cwd"),
            "source": f"herdr:{agent}",
            "focus_url": f"http://127.0.0.1:{FOCUS_PORT}/focus/{urllib.parse.quote(addr, safe='')}",
            "species": pet["species"],
            "rarity": pet["rarity"],
            "eyes": pet["eyes"],
            "hat": pet["hat"],
            "shiny": pet["shiny"],
            "pet_name": display_name,
            "ttl_seconds": 120,
        }
        if include_status:
            payload["status"] = computed_status
        http_req("POST", f"{BASE}/{urllib.parse.quote(aid, safe='')}", payload)

    for gone in seen_ids - current_ids:
        http_req("DELETE", f"{BASE}/{urllib.parse.quote(gone, safe='')}")
        prev_meta.pop(gone, None)

    return current_ids


class _FocusHandler(http.server.BaseHTTPRequestHandler):
    def do_POST(self) -> None:
        self._handle()

    def do_GET(self) -> None:
        self._handle()

    def _send_json(self, obj: dict) -> None:
        body = json.dumps(obj).encode("utf-8")
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def _handle(self) -> None:
        raw_path = self.path.split("?", 1)[0]
        if raw_path.startswith("/focus/"):
            addr = urllib.parse.unquote(raw_path[len("/focus/"):])
            if re.fullmatch(r"[A-Za-z0-9_-]+", addr):
                subprocess.run(["herdr-app", "do", "agent.focus", "--terminal", addr],
                               stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=5)
                subprocess.run(["open", "-b", "dev.herdr.app"],
                               stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=5)
                self._send_json({"ok": True, "terminal": addr})
                return

        if raw_path.startswith("/focus-iterm/"):
            sid = urllib.parse.unquote(raw_path[len("/focus-iterm/"):])
            guid = sid.split(":", 1)[-1]
            if re.fullmatch(r"[A-Za-z0-9_:-]+", guid):
                script = f'''
tell application "iTerm2"
    activate
    repeat with w in windows
        repeat with t in tabs of w
            repeat with s in sessions of t
                if unique ID of s is "{guid}" then
                    select t
                    select s
                    select w
                    return
                end if
            end repeat
        end repeat
    end repeat
end tell
'''
                subprocess.run(["osascript", "-e", script],
                               stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=5)
                self._send_json({"ok": True, "iterm_session": guid})
                return

        if raw_path.startswith("/focus-app/"):
            app = urllib.parse.unquote(raw_path[len("/focus-app/"):])
            if re.fullmatch(r"[A-Za-z0-9 ._-]+", app):
                subprocess.run(["open", "-a", app],
                               stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=5)
                self._send_json({"ok": True, "app": app})
                return

        self.send_response(404)
        self.end_headers()

    def log_message(self, format: str, *args) -> None:
        return


def start_focus_server() -> None:
    http.server.ThreadingHTTPServer.allow_reuse_address = True
    server = http.server.ThreadingHTTPServer(("127.0.0.1", FOCUS_PORT), _FocusHandler)
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--once", action="store_true", help="Sync once and exit")
    parser.add_argument("--interval", type=float, default=3.0, help="Poll interval in seconds")
    args = parser.parse_args()

    if not args.once:
        start_focus_server()

    seen: set[str] = set()
    prev_meta: dict[str, tuple[str, int, int]] = {}
    seen = sync_once(seen, prev_meta)
    if args.once:
        return 0

    while True:
        time.sleep(args.interval)
        seen = sync_once(seen, prev_meta)


if __name__ == "__main__":
    sys.exit(main())
