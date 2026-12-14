"""F04a. Pure balance and an in-memory projection of synthetic landing events."""
from dataclasses import dataclass

# (eligible lifetime landings, percent bonus), indexed by rank
TIERS = ((0, 0), (10, 5), (25, 10), (50, 15), (100, 20))


@dataclass(frozen=True)
class Summary:
    landings: int
    rank: int
    bonus_percent: int
    to_next: int | None

    @property
    def multiplier(self):
        return (100 + self.bonus_percent) / 100

    def phone(self):
        next_rank = "MAX" if self.to_next is None else f"{self.to_next} to next"
        return f"Rank {self.rank} | Reel +{self.bonus_percent}% | {next_rank}"


def rank_for(landings: int) -> Summary:
    if type(landings) is not int or landings < 0:
        raise ValueError("expected a nonnegative landing count")
    rank = max(i for i, (minimum, _) in enumerate(TIERS) if landings >= minimum)
    remaining = TIERS[rank + 1][0] - landings if rank + 1 < len(TIERS) else None
    return Summary(landings, rank, TIERS[rank][1], remaining)


def identifier(value):
    return isinstance(value, str) and bool(value.strip()) and value == value.strip()


@dataclass(frozen=True)
class Profile:
    owner: str  # opaque synthetic account/slot/lineage/character key
    session: str
    checkpoint: str
    verified: bool = False


@dataclass(frozen=True)
class Catch:
    profile: Profile
    catch_id: str
    outcome: str
    mode: str
    recognized: bool


class History:
    """One trusted checkpoint per owner. No import of installation-wide totals."""

    def __init__(self, checkpoints: dict[str, str]):
        self._checkpoints = checkpoints.copy()
        self._seen = set()
        self._counts = {}
        self._current = None
        self.generation = 0

    @property
    def current(self):
        return self._current

    def bind(self, profile: Profile | None) -> bool:
        self.generation += 1
        self._current = None
        if (profile is None or profile.verified is not True
                or not all(map(identifier, (profile.owner, profile.session, profile.checkpoint)))
                or self._checkpoints.get(profile.owner) != profile.checkpoint):
            return False
        self._current = profile
        return True

    def record(self, event: Catch) -> bool:
        if (self.current is None or event.profile != self.current or event.profile.verified is not True
                or not identifier(event.catch_id) or event.catch_id in self._seen
                or event.recognized is not True or event.mode != "free_roam"
                or event.outcome not in ("landed", "kept", "released")):
            return False
        self._seen.add(event.catch_id)
        owner = self.current.owner
        self._counts[owner] = self._counts.get(owner, 0) + 1
        return True

    def summary(self) -> Summary | None:
        if self.current is None:
            return None
        return rank_for(self._counts.get(self.current.owner, 0))


if __name__ == "__main__":
    print("Landings | Rank | Bonus | Input | To next")
    for n in (0, 9, 10, 24, 25, 49, 50, 99, 100, 101):
        s = rank_for(n)
        print(f"{n} | {s.rank} | +{s.bonus_percent}% | {s.multiplier:.2f}x | "
              f"{s.to_next if s.to_next is not None else 'MAX'}")
