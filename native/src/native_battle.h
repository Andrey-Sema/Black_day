#pragma once
#include "battle_state.hpp"
#include "battle_formation.hpp"
#include "native_targets.h"

namespace blackday {

// One GDExtension object per world: the spatial index and geometry inherited from
// NativeTargets are the very same objects used by the stage-2 soldier command.
// While SimWorld owns the battle, results are proposals, not a second simulation.
class NativeBattle : public NativeTargets {
	GDCLASS(NativeBattle, NativeTargets)

public:
	int64_t battle_version() const { return 1; }
	bool open_battle(int64_t generation, const godot::PackedFloat64Array &rules);
	godot::PackedInt64Array squad_schedule(const godot::PackedInt64Array &request);
	godot::PackedFloat64Array squad_anchor(const godot::PackedInt64Array &key,
			const godot::PackedFloat64Array &request);

	godot::PackedFloat64Array squad_placement(const godot::PackedInt64Array &key,
			const godot::PackedFloat64Array &request);

protected:
	static void _bind_methods();

private:
	BattleState state_;
	std::vector<formation::WaitingSquad> waiting_;
	formation::Landing landing_;
	uint64_t generation_ = 0;
	int64_t sequence_ = 0;
	double ease_ = 0, slow_ = 0, wait_ = 0, engaged_ = 0;
	int64_t patience_ = 0, tick_rate_ = 0;
	std::unordered_map<int64_t, size_t> squads_;

	bool accepts(const int64_t *key) const;
	BattleSquad &record(const int64_t *key);
};
} // namespace blackday
