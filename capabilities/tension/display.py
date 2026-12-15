"""F05 · Rank-based line tension cue, a pure offline display model.

The only gameplay signal is the rod line tension that F02 read at rod extension +0x98
(0 to 1, quantized in 0.01 steps). Nothing here reads or writes the game, scales input or
changes fish pull, struggle or break rules. The model never takes button or stick state:
a pressed button does not mean the line is tight (F04c measured a 1.2 to 1.7 s latched tail
after a button release), so tension is never derived from input.

What the display must not imply:

* No danger zone, break prediction, countdown or safe band. The 0.5 shake tunable has no
  verified relationship to breaks, and no break was ever observed (F02, F04c).
* No reliance on color. Every state is a word plus a distinct glyph shape.

The view is hidden whenever the signal is stale, unsupported or ambiguous, and all history is
cleared between casts and at every interruption (gap, pause, reload, mode change, cast exit).
"""
from dataclasses import dataclass, field
import math

HOOKED = 9                 # fishing task phase while a fish is on the line
SUPPORTED_MODES = (0, 1)   # raw hold-to-reel setting: 0 stick, 1 button. Raw 2 is untested.
GAP_MS = 150               # a longer step in game or wall time is a gap, never interpolated
JUMP = 0.10                # observed per-tick change is at most 0.03 in 10 hooked fights
LOW, HIGH = 0.0, 1.0       # the script passes an integer 0..100 divided by 100
PEAK_MS = 5000             # recent-peak memory for the top tier
RANKS = range(5)           # F04 trial ranks 0..4


@dataclass(frozen=True)
class Profile:
    """How much a rank sees. Rates are tension units per second, not tension levels."""
    tier: str
    window_ms: int          # trend window: shorter means faster but needs a cleaner signal
    hold_ms: int            # a shown direction stays at least this long (anti-flicker)
    on_rate: float          # |slope| needed to call a direction
    off_rate: float         # |slope| below which the trend is steady (hysteresis)
    strength: tuple = ()    # rate steps for chevrons, empty for direction only
    level: bool = False     # show the current level as a plain open-ended bar
    peak: bool = False      # show the highest level of the last PEAK_MS
    slow_ms: int = 0        # second, longer window that also catches slow steady drifts
    slow_rate: float = 0.0


PROFILES = {
    0: Profile("basic", 900, 600, 0.06, 0.03),
    1: Profile("basic", 750, 500, 0.06, 0.03),
    2: Profile("practised", 600, 400, 0.05, 0.025, strength=(0.15,), slow_ms=1500, slow_rate=0.025),
    3: Profile("experienced", 450, 300, 0.05, 0.025, strength=(0.10, 0.25), level=True,
               slow_ms=1200, slow_rate=0.025),
    4: Profile("experienced", 300, 250, 0.05, 0.025, strength=(0.10, 0.25), level=True, peak=True,
               slow_ms=1200, slow_rate=0.025),
}


@dataclass(frozen=True)
class Sample:
    """One script tick. There is deliberately no field for buttons or sticks."""
    timer: int                 # game timer, ms
    wall: int                  # monotonic wall clock, ms
    epoch: int                 # task or session epoch from the probe; a change is a reload
    mode: int                  # raw hold-to-reel setting
    phase: int
    tension: float             # NaN when the probe could not read it
    supported: bool = True     # build and fingerprint checks passed


@dataclass(frozen=True)
class View:
    shown: bool
    reason: str                # 'ok' or why the cue is hidden
    rank: int | None = None
    tier: str | None = None
    direction: str | None = None   # 'rising', 'easing' or 'steady'
    strength: int = 0              # 0 when the tier has no chevrons
    level: float | None = None     # only for tiers with a level bar
    peak: float | None = None      # only for the top tier
    peak_age_ms: int | None = None

    def text(self, width=20):
        """Monochrome rendering. Shape and word carry the meaning, never color."""
        if not self.shown:
            return f"   · {self.reason}"
        glyph = {"rising": "▲", "easing": "▼", "steady": "■"}[self.direction]
        mark = glyph * max(1, self.strength) if self.direction != "steady" else glyph
        out = f"{mark:<3} {self.direction.upper():<7}"
        if self.level is not None:
            out += " " + bar(self.level, self.peak, width)
            out += f" {round(self.level * 100):>3}"
        if self.peak is not None and self.peak > (self.level or 0):
            out += f"  peak {round(self.peak * 100)} {self.peak_age_ms / 1000:.1f}s ago"
        return out


def bar(level, peak=None, width=20):
    """An open bar with no frame, tick marks or zones. Full width is the field's own maximum."""
    n = max(0, min(width, round(level * width)))
    cells = ["▮"] * n + [" "] * (width - n)
    if peak is not None and peak > level:
        p = max(0, min(width - 1, round(peak * width) - 1))
        if p >= n:
            cells[p] = "╎"
    return "".join(cells)


