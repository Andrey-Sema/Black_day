# gdlint: disable=max-file-lines
extends RefCounted
## Independent replay and parity serializer. Keep all scalar/vector bits.
const Director = preload("res://src/sim/siege/siege_session_director.gd")
var _buf := PackedByteArray()


func _bits(value: float) -> int:
	_buf.encode_double(0, value)
	return _buf.decode_s64(0)


func capture(w: SimWorld, generation: int) -> PackedInt64Array:
	_buf.resize(8)
	var f := w.siege.fortress
	var gate := f.segments[f.gate_index]
	var out := PackedInt64Array(
		[
			SiegeSession.VERSION,
			generation,
			w.tick,
			w.rng.state,
			w.siege.winner,
			w.siege.phase,
			w.siege.night_end,
			int(gate.leaves_open),
			int(gate.grate_raised),
			w.siege.keep.hp,
			w.siege.keep.held_ticks,
			int(w.siege.night_repair_enabled()),
			w.siege.powder_hp,
			w.siege.powder_heat,
			f.segments.size() + (f.ring.pieces.size() if f.ring != null else 0)
		]
	)
	for segment in f.segments:
		out.append(segment.hp)
		out.append(segment.heat_until)
	if f.ring != null:
		for part in f.ring.pieces:
			out.append(part.hp)
			out.append(part.heat_until)
	for wall in w.siege.works.walls:
		out.append_array(PackedInt64Array([wall.id, wall.hp, wall.max_hp, wall.level]))
	out.append(w.units.size())
	for b in w.units:
		var s := w.get_squad(b.squad_id)
		out.append_array(
			PackedInt64Array(
				[
					b.id,
					b.team,
					b.hp,
					b.max_hp,
					b.squad_id,
					_bits(b.pos.x),
					_bits(b.pos.y),
					_bits(b.z),
					_bits(b.velocity.x),
					_bits(b.velocity.y),
					b.target_id,
					b.run_ticks,
					b.still_ticks,
					b.cooldown_ticks,
					b.engaged_ticks,
					b.state,
					s.id,
					_bits(s.anchor.x),
					_bits(s.anchor.y),
					_bits(s.facing.x),
					_bits(s.facing.y),
					s.target_squad_id,
					s.thought_tick,
					s.updated_pass,
					int(s.think_now),
					int(s.settled),
					s.contact_until,
					s.shock,
					s.fire_mode,
					s.mode,
					s.order,
					_bits(s.prev_anchor.x),
					_bits(s.prev_anchor.y),
					b.slow_until,
					_bits(b.slow_factor)
				]
			)
		)
	out.append(w.projectiles.active.size())
	for p in w.projectiles.active:
		out.append_array(
			PackedInt64Array(
				[
					p.id,
					p.source_id,
					p.team,
					p.kind,
					p.launch_tick,
					p.arrive_tick,
					p.crit_aim,
					_bits(p.origin.x),
					_bits(p.origin.y),
					_bits(p.target.x),
					_bits(p.target.y),
					_bits(p.origin_height),
					_bits(p.target_height),
					_bits(p.arc_height)
				]
			)
		)
	out.append(w.corpses.size())
	for c in w.corpses:
		out.append_array(PackedInt64Array([c.team, c.tick, _bits(c.pos.x), _bits(c.pos.y)]))
	out.append(w.events.size())
	for e in w.events:
		out.append_array(
			PackedInt64Array(
				[
					e.type,
					e.source_id,
					e.source_team,
					e.target_id,
					e.amount,
					_bits(e.from.x),
					_bits(e.from.y),
					_bits(e.to.x),
					_bits(e.to.y),
					_bits(e.source_z),
					_bits(e.target_z),
					int(e.ranged),
					int(e.critical),
					e.projectile_kind
				]
			)
		)
	var towers := w.siege.towers.values()
	towers.append_array(w.siege.works.towers)
	if w.siege.ring_turrets != null:
		towers.append_array(w.siege.works.ring_towers)
	out.append(towers.size())
	for t: SiegeTower in towers:
		out.append_array(
			PackedInt64Array(
				[
					t.site,
					w.siege.fortress.section_at(t.ground.y).index if t.section < 0 else t.section,
					t.profile.id.hash(),
					t.hp,
					t.struck_until,
					t.heat_until,
					t.ready_at,
					t.aim
				]
			)
		)
	out.append(w.siege.machines.size())
	for m in w.siege.machines:
		out.append_array(
			PackedInt64Array(
				[
					m.id,
					m.profile.id.hash(),
					m.target_section,
					_bits(m.pos.x),
					_bits(m.pos.y),
					m.state,
					m.hp,
					m.ready_at,
					m.heat_until,
					m.shots,
					m.slow_until,
					m.marked_until,
					int(m.player_ordered),
					_bits(m.march_x),
					_bits(m.march_speed),
					m.bearers,
					m.moved_at,
					m.aim_site,
					m.aim_moves
				]
			)
		)
	var field := w.siege.works.traps
	out.append(w.siege.traps.size() + field.size())
	for t: SiegeTrap in w.siege.traps.values():
		out.append_array(
			PackedInt64Array([t.section, t.hp, t.ready_at, t.heat_until, int(t.spent)])
		)
	for i in field.size():
		var t := field[i]
		var id := SiegeSession.Towers.FIELD_TRAP + i
		out.append_array(PackedInt64Array([id, t.hp, t.ready_at, t.heat_until, int(t.spent)]))
	out.append(w.siege.shots.size())
	for p in w.siege.shots:
		out.append_array(
			PackedInt64Array(
				[
					p.kind,
					p.team,
					_bits(p.origin.x),
					_bits(p.origin.y),
					_bits(p.point.x),
					_bits(p.point.y),
					p.start_tick,
					p.hit_tick,
					p.section,
					p.target_id,
					p.damage,
					_bits(p.radius),
					int(p.bounces),
					int(p.lob),
					int(p.arrow),
					[&"", &"tar", &"frost", &"fire"].find(p.effect),
					_bits(p.elevation),
					int(p.skewer),
					_bits(p.skewer_from.x),
					_bits(p.skewer_from.y),
					_bits(p.pierce),
					p.shock,
					p.look.hash() if not p.look.is_empty() else 0,
					_bits(p.weapon_side),
					p.bonus_vs.size()
				]
			)
		)
		for tag: StringName in p.bonus_vs:
			out.append(1 << SiegeSession.Towers.TAGS.find(tag))
			out.append(_bits(p.bonus_vs[tag]))
	for b in w.units:
		out.append(w.get_squad(b.squad_id).wall_section)
	for b in w.units:
		for v: Vector2 in [b.shoved, b.push_carry, b.push_later, b.push_last]:
			out.append(_bits(v.x))
			out.append(_bits(v.y))
	if f.ring != null:
		var watch := w.siege.corners
		for i in 4:
			out.append(watch._ready[i] if watch != null else 0)
			out.append(watch.fired_at[i] if watch != null else -1)
		for part in f.all_gates:
			out.append(part.index)
			out.append(int(part.leaves_open))
			out.append(int(part.grate_raised))
		for b in w.units:
			var modules := w.get_squad(b.squad_id).wall_modules
			out.append(modules.size())
			for id in modules:
				out.append(id)
	elif w.front != null and w.front.layout == "river":
		for part in f.segments:
			if part.gate:
				out.append(part.index)
				out.append(int(part.leaves_open))
				out.append(int(part.grate_raised))
	if w.morale != null:
		for team in 2:
			out.append(w._routed_since.get(team, -1) as int)
		for b in w.units:
			out.append(int(b.withdrawing))
		for s in w.squads:
			out.append_array(
				PackedInt64Array(
					[
						s.id,
						s.resolve,
						int(s.led),
						int(s.routed),
						int(s.broken),
						s.routed_at,
						s.rally_calm,
						s.rallies,
						s.rally_until,
						s.alarm_tick
					]
				)
			)
		var ids := w.morale.escaped.keys()
		ids.sort()
		for id: int in ids:
			out.append(id)
			out.append(w.morale.escaped[id])
		for actor in w.units:
			out.append(actor.cursed_until)
		for squad in w.squads:
			out.append_array(
				PackedInt64Array(
					[
						squad.surge_at,
						squad.surge_until,
						squad.support_ready,
						squad.melee_ticks,
						squad.recharge_until,
						_bits(squad.recharge_point.x),
						_bits(squad.recharge_point.y)
					]
				)
			)
	if w.supplies != null:
		var stock := w.supplies
		out.append_array(
			PackedInt64Array(
				[
					stock.powder,
					stock.powder_spent,
					int(stock.warehouse_lost),
					stock.kills,
					stock.bounty,
					stock.crystals,
					stock.shooter_gold
				]
			)
		)
	if w.assault_player != null:
		var e := w.assault_player
		out.append(e.defender_powder)
		out.append(e.field_camp.spent)
		out.append(e.field_camp.powder_left)
		for name in StoryFieldCamp.BUILDINGS:
			var work: SiegeMachine = e.field_camp.entries.get(name)
			out.append(work.id if work != null else 0)
		out.append(e.engine_purchases)
		out.append_array(PackedInt64Array([e.gold_left(), e.spent, e.room_left(), e.hired.size()]))
		for hired in e.hired:
			out.append(hired.id)
		if e.director != null:
			for id in e.director.patrols:
				var task: SiegeTask = w.siege.tasks.get(id)
				out.append(id)
				out.append(task.target if task != null else -1)
		for part in f.segments:
			out.append(int(part.captured))
		if f.ring != null:
			for part in f.ring.pieces:
				out.append(int(part.captured))
		for s in w.squads:
			out.append_array(
				PackedInt64Array(
					[s.climb_machine, s.climb_at, s.wall_since, s.wall_place, s.engine_ready]
				)
			)
	# The escort's convoy is not a task of the owner's record (SiegeSessionEscort).
	var task := w.opening if w.opening != null and w.opening.kind != "escort" else null
	if task != null:
		out.append_array(PackedInt64Array([task.deadline, int(task.complete), task._relief.size()]))
	if w.commander != null and not w.commander.raid and w.supplies != null:
		var d := w.commander
		var o := task
		if o == null:
			out.append(-1)
		out.append_array(PackedInt64Array([d.camp_day, d.difficulty, d.oaths, 0]))
		if o != null:
			out.append_array(
				PackedInt64Array(
					[
						o.needed,
						o.held,
						int(o.blocked),
						_bits(o.point.x),
						_bits(o.point.y),
						_bits(o.radius)
					]
				)
			)
		out.append_array(
			PackedInt64Array(
				[
					d.budget,
					d.budget_ceiling,
					d.spent,
					d.west_budget,
					d.west_spent,
					d.waves,
					d.next_wave,
					d.wave_count,
					d.extra_squads,
					d.extra_ladders,
					w.siege.enemy_engine_hp_percent,
					w.siege.crown_reserves_left,
					w.supplies.mana,
					w.supplies.starting_gold,
					w.supplies.found_gold,
					w.siege.incidents.find_ready_at
				]
			)
		)
	if w.commander != null and w.commander.raid and w.supplies != null:
		var d := w.commander
		out.append_array(
			PackedInt64Array(
				[
					d.camp_day,
					d.difficulty,
					d.oaths,
					1,
					d.budget,
					d.budget_ceiling,
					d.spent,
					d.waves,
					d.next_wave,
					d.extra_squads,
					w.supplies.mana,
					w.supplies.starting_gold,
					d.raid_smoke_squad,
					d.smoke_until,
					_bits(d.smoke.x),
					_bits(d.smoke.y),
					w.supplies.found_gold,
					w.siege.incidents.find_ready_at
				]
			)
		)
	if w.commander != null and w.supplies != null:
		var incidents := w.siege.incidents
		out.append_array(
			PackedInt64Array(
				[
					incidents.fallen,
					incidents.lost_squads,
					incidents.king_at,
					int(incidents.king_arrived)
				]
			)
		)
		if w.front != null and w.front.objective == "well":
			out.append(w.front.well_taint)
			out.append(int(w.front.well_lost))
		var evacuation := w.front != null and w.front.objective == "evacuate"
		if evacuation:
			out.append_array(PackedInt64Array([int(w.front.evac_started), w.front.evacuated]))
		if (
			(w.front != null and w.front.objective == "commander")
			or SiegeSession.Defense.Baron.leader(w.front)
		):
			var leader := w.get_squad(w.front.boss_squad)
			out.append(w.front.boss_squad)
			out.append(int(leader != null))
			out.append(int(leader != null and leader.enraged))
		if w.front != null and w.front.objective == "boss" and w.front.boss_kind == &"ogre_ram":
			var engine := w.siege.get_machine(w.front.boss_engine)
			out.append(w.front.boss_engine)
			out.append(int(engine != null and engine.active()))
		var hard_story := Director.Hard.fits(w)
		var pair := (
			w.commander.hard
			and not w.commander.raid
			and w.front == null
			and w.commander.escalation in [12, 13]
			and not hard_story
		)
		var formation := SiegeSession.Defense.Orchard.company_profile(w)
		if formation:
			out.append(incidents.barn_gold)
			out.append(int(incidents.barn_taken))
			out.append(w.commander.captain_kinds.size())
			for i in w.commander.captain_kinds.size():
				var planned := w.commander.captain_kinds[i]
				out.append([&"drill_captain", &"war_captain", &"shield_captain"].find(planned))
				out.append(w.commander.captain_waves[i])
			out.append(w.captain_squads.size())
			for member in w.captain_squads:
				out.append(member.id)
				out.append(member.escort_id)
				out.append(member.ability_ready)
		if hard_story or Director.Baron.leader(w.front):
			if incidents.barn_gold:
				out.append(incidents.barn_gold)
				out.append(int(incidents.barn_taken))
			var officer: SimSquad = null
			for member in w.captain_squads:
				if member.team == 1:
					officer = member
					break
			var planned := w.commander.captain_kinds
			var kind := 0
			if not planned.is_empty():
				kind = [&"drill_captain", &"war_captain", &"shield_captain"].find(planned[0]) + 1
			out.append(kind)
			out.append(officer.id if officer != null else -1)
			out.append(officer.escort_id if officer != null else -1)
			out.append(officer.ability_ready if officer != null else 0)
		if pair:
			if incidents.barn_gold:
				out.append(incidents.barn_gold)
				out.append(int(incidents.barn_taken))
			var kinds := w.commander.captain_kinds
			out.append(0 if kinds.is_empty() else (31 if kinds[0] == &"war_captain" else 13))
			for slot in 2:
				var cap: SimSquad = null
				if slot < kinds.size():
					for member in w.captain_squads:
						if member.def.id == kinds[slot]:
							cap = member
				out.append(cap.id if cap != null else -1)
				out.append(cap.escort_id if cap != null else -1)
				out.append(cap.ability_ready if cap != null else 0)
		if (
			pair
			or hard_story
			or Director.Baron.leader(w.front)
			or formation
			or (w.front != null and w.front.terrain == "port" and w.commander.escalation == 18)
		):
			var ruse := w.commander.ruses
			out.append(ruse.reserve_gold)
			out.append(ruse.reserve_at)
			out.append(ruse.kind)
			if ruse.kind != AssaultRuses.Kind.NONE:
				if ruse.kind != AssaultRuses.Kind.RESERVE:
					out.append(ruse.origin)
					out.append(ruse.target)
					out.append(int(ruse.turned))
				out.append(ruse.squads.size())
				for id in ruse.squads:
					out.append(id)
				out.append(ruse.machines.size())
				for id in ruse.machines:
					out.append(id)
		elif incidents.barn_gold:
			out.append(incidents.barn_gold)
			out.append(int(incidents.barn_taken))
			if not incidents.barn_bandits:
				var captain := w.captain_squads[0] if not w.captain_squads.is_empty() else null
				var planned := w.commander.captain_kinds
				out.append(
					(
						3
						if &"war_captain" in planned
						else (
							2 if &"shield_captain" in planned else int(&"drill_captain" in planned)
						)
					)
				)
				out.append(captain.id if captain != null else -1)
				out.append(captain.escort_id if captain != null else -1)
				if evacuation or Director.typed_barn_officer(w):
					out.append(captain.ability_ready if captain != null else 0)
				if w.commander.difficulty == AssaultDirector.Difficulty.VETERAN and w.front == null:
					out.append(w.commander.ruses.reserve_gold)
					out.append(w.commander.ruses.reserve_at)
				# The native unarmed-barn record includes the split marker on Recruit too.
				if w.commander.oaths == AssaultDirector.Oath.DOUBLE_FRONT:
					var tactic := w.commander.ruses
					out.append(int(tactic.kind == AssaultRuses.Kind.SPLIT))
					if tactic.kind == AssaultRuses.Kind.SPLIT:
						out.append(tactic.origin)
						out.append(tactic.target)
						out.append(int(tactic.turned))
						out.append(tactic.squads.size())
						for id in tactic.squads:
							out.append(id)
						out.append(tactic.machines.size())
						for id in tactic.machines:
							out.append(id)
		elif (
			w.commander.escalation == 9
			and w.commander.difficulty == AssaultDirector.Difficulty.VETERAN
			and w.front == null
		):
			var officer := w.captain_squads[0] if not w.captain_squads.is_empty() else null
			out.append(3 if &"war_captain" in w.commander.captain_kinds else 0)
			out.append(officer.id if officer != null else -1)
			out.append(officer.escort_id if officer != null else -1)
			out.append(w.commander.ruses.reserve_gold)
			out.append(w.commander.ruses.reserve_at)
			out.append(officer.ability_ready if officer != null else 0)
		for s in w.squads:
			if s.team != 0:
				continue
			out.append(s.king_rally_until)
			out.append(int(s.king_destination.is_finite()))
			if s.king_destination.is_finite():
				out.append_array(
					PackedInt64Array(
						[
							_bits(s.king_destination.x),
							_bits(s.king_destination.y),
							_bits(s.march_speed)
						]
					)
				)
		var yard := w.siege.works.buildings
		if not yard.is_empty():
			for b in yard:
				out.append(incidents.buildings.find(b.kind))
				out.append(_bits(b.point.x))
				out.append(_bits(b.point.y))
				out.append(b.hp)
			out.append(incidents.sabotaged.size())
			for kind in incidents.sabotaged:
				out.append(incidents.buildings.find(kind))
	# An undead defense also produces ordinary director announcements, which
	# evict older notices from the six-line HUD at different points. Its
	# ordered summons are checked via the publication cursor, not that cache.
	if (
		w.front != null
		and w.front.faction_id == "undead"
		and SiegeSession.Defense.Orchard.company_profile(w)
	):
		out.append(w.front.raised)
	if w.front != null and w.morale != null and w.front.faction_id == "barons":
		out.append(w.front.raised)
		for n: Array in w.siege.notices:
			if n[0] == "Tunnel detected: %s":
				out.append(1)
				out.append((n[2] as int) + 1)
			if n[0] == "The dead are rising":
				out.append(2)
				out.append(0)
		out.append(0)
	if (
		w.front != null
		and (
			(w.morale != null and w.front.faction_id == "barons")
			or (
				w.front.faction_id == "horde"
				and (
					SiegeSession.Defense.Orchard.company_profile(w)
					or (
						w.commander != null
						and w.commander.escalation == 17
						and w.front.objective == "boss"
						and w.front.boss_kind == &"ogre_ram"
					)
				)
			)
		)
	):
		for s in w.squads:
			out.append(int(s.tunnel_open))
			out.append(s.tunnel_ready)
	preload("res://src/sim/siege/siege_session_talk.gd").record(w, out)
	preload("res://src/core/siege_frontage.gd").record(w, out)
	preload("res://src/core/siege_walk_route.gd").record(w, out)
	var armor := w.db.rules.heroes.vest_armor
	if armor > 0:
		for squad in w.squads:
			if not squad.members.is_empty() and squad.hero_gear == HeroProgress.Gear.VEST:
				out.append_array(PackedInt64Array([0x56455354, squad.id, armor]))
	return out
