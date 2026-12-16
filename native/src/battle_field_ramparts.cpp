#include "native_siege_session.h"
#include "battle_structures.hpp"

namespace blackday {
namespace {
using siege_shadow::vec;
BattleSection field_section(const FieldRampartOwner &field, const FieldRampartOwner::Post &post,
		uint64_t generation) {
	const auto &wall = field.walls[post.wall_slot];
	BattleSection result{};
	result.key = {post.public_id,generation};
	result.hp = wall.hp;
	result.max_hp = wall.max_hp;
	result.horizontal = wall.across;
	result.band = vec(post.lo,post.hi);
	const auto middle = (post.lo+post.hi)*0.5;
	result.center = wall.across ? vec(middle,wall.cy) : vec(wall.cx,middle);
	return result;
}
}

bool NativeSiegeSession::Core::dismount_field(BattleSquad &s) {
	const auto *post = field_ramparts.find_any(s.wall_section);
	if (!post) return false;
	auto section = field_section(field_ramparts,*post,w.generation);
	return dismount(s,section);
}

int NativeSiegeSession::Core::field_wall_contact(godot::Vector2 point, double reach, int64_t damage) {
	if (!field_ramparts.armed || field_ramparts.walls.empty()) return 0;
	// Exactly one independent wall until ordered merging qualifies.
	const auto &piece = field_ramparts.walls.front();
	const auto &r = piece.rect;
	const godot::Rect2 rect(r.x,r.y,r.width,r.height);
	if (piece.hp <= 0 || !rect.grow(real_t(reach)).has_point(point)) return 0;
	if (damage == 0) return 1; // A soldier in cooldown is still committed to the wall.
	BattleEvents events(w);
	auto drop = [&](const auto &posts, size_t slot) {
		for (const auto &post : posts) {
			if (post.wall_slot != slot) continue;
			const auto section = field_section(field_ramparts,post,w.generation);
			for (auto &squad : w.squads) {
				if (squad.members.empty()) continue;
				const auto has = [&](const auto &ids) {
					return std::find(ids.begin(),ids.end(),post.public_id) != ids.end();
				};
				bool hit = squad.wall_section == post.public_id || has(squad.wall_modules);
				if (!hit && !has(squad.wall_walk_path)) continue;
				if (!squad.wall_walk_path.empty()) {
					hit = false;
					for (const auto &member : squad.members) {
						const auto *actor = events.find_actor(member);
						if (!actor) return false;
						const auto along = section.horizontal ? actor->position.x : actor->position.y;
						if (along >= post.lo && along < post.hi) hit = true;
					}
				}
				if (!dismount_field(squad)) return false;
				if (!hit) continue;
				for (const auto &member : squad.members) {
					auto *actor = events.find_actor(member);
					if (!actor) return false;
					events.hurt(*actor,squad,events.positive(actor->max_hp/6),section.center,0);
				}
			}
		}
		return true;
	};
	const auto result = field_ramparts.damage(0,damage,drop);
	if (result == FieldRampartOwner::Hit::IGNORED) return -1;
	if (result == FieldRampartOwner::Hit::TORN_DOWN) {
		if (map.walls.size() != 1 || map.walls.front() != rect || map.solids.empty() ||
				map.solids.front() != rect || map.blocks.empty() || map.blocks.front() != rect) return -1;
		map.walls.clear();
		map.solids.erase(map.solids.begin());
		map.blocks.erase(map.blocks.begin());
		BattleStructures(events).field_wall_torn_down(piece.id);
	}
	return 1;
}

} // namespace blackday
