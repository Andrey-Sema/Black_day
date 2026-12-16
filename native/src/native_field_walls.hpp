#pragma once

#include "shield_break_kernel.hpp"

#include <cstddef>
#include <utility>
#include <vector>

namespace blackday {

// Source of truth for the field-wall part of a future native-owned battle. Loading
// validation is transactional: a malformed packet never changes the accepted state.
// IDs are those of a runtime FieldWorks generation, not CampaignFort save IDs.
class NativeFieldWalls {
public:
	enum Column { ID, CX, CY, X, Y, WIDTH, HEIGHT, HP, MAX_HP, LEVEL, ACROSS, ROW };
	enum class Hit { IGNORED, WOUNDED, REMOVED };

	struct Wall {
		int64_t id = 0, hp = 0, max_hp = 0, level = 1;
		double cx = 0, cy = 0;
		shield_break::Rectangle rect{};
		bool across = false;
	};

	template <typename Rows>
	bool load(const Rows &rows, int64_t revision) {
		const auto size = int64_t(rows.size());
		if (size % ROW != 0 || size / ROW > shield_break::MAX_WALLS || revision < 0 ||
				revision == std::numeric_limits<int64_t>::max()) return false;
		std::vector<Wall> imported;
		imported.reserve(std::size_t(size / ROW));
		int64_t previous = 0;
		for (int64_t i = 0; i < size; i += ROW) {
			for (int64_t k = 0; k < ROW; ++k) {
				if (!shield_break::representable(rows[i+k])) return false;
			}
			// Match the integer values representable without rounding in PackedFloat64Array.
			if (!positive_integer(rows[i+ID]) || !positive_integer(rows[i+HP]) ||
					!positive_integer(rows[i+MAX_HP]) || rows[i+HP] > rows[i+MAX_HP] ||
					(rows[i+LEVEL] != 1 && rows[i+LEVEL] != 2) ||
					(rows[i+ACROSS] != 0 && rows[i+ACROSS] != 1) ||
					rows[i+WIDTH] <= 0 || rows[i+HEIGHT] <= 0) return false;
			const int64_t id = int64_t(rows[i+ID]);
			if (id <= previous) return false;
			previous = id;
			imported.push_back(Wall{id, int64_t(rows[i+HP]), int64_t(rows[i+MAX_HP]),
					int64_t(rows[i+LEVEL]), rows[i+CX], rows[i+CY],
					{float(rows[i+X]), float(rows[i+Y]), float(rows[i+WIDTH]), float(rows[i+HEIGHT])},
					rows[i+ACROSS] != 0});
		}
		walls_ = std::move(imported);
		revision_ = revision;
		return true;
	}

	Hit damage(int64_t id, int64_t amount) {
		if (amount <= 0) return Hit::IGNORED;
		for (auto it = walls_.begin(); it != walls_.end(); ++it) {
			if (it->id != id) continue;
			if (it->hp > amount) {
				it->hp -= amount;
				return Hit::WOUNDED;
			}
			if (revision_ == std::numeric_limits<int64_t>::max()) return Hit::IGNORED;
			walls_.erase(it);
			++revision_;
			return Hit::REMOVED;
		}
		return Hit::IGNORED;
	}

	const std::vector<Wall> &walls() const { return walls_; }
	int64_t revision() const { return revision_; }

	// Snapshot is in authored order; callers publish it with the current owner generation.
	std::vector<double> snapshot() const {
		std::vector<double> out;
		out.reserve(walls_.size() * ROW);
		for (const auto &wall : walls_) {
			out.insert(out.end(), {double(wall.id), wall.cx, wall.cy, wall.rect.x, wall.rect.y,
					wall.rect.w, wall.rect.h, double(wall.hp), double(wall.max_hp),
					double(wall.level), double(wall.across)});
		}
		return out;
	}

	// Supply the exact, current live subset to the same first-pair selection as the reference.
	std::vector<double> scout_rows() const {
		std::vector<double> out;
		out.reserve(walls_.size() * shield_break::ROW);
		for (const auto &wall : walls_) {
			out.insert(out.end(), {wall.cx, wall.cy, wall.rect.x, wall.rect.y,
					wall.rect.w, wall.rect.h, double(wall.hp)});
		}
		return out;
	}

private:
	static bool positive_integer(double value) {
		return value >= 1 && value <= 9007199254740991.0 && std::floor(value) == value;
	}
	std::vector<Wall> walls_;
	int64_t revision_ = 0;
};

} // namespace blackday
