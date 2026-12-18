"""LOOP1 cash balance model. Planning figures, not gameplay evidence.

usage: python capabilities/trip/balance.py [ATLAS_JSON CONFIG_JSON]

Without the private atlas every area is assumed 2.5 km from the buyer. Prints minutes and dollars
only, never coordinates. The price rule must match capabilities/trip/trip.lua (T.price).
"""
import json, math, random, sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
MULT, PER_LB, DEALER, TROPHY = 6, 2, 1.25, 0.25          # keep in step with trip.lua
WALLET_CAP = 20000
TARGETS = {"Stoplight Parrotfish": 32, "Channel Catfish": 98, "Atlantic Spadefish": 96, "Permit": 322, "Cobia": 337}
# Typical landed weight in lb by lure class (owner catches: 1.5 lb parrotfish, 5.4 lb snapper; game texts:
# 20 lb permit, 21 lb cobia). Spread is +-50 %.
WEIGHT = {"Small": 2.0, "Medium": 6.0, "Large": 18.0, "Candy": 4.0}
BITE_S = {"Small": 75, "Medium": 110, "Large": 150, "Candy": 180}   # first owner landing took 77 s
LOSS = {"Small": 0.15, "Medium": 0.25, "Large": 0.35, "Candy": 0.3}
TARGET_SHARE = 0.5          # half the landings at a marked area are the target, the rest common bycatch
SPEED = {"Bombora": 11.0, "fast boat": 22.0}                       # m/s, straight-line equivalent
SELL_S = 90                 # walk up, mark all, confirm, auto payout


def price(guide, cls, oz, name, legal=True):
    base = guide * MULT + (oz // 16) * PER_LB
    t = TARGETS.get(name)
    if t and oz > t:
        base += round(guide * MULT * TROPHY)
    return base if legal else math.floor(base * DEALER)


def lure_class(lure):
    return "Candy" if lure.startswith("Candy") else lure.split()[0].replace("Small or large", "Small")


def load():
    guide = {}
    names = dict(l.split(" ", 1) for l in (ROOT / "Club/species.txt").read_text().splitlines() if l)
    for line in (ROOT / "Club/guide.txt").read_text().splitlines():
        key, tier, p, where, lure = line.split("|")
        guide[key] = dict(name=names[key], tier=int(tier), guide=int(p), lure=lure, cls=lure_class(lure), km=2.5)
    if len(sys.argv) == 3:
        atlas = json.loads(Path(sys.argv[1]).read_text())
        shop = json.loads(Path(sys.argv[2]).read_text())["shop"]
        for row in atlas:
            if row.get("key") in guide:
                guide[row["key"]]["km"] = math.hypot(row["x"] - shop[0], row["y"] - shop[1]) / 1000
    return guide


def trip(g, speed, rng, bycatch):
    t, cash = 2 * g["km"] * 1000 / speed + SELL_S, 0
    for _ in range(6):
        while True:
            t += BITE_S[g["cls"]] * rng.uniform(0.6, 1.4)
            if rng.random() >= LOSS[g["cls"]]:
                break
        f = g if rng.random() < TARGET_SHARE else bycatch
        oz = int(WEIGHT[f["cls"]] * rng.uniform(0.5, 1.5) * 16)
        cash += price(f["guide"], f["cls"], oz, f["name"])
    return t / 60, cash


def main():
    guide = load()
    rng = random.Random(7)
    common = {c: min((g for g in guide.values() if g["cls"] == c), key=lambda g: g["guide"]) for c in WEIGHT}
    rows = []
    for g in guide.values():
        for boat, v in SPEED.items():
            runs = [trip(g, v, rng, common[g["cls"]]) for _ in range(400)]
            mins = sum(r[0] for r in runs) / len(runs)
            cash = sum(r[1] for r in runs) / len(runs)
            rows.append((g["name"], g["cls"], boat, mins, cash, cash / mins * 60))
    rows.sort(key=lambda r: (r[2], -r[5]))
    print("%-26s %-6s %-9s %6s %7s %8s" % ("target", "lure", "boat", "min", "trip $", "$/hour"))
    for r in rows:
        print("%-26s %-6s %-9s %6.1f %7.0f %8.0f" % r)
    for boat in SPEED:
        b = [r for r in rows if r[2] == boat]
        print(f"{boat}: trips {min(r[4] for r in b):.0f}-{max(r[4] for r in b):.0f} $, "
              f"{min(r[5] for r in b):.0f}-{max(r[5] for r in b):.0f} $/hour; wallet cap {WALLET_CAP} after "
              f"{WALLET_CAP / max(r[4] for r in b):.1f} best trips")


if __name__ == "__main__":
    main()
