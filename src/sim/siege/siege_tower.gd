class_name SiegeTower
extends RefCounted
## One emplacement on the wall, with three levels and a permanent upgrade branch. It stands at
## [member site] (field y, px) anywhere along the wall; [member section] is the wall section
## under it (a breach there destroys it, a capture silences it).

enum Branch { NONE, POWER, RANGE }

## Checkpoints from before the balance pass can contain these larger tower HP totals.
const PRE_NERF_HP_PER_LEVEL: float = 0.24

var section: int
var site: int
var profile: SiegeProfile
var level: int = 1
var branch: Branch = Branch.NONE
var hp: int
## A purchased bastion remembers its masonry mounting even when struck down.
var in_wall: bool = false
## Extra health in percent of the type's (a doctrine of castle architecture, 0.18.0).
var health_percent: int = 0
var heat_until: int = 0
var ready_at: int = 0
## Struck by an enemy engine: no repairs (sapper tower, sappers, paid) until this tick.
var struck_until: int = 0
## Saboteurs put the tower out of action until this tick (SiegeIncidents): it holds its
## shot (ready_at) and the view shows it idle, not frozen mid-release.
var sabotaged_until: int = 0
## Where a tower built on the open field stands (FieldWorks); INF for a tower on the wall.
var ground: Vector2 = Vector2.INF
## Original ring turrets target outward, cannot fire across the courtyard and are not upgrades.
var ring_turret: bool = false
var ring_masked: bool = false  ## a player-built wall tower takes precedence
var ring_court: Rect2
var ring_width: float
## Where a sector tower (profile.arc) points: degrees from straight out to the field (+x),
## turned by the player (SiegeCommand.Action.AIM_TOWER). Towers that shoot all round ignore it.
var aim: int = 0:
	set(value):
		aim = value
		_facing = SteadyAngle.rotated(_outward, deg_to_rad(float(value)))
var _facing := Vector2.RIGHT
var _outward := Vector2.RIGHT


func _init(index: int, definition: SiegeProfile, p_site: int = 0) -> void:
	section = index
	site = p_site
	profile = definition
	hp = profile.hp


## Where the tower stands and shoots from: on the wall line, or its spot on the field.
func point(wall: SiegeFortress) -> Vector2:
	if ground.is_finite():
		return ground
	var place := wall.segment(section)
	return wall.position_on(place, float(SiegeBattle.wall_site_along(site)))


func set_ground(at: Vector2, wall: SiegeFortress) -> void:
	ground = at
	if wall.west_field and at.x < wall.ring.rear_x:
		orient(Vector2.LEFT)


func orient(outward: Vector2) -> void:
	_outward = outward
	_facing = SteadyAngle.rotated(_outward, deg_to_rad(float(aim)))


func on_field() -> bool:
	return ground.is_finite()


## True for a tower that fires only into a sector (ballista, catapult, cannon, bombard).
func sector() -> bool:
	return profile.arc > 0.0


## Unit vector of where the tower points.
func facing() -> Vector2:
	return _facing


## Cannons and bombards turn themselves; the throwing and bolt engines keep manual sectors.
func automatic_gun(siege: SiegeBattle) -> bool:
	return siege.auto_guns and profile.mode == &"ball" and not ring_turret


func auto_can_face(target_offset: Vector2) -> bool:
	# A terrace can turn all round; an emplacement in the curtain has no inner embrasure.
	return on_field() or target_offset.dot(_outward) >= 0.0


func track(target_offset: Vector2) -> void:
	if target_offset.length_squared() >= 1.0:
		aim = (
			posmod(roundi(rad_to_deg(SteadyAngle.between(_outward, target_offset))) + 180, 360)
			- 180
		)


func weapon_side() -> float:
	var horizontal := _outward.x if absf(_facing.x) < 0.001 else _facing.x
	return -1.0 if horizontal < 0.0 else 1.0


## Whether [param target] lies in the field of fire of the tower standing at [param from]:
## always for a tower that shoots all round. The tower's own spot counts as inside.
func covers(from: Vector2, target: Vector2) -> bool:
	if (
		ring_turret
		and (ring_court.has_point(target) or FieldWorks._entry(ring_court, from, target) >= 0.0)
	):
		return false
	if not sector():
		return true
	var offset := target - from
	if offset.length_squared() < 1.0:
		return true
	return offset.normalized().dot(_facing) >= profile.arc_cos


## Turns the sector by [param degrees]: a wall tower at most [param limit] either way from
## straight out (it cannot shoot into its own courtyard), a field tower all round. True when
## the aim changed.
func turn(degrees: int, limit: int) -> bool:
	if not sector() or degrees == 0:
		return false
	var before := aim
	if on_field():
		aim = posmod(aim + degrees + 180, 360) - 180
	else:
		aim = clampi(aim + degrees, -limit, limit)
	return aim != before


func max_hp(catalog: SiegeCatalog) -> int:
	var whole := roundi(profile.hp * (1.0 + float(level - 1) * catalog.number("upgrade_hp")))
	return whole + whole * health_percent / 100


## Validate saved HP against the old and current caps, then apply only the current cap.
## This keeps old forts loadable without admitting arbitrary HP or keeping the old bonus.
func read_saved_hp(raw: Variant, catalog: SiegeCatalog) -> int:
	var cap := max_hp(catalog)
	var old_cap := roundi(profile.hp * (1.0 + float(level - 1) * PRE_NERF_HP_PER_LEVEL))
	var saved := DataConvert.to_float(raw, -1.0)
	if not is_finite(saved) or saved != floorf(saved) or saved < 0.0 or saved > maxi(cap, old_cap):
		return -1
	return mini(int(saved), cap)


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
