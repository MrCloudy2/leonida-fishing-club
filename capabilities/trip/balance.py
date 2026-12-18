"""LOOP2 cash balance model, before (LOOP1 rule) and after (career.lua). Planning figures only.

usage: python capabilities/trip/balance.py [ATLAS_JSON CONFIG_JSON]   compare economies
       python capabilities/trip/balance.py --check                   prices match career.lua

Without the private atlas every area is 2.5 km from either buyer. Prints minutes and dollars only,
never coordinates. Bite, loss and weight figures are assumptions calibrated on LOOP1 owner play
(66 s to the free lead, 77 s to the first fish, 1.5-5.4 lb typical catches).
"""
import json, math, random, subprocess, sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
WALLET_CAP = 20000
TARGETS = {"Stoplight Parrotfish": 32, "Channel Catfish": 98, "Atlantic Spadefish": 96, "Permit": 322, "Cobia": 337}
# career.lua constants (checked by --check against the Lua source of truth).
LEGAL = {1: 6, 2: 8, 3: 10}
PER_LB = 2
DEALER = [125, 160, 200, 250]
PROTECTED = {"Hogfish", "Northern Red Snapper", "Black Grouper", "Common Snook", "Permit", "Cobia"}
PROHIBITED = {"Yellowtail Snapper", "Spotted Moray Eel", "Atlantic Tarpon"}
PERMITS = {2: 4000, 3: 10000}        # permanent passes
FENCE = 80                           # % of the club list for an ordinary fish poached without a licence
LEGAL_BONUS = [40, 80, 130, 200]            # per requested fish
DEALER_BONUS = [40, 50, 60, 75]
COOL = {"legal": [300, 150, 0, 0], "dealer": [180, 90, 0, 0]}      # active seconds after a completed order
RANKS = ["Starter", "Regular", "Specialist", "Pro"]
WEIGHT = {"Small": 2.0, "Medium": 6.0}
BITE_S = {"Small": 75, "Medium": 110}
LOSS = {"Small": 0.15, "Medium": 0.25}
SPEED = 11.0          # m/s, Bombora straight-line equivalent
SELL_S = 90           # walk up, mark all, confirm, auto payout


def load():
    names = dict(l.split(" ", 1) for l in (ROOT / "Club/species.txt").read_text().splitlines() if l)
    guide = {}
    for line in (ROOT / "Club/guide.txt").read_text().splitlines():
        key, tier, p, _, lure = line.split("|")
        cls = lure.split()[0].replace("Small or large saltwater*", "Small")
        guide[names[key]] = dict(key=key, tier=int(tier), guide=int(p), lure=lure, cls=cls, km=(2.5, 2.5))
    return guide


def legal_list(g, name):
    lst = g["guide"] * LEGAL[g["tier"]]
    return lst * 150 // 100 if name in PROTECTED else lst


def dealer_list(g, name, rank):
    lst = g["guide"] * LEGAL[g["tier"]] * DEALER[rank] // 100
    return lst * 130 // 100 if name in PROHIBITED else lst


def dealer_price(g, name, legal, rank):
    """The dealer: dealer rates for endangered fish and legal fish its job takes, a fence rate otherwise."""
    if legal or name in PROHIBITED:
        return dealer_list(g, name, rank)
    return g["guide"] * LEGAL[g["tier"]] * FENCE // 100


