#pragma once
#include "battle_state.hpp"
#include "siege_geometry.hpp"

namespace blackday {
// For a player-controlled expedition observe_fire is never called. Defense
// sees actual nonlethal hits in addition to scouted traps and approach losses.
class ExpeditionDanger {
	using Vec = godot::Vector2;
	struct Cell { int x, y, score; };
	std::vector<Cell> cells;
	// DangerMap._observed_losses and _current_fire: what infantry saw itself,
	// without the scouted traps that cells also count.
	std::vector<Cell> losses, fire;

	static void add(std::vector<Cell> &into, Vec point, int score) {
		const int x = int(std::floor(point.x/64)), y = int(std::floor(point.y/64));
		for (auto &cell : into) {
			if (cell.x != x || cell.y != y) continue;
			cell.score += score;
			return;
		}
		into.push_back({x,y,score});
	}
	void add(Vec point, int score) { add(cells,point,score); }

	// add() keeps one integer score per cell. Sort only once at the refresh
	// boundary, then query the same cell without rescanning the full map.
	static bool precedes(const Cell &a, const Cell &b) {
		return a.x < b.x || (a.x == b.x && a.y < b.y);
	}
	static void prepare(std::vector<Cell> &into) {
		std::sort(into.begin(),into.end(),precedes);
	}
	static int score_at(const std::vector<Cell> &from_cells, int x, int y) {
		if (from_cells.size() <= 8) {
			for (const auto &cell : from_cells) if (cell.x == x && cell.y == y) return cell.score;
			return 0;
		}
		const auto match = std::lower_bound(from_cells.begin(),from_cells.end(),Cell{x,y,0},precedes);
		return match != from_cells.end() && match->x == x && match->y == y ? match->score : 0;
	}

	static int along(const std::vector<Cell> &from_cells, Vec from, Vec to) {
		if (from_cells.empty()) return 0;
		const int steps = std::max(1,int(std::ceil(double(from.distance_to(to))/64)));
		int total = 0;
		for (int i = 1; i <= steps; ++i) {
			const auto p = from.lerp(to, real_t(double(i)/steps));
			const int x = int(std::floor(p.x/64)), y = int(std::floor(p.y/64));
			total += score_at(from_cells,x,y);
		}
		return total;
	}
public:
	void refresh(BattleState &w, const siege_shadow::Map &map) {
		if ((w.tick - 1) % 40) return;
		cells.clear();
		losses.clear();
		fire.clear();
		// SiegeFortress.open_approach includes the western field. The
		// director also keeps a loss-only view for choosing a western
		// lane; infantry detours must see both losses and visible traps.
		auto approach = [&](Vec p) { return p.x >= map.x || (map.west && p.x <= map.rear); };
		for (const auto &body : w.corpses) {
			if (body.team == 1 && body.tick >= w.tick - 1800 && approach(body.position)) {
				add(body.position,3);
				add(losses,body.position,3);
			}
		}
		auto &recent = w.pressure.recent;
		for (size_t i=0; i<recent.size();) {
			const auto &hit = recent[i];
			const auto age = w.tick-hit.tick;
			const auto strength = hit.points-age/20;
			if (age >= 160 || strength <= 0) {
				recent[i] = recent.back();
				recent.pop_back();
				continue;
			}
			add({real_t(hit.x*64),real_t(hit.y*64)},int(strength));
			add(fire,{real_t(hit.x*64),real_t(hit.y*64)},int(strength));
			++i;
		}
		for (const auto &trap : w.traps) {
			if (trap.hp && trap.mode != BattleTrap::MINE && approach(trap.position))
				add(trap.position,12);
		}
		prepare(cells);
		prepare(losses);
		prepare(fire);
	}

	// WestAssault reads observed_along (not traps); non-lethal fire
	// is observed only east of the fortress. Preserve the refresh
	// boundary: no corpse from the intervening 39 ticks is visible yet.
	void refresh_west_losses(const BattleState &w, double rear) {
		if ((w.tick - 1) % 40) return;
		cells.clear();
		for (const auto &body : w.corpses) {
			if (body.team == 1 && body.tick >= w.tick - 1800 && body.position.x <= rear)
				add(body.position,3);
		}
		prepare(cells);
	}

	int fire_along(Vec from, Vec to) const { return along(fire,from,to); }
	int observed_along(Vec from, Vec to) const { return along(losses,from,to) + along(fire,from,to); }

	double operator()(Vec from, Vec to) const {
		const double length = siege_shadow::dist(from,to);
		return length + price(from,to,length);
	}

	double price(Vec from, Vec to, double length) const {
		if (cells.empty()) return 0;
		const int steps = std::max(1,int(std::ceil(length/64)));
		int total = 0;
		for (int i = 1; i <= steps; ++i) {
			const auto p = from.lerp(to, real_t(double(i)/steps));
			const int x = int(std::floor(p.x/64)), y = int(std::floor(p.y/64));
			total += score_at(cells,x,y);
		}
		return total * 9.0;
	}
};
} // namespace blackday
