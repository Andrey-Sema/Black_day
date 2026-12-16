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

	void add(Vec point, int score) {
		const int x = int(std::floor(point.x/64)), y = int(std::floor(point.y/64));
		for (auto &cell : cells) {
			if (cell.x != x || cell.y != y) continue;
			cell.score += score;
			return;
		}
		cells.push_back({x,y,score});
	}
public:
	void refresh(BattleState &w, const siege_shadow::Map &map) {
		if ((w.tick - 1) % 40) return;
		cells.clear();
		// SiegeFortress.open_approach includes the western field. The
		// director also keeps a loss-only view for choosing a western
		// lane; infantry detours must see both losses and visible traps.
		auto approach = [&](Vec p) { return p.x >= map.x || (map.west && p.x <= map.rear); };
		for (const auto &body : w.corpses) {
			if (body.team == 1 && body.tick >= w.tick - 1800 && approach(body.position))
				add(body.position,3);
		}
		auto &fire = w.pressure.recent;
		for (size_t i=0; i<fire.size();) {
			const auto &hit = fire[i];
			const auto age = w.tick-hit.tick;
			const auto strength = hit.points-age/20;
			if (age >= 160 || strength <= 0) {
				fire[i] = fire.back();
				fire.pop_back();
				continue;
			}
			add({real_t(hit.x*64),real_t(hit.y*64)},int(strength));
			++i;
		}
		for (const auto &trap : w.traps) {
			if (trap.hp && trap.mode != BattleTrap::MINE && approach(trap.position))
				add(trap.position,12);
		}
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
	}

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
			for (const auto &cell : cells) {
				if (cell.x == x && cell.y == y) total += cell.score;
			}
		}
		return total * 9.0;
	}
};
} // namespace blackday
