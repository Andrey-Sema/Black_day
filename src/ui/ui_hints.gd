class_name UiHints
extends RefCounted
## Tooltips: what each battle button does and, when it is greyed out, why. Players reported
## a wall of state buttons with no explanation; every button now says what it is for.
## English source strings, translated through data/i18n/ru.po.

const ORDERS: Dictionary[StringName, String] = {
	&"formation_line": "Line: a wide front, more soldiers reach the enemy at once.",
	&"formation_column": "Column: a narrow, deep file for roads, gates and wall walks.",
	&"formation_wedge": "Wedge: a cavalry charge formation that drives into enemy lines.",
	&"formation_square": "Square: a block that faces every side.",
	&"formation_tight": "Tight ranks: soldiers close up to the usual spacing.",
	&"formation_loose":
	(
		"Loose ranks: soldiers spread out. Arrows and bullets wound a sixth less and a blast"
		+ " catches fewer, but resolve is lower."
	),
	&"formation_turtle": "Turtle: shields up; about half the missile damage, a third slower.",
	&"stance_aggressive": "Aggressive: chase and attack any enemy in sight.",
	&"stance_defensive": "Defensive: fight enemies that come close, then hold position.",
	&"stance_hold": "Hold ground: never leave the position, even when attacked.",
	&"fire_at_will": "Fire at will: every shooter fires as soon as it is ready.",
	&"fire_volley": "Volley: shooters wait for each other and fire together.",
	&"fire_hold_fire": "Hold fire: do not shoot (for an ambush or to save powder).",
	&"attack_move": "Attack move: walk to a point and fight everything on the way.",
	&"retreat": "Retreat: fall back to the rally point.",
	&"set_rally_point": "Rally point: where Retreat leads and where a Sortie forms up.",
	&"sortie": "Sortie: form up at the rally point, then strike the point you click.",
}

const SIEGE: Dictionary[int, String] = {
	SiegeCommand.Action.OPEN_GATE:
	"Open or close the gate. Open gates let your troops out, and the enemy in.",
	SiegeCommand.Action.LOWER_GRATE: "Drop or raise the iron grate behind the gate.",
	SiegeCommand.Action.NIGHT_REPAIR: "Repair walls and towers during the night after the assault.",
	SiegeCommand.Action.MOUNT: "Send the selected infantry up onto the chosen wall section.",
	SiegeCommand.Action.REPAIR: "Selected sappers repair the chosen wall section.",
	SiegeCommand.Action.BUILD_TOWER: "Choose a tower and click a free spot on the field.",
	SiegeCommand.Action.UPGRADE_POWER: "Upgrade the section's tower: more damage.",
	SiegeCommand.Action.UPGRADE_RANGE:
	"Upgrade the section's tower: reach and damage, cheaper than power.",
	SiegeCommand.Action.BUILD_TRAP:
	"Choose a trap and click a free spot in the path of the attackers.",
	SiegeCommand.Action.IGNITE_TRAP: "Selected squad sets the tar in front of the section on fire.",
	SiegeCommand.Action.ATTACK_ENGINE: "Selected squads attack the chosen enemy engine.",
	SiegeCommand.Action.PUSH:
	"Selected infantry push the chosen ladder or siege tower off the wall.",
	SiegeCommand.Action.IGNITE_ENGINE: "Selected squad sets the chosen wooden engine on fire.",
	SiegeCommand.Action.COUNTERMINE: "Selected sappers dig against the chosen enemy mine.",
	SiegeCommand.Action.BUILD_WALL: FIELD_WALL,
}
## The traitors' broken gate (SiegeIncidents).
const GATE_BROKEN: String = (
	"Traitors broke the gate mechanism: it stays open until the end of the campaign."
	+ " Mend it between battles on the keep page for 600 gold."
)
## The keep page's demolish tile (CampaignDemolition).
const DEMOLISH: String = (
	"Click one of your field towers or courtyard buildings to tear it down: 70% of its price"
	+ " comes back, less for a damaged one. Wall towers: click the wall section. Right-click"
	+ " to stop."
)
## Building on the open field (FieldWorks).
const FIELD_WALL: String = (
	"Click the field to lay a wall. Place a parallel piece against the inner face of the"
	+ " fortress wall to add eight defenders, up to two extra layers. Right-click to stop."
)

