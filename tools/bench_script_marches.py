#!/usr/bin/env python3
"""Synthetic scheduler A/B: python tools/bench_script_marches.py --before 31a80b2.

Requires Git and a GCC-compatible C++17 compiler; no Godot build is needed.
Uses the actual script_marches() bodies, with fake placement effects and a
176-byte Linux actor fixture. Measures a scheduler pulse (one per five ticks),
not battle tick time, Windows, GPU usage or FPS. The due case exercises crowd
accounting at the cap, not deployment cost. For behavior in the game use
tools/run_tests.sh --require-native --filter=test_script_march_scheduling.
"""

import argparse
from pathlib import Path
import re
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
SOURCE = Path("native/src/battle_script.cpp")


def source_at(ref):
    if ref is None:
        return (ROOT / SOURCE).read_text(encoding="utf-8")
    return subprocess.check_output(["git", "show", f"{ref}:{SOURCE.as_posix()}"], cwd=ROOT, text=True)

def extract(source, label):
    f = re.search(r"bool NativeSiegeSession::Core::script_marches\(\) \{.*?\n\}", source, flags=re.S)
    assert f is not None
    return f.group().replace(
        "bool NativeSiegeSession::Core::script_marches()",
        f"__attribute__((noinline)) bool Core::{label}()",
    )

