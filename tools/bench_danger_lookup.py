#!/usr/bin/env python3
"""Compare the actual native DangerMap lookup and refresh, not pathfinding/FPS.

Run after building the Linux debug library (Godot C++ headers and static lib):
  python tools/bench_danger_lookup.py --before 31a80b2
  python tools/bench_danger_lookup.py --before OLD_REF --after NEW_REF
Checks exact scores and refresh effects before timing. Synthetic paths, corpses,
traps and observed fire; not an entire battle or a game performance measurement.
"""

import argparse
from pathlib import Path
import subprocess
import tempfile

SOURCE = "native/src/battle_danger.hpp"

CPP = r"""
#define ExpeditionDanger BeforeDanger
#include "before.hpp"
#undef ExpeditionDanger
#define ExpeditionDanger AfterDanger
#include "after.hpp"
#undef ExpeditionDanger

#include <cassert>
#include <chrono>
#include <iomanip>
#include <iostream>
#include <random>

using namespace blackday;
using Vec = godot::Vector2;
using Path = std::pair<Vec,Vec>;

BattleState fixture(int cells) {
    BattleState w;
    w.tick = 41;
    w.pressure.enabled = true;
    for (int i=0;i<cells;++i) {
        const auto x = (i%32-16)*64, y = (i/32-10)*64;
        w.corpses.push_back({Vec(x,y),0,1,20});
        if (i % 17 == 0 && w.corpses.size() < 800)
            w.corpses.push_back({Vec(x+1,y+1),0,1,20}); // same cell, sum
        if (i % 5 == 0) {
            w.pressure.recent.push_back({x/64,y/64,i%10 == 0 ? 1 : 40,18});
            BattleTrap t;
            t.position = Vec(x+3,y+3);
            t.hp = 1;
            t.mode = i%10 == 0 ? BattleTrap::MINE : BattleTrap::TAR;
            w.traps.push_back(t);
        }
    }
    if (cells) {
        w.corpses.push_back({Vec(-64,-64),0,0,20}); // allied death ignored
        w.corpses.push_back({Vec(-64,-64),0,1,-1800}); // stale
        w.pressure.recent.push_back({-1,-1,-1000,18}); // expired
    }
    return w;
}

std::vector<Path> paths() {
    std::mt19937 rng(507);
    std::vector<Path> result;
    for (int i=0;i<1250;++i) {
        const auto coord = [&]() { return int(rng()%2049)-1024; };
        const Vec a(coord(),coord()), b(coord(),coord());
        result.emplace_back(a,b);
    }
    // Exact negative/positive cell boundaries, zero distance, repeated visits.
    result.push_back({Vec(-128,-128),Vec(128,128)});
    result.push_back({Vec(-64,-64),Vec(-64,-64)});
    result.push_back({Vec(-65,63),Vec(-63,65)});
    result.push_back({Vec(-1,-1),Vec(0,0)});
    return result;
}

template<class A,class B>
void compare(const A &before,const B &after,const std::vector<Path> &samples) {
    for (const auto &p : samples) {
        assert(before(p.first,p.second) == after(p.first,p.second));
        assert(before.fire_along(p.first,p.second) == after.fire_along(p.first,p.second));
        assert(before.observed_along(p.first,p.second) == after.observed_along(p.first,p.second));
    }
}

void compare_pressure(const BattleState &a,const BattleState &b) {
    assert(a.pressure.recent.size() == b.pressure.recent.size());
    for (size_t i=0;i<a.pressure.recent.size();++i) {
        const auto &x = a.pressure.recent[i], &y = b.pressure.recent[i];
        assert(x.x == y.x && x.y == y.y && x.tick == y.tick && x.points == y.points);
    }
}

template<class Danger>
std::pair<double,double> measure_queries(const Danger &d,const std::vector<Path> &samples) {
    double checksum=0;
    const auto start = std::chrono::steady_clock::now();
    for (int k=0;k<5;++k) for (const auto &p : samples) {
        checksum += d(p.first,p.second);
        checksum += d.fire_along(p.first,p.second);
        checksum += d.observed_along(p.first,p.second);
    }
    const auto elapsed = std::chrono::duration<double,std::nano>(
        std::chrono::steady_clock::now()-start).count();
    return {elapsed/(5*samples.size()*3),checksum};
}

template<class Danger>
double measure_refresh(const BattleState &w,const siege_shadow::Map &map) {
    Danger d;
    double elapsed=0;
    for (int i=0;i<50;++i) {
        auto fresh = w;
        const auto start = std::chrono::steady_clock::now();
        d.refresh(fresh,map);
        elapsed += std::chrono::duration<double,std::micro>(
            std::chrono::steady_clock::now()-start).count();
    }
    return elapsed/50;
}

int main() {
    siege_shadow::Map map{};
    map.x = 32; map.rear = -32; map.west = true;
    const auto samples = paths();
    std::cout << "nominal_cells,query_before_ns,query_after_ns,refresh_before_us,refresh_after_us\n";
    for (int cells : {0,4,32,128,512,740}) {
        auto a = fixture(cells), b = a;
        BeforeDanger before, west_before;
        AfterDanger after, west_after;
        before.refresh(a,map); after.refresh(b,map);
        compare(before,after,samples); compare_pressure(a,b);
        west_before.refresh_west_losses(a,map.rear); west_after.refresh_west_losses(b,map.rear);
        compare(west_before,west_after,samples);
        a.tick = b.tick = 55;
        const BattleCorpse extra{Vec(-64,-64),0,1,55};
        a.corpses.push_back(extra); b.corpses.push_back(extra);
        before.refresh(a,map); after.refresh(b,map);
        compare(before,after,samples); compare_pressure(a,b);
        west_before.refresh_west_losses(a,map.rear); west_after.refresh_west_losses(b,map.rear);
        compare(west_before,west_after,samples);
        a.tick = b.tick = 81;
        before.refresh(a,map); after.refresh(b,map);
        compare(before,after,samples); compare_pressure(a,b);
        west_before.refresh_west_losses(a,map.rear); west_after.refresh_west_losses(b,map.rear);
        compare(west_before,west_after,samples);
        std::array<double,7> old_time{}, new_time{}, old_refresh{}, new_refresh{};
        for (int i=0;i<7;++i) {
            std::pair<double,double> old{}, now{};
            if (i&1) now = measure_queries(after,samples);
            old = measure_queries(before,samples);
            if (!(i&1)) now = measure_queries(after,samples);
            assert(old.second == now.second);
            old_time[i]=old.first; new_time[i]=now.first;
            auto state = fixture(cells);
            old_refresh[i]=measure_refresh<BeforeDanger>(state,map);
            new_refresh[i]=measure_refresh<AfterDanger>(state,map);
        }
        std::sort(old_time.begin(),old_time.end()); std::sort(new_time.begin(),new_time.end());
        std::sort(old_refresh.begin(),old_refresh.end()); std::sort(new_refresh.begin(),new_refresh.end());
        std::cout << cells << ',' << std::fixed << std::setprecision(2)
                  << old_time[3] << ',' << new_time[3] << ',' << old_refresh[3]
                  << ',' << new_refresh[3] << '\n';
    }
    std::cout << "exact old/new scores and refreshed pressure for all 45144 path/state pairs\n";
}
"""


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--before", required=True, help="baseline Git ref")
    parsed = parser.add_mutually_exclusive_group()
    parsed.add_argument("--after", help="candidate Git ref (default: working tree)")
    parsed.add_argument("--after-file", type=Path, help="candidate native header before integration")
    parser.add_argument("--cxx", default="c++", help="GCC-compatible C++ compiler")
    parser.add_argument("--repo", type=Path, default=Path(__file__).resolve().parents[1])
    args = parser.parse_args()
    repo = args.repo.resolve()
    def read(ref):
        return subprocess.check_output(["git", "show", f"{ref}:{SOURCE}"], cwd=repo, text=True)
    before = read(args.before)
    if args.after_file is not None:
        after = args.after_file.read_text()
    else:
        after = read(args.after) if args.after else (repo / SOURCE).read_text()
    cpp = repo / "native/godot-cpp"
    archives = list((cpp / "bin").glob("libgodot-cpp.linux.template_debug*.a"))
    if len(archives) != 1:
        parser.error("build exactly one Linux template_debug godot-cpp archive first")
    with tempfile.TemporaryDirectory(prefix="danger-lookup-ab-") as name:
        path = Path(name)
        (path / "before.hpp").write_text(before)
        (path / "after.hpp").write_text(after)
        (path / "a.cpp").write_text(CPP)
        exe = path / "ab"
        subprocess.run([
            args.cxx, "-std=c++17", "-O3", "-ffp-contract=off", "-Wall", "-Wextra", "-Werror",
            "-I", str(repo / "native/src"), "-isystem", str(cpp / "include"),
            "-isystem", str(cpp / "gen/include"), "-isystem", str(cpp / "gdextension"),
            str(path / "a.cpp"), str(archives[0]), "-pthread", "-o", str(exe),
        ], check=True)
        subprocess.run([str(exe)], check=True)


if __name__ == "__main__":
    main()
