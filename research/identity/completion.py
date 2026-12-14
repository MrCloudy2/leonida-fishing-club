"""S04 standalone host-side receipt clock. Real input cannot assert completion."""
import argparse
from collections import Counter
import json
from pathlib import Path
import re
import threading
import time

from observe import watch


SAMPLE = re.compile(r"ViceMenu: Lua Completion: S04 (start|gap|(?:loading|fade|inactive|playing|unavailable) (?:busy|other|\?) (?:busy|other|\?))$")
THREAD = re.compile(r"plugin scripts run in game script thread (\d+) ")


def hints(stream):
    # Handles stay in memory only. Re-election can also happen without a load.
    seen = set()
    for line in stream:
        m = SAMPLE.search(line.rstrip())
        if m:
            yield m[1]
        m = THREAD.search(line)
        if m:
            yield "thread_repeat" if m[1] in seen else "thread_new"
            seen.add(m[1])
        if "stopped: electing another" in line:
            yield "thread_stop"


def follow(path):
    if path.exists():
        raise ValueError("use a fresh isolated mods directory")
    while not path.exists():
        time.sleep(0.05)
    with path.open("rb") as f:
        partial = b""
        while True:
            chunk = f.read(65536)
            if chunk:
                parts = (partial + chunk).split(b"\n")
                partial = parts.pop()
                if len(partial) > 65536:
                    raise ValueError("oversized log line")
                for line in parts:
                    yield line.decode(errors="replace")
            else:
                if path.stat().st_size < f.tell():
                    raise ValueError("log truncated")
                time.sleep(0.05)


def capture(data, log):
    lock = threading.Lock()

    def emit(kind, slot=None):
        with lock:
            print(json.dumps([time.monotonic_ns()//1000000, kind, slot]), flush=True)

    def read_game():
        try:
            for hint in hints(follow(log)):
                emit(hint)
        finally:
            emit("log_lost")

    threading.Thread(target=read_game, daemon=True).start()
    try:
        for kind, slot in watch(data):
            emit(kind, slot)
    finally:
        emit("watch_end")


def summary(rows):
    counts, payloads, destinations = Counter(), [], []
    last = -1
    for tick, kind, slot in rows:
        if tick < last:
            raise ValueError("out of order")
        last = tick
        if kind in ("payload", "destination"):
            if type(slot) is not int or not 0 <= slot <= 15:
                raise ValueError("unknown slot")
            (payloads if kind == "payload" else destinations).append(slot)
        elif kind not in {"header", "ready", "new-container", "watch_end", "log_lost",
                          "thread_new", "thread_repeat", "thread_stop"}:
            if not SAMPLE.fullmatch("ViceMenu: Lua Completion: S04 " + kind):
                raise ValueError("unexpected live evidence")
        counts[kind] += 1
    return dict(observations=dict(counts), payloads=payloads, destinations=destinations,
                delivery="unknown", application="unknown",
                reason="no operation-bound port or title result")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="action", required=True)
    live = sub.add_parser("watch")
    live.add_argument("data", type=Path)
    live.add_argument("log", type=Path)
    report = sub.add_parser("report")
    report.add_argument("events", type=Path)
    report.add_argument("--start", type=int, default=0)
    report.add_argument("--end", type=int, default=2**63)
    if (args := parser.parse_args()).action == "watch":
        try:
            capture(args.data, args.log)
        except KeyboardInterrupt:
            pass
    else:
        with args.events.open() as f:
            print(json.dumps(summary(row for row in map(json.loads, f) if args.start <= row[0] < args.end)))
