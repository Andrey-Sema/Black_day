class_name TalkChat
extends RefCounted
## Conversations of battle chatter (0.15.0): who may join, when a talk breaks off, the lines
## of each step. Static helpers of BattleTalk.


static func try_chat(
	talk: BattleTalk, world: SimWorld, squad: SimSquad, situation: StringName
) -> bool:
	if talk.chats.size() >= BattleTalk.MAX_CHATS or not talk.catalog.talks.has(situation):
		return false
	if talk.dice.randi_range(0, 999) >= BattleTalk.CHAT_PERMILLE:
		return false
	var profile := talk.voice(squad, talk.catalog.profile_of(squad.def))
	var options: Array[TalkCatalog.Talk] = []
	for option: TalkCatalog.Talk in talk.catalog.talks[situation]:
		if profile.id in option.openers and (not option.aware or squad.awareness >= 1):
			options.append(option)
	if options.is_empty():
		return false
	var pick := hash([world.rng_seed, world.tick, squad.id, "chat"])
	var plan := options[posmod(pick, options.size())]
	var chat := BattleTalk.Chat.new()
	chat.talk = plan
	chat.started = world.tick
	chat.squads[&"opener"] = squad.id
	for step in plan.steps:
		if chat.squads.has(step.by):
			continue
		var joining := partner(talk, world, squad, step, chat)
		if joining == null:
			return false
		chat.squads[step.by] = joining.id
	talk.tokens -= 1.0
	say_step(talk, world, chat, 0)
	chat.next_tick = world.tick + talk.rules.step_ticks
	talk.chats.append(chat)
	if plan.mark != &"":
		talk.stats[String(plan.mark)] = true
	return true


static func partner(
	talk: BattleTalk,
	world: SimWorld,
	opener: SimSquad,
	step: TalkCatalog.Step,
	chat: BattleTalk.Chat
) -> SimSquad:
	var best: SimSquad = null
	var best_distance := talk.rules.reply_range * talk.rules.reply_range
	for squad in world.squads:
		if squad.routed or not squad.is_alive() or squad.talk_ready > world.tick:
			continue
		if chat.squads.values().has(squad.id):
			continue
		var ally := squad.team == opener.team
		if (step.side == &"ally" and not ally) or (step.side == &"enemy" and ally):
			continue
		var profile := talk.voice(squad, talk.catalog.profile_of(squad.def))
		if not step.profiles.is_empty() and (profile == null or profile.id not in step.profiles):
			continue
		var distance := squad.anchor.distance_squared_to(opener.anchor)
		if distance < best_distance:
			best = squad
			best_distance = distance
	return best


static func advance(talk: BattleTalk, world: SimWorld) -> void:
	var kept: Array[BattleTalk.Chat] = []
	for chat in talk.chats:
		if chat.next_tick > world.tick:
			kept.append(chat)
			continue
		if not holds(talk, world, chat):
			continue  # broken off: someone fell, fled, left or has worse things to face
		say_step(talk, world, chat, chat.step)
		chat.step += 1
		chat.next_tick = world.tick + talk.rules.step_ticks
		if chat.step < chat.talk.steps.size():
			kept.append(chat)
	talk.chats = kept


static func holds(talk: BattleTalk, world: SimWorld, chat: BattleTalk.Chat) -> bool:
	var opener := world.get_squad(chat.squads[&"opener"])
	for by: StringName in chat.squads:
		var squad := world.get_squad(chat.squads[by])
		if squad == null or not squad.is_alive() or squad.routed or opener == null:
			return false
		if squad.anchor.distance_to(opener.anchor) > talk.rules.reply_range * 1.5:
			return false
		if squad.alarm_tick > chat.started:
			return false  # a leader fell or the squad broke since the talk began
	return true


static func say_step(talk: BattleTalk, world: SimWorld, chat: BattleTalk.Chat, index: int) -> void:
	var step := chat.talk.steps[index]
	var squad := world.get_squad(chat.squads[step.by])
	if squad == null or squad.members.is_empty():
		return
	var first := not chat.spoke.has(squad.id)
	chat.spoke[squad.id] = true
	var tone := TalkCatalog.Tone.AWARE if chat.talk.aware else TalkCatalog.Tone.SERIOUS
	var effect := BattleTalk.Effect.NONE
	if first:
		squad.talk_ready = world.tick + talk.rules.cooldown_ticks
		effect = BattleTalk.EFFECT_NAMES.get(step.effect, BattleTalk.Effect.NONE)
	if effect == BattleTalk.Effect.STEADY and not _authority(talk, squad):
		effect = BattleTalk.Effect.NONE  # only officers' words steady the squads around them
	talk.emit(
		world,
		squad,
		step.text,
		step.text,
		BattleTalk.style(effect, tone, squad.team),
		chat.talk.situation
	)
	if effect != BattleTalk.Effect.NONE:
		TalkMood.apply(talk, world, squad, talk.catalog.profile_of(squad.def), effect)


## Whether [param squad] speaks with authority (BattleTalk.voice, as for single lines).
static func _authority(talk: BattleTalk, squad: SimSquad) -> bool:
	var profile := talk.catalog.profile_of(squad.def)
	return profile != null and talk.voice(squad, profile).authority

# --- self-awareness -----------------------------------------------------------------------
