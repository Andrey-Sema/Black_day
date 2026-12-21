extends RefCounted
## Imported once, from the same packaged catalog as the reference battle.
## Text ids are zero-based offsets in all_texts(); -1 is the absent plain line.
const STAGES: Array[StringName] = [&"doubt", &"realize", &"brave", &"calm"]
const MARKS: Array[StringName] = [
	&"", &"aware_first", &"aware_rally", &"immortal_fell", &"vets_question"
]


static func _bits(value: float) -> int:
	var raw := PackedByteArray()
	raw.resize(8)
	raw.encode_double(0, value)
	return raw.decode_s64(0)


static func encode(world: SimWorld, templates: SimWorld = null) -> PackedInt64Array:
	var t := world.talk
	if t == null:
		return PackedInt64Array([0])
	var r := t.rules
	var c := t.catalog
	if (
		t.finished
		or t.catalog != world.db.talk
		or t.rules != world.db.rules.talk
		or t.spoken
		or t.awakened
		or not t.pending.is_empty()
		or not t.chats.is_empty()
		or not t.recent.is_empty()
		or not t.echoes.is_empty()
		or not t.stats.is_empty()
		or t.tokens != r.burst
		or not c.errors.is_empty()
	):
		return PackedInt64Array()
	var out := PackedInt64Array(
		[
			2,
			world.rng_seed,
			t.dice.state,
			int(t.awareness_effects),
			r.cooldown_ticks,
			_bits(r.lines_per_second),
			r.burst,
			_bits(r.effect_range),
			_bits(r.reply_range),
			r.step_ticks,
			r.rank_threshold,
			_bits(r.rank_factor),
			r.cheer_heart,
			r.steady_shock,
			r.fear_shock,
			r.taunt_shock,
			_bits(r.enemy_factor),
			r.heart_cap,
			r.heart_decay,
			r.heat_ticks,
			r.max_recipients,
			r.humor_permille,
			r.meta_permille,
			r.idle_ticks,
			r.sweep_ticks,
			r.aware_permille,
			r.aware_max,
			r.aware_positive,
			r.aware_negative,
			r.order_spam,
			r.order_window_ticks
		]
	)
	var words := c.all_texts()
	var ids: Dictionary[String,int] = {}
	out.append(words.size())
	for i in words.size():
		if not ids.has(words[i]):
			ids[words[i]] = i
		out.append(words[i].hash())
	var kinds := TalkCatalog.SITUATIONS.duplicate()
	kinds.append_array(STAGES)
	for kind: StringName in kinds:
		out.append(BattleTalk.PRIORITY.get(kind, 1) as int)
	var names := c.profiles.keys()
	out.append(names.size())
	for p: TalkCatalog.Profile in c.profiles.values():
		out.append_array(
			PackedInt64Array(
				[
					_bits(p.susceptible),
					TalkCatalog.TAUNT_TAKES.find(p.takes_taunt),
					int(p.authority),
					int(p.taunts),
					names.find(p.aware),
					int(p.id == &"aware_brute")
				]
			)
		)
		for kind: StringName in kinds:
			var lines := c.lines_for(p, kind)
			out.append(lines.size())
			for line: TalkCatalog.Line in lines:
				out.append_array(
					PackedInt64Array([ids[line.text], line.tone, line.mood, line.when])
				)
	for kind: StringName in kinds:
		var plans: Array = c.talks.get(kind, [])
		out.append(plans.size())
		for plan: TalkCatalog.Talk in plans:
			out.append_array(
				PackedInt64Array([int(plan.aware), MARKS.find(plan.mark), plan.openers.size()])
			)
			for name in plan.openers:
				out.append(names.find(name))
			var roles: Array[StringName] = [&"opener"]
			out.append(plan.steps.size())
			for step in plan.steps:
				if not roles.has(step.by):
					roles.append(step.by)
				var side := 1 if step.side == &"ally" else (2 if step.side == &"enemy" else 0)
				out.append_array(
					PackedInt64Array(
						[
							roles.find(step.by),
							side,
							ids[step.text],
							TalkCatalog.EFFECTS.find(step.effect),
							step.profiles.size()
						]
					)
				)
				for name in step.profiles:
					out.append(names.find(name))
	out.append(world.squads.size())
	var n := templates.squads.size() if templates != null else 0
	out.append(n)
	var list := world.squads.duplicate()
	if templates != null:
		list.append_array(templates.squads)
		if world.commander != null and world.siege.fortress.west_field:
			# The final corner-window definition never becomes a squad.
			list.append(templates.squads[0])
			out[out.size() - 1] += 1
	for s: SimSquad in list:
		var p := c.profile_of(s.def)
		if (
			p == null
			or s.heart
			or s.awareness
			or s.talk_ready
			or s.talk_heat
			or s.heat_until
			or s.talk_flags
			or s.order_since
			or s.idle_since
			or s.kills_since
			or s.losses_since
			or s.immortal
			or s.order_count
			or s.kills_recent
			or s.losses_recent
			or s.survivor_since
		):
			return PackedInt64Array()
		var fear := s.def.has_tag(&"fear") or s.def.has_tag(&"boss") or s.def.has_tag(&"captain")
		out.append_array(
			PackedInt64Array(
				[
					names.find(p.id),
					TalkMood.rank_of(s),
					int(fear),
					int(s.stance == SimSquad.Stance.HOLD_GROUND),
					names.find(t.voice(s, p).id)
				]
			)
		)
	return out


static func record(world: SimWorld, out: PackedInt64Array) -> void:
	var t := world.talk
	if t == null:
		return
	var marks := 0
	for key: String in t.stats:
		marks |= 1 << MARKS.find(StringName(key))
	out.append_array(
		PackedInt64Array(
			[
				t.spoken,
				t.dice.state,
				t.chats.size(),
				t.awakened,
				_bits(t.tokens),
				int(t.finished),
				marks
			]
		)
	)
	for s in world.squads:
		out.append_array(
			PackedInt64Array(
				[
					s.id,
					s.heart,
					s.awareness,
					s.talk_ready,
					s.talk_heat,
					s.heat_until,
					s.talk_flags,
					s.order_count,
					s.order_since,
					s.idle_since,
					s.kills_recent,
					s.kills_since,
					s.losses_recent,
					s.losses_since,
					s.survivor_since,
					int(s.immortal)
				]
			)
		)
	for e in world.events:
		if e.type == SimEvent.Type.TALK:
			out.append_array(
				PackedInt64Array([e.line.hash(), e.plain.hash(), e.priority, int(e.wink)])
			)