def _slope(points):
    """Least squares slope in units per second over (ms, value) points."""
    n = len(points)
    mt = sum(t for t, _ in points) / n
    mv = sum(v for _, v in points) / n
    den = sum((t - mt) ** 2 for t, _ in points)
    if den == 0:
        return 0.0
    return 1000.0 * sum((t - mt) * (v - mv) for t, v in points) / den


@dataclass
class TensionCue:
    """Feed samples in order. Each call returns the view to draw until the next sample.

    A rank set during a cast takes effect at the next cast, as in F04.
    """
    rank: int = 0
    _pending: int | None = None
    _active: int | None = None
    _last: Sample | None = None
    _hist: list = field(default_factory=list)
    _peaks: list = field(default_factory=list)
    _dir: str | None = None
    _since: int = 0
    _view: View | None = None
    _strength: int = 0
    _strength_since: int = 0

    def __post_init__(self):
        self.set_rank(self.rank)

    def set_rank(self, rank):
        if type(rank) is not int or rank not in RANKS:
            raise ValueError("rank must be an integer 0..4")
        self._pending = rank

    def _clear(self):
        self._hist.clear()
        self._peaks.clear()
        self._dir = None
        self._since = 0
        self._strength = 0
        self._strength_since = 0

    def _end_cast(self):
        self._clear()
        self._active = None

    def feed(self, s: Sample) -> View:
        self._view = self._feed(s)
        return self._view

    def _feed(self, s):
        prev, self._last = self._last, s
        if not s.supported or s.mode not in SUPPORTED_MODES:
            self._end_cast()
            return View(False, "unsupported")
        if s.phase != HOOKED:
            self._end_cast()
            return View(False, "not-hooked")
        interruption = None
        if prev is not None and self._active is not None:
            if s.epoch != prev.epoch or s.mode != prev.mode:
                interruption = "reset"
                self._end_cast()
            elif s.timer < prev.timer or s.wall <= prev.wall:
                interruption = "reset"
                self._end_cast()
            elif s.timer == prev.timer:
                interruption = "paused"
                self._clear()
            elif s.timer - prev.timer > GAP_MS or s.wall - prev.wall > GAP_MS:
                interruption = "gap"
                self._clear()
        if self._active is None:              # first hooked sample of a cast
            self._active = self._pending
            self._clear()
        if interruption:
            return View(False, interruption, self._active)
        t = s.tension
        if not math.isfinite(t):
            self._clear()
            return View(False, "no-data", self._active)
        if t < LOW or t > HIGH or (self._hist and abs(t - self._hist[-1][1]) > JUMP):
            self._clear()
            return View(False, "ambiguous", self._active)
        p = PROFILES[self._active]
        self._hist.append((s.timer, t))
        while self._hist and self._hist[0][0] < s.timer - max(p.window_ms, p.slow_ms):
            self._hist.pop(0)
        if p.peak:
            self._peaks.append((s.timer, t))
            while self._peaks and self._peaks[0][0] < s.timer - PEAK_MS:
                self._peaks.pop(0)
        fast = [x for x in self._hist if x[0] >= s.timer - p.window_ms]
        if len(fast) < 3 or fast[-1][0] - fast[0][0] < 0.6 * p.window_ms:
            return View(False, "warming", self._active, p.tier)
        rate = _slope(fast)
        drift = 0           # -1, 0 or +1 from the slow window, only for tiers that have one
        if p.slow_ms and self._hist[-1][0] - self._hist[0][0] >= 0.8 * p.slow_ms:
            slow = _slope(self._hist)
            drift = (slow >= p.slow_rate) - (slow <= -p.slow_rate)
        want = self._dir
        if rate >= p.on_rate or (drift > 0 and rate >= 0):
            want = "rising"
        elif rate <= -p.on_rate or (drift < 0 and rate <= 0):
            want = "easing"
        elif abs(rate) < p.off_rate or want is None:
            want = "steady"
        changed = want != self._dir and (self._dir is None or s.timer - self._since >= p.hold_ms)
        if changed:
            self._dir, self._since = want, s.timer
        strength, agrees = 0, True
        if p.strength and self._dir != "steady":
            agrees = rate > 0 if self._dir == "rising" else rate < 0
            strength = 1 + sum(abs(rate) >= x for x in p.strength) if agrees else 1
        # Chevrons also hold for hold_ms, except a fall to one chevron when the rate disagrees.
        if changed or strength == 0 or s.timer - self._strength_since >= p.hold_ms or (
                strength == 1 and not agrees):
            if strength != self._strength or changed:
                self._strength_since = s.timer
            self._strength = strength
        strength = self._strength
        peak = age = None
        if p.peak:
            pt, peak = max(self._peaks, key=lambda x: (x[1], x[0]))
            age = s.timer - pt
        return View(True, "ok", self._active, p.tier, self._dir, strength,
                    t if p.level else None, peak, age)

    def at(self, wall: int) -> View:
        """View for a frame drawn between samples. Hides once the last sample is stale."""
        if self._last is None or self._view is None:
            return View(False, "not-hooked")
        if wall - self._last.wall > GAP_MS:
            return View(False, "stale", self._active)
        return self._view
