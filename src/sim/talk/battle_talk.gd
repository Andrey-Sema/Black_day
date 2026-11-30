class_name BattleTalk
extends RefCounted
## Battle chatter in the simulation (0.15.0; numbers in rules.json "talk", lines in
## data/talk.json). Squads speak when something happens to them: no per-frame polling of
## every soldier. Battle events (deaths, routs, rallies, a fallen leader, a breach, orders...)
## are noted as they happen; a slow sweep (one squad in sweep_ticks each tick) notices quiet
## things: the enemy in sight, being outnumbered or surrounded, idleness. Each tick the most
## important noted moments are spoken, as many as the battle-wide budget allows.
##
## What a line says is picked by a hash of the seed, tick, squad and situation: adding or
## rewording a line changes no outcome. Whether to speak, conversations and self-awareness use
## [member dice], a generator of their own: the combat dice never see them. What a line does
## depends on the situation and the speaker, never on its text:
##   cheer  — heart (temporary resolve) for allies around;
##   steady — an officer takes shock off allies around (only authorities);
##   fear   — a frightened squad spreads a little shock (never past FEAR_CEILING: words alone
##            do not break a steady squad, and a talk effect never raises a new talk event);
##   taunt  — shock on enemies around, weaker than on friends (enemy_factor); some take it as a
##            challenge (heart instead) and the undead not at all.
## Every effect fades for a squad that heard words lately (heat), heart is capped, at most
## max_recipients squads hear one line, and speakers of rank 3+ reach and weigh 1.3x, once.

enum Effect { NONE, CHEER, STEADY, FEAR, TAUNT }
## Bubble looks the view paints (cosmetic only).
enum Style { NEUTRAL, CHEER, FEAR, ANGER, ORDER, JOKE, THREAT, ODD }

const EFFECT_NAMES: Dictionary[StringName, Effect] = {
	&"cheer": Effect.CHEER, &"steady": Effect.STEADY, &"fear": Effect.FEAR, &"taunt": Effect.TAUNT
}
## Shock above which a frightened line adds no more (see above).
const FEAR_CEILING: int = 30
## Conversations at once, and the chance (per mille) that a speaker opens one when it can.
const MAX_CHATS: int = 4
const CHAT_PERMILLE: int = 450
## Noted moments kept per tick at most (the rest of a busy tick is dropped).
const MAX_PENDING: int = 48
## A situation one squad spoke of is not spoken of again by its side for this long (several
## squads seeing the same ram do not all say so), except the moments everyone reacts to.
const ECHO_TICKS: int = SimWorld.TICK_RATE * 6
const ECHOES: Array[StringName] = [&"panic", &"rally", &"victory", &"defeat"]
## Lines said lately: the same words are not picked again while another fits.
const RECENT_LINES: int = 16
## Ticks a lone survivor (one man of a squad) must last to wonder about it.
const SURVIVOR_TICKS: int = SimWorld.TICK_RATE * 20
## Distances of the sweep (px): the local count for outnumbering, surrounding, and how near an
## engine must come to be talked about.
const COUNT_RANGE: float = 260.0
const SURROUND_RANGE: float = 160.0
const ENGINE_RANGE: float = 520.0
## Flags of things a squad has already talked about (SimSquad.talk_flags).
const SEEN_ENEMY: int = 1
const SEEN_DREAD: int = 2
const SEEN_ENGINE: int = 4
const SAID_LOSSES: int = 8
const SAID_WAITING: int = 16
const SAID_OUTNUMBER: int = 32
const SAID_OUTNUMBERED: int = 64
const SAID_SURROUNDED: int = 128
const SAID_IDLE: int = 256
const SAID_SURVIVOR: int = 512
const SAID_NO_AMMO: int = 1024
const PRIORITY: Dictionary[StringName, int] = {
	&"victory": 10,
	&"defeat": 10,
	&"leader_down": 9,
	&"panic": 8,
	&"rally": 7,
	&"breach": 7,
	&"dread": 6,
	&"big_kill": 6,
	&"losses": 5,
	&"ally_down": 5,
	&"surrounded": 5,
	&"outnumbered": 4,
	&"engines": 4,
	&"reinforce": 4,
	&"no_ammo": 4,
	&"maneuver": 4,
	&"approach": 3,
	&"success": 3,
	&"failure": 3,
	&"bombard": 3,
	&"retreat": 3,
	&"wounded": 2,
	&"outnumber": 2,
	&"order": 1,
	&"idle": 1,
	&"waiting": 1,
}


