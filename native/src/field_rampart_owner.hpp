#pragma once

#include "field_rampart_kernel.hpp"

#include <algorithm>
#include <cstddef>
#include <utility>
#include <vector>

namespace blackday {

// Player field posts deliberately do not extend the dense curtain arrays.
// They have stable public IDs and dense private slots in this independent table.
class FieldRampartOwner {
public:
	struct Bounds {
		double x, y, width, height;
		bool has(double px, double py) const {
			return px >= x && py >= y && px < x+width && py < y+height;
		}
	};
	struct Wall {
		int64_t id = -1, hp = 0, max_hp = 0, level = 1;
		Bounds rect{};
		double cx = 0, cy = 0;
		bool across = false;
	};
	struct Post {
		int64_t public_id = -1;
		size_t wall_slot = 0;
		double lo = 0, hi = 0, nx = 0, ny = 0;
	};
	enum class Hit { IGNORED, WOUNDED, TORN_DOWN };
	enum : int64_t { VERSION = 1, HEADER = 5, ROW = 11, MAX_HP = 1000000 };

	template <typename Rows>
	bool load(const Rows &rows, Bounds ground, double keep_x, double keep_y) {
		if (rows.size() < HEADER || rows[0] != VERSION || rows[1] < 0 ||
				rows[1] > 1000000 || std::floor(rows[1]) != rows[1] ||
				!(rows[2] > 14 && rows[2] <= 500) || rows[3] != 1 || !(rows[4] >= 0 && rows[4] <= 2) || rows.size() != HEADER + ROW)
			return false; // Exactly one legal prepared field wall for the first owner slice.
		for (int64_t i = HEADER; i < int64_t(rows.size()); ++i)
			if (!field_rampart::valid(rows[i])) return false;
		Wall one;
		const auto first = HEADER;
		one.id = int64_t(rows[first]);
		one.cx = rows[first+1];
		one.cy = rows[first+2];
		one.rect = {rows[first+3], rows[first+4], rows[first+5], rows[first+6]};
		one.across = rows[first+7] == 1;
		one.hp = int64_t(rows[first+8]);
		one.max_hp = int64_t(rows[first+9]);
		one.level = int64_t(rows[first+10]);
		if (one.hp <= 0 || one.hp > one.max_hp || one.max_hp > MAX_HP ||
				double(one.hp) != rows[first+8] || double(one.max_hp) != rows[first+9] ||
				one.level != 1 || double(one.level) != rows[first+10] ||
				one.rect.x < ground.x || one.rect.y < ground.y ||
				one.rect.x + one.rect.width > ground.x + ground.width ||
				one.rect.y + one.rect.height > ground.y + ground.height ||
				!one.rect.has(one.cx,one.cy)) return false;
		std::vector<double> module_input;
		for (auto i = first; i < first + field_rampart::INPUT; ++i) module_input.push_back(rows[i]);
		std::vector<Post> imported;
		if (!field_rampart::modules(module_input, keep_x, keep_y,
				[&](int64_t id, double lo, double hi, double nx, double ny) {
					imported.push_back({id,0,lo,hi,nx,ny});
				})) return false;
		posts = std::move(imported);
		walls = {one};
		revision = int64_t(rows[1]);
		deck = rows[2];
		strike_share = rows[4];
		armed = true;
		return true;
	}

	static bool is_field(int64_t id) { return id >= field_rampart::BASE; }

	const Post *find_any(int64_t public_id) const {
		const auto it = std::lower_bound(posts.begin(),posts.end(),public_id,
				[](const Post &p, int64_t value) { return p.public_id < value; });
		return it != posts.end() && it->public_id == public_id ? &*it : nullptr;
	}
	const Post *find(int64_t public_id) const {
		const auto *post = find_any(public_id);
		return post && walls[post->wall_slot].hp > 0 ? post : nullptr;
	}

	template <typename Teardown>
	Hit damage(size_t slot, int64_t amount, Teardown drop) {
		if (slot >= walls.size() || amount <= 0 || walls[slot].hp <= 0) return Hit::IGNORED;
		auto &piece = walls[slot];
		if (amount < piece.hp) {
			piece.hp -= amount;
			return Hit::WOUNDED;
		}
		// Preserve the obstacle and module geometry while the garrison lands.
		// The caller walks the two public IDs in order and handles shared squads once.
		const auto previous = piece.hp;
		piece.hp = 0;
		if (!drop(posts, slot)) {
			piece.hp = previous;
			return Hit::IGNORED; // The enclosing authoritative tick must abort.
		}
		++revision;
		return Hit::TORN_DOWN;
	}

	std::vector<Wall> walls;
	std::vector<Post> posts;
	int64_t revision = 0;
	double deck = 0, strike_share = 0;
	bool armed = false;
};

} // namespace blackday
