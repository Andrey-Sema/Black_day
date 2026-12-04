class_name SiegeTower
extends RefCounted
## One emplacement on the wall, with three levels and a permanent upgrade branch. It stands at
## [member site] (field y, px) anywhere along the wall; [member section] is the wall section
## under it (a breach there destroys it, a capture silences it).

enum Branch { NONE, POWER, RANGE }

var section: int
var site: int
var profile: SiegeProfile
var level: int = 1
var branch: Branch = Branch.NONE
var hp: int
## Extra health in percent of the type's (a doctrine of castle architecture, 0.18.0).
var health_percent: int = 0
var heat_until: int = 0
var ready_at: int = 0
## Struck by an enemy engine: no repairs (sapper tower, sappers, paid) until this tick.
var struck_until: int = 0
## Where a tower built on the open field stands (FieldWorks); INF for a tower on the wall.
var ground: Vector2 = Vector2.INF


func _init(index: int, definition: SiegeProfile, p_site: int = 0) -> void:
	section = index
	site = p_site
	profile = definition
	hp = profile.hp


## Where the tower stands and shoots from: on the wall line, or its spot on the field.
func point(wall: SiegeFortress) -> Vector2:
	return ground if ground.is_finite() else Vector2(wall.x, float(site))


func on_field() -> bool:
	return ground.is_finite()


func max_hp(catalog: SiegeCatalog) -> int:
	var whole := roundi(profile.hp * (1.0 + float(level - 1) * catalog.number("upgrade_hp")))
	return whole + whole * health_percent / 100


## Health without a doctrine's extra share: what a campaign stores between battles (the next
## battle toughens the tower again).
func plain_hp() -> int:
	return maxi(1, hp * 100 / (100 + health_percent)) if hp > 0 else 0


## Sturdier by [param percent] (a doctrine, 0.18.0): its health grows in the same share.
func toughen(percent: int, catalog: SiegeCatalog) -> void:
	if percent <= 0 or health_percent == percent:
		return
	var before := max_hp(catalog)
	health_percent = percent
	if hp > 0:
		hp = maxi(1, hp * max_hp(catalog) / maxi(1, before))


func upgrade(choice: Branch, catalog: SiegeCatalog) -> void:
	if level >= 3 or hp <= 0 or (branch != Branch.NONE and branch != choice):
		return
	var before := max_hp(catalog)
	level += 1
	branch = choice
	hp += max_hp(catalog) - before


func reach(catalog: SiegeCatalog) -> float:
	var bonus := (
		float(level - 1) * catalog.number("upgrade_range") if branch == Branch.RANGE else 0.0
	)
	return profile.reach * (1.0 + bonus)


## Damage of a shot. The RANGE branch adds a little too (upgrade_range_power): reach alone
## changed nothing in the probes (enemies come to the wall anyway), so it was never worth 110.
func damage_value(catalog: SiegeCatalog) -> int:
	var share := 0.0
	if branch == Branch.POWER:
		share = catalog.number("upgrade_power")
	elif branch == Branch.RANGE:
		share = catalog.number("upgrade_range_power")
	return roundi(profile.damage * (1.0 + float(level - 1) * share))


## Arquebus bastions use the infantry round; cannon and bombard use the artillery charge.
func powder_cost(economy: RulesCatalog.Economy) -> int:
	if profile.mode == &"ball" or profile.id == &"mortar":
		return economy.powder_per_cannon
	return economy.powder_per_shot if profile.id == &"arquebus" else 0