class Note:
	extends RefCounted
	var squad_id: int
	var situation: StringName
	var priority: int
	## Where it happened, seen from the squad: -1 on its left, 1 on its right, 0 ahead,
	## behind or nowhere in particular (lines marked "when": "left" or "right" need it).
	var side: int = 0


class Chat:
	extends RefCounted
	var talk: TalkCatalog.Talk
	var step: int = 1
	var next_tick: int
	var started: int
	var squads: Dictionary[StringName, int] = {}  ## by (opener/reply/third) -> squad id
	var spoke: Dictionary[int, bool] = {}  ## squads whose first word (and effect) is used


var catalog: TalkCatalog
var rules: TalkRules
var dice: RandomNumberGenerator = RandomNumberGenerator.new()
## Scenario rule (replay setup "awareness"): self-awareness changes morale. When false the
## stages and lines still come, without effects.
var awareness_effects: bool = true
var spoken: int = 0
var tokens: float = 0.0
var chats: Array[Chat] = []
var finished: bool = false
## Squads that fully awoke (stage 2+) this battle.
var awakened: int = 0
## Hidden achievements read after the battle: "aware_first", "aware_rally", "immortal_fell",
## "vets_question".
var stats: Dictionary[String, bool] = {}
var pending: Array[Note] = []
var killers: Dictionary[int, int] = {}  ## scratch: victim unit id -> source unit id
var heard: Dictionary[int, bool] = {}  ## scratch: squads that heard the current line
var query: Array[SimUnit] = []
## Last tick each side spoke of a situation ("team:situation"), and the latest lines.
var echoes: Dictionary[String, int] = {}
var recent: PackedStringArray = []


func _init(p_catalog: TalkCatalog, p_rules: TalkRules, seed_value: int) -> void:
	catalog = p_catalog
	rules = p_rules
	dice.seed = hash([seed_value, "talk"])
	tokens = float(rules.burst)


## Something happened to [param squad] worth a word (called from the battle's systems).
func note(squad: SimSquad, situation: StringName, side: int = 0) -> void:
	if squad == null or pending.size() >= MAX_PENDING:
		return
	var entry := Note.new()
	entry.squad_id = squad.id
	entry.situation = situation
	entry.priority = PRIORITY.get(situation, 1)
	entry.side = side
	pending.append(entry)


## Orders given to squads (commands are in the replay, so this is deterministic): dithering
## (order_spam orders within the window) is a strange moment and a reason to grumble.
func on_orders(world: SimWorld, squad_ids: PackedInt32Array) -> void:
	for id in squad_ids:
		var squad := world.get_squad(id)
		if squad == null:
			continue
		if world.tick - squad.order_since > rules.order_window_ticks:
			squad.order_since = world.tick
			squad.order_count = 0
		squad.order_count += 1
		squad.idle_since = world.tick
		squad.talk_flags &= ~SAID_IDLE
		if squad.order_count == rules.order_spam:
			note(squad, &"order")
			TalkAwareness.strange(self, world, squad)


## One tick of chatter, run before the dead are removed (their tags still readable).
func update(world: SimWorld) -> void:
	tokens = minf(float(rules.burst), tokens + rules.lines_per_second / SimWorld.TICK_RATE)
	TalkWatch.read_events(self, world)
	TalkWatch.sweep(self, world)
	TalkChat.advance(self, world)
	_speak_pending(world)


## The battle is decided: a few squads near the end of it have their say.
func finish(world: SimWorld, winner: int) -> void:
	if finished:
		return
	finished = true
	tokens = float(rules.burst)
	var said := 0
	for squad in world.squads:
		if squad.routed or not squad.is_alive() or said >= 4:
			continue
		var situation := &"victory" if squad.team == winner else &"defeat"
		if dice.randi_range(0, 99) < 35:
			say(world, squad, situation, true)
			said += 1


func checksum() -> int:
	return hash([spoken, dice.state, chats.size(), awakened, tokens])


# --- noticing -----------------------------------------------------------------------------


