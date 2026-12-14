"""Experimental helper admission at safe dispatch boundaries, no OS/runtime hooks.

Output is an allowance for *new* helpers on the next job, never permission to
retire an in-flight worker. A zero result means the original reference path,
not the isolated split/0 prototype. No affinity or scheduling calls.
"""

from dataclasses import dataclass
from math import isfinite

QUIET = 15.0
COOLDOWN = 30.0
MAX_GAP = 2.0
MAX_QUEUE = 0.05
HARD_QUEUE = 0.10


def finite(value):
    return (type(value) is float and isfinite(value)) or (type(value) is int and abs(value) <= 2**53)


@dataclass(frozen=True)
class Certificate:
    # Key must identify executable, hardware, OS/runtime, load and camera class.
    key: str
    platform: str
    max_extra: int
    parity: bool = False
    release_ab: bool = False
    present_input: bool = False
    scheduler_trace: bool = False
    sustained_seconds: float = 0.0

    def cap(self):
        if not self.key or type(self.max_extra) is not int or self.max_extra not in (1, 2):
            return 0
        if not all(x is True for x in (
            self.parity, self.release_ab, self.present_input, self.scheduler_trace
        )):
            return 0
        if self.platform == "windows":
            return self.max_extra
        if self.platform == "android":
            if finite(self.sustained_seconds) and self.sustained_seconds >= 1800:
                return 1
        return 0


@dataclass(frozen=True)
class Window:
    now: float              # seconds, monotonic
    key: str
    generation: int
    active: bool
    watchdog: bool
    api_ok: bool
    pressure: float | None  # normalized by adapter, 0 cool ... 1 critical
    queue: float            # p95 scheduler delay / positive time budget
    load: float             # p95 eligible work / positive time budget
    due: int                # overdue simulation ticks
    age: float = 0.0        # telemetry age in seconds


class Budget:
    def __init__(self, certificate):
        self.certificate = certificate
        self.reset()

    def reset(self):
        self.level = 0
        self.last = None
        self.generation = None
        self.changed = None
        self.direction = 0
        self.since = None

    def decide(self, w):
        # No certificate, no extra worker. There is no topology-based override.
        limit = self.certificate.cap()
        if (not limit or w.key != self.certificate.key or w.active is not True
                or w.api_ok is not True or w.watchdog is not False
                or type(w.generation) is not int or w.generation < 0
                or type(w.due) is not int or w.due != 0
                or not all(finite(v) for v in (w.now, w.pressure, w.queue, w.load, w.age))
                or not 0 <= w.pressure < 0.75 or w.now < 0 or w.load < 0
                or not 0 <= w.queue < HARD_QUEUE or not 0 <= w.age <= MAX_GAP):
            self.reset()
            return 0
        if (self.last is None or self.generation != w.generation
                or not 0 < w.now - self.last <= MAX_GAP):
            self.reset()
            self.generation = w.generation
            self.last = self.changed = w.now
            return 0
        self.last = w.now
        # Up/down hysteresis. Move only one level; emergency reset bypasses the
        # minimum interval but starts another full cooldown before any retry.
        direction = 0
        if self.level and (w.pressure >= 0.60 or w.queue >= MAX_QUEUE or w.load < 0.10):
            direction = -1
        elif (self.level < limit and w.pressure <= 0.40 and w.queue < 0.025
              and w.load >= (0.25 if self.level == 0 else 0.50)):
            direction = 1
        if direction != self.direction:
            self.direction = direction
            self.since = w.now
        if (direction and w.now - self.since >= QUIET and w.now - self.changed >= COOLDOWN):
            self.level += direction
            self.changed = w.now
            self.direction = 0
            self.since = None
        return self.level
