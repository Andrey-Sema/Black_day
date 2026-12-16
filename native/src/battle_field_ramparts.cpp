#include "native_siege_session.h"
#include "battle_structures.hpp"
#include "battle_ring.hpp"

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

godot::Vector2 NativeSiegeSession::Core::field_rampart_seat(const FieldRampartOwner::Post &post, int slot) const {
	const auto &wall = field_ramparts.walls[post.wall_slot];
	const auto along = post.lo + (post.hi-post.lo)*((double(slot%2)+0.5)/2.0);
	const auto half = (wall.across ? wall.rect.height : wall.rect.width)*0.5;
	const auto offset = half*(0.5-double(slot/2));
	return vec(wall.across ? along : wall.cx, wall.across ? wall.cy : along) +
			vec(post.nx,post.ny)*godot::real_t(offset);
}

bool NativeSiegeSession::Core::field_mount_request(size_t index, int64_t target) const {
	const auto &s = w.squads[index];
	if (s.team != 0 || s.routed || s.members.empty() || s.members.size() > 8) return false;
	const auto &a = w.actors[size_t(s.members.front().id-1)];
	const auto tags = w.definitions[size_t(a.def_id)].tags;
	if (airborne(a) || a.radius > 15 || !(tags & BattleEvents::RANGED) ||
			!(tags & BattleEvents::INFANTRY) || (tags & BattleEvents::CAVALRY)) return false;
	if (FieldRampartOwner::is_field(target)) return field_ramparts.find(target) != nullptr;
	if (!FieldRampartOwner::is_field(s.wall_section) || target < 0 || size_t(target) >= w.sections.size())
		return false;
	const auto &section = w.sections[size_t(target)];
	return section.hp > 0 && !section.captured;
}

bool NativeSiegeSession::Core::field_mount_step(size_t index) {
	auto &s = w.squads[index];
	auto &o = orders[index];
	const auto target = o.mount;
	const bool to_field = FieldRampartOwner::is_field(target);
	const bool from_field = FieldRampartOwner::is_field(s.wall_section);
	if (!to_field && !from_field) return false;
	o.mount = -1;
	const auto *post = field_ramparts.find(target);
	if (to_field && !post) return true;
	auto &a = w.actors[size_t(s.members.front().id-1)];
	BattleEvents events(w);
	BattleStructures structures(events);
	if (!to_field) {
		// Disconnected field and ring runs cannot be walked across. Select a
		// legal ring run before giving up the old post, then approach next tick.
		if (target < 0 || size_t(target) >= w.sections.size()) return true;
		const auto dir = curtain::run(map,size_t(target));
		for (int64_t turn=0; turn < int64_t(w.sections.size())*2; ++turn) {
			const auto slot = target+(turn+1)/2*(turn%2 ? 1 : -1);
			if (slot < 0 || size_t(slot) >= w.sections.size() ||
					curtain::run(map,size_t(slot)) != dir || !reserve_modules(s,a,size_t(slot),false)) continue;
			if (!dismount_field(s)) w.aborted = true;
			else o.mount = target;
			return true;
		}
		structures.no_wall_room();
		return true;
	}
	if (s.wall_section == target ||
			std::find(s.wall_modules.begin(),s.wall_modules.end(),target) != s.wall_modules.end()) return true;
	for (const auto &other : w.squads) {
		if (&s == &other || other.members.empty()) continue;
		if (field_ramparts.find(other.wall_section)) {
			structures.no_wall_room();
			return true;
		}
	}
	if (s.wall_section >= 0) {
		if (size_t(s.wall_section) >= w.sections.size() ||
				!dismount(s,w.sections[size_t(s.wall_section)])) w.aborted = true;
		else o.mount = target;
		return true;
	}
	const auto section = field_section(field_ramparts,*post,w.generation);
	const auto &wall = field_ramparts.walls[post->wall_slot];
	const double half = 0.5*(wall.across ? wall.rect.height : wall.rect.width);
	const auto approach = section.center - vec(post->nx,post->ny)*godot::real_t(half+a.radius+4.0);
	if (s.anchor.distance_to(approach) > 45.0) {
		o.mount = target;
		move_anchor(index,approach,27.0);
		return true;
	}
	auto middle = vec(0,0);
	const auto old = s.anchor;
	size_t member = 0;
	for (size_t module = 0; module < field_ramparts.posts.size(); ++module) {
		const auto &part = field_ramparts.posts[module];
		const size_t count = s.members.size()/2 + (module < s.members.size()%2 ? 1 : 0);
		for (size_t k = 0; k < count; ++k) {
			const auto actor_index = size_t(s.members[member++].id-1);
			auto &unit = w.actors[actor_index];
			const auto point = field_rampart_seat(part, count == 2 && k == 1 ? 3 : int(k));
			bodies.move(unit.position,point,actor_index);
			unit.position = motion[actor_index].previous = point;
			unit.z = field_ramparts.deck;
			unit.target_id = -1;
			middle += point;
		}
	}
	s.anchor = s.previous = middle / godot::real_t(member);
	anchors.move(old,s.anchor,index);
	const auto counterpart = field_ramparts.posts[0].public_id == target ?
			field_ramparts.posts[1].public_id : field_ramparts.posts[0].public_id;
	s.wall_section = target;
	s.wall_modules = {target,counterpart};
	s.wall_since = w.tick;
	s.think_now = true;
	s.facing = vec(post->nx,post->ny);
	o.wall_files = 4;
	o.wall_spacing = std::min(roster[size_t(a.def_id)].spacing,a.radius*wall_ratio);
	++w.occupancy_revision;
	return true;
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