func _speak_pending(world: SimWorld) -> void:
	if pending.is_empty():
		return
	pending.sort_custom(
		func(a: Note, b: Note) -> bool:
			return a.priority > b.priority or (a.priority == b.priority and a.squad_id < b.squad_id)
	)
	for entry in pending:
		if tokens < 1.0:
			break
		var squad := world.get_squad(entry.squad_id)
		if squad == null or not squad.is_alive() or squad.talk_ready > world.tick:
			continue
		if squad.routed and entry.situation not in [&"panic", &"rally"]:
			continue
		var echo := "%d:%s" % [squad.team, entry.situation]
		if (
			entry.situation not in ECHOES
			and world.tick - echoes.get(echo, -ECHO_TICKS) < ECHO_TICKS
		):
			continue
		echoes[echo] = world.tick
		if TalkChat.try_chat(self, world, squad, entry.situation):
			continue
		say(world, squad, entry.situation, false, entry.side)
	pending.clear()


## [param squad] says a line for [param situation]. With [param free] the token budget and
## cooldown are not asked (the end of the battle).
func say(
	world: SimWorld, squad: SimSquad, situation: StringName, free: bool, side: int = 0
) -> bool:
	var profile := catalog.profile_of(squad.def)
	if profile == null:
		return false
	profile = voice(squad, profile)
	if catalog.lines_for(profile, situation).is_empty():
		return false
	# Whether the moment is spoken never depends on the words: with lines for the situation
	# but none that fits ("when"), it passes in silence with the same cost and effect (a line
	# added to such a situation used to make the squad speak, and change the battle).
	var choice := pick(world, squad, profile, situation, side)
	if not free:
		tokens -= 1.0
	squad.talk_ready = world.tick + rules.cooldown_ticks
	var effect := effect_of(situation, profile)
	if choice.is_empty():
		spoken += 1
	else:
		var line: TalkCatalog.Line = choice[0]
		var plain: TalkCatalog.Line = choice[1]
		emit(world, squad, line.text, plain.text, style(effect, line.tone, squad.team), situation)
		world.events.back().wink = line.tone == TalkCatalog.Tone.META
	TalkMood.apply(self, world, squad, profile, effect)
	return true


## The profile [param squad] speaks with: veterans of the line speak as veterans.
func voice(squad: SimSquad, profile: TalkCatalog.Profile) -> TalkCatalog.Profile:
	if squad.veteran_grade >= 2 and not profile.authority and squad.team == 0:
		var veteran: TalkCatalog.Profile = catalog.profiles.get(catalog.veteran_profile)
		if veteran != null and profile.takes_taunt == &"fear":
			return veteran
	return profile


## [line, plain]: the line said and a serious one for players who switched the winks off.
func pick(
	world: SimWorld,
	squad: SimSquad,
	profile: TalkCatalog.Profile,
	situation: StringName,
	side: int = 0
) -> Array:
	var lines := usable_lines(catalog.lines_for(profile, situation), holding(world, squad), side)
	if lines.is_empty():
		return []
	var low := squad.routed or squad.resolve < 45
	var mood := TalkCatalog.Mood.LOW if low else TalkCatalog.Mood.HIGH
	var roll := posmod(hash([world.rng_seed, world.tick, squad.id, situation]), 1000)
	var tone := TalkCatalog.Tone.SERIOUS
	if roll < rules.meta_permille:
		tone = TalkCatalog.Tone.META
	elif roll < rules.meta_permille + rules.humor_permille:
		tone = TalkCatalog.Tone.HUMOR
	var plain := _choose(lines, TalkCatalog.Tone.SERIOUS, mood, roll)
	if plain == null:
		plain = _choose(lines, TalkCatalog.Tone.SERIOUS, TalkCatalog.Mood.ANY, roll)
	if plain == null:
		plain = _first_plain(lines)
	var line := _choose(lines, tone, mood, roll)
	if line == null:
		line = plain
	if line == null or plain == null:
		return []
	return [line, plain]


func _choose(
	lines: Array, tone: TalkCatalog.Tone, mood: TalkCatalog.Mood, roll: int
) -> TalkCatalog.Line:
	var fitting: Array[TalkCatalog.Line] = []
	for line: TalkCatalog.Line in lines:
		if line.tone == tone and (line.mood == TalkCatalog.Mood.ANY or line.mood == mood):
			fitting.append(line)
	if fitting.is_empty():
		return null
	var start := posmod(hash([roll, fitting.size()]), fitting.size())
	# Only the words change here, never whether a line is said: what is said stays decor.
	for step in fitting.size():
		var line := fitting[(start + step) % fitting.size()]
		if line.text not in recent:
			return line
	return fitting[start]