## What a troop class is for, in plain words: the first line of a unit's card (StatCard).
const ROLES: Dictionary[StringName, String] = {
	&"infantry": "Why: holds the wall and the gate and fights up close. Your main line.",
	&"ranged": "Why: shoots from the wall and thins the enemy out before he climbs.",
	&"cavalry": "Why: rides out of the gate and runs down shooters and engine crews.",
	&"mages": "Why: spells hit a small crowd or heal; every 37-49 s a triple volley.",
	&"heroes":
	(
		"Why: a leader. Strong in a fight; squads near him fight harder and stand firmer,"
		+ " and his ability brings fleeing squads back."
	),
	&"support": "Why: heals, repairs walls, steadies nearby squads or burns enemy engines.",
	&"mercenaries":
	(
		"Why: dear soldiers of any tier from the mercenary camp, past the barracks and schools;"
		+ " 14% stronger than ours but less steady, and they leave after losing 70%."
	),
}

## What each support unit is for, in place of the support class's line: the five read as
## one unit before (playtest 0.26.0). Templates take numbers from data/rules.json.
const SUPPORT_ROLES: Array[Array] = [
	[
		&"healer",
		(
			"Why: heals. Every %s s each medic patches the most wounded soldier within %d px"
			+ " by %d HP; the wounded go back to the line."
		)
	],
	[
		&"banner",
		(
			"Why: the strongest steadying, close by: squads within %d px get +%d resolve and"
			+ " rally faster."
		)
	],
	[
		&"drum",
		(
			"Why: drums carry far: squads within %d px get +%d resolve and rally faster."
			+ " Weaker than a banner, but covers more of the line."
		)
	],
	[&"sapper", "Why: repairs walls and gates on your order and digs countermines against mines."],
	[&"saboteur", "Why: sallies out to set enemy siege engines on fire."],
]

