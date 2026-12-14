"""Synthetic contract tests only; these do not probe a physical device."""
from dataclasses import replace
import random
import unittest

from budget import Budget, Certificate, Window


WIN = Certificate("matched", "windows", 2, True, True, True, True)
PHONE = replace(WIN, platform="android", sustained_seconds=1800)
GOOD = Window(0, "matched", 1, True, False, True, 0.3, 0.01, 0.6, 0)


def run(b, start, stop, **changes):
    return [b.decide(replace(GOOD, now=i, **changes)) for i in range(start, stop)]


class TestBudget(unittest.TestCase):
    def test_no_automatic_certificate(self):
        for cert in (
            Certificate("matched", "windows", 2), replace(PHONE, sustained_seconds=1799),
            replace(PHONE, sustained_seconds=float("inf")), replace(WIN, platform="linux"),
            replace(WIN, key="other"), replace(WIN, max_extra=64), replace(WIN, max_extra=True),
            replace(WIN, parity=False), replace(WIN, release_ab=False),
            replace(WIN, present_input=False), replace(WIN, scheduler_trace=False)
        ):
            self.assertEqual(set(run(Budget(cert), 0, 91)), {0})

    def test_hysteresis_and_caps(self):
        b = Budget(WIN)
        self.assertEqual(run(b, 0, 61), [0]*30 + [1]*30 + [2])
        self.assertEqual(run(b, 61, 91, pressure=0.51), [2]*30)
        self.assertEqual(run(b, 91, 107, pressure=0.61), [2]*15 + [1])
        self.assertEqual(run(b, 107, 137, queue=0.05), [1]*29 + [0])
        self.assertEqual(run(b, 137, 167), [0]*29 + [1])
        self.assertEqual(run(Budget(PHONE), 0, 121), [0]*30 + [1]*91)

    def test_noise_and_quiet(self):
        b = Budget(WIN)
        for i in range(300):
            self.assertEqual(run(b, i, i+1, load=0.1 if i%14 == 0 else 0.6), [0])
        self.assertEqual(run(b, 300, 320, pressure=0.70), [0]*20)
        self.assertEqual(run(b, 320, 337), [0]*15+[1]*2)
        self.assertEqual(run(b, 337, 360, load=0.20), [1]*23)

    def test_emergency_stop_then_fresh_evidence(self):
        for change in (
            dict(api_ok=False), dict(active=False), dict(watchdog=True), dict(pressure=None),
            dict(pressure=float("nan")), dict(pressure=float("inf")), dict(pressure=-0.1),
            dict(pressure=0.75), dict(pressure=1.1), dict(pressure=True), dict(pressure=10**400),
            dict(due=1), dict(due=-1), dict(queue=0.1), dict(queue=-0.1), dict(load=-1),
            dict(age=2.01), dict(age=-0.1), dict(age=float("nan")), dict(key="new")
        ):
            with self.subTest(change=change):
                b = Budget(WIN)
                self.assertEqual(run(b, 0, 61)[-1], 2)
                self.assertEqual(run(b, 61, 62, **change), [0])
                self.assertEqual(run(b, 62, 93), [0]*30+[1])

    def test_stale_windows_and_scene_replacement(self):
        for stamp in (1, 60, 64):
            b = Budget(WIN)
            self.assertEqual(run(b, 0, 61)[-1], 2)
            self.assertEqual(run(b, stamp, stamp+31), [0]*30+[1])
        b = Budget(PHONE)
        self.assertEqual(run(b, 0, 31)[-1], 1)
        self.assertEqual(run(b, 31, 62, generation=2), [0]*30+[1])

    def test_randomized_bound(self):
        rng = random.Random(71)
        for cert, limit in [(WIN,2), (PHONE,1), (replace(WIN, parity=False),0)]:
            b = Budget(cert)
            for i in range(10000):
                danger = rng.random() < 0.02
                level = b.decide(replace(GOOD, now=i, watchdog=danger,
                                         load=rng.uniform(0.2,0.95)))
                self.assertTrue(0 <= level <= limit)
                if danger:
                    self.assertEqual(level,0)


if __name__ == "__main__":
    unittest.main()