## The lines of [param lines] whose "when" fits: a call to push on is no line for a squad
## holding the wall, and "watch the left" only for a loss on the left.
static func usable_lines(lines: Array, holds: bool, side: int) -> Array:
	var usable: Array = []
	for line: TalkCatalog.Line in lines:
		var fits := true
		match line.when:
			TalkCatalog.When.ADVANCING:
				fits = not holds
			TalkCatalog.When.HOLDING:
				fits = holds
			TalkCatalog.When.LEFT:
				fits = side < 0
			TalkCatalog.When.RIGHT:
				fits = side > 0
		if fits:
			usable.append(line)
	return usable


## Whether [param squad] holds rather than advances: ordered to hold, standing or bracing,
## on the wall, or a defender of a siege who is not in a fight.
static func holding(world: SimWorld, squad: SimSquad) -> bool:
	if squad.stance == SimSquad.Stance.HOLD_GROUND or squad.wall_section >= 0:
		return true
	if squad.mode == SimSquad.Mode.HOLD or squad.mode == SimSquad.Mode.BRACE:
		return true
	return world.siege != null and squad.team == 0 and squad.mode != SimSquad.Mode.ENGAGE


## -1 when [param point] lies clearly to the left of [param squad]'s front, 1 to the right,
## 0 ahead or behind (within 30 degrees of the facing line).
static func side_of(squad: SimSquad, point: Vector2) -> int:
	var offset := point - squad.anchor
	var length := offset.length()
	if length < 1.0:
		return 0
	var across := (squad.facing.x * offset.y - squad.facing.y * offset.x) / length
	if absf(across) < 0.5:
		return 0
	return -1 if across < 0.0 else 1  # y grows down the screen: the left of +x is -y


static func _first_plain(lines: Array) -> TalkCatalog.Line:
	for line: TalkCatalog.Line in lines:
		if line.tone != TalkCatalog.Tone.META:
			return line
	return null


## What a line of [param situation] does, by who says it.
static func effect_of(situation: StringName, profile: TalkCatalog.Profile) -> Effect:
	match situation:
		&"success", &"big_kill", &"rally", &"reinforce", &"maneuver", &"victory", &"outnumber":
			return Effect.CHEER
		&"losses", &"outnumbered", &"surrounded", &"ally_down", &"leader_down", &"breach":
			if profile.authority:
				return Effect.STEADY
			return Effect.FEAR if profile.susceptible >= 1.2 else Effect.NONE
		&"panic":
			return Effect.STEADY if profile.authority else Effect.FEAR
		&"approach", &"dread":
			if profile.taunts:
				return Effect.TAUNT
			if situation == &"dread" and profile.susceptible >= 1.2:
				return Effect.FEAR
	return Effect.NONE


static func style(effect: Effect, tone: TalkCatalog.Tone, team: int) -> Style:
	if tone == TalkCatalog.Tone.HUMOR:
		return Style.JOKE
	if tone == TalkCatalog.Tone.AWARE:
		return Style.ODD
	match effect:
		Effect.CHEER:
			return Style.CHEER
		Effect.STEADY:
			return Style.ORDER
		Effect.FEAR:
			return Style.FEAR
		Effect.TAUNT:
			return Style.THREAT if team == 1 else Style.ANGER
	return Style.NEUTRAL


func emit(
	world: SimWorld,
	squad: SimSquad,
	text: String,
	plain: String,
	look: Style,
	situation: StringName
) -> void:
	var event := SimEvent.new()
	event.type = SimEvent.Type.TALK
	event.source_id = squad.id
	event.source_team = squad.team
	event.target_id = squad.members[0].id if not squad.members.is_empty() else -1
	event.from = squad.members[0].pos if not squad.members.is_empty() else squad.anchor
	event.line = text
	event.plain = plain
	event.amount = look
	event.priority = PRIORITY.get(situation, 1)
	world.events.append(event)
	recent.append(text)
	if recent.size() > RECENT_LINES:
		recent.remove_at(0)
	spoken += 1

# --- effects ------------------------------------------------------------------------------