def price(g, name, oz, legal, rank=0, buyer=None):
    market = buyer == "market" or (buyer is None and not legal)
    base = dealer_price(g, name, legal, rank) if market else legal_list(g, name)
    t = TARGETS.get(name)
    return base + (oz // 16) * PER_LB + ((legal_list(g, name) + 2) // 4 if t and oz > t else 0)


def old_price(g, name, oz, legal):
    """LOOP1: guide x6, +$2/lb, +25 % above the challenge weight, dealer +25 %."""
    base = g["guide"] * 6 + (oz // 16) * 2
    t = TARGETS.get(name)
    if t and oz > t:
        base += (g["guide"] * 6 + 2) // 4
    return base if legal else base * 5 // 4


def tag_cost(g, name):
    return max(25, (legal_list(g, name) * 35 // 100 + 12) // 25 * 25)


def trip(g, legal, value, rng, tag=0, km=None):
    """One six-fish trip to one area and back to one buyer. Returns (minutes, cash)."""
    km = km if km is not None else g["km"][0 if legal else 1]
    t, cash = 2 * km * 1000 / SPEED + SELL_S, 0
    for _ in range(6):
        while True:
            t += BITE_S[g["cls"]] * rng.uniform(0.6, 1.4)
            if rng.random() >= LOSS[g["cls"]]:
                break
        oz = int(WEIGHT[g["cls"]] * rng.uniform(0.5, 1.5) * 16)
        cash += value(oz) - tag
    return t / 60, cash


def average(fn, runs=400):
    rows = [fn() for _ in range(runs)]
    return sum(r[0] for r in rows) / runs, sum(r[1] for r in rows) / runs


def scenarios(guide):
    rng = random.Random(7)
    out = []

    def add(label, mins, cash, note=""):
        out.append((label, mins, cash, cash / mins * 60, note))

    pf, ys, hog = guide["Stoplight Parrotfish"], guide["Yellowtail Snapper"], guide["Hogfish"]
    tg = guide["Tiger Grouper"]
    m, c = average(lambda: trip(pf, True, lambda oz: old_price(pf, "Stoplight Parrotfish", oz, True), rng))
    add("BEFORE legal Parrotfish (LOOP1)", m, c)
    m, c = average(lambda: trip(pf, False, lambda oz: old_price(pf, "Stoplight Parrotfish", oz, False), rng))
    add("BEFORE dealer Parrotfish (LOOP1)", m, c)
    m, c = average(lambda: trip(pf, True, lambda oz: price(pf, "Stoplight Parrotfish", oz, True), rng))
    add("AFTER Starter legal Parrotfish", m, c, "starting broke, no fees")
    base_legal = c / m * 60
    # Legal order: two 3-fish two-species orders per trip, 3 x $40 x 1.25 bonus each, 5 min cooldown.
    bonus = LEGAL_BONUS[0] * 3 * 125 // 100
    m, c = average(lambda: trip(pf, True, lambda oz: price(pf, "Stoplight Parrotfish", oz, True), rng))
    add("AFTER Starter legal + orders", m, c + 2 * bonus, "+%d%% over solo, Coastal saved in %.1f trips" % (
        round(200 * bonus / c), PERMITS[2] / (c + 2 * bonus)))
    # Black market (after two club orders): endangered Yellowtail with no job, at each rank.
    # Rank decides the tiers the dealer takes: tier 2 from the start, tier 3 from Specialist.
    for rank in (0, 1, 2, 3):
        m, c = average(lambda: trip(ys, False, lambda oz: price(ys, "Yellowtail Snapper", oz, False, rank), rng))
        add("AFTER %s poached Yellowtail (no job)" % RANKS[rank], m, c, "%.1fx early legal" % (c / m * 60 / base_legal))
    # No Coastal permit: a Hogfish is poached and fetches the fence rate.
    m, c = average(lambda: trip(hog, False, lambda oz: price(hog, "Hogfish", oz, False, 1), rng))
    add("AFTER Regular poached Hogfish (fence)", m, c, "%d%% of club list" % FENCE)
    fence_c = c
    # Stage-3 job (Hog Box: 2 Hogfish + 1 Yellowtail) on top, dealer rates for its fish.
    bids = 2 * dealer_list(hog, "Hogfish", 1) + dealer_list(ys, "Yellowtail Snapper", 1)
    job = bids * DEALER_BONUS[1] // 100 * 125 // 100
    add("AFTER Regular Hogfish + Hog Box job", m, c + job + 2 * (dealer_list(hog, "Hogfish", 1) - dealer_price(hog, "Hogfish", False, 1)),
        "job bonus $%d" % job)
    m, c = average(lambda: trip(hog, True, lambda oz: price(hog, "Hogfish", oz, True), rng, tag=tag_cost(hog, "Hogfish")))
    add("AFTER Coastal legal Hogfish with tags", m, c, "tag $%d each, %+d%% vs poached" % (
        tag_cost(hog, "Hogfish"), round(100 * (c - fence_c) / fence_c)))
    m, c = average(lambda: trip(tg, True, lambda oz: price(tg, "Tiger Grouper", oz, True), rng))
    add("AFTER Coastal legal Tiger Grouper", m, c, "permit $%d back in %.1f trips" % (PERMITS[2], PERMITS[2] / c))
    mor = guide["Spotted Moray Eel"]
    for rank in (2, 3):
        m, c = average(lambda: trip(mor, False, lambda oz: price(mor, "Spotted Moray Eel", oz, False, rank), rng))
        add("AFTER %s poached Moray (no job)" % RANKS[rank], m, c, "%.1fx early legal" % (c / m * 60 / base_legal))
    return out, base_legal


def check():
    """Every catchable price in career.lua equals this model, at every rank."""
    guide = load()
    lua = r'''
local shop=dofile("capabilities/shop/shop.lua")
local C=dofile("capabilities/trip/career.lua")
local function r(p) local f=assert(io.open(p)); local t=f:read("a"); f:close(); return t end
local cat=shop.parse_catalogue(r("Club/species.txt"),r("Club/guide.txt"))
local c=C.new(cat)
for k,n in pairs(cat.fish) do
  for rank=1,4 do io.write(n,"|",rank,"|",c:price(k,40,true,rank),"|",c:price(k,40,false,rank),"|",c:tagCost(k) or 0,"|",c:price(k,40,true,rank,"market"),"\n") end
end'''
    text = subprocess.run(["lua5.4", "-"], input=lua, text=True, capture_output=True, cwd=ROOT, check=True).stdout
    n = 0
    for line in text.splitlines():
        name, rank, lp, dp, tag, jp = line.split("|")
        g, rank = guide[name], int(rank) - 1
        assert int(lp) == price(g, name, 40, True), (name, lp)
        assert int(dp) == price(g, name, 40, False, rank), (name, rank, dp)
        assert int(jp) == price(g, name, 40, True, rank, "market"), (name, rank, jp)
        assert int(tag) == (tag_cost(g, name) if name in PROTECTED else 0), (name, tag)
        n += 1
    print("balance.py matches career.lua for", n, "species x rank prices")


def main():
    if sys.argv[1:] == ["--check"]:
        return check()
    guide = load()
    if len(sys.argv) == 3:
        atlas = json.loads(Path(sys.argv[1]).read_text())
        cfg = json.loads(Path(sys.argv[2]).read_text())
        for row in atlas:
            if row.get("name") in guide and "key" in row:
                d = lambda p: math.hypot(row["x"] - p[0], row["y"] - p[1]) / 1000
                guide[row["name"]]["km"] = (d(cfg["shop"]), d(cfg["dealer9"]))
    rows, base = scenarios(guide)
    print("%-40s %6s %7s %8s  %s" % ("six-fish trip", "min", "cash", "$/hour", "note"))
    for r in rows:
        print("%-40s %6.1f %7.0f %8.0f  %s" % r)
    print("First upgrade: Coastal permit $%d, then Offshore $%d. Tags: %s." % (PERMITS[2], PERMITS[3], ", ".join(
        "%s $%d" % (n, tag_cost(guide[n], n)) for n in sorted(PROTECTED) if guide[n]["cls"] in WEIGHT)))
    print("Wallet cap $%d: payouts above it stay unpaid and are paid later, never lost." % WALLET_CAP)


if __name__ == "__main__":
    main()
