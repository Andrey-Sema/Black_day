class_name TowerLines
extends RefCounted
## The keep's wall towers stand in two lines: a tower closer than ROW_GAP to the last one by the
## wall stands behind it, deeper in the courtyard (MarchFortress draws it there), and reaches
## further (siege.json second_line_reach_percent) to make up for standing back.

## Towers closer than this along the wall (field px) stand in different lines.
const ROW_GAP: int = 220


## Line of a tower at [param spot] among towers at [param sites] (wrecks included; [param spot]
## counts even when not built yet): 0 by the wall, 1 behind it. Going along the wall, a tower
## takes the first line unless the last tower there is closer than ROW_GAP and the second line
## has room.
static func row(sites: Array, spot: int) -> int:
	var ordered: Array[int] = []
	for other: int in sites:
		ordered.append(other)
	if not ordered.has(spot):
		ordered.append(spot)
	ordered.sort()
	var last: Array[int] = [-ROW_GAP * 2, -ROW_GAP * 2]
	for other in ordered:
		var line := 0
		if other - last[0] < ROW_GAP and other - last[1] >= ROW_GAP:
			line = 1
		last[line] = other
		if other == spot:
			return line
	return 0


## Line of wall tower [param tower] in [param siege]; field towers are always in the first.
static func of(siege: SiegeBattle, tower: SiegeTower) -> int:
	if tower.on_field():
		return 0
	if not siege.fortress.west_field:
		return row(siege.towers.keys(), tower.site)
	var rear := siege.fortress.west_section(tower.section)
	var sites: Array[int] = []
	for other: SiegeTower in siege.towers.values():
		if siege.fortress.west_section(other.section) == rear:
			sites.append(SiegeBattle.wall_site_along(other.site))
	return row(sites, SiegeBattle.wall_site_along(tower.site))


## Reach of wall or field tower [param tower] in [param siege]: its own, the keep's and the
## doctrines' bonus (tower_reach) and, in the second line, second_line_reach_percent.
static func reach(siege: SiegeBattle, tower: SiegeTower) -> float:
	if tower.ring_turret:
		return tower.profile.reach
	var percent := siege.tower_reach
	if of(siege, tower) == 1:
		percent += roundi(siege.catalog.number("second_line_reach_percent"))
	return tower.reach(siege.catalog) * (100 + percent) / 100.0
