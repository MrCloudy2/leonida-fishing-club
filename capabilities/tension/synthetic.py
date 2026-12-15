"""F05 · Deterministic synthetic fights in the F02 probe row format. No game data.

The generator follows the observed and documented shape only: the fishing script keeps an
integer 0..100, raises it by 2 per script update while the processed reel input is positive
during a struggle, lowers it by 3 otherwise and passes value/100 to the rod (ragetools note,
consistent with F02's 0.01 quantization). The cadence is set to the F02 rates: about 0.1 per
second rising and 0.25 per second easing. Struggles start every 12 s and last about 5 s (F02). Button mode keeps the processed
input positive for 1.3 s after a release (F04c tail). Stick input has no tail.
"""
import random

F02_HEADER = ("ms,timer,epoch,mode,phase,flags,rod,active,input,speed,line,tension,f94,f9c,"
              "buttons,lt,rt,lx,ly,rx,ry")
BUTTON_X = 0x4000
TAIL_MS = 1300


def struggling(t):
    return t % 12000 < 5000


def default_hands(t):
    """Tap X, pause twice during a struggle and once in a calm."""
    pauses = ((2500, 4200), (13500, 15500), (7000, 8000))
    return not any(a <= t < b for a, b in pauses)


def fight(duration=20000, mode=1, hands=default_hands, seed=5, epoch=3, start_timer=100000,
          start_wall=5000000, lead=10, tail=5, events=()):
    """Return a list of row dicts: lead lure rows, a hooked fight, then post-hook rows.

    events is a sequence of (hooked_ms, kind) with kind in
    'pause' (game timer freezes for 600 ms of wall time), 'gap' (400 ms stall),
    'nan' (one unreadable tension), 'jump' (one implausible value), 'reload' (epoch + 1),
    'mode' (switch hold setting), 'unsupported' (build check fails for one row).
    """
    rng = random.Random(seed)
    rows, timer, wall, value, last_press = [], start_timer, start_wall, 0, None
    pending = sorted(events)
    phase = 4
    for k in range(lead):
        rows.append(_row(wall, timer, epoch, mode, phase, 0, 0.0, 0, 0))
        timer += 55
        wall += 55
    t0 = timer
    tick = 0
    while timer - t0 <= duration:
        t = timer - t0
        kind = pending.pop(0)[1] if pending and pending[0][0] <= t else None
        if kind == "pause":            # the game timer stands still while the wall clock runs
            for _ in range(10):
                wall += 60
                rows.append(_row(wall, rows[-1]["timer"], epoch, mode, 9, 8 if struggling(t) else 0, value / 100, 0, 0))
            wall += 60
        elif kind == "gap":
            timer += 400
            wall += 400
            t = timer - t0
        elif kind == "reload":
            epoch += 1
        elif kind == "mode":
            mode = 1 - mode
        pressed = hands(t)
        if pressed:
            last_press = t
        if mode == 1:
            reel = last_press is not None and t - last_press <= TAIL_MS
            buttons = BUTTON_X if pressed and (t // 110) % 2 == 0 else 0
            stick = 0
        else:
            reel = pressed
            buttons = 0
            stick = 30000 if pressed else 0
        if reel and struggling(t):
            value = min(100, value + 2) if tick % 4 == 0 else value
        elif tick % 2 == 0:
            value = max(0, value - 3)
        tension = value / 100
        if kind == "nan":
            tension = float("nan")
        elif kind == "jump":
            tension = min(1.0, tension + 0.5)
        rows.append(_row(wall, timer, epoch, mode, 9, 8 if struggling(t) else 0, tension, buttons,
                         stick, reel, supported=kind != "unsupported", angle=tick))
        tick += 1
        step = 55 + rng.randint(-6, 12)
        timer += step
        wall += step
    for k in range(tail):
        rows.append(_row(wall, timer, epoch, mode, 11, 0, 0.0, 0, 0))
        timer += 55
        wall += 55
    return rows


def _row(wall, timer, epoch, mode, phase, rod, tension, buttons, stick, reel=False, supported=True, angle=0):
    # A turning stick vector so the F04c classifier sees rotation, not a held stick.
    rx, ry = (0, 0) if not stick else ((30000, 0), (0, 30000), (-30000, 0), (0, -30000))[angle % 4]
    return dict(ms=wall, timer=timer, epoch=epoch, mode=mode, phase=phase, flags=1 if reel else 0,
                rod=rod, active=1 if reel else 0, input=0.97 if reel else 0.0, tension=tension,
                buttons=buttons, rx=rx, ry=ry, supported=supported)


def log_lines(rows):
    """Render rows as ViceHook log lines from the F02 probe, as response.parse reads them."""
    out = [f"[00:00:00.000] F02 start {F02_HEADER}"]
    line = 30.0
    for r in rows:
        line -= 0.01 if r["active"] else 0
        if not r["supported"]:
            out.append("[00:00:00.000] F02 fingerprint failed")
            continue
        tension = "nan" if r["tension"] != r["tension"] else f"{r['tension']:.2f}"
        cells = [r["ms"], r["timer"], r["epoch"], r["mode"], r["phase"], r["flags"], r["rod"], r["active"],
                 f"{r['input']:.2f}", "0", f"{line:.2f}", tension, "0", "0", r["buttons"], 0, 0, 0, 0,
                 r["rx"], r["ry"]]
        out.append("[00:00:00.000] F02 row " + ",".join(str(c) for c in cells))
    return out
