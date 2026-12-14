"""Single-threaded model. No native bindings, memory addresses or game state."""
from contextlib import contextmanager
from dataclasses import dataclass
from math import isfinite

from skill import History, Profile


@dataclass(frozen=True)
class Context:
    profile: Profile
    enabled: bool = False
    build_verified: bool = False
    mode: str = "unknown"
    exclusive: bool = False  # False includes unknown or EasyFishing present

    def allowed(self, history):
        return (self.enabled is True and history.current is not None
                and history.current == self.profile and self.profile.verified is True
                and self.build_verified is True and self.mode == "free_roam"
                and self.exclusive is True)


@dataclass(frozen=True)
class Reading:
    value: float
    owner: str | None = None


class ReelSlot:
    """A new immutable reading on EVERY write, even if the numeric value repeats."""

    def __init__(self, value):
        self.write(value)

    def write(self, value, owner=None):
        self.reading = Reading(value, owner)
        return self.reading


def finite(value):
    # Reject malformed samples, including integers too large to convert to float.
    return (type(value) is float and isfinite(value)) or (
        type(value) is int and value.bit_length() <= 53)


class Reel:
    """One simulated reel field. begin() is called once per new cast."""

    def __init__(self, history: History, slot: ReelSlot):
        self.history = history
        self.slot = slot
        self.context = None
        self.snapshot = None
        self._expected = None

    def begin(self, context: Context) -> bool:
        if self.context is not None or context is None or not context.allowed(self.history):
            return False
        reading = self.slot.reading
        value = reading.value
        summary = self.history.summary()
        if (reading.owner is not None or not finite(value) or value <= 0
                or not isfinite(value * summary.multiplier)):
            return False
        self._generation = self.history.generation
        self.context = context
        self.snapshot = summary
        self._baseline = value
        self._expected = reading
        return True

    @contextmanager
    def cast(self, context):
        """For a caller with a scoped cast lifetime, including exceptional exit."""
        started = self.begin(context)
        snapshot = self.snapshot
        try:
            yield started
        finally:
            if started and self.snapshot is snapshot:
                self.stop()

    def _restore(self):
        if self._expected is not None and self.slot.reading is self._expected:
            if self._expected.owner == "skill":
                self._expected = self.slot.write(self._baseline)

    def stop(self):
        """End, disable, interruption and orderly reload use the same cleanup."""
        self._restore()
        self.context = self.snapshot = self._expected = None

    def sample(self, context: Context, input_amount: float, *, hooked: bool) -> float:
        """Return the effective coefficient. Never synthesize player input."""
        if self.context is None:
            return self.slot.reading.value
        if (context != self.context or not context.allowed(self.history)
                or self.history.generation != self._generation
                or self.slot.reading is not self._expected
                or not finite(input_amount)
                or type(hooked) is not bool):
            self.stop()
        elif not hooked or input_amount <= 0 or self.snapshot.rank == 0:
            self._restore()
        elif self._expected.owner is None:
            self._expected = self.slot.write(self._baseline * self.snapshot.multiplier, "skill")
        return self.slot.reading.value