## Tower and trap kinds by their profile mode (data/siege.json).
const TOWERS: Dictionary[StringName, String] = {
	&"rapid": "Shoots arrows quickly at attackers and engines in reach.",
	&"pierce": "Heavy bolts at attackers and siege engines.",
	&"ball": "Cannon: bouncing cannonballs. Uses gunpowder in the campaign.",
	&"splash": "Lobs shots that hit everyone around the impact.",
	&"tar": "Pours burning tar that slows and burns attackers below.",
	&"watch": "Watchtower: boosts nearby towers and marks engines. Click for a defense report.",
	&"magic": "Magic bolts at attackers in reach.",
	&"frost": "Frost shots that slow the attackers they hit.",
	&"fire": "Fire shots that set the impact area ablaze.",
	&"heal": "Heals every wounded soldier nearby; the healed return to the fight.",
	&"skewer": "Ballista: a heavy bolt that runs through the whole line behind its target.",
	&"catapult": "Catapult: hurls a great stone into the crowd; smashes siege engines.",
	&"repair": "Repairs wall sections and towers nearby and collapses enemy mines.",
}
## Added to the hint of a tower that fires only into a sector (0.21.0).
const SECTOR: String = "Fires only into its sector: turn it in the tower's menu, the rest is blind."
const AUTO_SECTOR: String = "Aims at the nearest reachable enemy."
## Roles of single towers (0.15.0), over the hint of their mode.
const TOWER_ROLES: Dictionary[StringName, String] = {
	&"arrow": "Bow tower: quick arrows, best on light infantry and flyers; weak on armour.",
	&"crossbow": "Crossbow tower: long reach, bolts that pierce armour; hunts heavy infantry.",
	&"arquebus": "Arquebus bastion: heavy shots that pierce armour and shake the squads they hit.",
	&"cannon": "Cannon: smashes siege engines and leads them as they roll. Uses gunpowder.",
	&"bombard": "Heavy bombard: the longest reach, breaks engines from afar. Uses gunpowder.",
	&"mortar": "Mortar: shells burst among crowds; plate shrugs off the fragments.",
	&"arcane":
	(
		"Arcane tower: bolts that ignore armour, deadly to undead, mages and flyers."
		+ " Ward: every misfortune of the keep (misfires, jams, ill omens, sparks, cracks)"
		+ " is 30% less likely. Several arcane towers do not add up."
	),
	&"frost": "Frost tower: slows attackers; hits riders and fast troops hardest.",
	&"flame": "Flame tower: burns crowds and undead at short reach; sets engines alight.",
	&"ballista": "Ballista: a bolt through the whole line, worst for monsters and giants.",
}
const TRAPS: Dictionary[StringName, String] = {
	&"stakes": "Stakes: wound and slow attackers; double damage to cavalry.",
	&"caltrops": "Caltrops: wound and slow attackers on foot.",
	&"tar": "Tar pit: slows attackers; light it to burn them.",
	&"mine": "Mine: one big blast when a crowd steps on it. Uses gunpowder.",
	&"moat": "Moat: slows attackers and engines. Freezes over in winter.",
	&"ward": "Ward: shields your soldiers nearby from enemy magic.",
}
const BUILDINGS: Dictionary[String, String] = {
	"castle":
	(
		"Castle upgrade. 1: +350 health, two firing battlements, an autonomous tier 4 guard"
		+ " and one extra place to hire."
		+ " 2: +600 health, a squad of swordsmen at the gate, and tier 5 squads may be hired."
		+ " The castle falls when destroyed or held by the enemy for 45 s."
	),
	"market":
	(
		"Market: more gold every day; feeds townsfolk and soldiers (0.4 gold a mouth each"
		+ " morning). Without it the houses lose 4-8 townsfolk a day and the garrison fights"
		+ " hungry (-20%); with it the houses fill 50% faster. Rank 2: a stall of rare goods."
	),
	"smithy":
	(
		"Smithy: assign two workers and supply a market. Makes metal, sells goods and improves"
		+ " armor. Required for gates and heavy towers."
	),
	"warehouse":
	"Warehouse: more gunpowder every day; stray sparks reach the powder store half as often.",
	"guild": "Mages' guild: mages hire without the fee; seers halve ill omens before battle.",
	"infirmary":
	(
		"Infirmary: saves a share of the fallen, but not wiped squads. Click it to see the wounded"
		+ " and return them for gold."
	),
	"barracks":
	(
		"Barracks: unlock tier 3 troops and add four squad slots. Click the building to open recruitment."
		+ " Drill yard: routed squads rally once more."
	),
	"tenement":
	"Tenement: +2 gold for every enemy slain and +100 gold every morning. One per housing level.",
	"house":
	(
		"House: townsfolk (12 to 42 by level; 6 come at once, +2 a morning, +3 with a"
		+ " market). Every townsman pays 4–6 gold each morning. A townsman refills a squad"
		+ " (2 soldiers up to tier 2, 1 above; tiers up to level + 1) or works the quarry."
		+ " Up to six houses, each one a level; place them in the courtyard or outside the walls."
	),
	"quarry":
	(
		"Quarry: click it to send up to 6 townsfolk to work there. With a worker, repairs"
		+ " mend 30% more and keep buildings are mended each morning; every worker mends"
		+ " walls and towers in battle (40 hp a minute) and puts out fires."
	),
	"tiltyard":
	"Tiltyard: automatically trains two melee squads. Click to promote infantry or cavalry.",
	"school":
	"School of bow and powder: automatically trains shooters. Click it for the four research stages.",
	"war_school":
	(
		"School of War: needed to hire tier 4 squads; every squad of the garrison deals 5%"
		+ " more damage and takes 5% less."
	),
	"chapel":
	(
		"Chapel: +8% resolve, 15% less undead damage and fear, 40% chance of an 8-gold tithe,"
		+ " and 40% less betrayal pressure from the fallen. Does not stack with a cathedral."
	),
	"cathedral":
	(
		"Cathedral: +16% resolve, 30% less undead damage and fear, 80% chance of an 8-gold tithe,"
		+ " and 80% less betrayal pressure from the fallen. Replaces the chapel's blessing."
	),
	"armory":
	(
		"Armory: a working smithy and 1 metal per kit. Up to 3 kits at dawn, 6 stored."
		+ " Regular hires consume a kit for a 20% discount."
	),
	"mercenary_camp":
	(
		"Mercenary camp: 2 mercenary squads a day, any tier, past barracks and schools."
		+ " Dear, 14% stronger than our own, less steady; they leave after losing 70%."
	),
}
## The market stall's offers (TownLife), by kind.
const STALL: Dictionary[String, String] = {
	"powder": "Cheap gunpowder: one shipment below the market's price.",
	"voucher": "Mason's voucher: the next building of this kind costs less, once.",
	"book":
	(
		"Book of the art of war: every squad of this branch gets +14% to two qualities"
		+ " and shrugs off 15% of every blow to its resolve, for the campaign."
	),
}
const TABS: Dictionary[StringName, String] = {
	&"orders": "Orders for the selected squads: formation, stance, fire and movement.",
	&"build": "Walls and gate, towers, traps and the keep's buildings.",
	&"walls": "Open, close or repair the selected gate.",
	&"towers": "Build towers and field walls.",
	&"traps": "Set traps in front of the wall.",
	&"army":
	(
		"Hire squads, dismiss them and equip heroes."
		+ " Select squads and right-click the wall or the yard to post them there."
		+ " Hold the right button and drag to line several squads up."
	),
	&"keep": "Buildings of the keep, supplies and your banner.",
}

## Keep works branches (KeepWorks): what ranks 1, 2 and 3 give.
const KEEP_WORKS: Dictionary[String, String] = {
	"masonry": "Walls take less damage (1, 3); repairs restore more (2).",
	"artillery": "Towers hit harder (1, 3) and reach further (2).",
	"garrison": "More squad slots (1), drilled recruits (2), armour for every soldier (3).",
}