stub = r"""
#include <algorithm>
#include <array>
#include <cassert>
#include <chrono>
#include <cstddef>
#include <cstdint>
#include <iomanip>
#include <iostream>
#include <string>
#include <tuple>
#include <vector>

constexpr int64_t MAX_ACTORS = 16000, SPAWN_ROOM = 200, MARCH_GAP = 60, DETACHMENT = 14;
constexpr bool BD_NO = false;
namespace curtain {
enum Run { EAST, NORTH, WEST, SOUTH };
bool across(Run r) { return r == NORTH || r == SOUTH; }
}
struct BattleSpirit { static constexpr int CAPTAIN = 1; int role = 0; };
struct BattleNotice { static constexpr int GENERAL_ARRIVES = 1; };
struct Squad { BattleSpirit spirit; struct { int64_t id = 0; } key; };
struct Actor {
    std::array<std::byte, 56> prefix{};
    int64_t team = 0;
    bool alive = false;
    std::array<std::byte, 111> suffix{};
};
static_assert(sizeof(Actor) == 176);
struct World {
    int64_t tick = 30;
    std::vector<Actor> actors;
    std::vector<Squad> squads;
    std::vector<int> noticed;
};
struct BattleEvents { World &w; explicit BattleEvents(World &world) : w(world) {} };
struct BattleStructures {
    BattleEvents &e;
    explicit BattleStructures(BattleEvents &events) : e(events) {}
    void side_assault(int lane) { e.w.noticed.push_back(lane); }
};
struct Defense { int waves = 1; struct Troop { int type = 0; }; std::array<Troop, 2> troops{{{0}, {1}}}; };
struct DefensePlan {
    struct Entry { int lane; int64_t kind, count; };
    std::vector<Entry> entries;
    void column(Defense &, World &, int, int side, int64_t kind, int64_t count, int64_t turn) {
        entries.push_back({int(side * 100 + turn), kind, count});
    }
};
struct Core {
    struct Script {
        struct March { int64_t tick, side, kind, squads; };
        bool enabled = true;
        std::vector<March> marches;
        int64_t crowd = 100, general_kind = 1, general = -1;
        std::array<int64_t, 4> ready{}, sent{};
        std::array<bool, 4> seen{};
    } script;
    struct Type { int64_t size = 8; };
    std::array<Type, 2> roster{{{8}, {1}}};
    World w;
    Defense defense;
    int map = 0;
    std::vector<std::tuple<int, int64_t, int64_t>> deployed;
    void script_notice(int kind, int64_t value) { w.noticed.push_back(kind * 1000 + value); }
    bool deploy_groups(const std::vector<DefensePlan::Entry> &entries, bool, bool) {
        for (const auto &entry : entries) {
            deployed.emplace_back(entry.lane, entry.kind, entry.count);
            if (entry.kind < 0) continue;
            for (int64_t i = 0; i < entry.count; ++i) {
                auto &s = w.squads.emplace_back();
                s.key.id = int64_t(w.squads.size());
                for (int64_t j = 0; j < roster[size_t(entry.kind)].size; ++j) {
                    auto &a = w.actors.emplace_back();
                    a.alive = true;
                    a.team = 1;
                }
            }
        }
        return true;
    }
    bool old_loop();
    bool new_loop();
};

Core fixture(int n) {
    Core c;
    c.w.actors.resize(n);
    for (int i = 0; i < n; ++i) {
        c.w.actors[i].team = i & 1;
        c.w.actors[i].alive = i % 3 == 1;
    }
    return c;
}

void compare(Core a, int from, int to) {
    auto b = a;
    for (int tick = from; tick <= to; ++tick) {
        a.w.tick = b.w.tick = tick;
        assert(a.old_loop() && b.new_loop());
        assert(a.deployed == b.deployed);
        assert(a.script.ready == b.script.ready);
        assert(a.script.sent == b.script.sent);
        assert(a.script.seen == b.script.seen);
        assert(a.script.general == b.script.general);
        assert(a.w.actors.size() == b.w.actors.size());
        assert(a.w.noticed == b.w.noticed);
        for (std::size_t i = 0; i < a.script.marches.size(); ++i)
            assert(a.script.marches[i].squads == b.script.marches[i].squads);
    }
}

double profile(Core &c, bool (Core::*fn)(), int n) {
    auto start = std::chrono::steady_clock::now();
    for (int i = 0; i < n; ++i) {
        c.w.tick = 30 + 5 * (i & 3);
        if (!(c.*fn)()) std::abort();
        asm volatile("" : : "r"(&c) : "memory");
    }
    return std::chrono::duration<double, std::nano>(std::chrono::steady_clock::now() - start).count() / n;
}

int main() {
    Core mixed = fixture(200);
    // Same-tick engine, troops from north, another eastern detachment, general and later row.
    // The engine increments alive for this pulse even though it did not add ordinary actors.
    mixed.script.crowd = 83;
    mixed.script.marches = {{20, 0, -1, 4}, {20, 1, 0, 3}, {20, 0, 0, 2},
                            {20, 3, -4, 1}, {500, 2, 0, 8}};
    compare(mixed, 0, 1200);
    // No more actor capacity: due rows must be retired on exactly the same pulse.
    auto saturated = fixture(15800);
    saturated.script.marches = {{20, 0, 0, 3}, {20, 1, 0, 2}, {100, 2, 0, 1}};
    compare(saturated, 0, 140);
    std::cout << "Semantic A/B: 1342 ticks, same remaining rows, cooldown, order, notices, actor counts\n";
    std::cout << "actors,case,old_ns_per_pulse,new_ns_per_pulse,ratio\n";
    for (int n : {100, 1000, 5000}) {
        for (int kind = 0; kind < 5; ++kind) {
            auto c = fixture(n);
            c.script.crowd = 1;
            if (kind == 1) c.script.marches = {{600, 0, 0, 3}}; // future
            if (kind == 2) {
                c.script.marches = {{20, 0, 0, 3}, {20, 0, 0, 3}, {600, 2, 0, 2}};
                c.script.ready[0] = 500; // side in cooldown
            }
            if (kind == 3) c.script.marches = {{20, 0, 0, 0}, {20, 1, 0, 0}}; // consumed
            if (kind == 4) c.script.marches = {{20, 0, 0, 3}, {20, 1, 0, 3}}; // due, at crowd cap
            std::array<double, 7> old{}, now{};
            for (int i = 0; i < 7; ++i) {
                if (i & 1) now[i] = profile(c, &Core::new_loop, 20000);
                old[i] = profile(c, &Core::old_loop, 20000);
                if (!(i & 1)) now[i] = profile(c, &Core::new_loop, 20000);
            }
            std::sort(old.begin(), old.end());
            std::sort(now.begin(), now.end());
            std::cout << n << ',' << std::array{"empty","future","cooldown","consumed","at-crowd-cap"}[kind]
                      << ',' << std::fixed << std::setprecision(2) << old[3] << ',' << now[3]
                      << ',' << old[3] / now[3] << '\n';
        }
    }
}
"""
def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--before", required=True, help="baseline Git ref")
    parser.add_argument("--after", help="candidate Git ref (default: working copy)")
    parser.add_argument("--cxx", default="c++", help="GCC-compatible compiler executable")
    args = parser.parse_args()
    old = extract(source_at(args.before), "old_loop")
    new = extract(source_at(args.after), "new_loop")
    with tempfile.TemporaryDirectory(prefix="script-pulse-") as directory:
        root = Path(directory)
        source = root / "bench.cpp"
        source.write_text(stub + old + "\n" + new, encoding="utf-8")
        exe = root / "bench"
        subprocess.run([
            args.cxx, "-std=c++17", "-O3", "-ffp-contract=off", "-Wall", "-Wextra",
            "-Werror", str(source), "-o", str(exe),
        ], check=True)
        subprocess.run([str(exe)], check=True)


if __name__ == "__main__":
    main()
