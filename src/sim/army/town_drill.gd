class_name TownDrill
extends RefCounted
## What the town gives a garrison squad in battle (0.17.0, SquadDrill): sacred resolve
## and ward against the undead, the branch's book of the art of war, and the toll of a hungry
## morning. Mercenaries who lost too many men leave the field (BattleMorale.assess).
## Numbers: the "town" section of rules.json; what the campaign brings: BattleSupplies.


static func equip(world: SimWorld, squad: SimSquad) -> void:
	var supplies := world.supplies
	if squad.team != 0 or supplies == null:
		return
	var rules := world.db.rules.town
	var morale := squad.def.morale
	if supplies.sanctuary != TownLife.Sanctuary.NONE:
		var cathedral := supplies.sanctuary == TownLife.Sanctuary.CATHEDRAL
		var blessed := SquadDrill.ensure(squad)
		var blessing := rules.cathedral_morale_percent if cathedral else rules.chapel_morale_percent
		var ward := (
			rules.cathedral_undead_ward_percent if cathedral else rules.chapel_undead_ward_percent
		)
		blessed.resolve += morale * blessing / 100
		blessed.undead_ward += ward
	var stats: Array = supplies.books.get(String(squad.def.branch), [])
	if not stats.is_empty():
		var taught := SquadDrill.ensure(squad)
		taught.steady += rules.book_ward_percent
		for stat: Variant in stats:
			_teach(taught, str(stat), rules.book_percent, morale)
	if supplies.hungry:
		var hungry := SquadDrill.ensure(squad)
		hungry.damage_percent -= rules.hunger_percent
		hungry.guard_percent -= rules.hunger_percent
		hungry.resolve -= morale * rules.hunger_percent / 100


static func _teach(drill: SquadDrill, stat: String, percent: int, morale: int) -> void:
	match stat:
		"damage":
			drill.damage_percent += percent
		"health":
			drill.guard_percent += percent
		"morale":
			drill.resolve += morale * percent / 100
		"aim":
			drill.aim_percent += percent


## Whether mercenary [param squad] has lost so many men that it leaves the field.
static func mercenaries_quit(world: SimWorld, squad: SimSquad) -> bool:
	if not squad.def.has_tag(&"mercenary") or squad.initial_members <= 0:
		return false
	var lost := squad.initial_members - squad.members.size()
	return lost * 100 > squad.initial_members * world.db.rules.town.mercenary_flee_percent