## Challenge rules: [CampaignState.Trial flag, name, description].
const TRIALS: Array[Array] = [
	[1, "Only the bow", "Only shooters can be hired."],
	[2, "Iron gate", "The gate and its grate stay shut: no sorties through it."],
	[4, "Bare walls", "No new towers or tower upgrades; traps and repairs are allowed."],
	[8, "Lean years", "Daily income is halved."],
	[16, "No second chances", "No loading a checkpoint and no retrying a lost day."],
]

const NO_SQUAD: String = "Select one of your squads first: left click, or drag a box around them."
const NEEDS_CAVALRY: String = "Only cavalry can form a wedge."
const NEEDS_SHIELDS: String = "Only shield-bearers (pavises, rondashiers) can form a turtle."
const NEEDS_SHOOTERS: String = "Only shooters have fire orders."
const NEEDS_INFANTRY: String = "Select infantry first (cavalry cannot climb)."
const NEEDS_SAPPERS: String = "Select sappers first."
const SECTION_DOWN: String = "This wall section is destroyed."
const SECTION_TAKEN: String = "The enemy holds this section."
const HAS_TOWER: String = "Too close to another tower: click a free spot on the wall."
const NO_TOWER: String = "Choose an existing tower with an upgrade available."
const HAS_TRAP: String = "A trap is already set here."
const NO_TAR: String = "There is no tar trap in front of this section."
const NO_DAMAGE: String = "The section and its tower are undamaged."
const MORNING_ONLY: String = "Towers and traps are built in the morning, before the assault."
const NOT_NOW: String = "Available while the assault is on."
const NOTHING_YESTERDAY: String = "Nothing was hired on the previous morning."
const HIRE_MORNING: String = "Squads are hired in the morning, before the assault."
const MANAGE_ONLY: String = "Available between battles: in the morning or at night."
## compose() answers kept for the current language: the panels ask again for every button on
## every frame (about a hundred a frame), and translating anew each time showed in the frame
## profile (docs/performance/FRAME_GAP.md). Translations change only with the language.
const COMPOSED_LIMIT: int = 2048

static var _composed: Dictionary[String, String] = {}
static var _composed_locale: String = ""


## [param hint] followed, when [param reason] is not empty, by why the button is disabled.
static func compose(hint: String, reason: String = "") -> String:
	var locale := TranslationServer.get_locale()
	if locale != _composed_locale or _composed.size() >= COMPOSED_LIMIT:
		_composed.clear()
		_composed_locale = locale
	var key := hint + "\n\u0001" + reason  # neither text holds U+0001
	if _composed.has(key):
		return _composed[key]
	var text := _composed_text(hint, reason)
	_composed[key] = text
	return text


static func _composed_text(hint: String, reason: String) -> String:
	var text := TranslationServer.translate(hint)
	if not reason.is_empty():
		text += (
			"\n"
			+ TranslationServer.translate("Unavailable: %s") % TranslationServer.translate(reason)
		)
	return text


## The build tile previews the infirmary's next rank, not the rank already standing.
static func infirmary_rows(state: CampaignState) -> Array:
	var rules := state.progress_rules
	if rules == null:
		return []
	var next := mini(state.building_count("infirmary"), state.building_limit("infirmary") - 1)
	return [
		[
			TranslationServer.translate("Fallen recovered"),
			"%d%%" % rules.infirmary_saved_percent[next]
		],
		[
			TranslationServer.translate("Rescue cap per battle"),
			str(rules.infirmary_rescue_cap[next])
		],
	]


## The support role line of [param def] ("" if it has none or [param db] is null), its
## numbers from the rules of [param db].
static func support_role(def: UnitDef, db: GameDB) -> String:
	if db == null:
		return ""
	for entry: Array in SUPPORT_ROLES:
		if not def.has_tag(entry[0] as StringName):
			continue
		var text := TranslationServer.translate(str(entry[1]))
		var morale := db.rules.morale
		var troops := db.rules.troops
		match entry[0] as StringName:
			&"healer":
				var every := float(troops.medic_interval_ticks) / SimWorld.TICK_RATE
				return text % [String.num(every, 1), roundi(troops.medic_range), troops.medic_heal]
			&"banner":
				return text % [roundi(morale.support_range), morale.banner_support]
			&"drum":
				var reach := maxf(morale.support_range, morale.drum_range)
				return text % [roundi(reach), morale.drum_support]
		return text
	return ""


static func sector_hint(profile: SiegeProfile) -> String:
	return AUTO_SECTOR if profile.mode == &"ball" else SECTOR
