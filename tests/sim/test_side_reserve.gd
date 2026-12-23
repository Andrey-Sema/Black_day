extends TestCase
## The reserve by the keep answers a breach of the northern or the southern wall (siege.json
## breach_relief_percent, native/src/battle_keep.cpp), on the days with side columns.
const Fronts = preload("res://tests/sim/test_side_fronts.gd")
## A squad of the reserve this far from its post (px) is not at the keep's defence any more.
const AFIELD: float = 300.0

var _breached: int = CastleSides.NONE  ## the side the column climbs
var _answered: bool = false  ## a squad of the reserve went there


## Runs a second morning without orders. For each foot squad of the reserve by the keep, how far
## it went from its post (px); [param percent] of the reserve may leave the keep for a breach.
func _reserve_goes(percent: float) -> Dictionary[Vector2, float]:
	var arm := func(db: GameDB) -> void: db.siege.rules["breach_relief_percent"] = percent
	var battle := Fronts.new()._second_day("cinder_yard", arm)
	var keep := battle.world.siege.keep.point
	var reach := battle.world.db.siege.number("keep_relief_range")
	var posts: Dictionary[int, Vector2] = {}
	for squad in battle.world.squads:
		if squad.team == 0 and squad.wall_section < 0 and KeepRelief.answers(squad.def):
			if squad.anchor.distance_to(keep) < reach:
				posts[squad.id] = squad.anchor
	var far: Dictionary[Vector2, float] = {}
	for i in 150:
		battle.run(20)
		if battle.over():
			break
		var ladder := battle.ladder()
		if ladder != null:
			_breached = CastleSides.of_section(battle.world.siege.fortress, ladder.target_section)
		for id in posts:
			var squad := battle.world.get_squad(id)
			if squad == null or not squad.is_alive() or squad.routed:
				continue
			var gone := squad.anchor.distance_to(posts[id])
			var before: float = far.get(posts[id], 0.0)
			far[posts[id]] = maxf(before, gone)
			if gone > AFIELD and _breached != CastleSides.NONE:
				var out := CastleSides.outward(_breached)
				_answered = _answered or (squad.anchor - posts[id]).dot(out) > AFIELD
	assert_eq(battle.runner.live.stopped, "")
	return far


func test_a_part_of_the_reserve_goes_to_the_breached_wall() -> void:
	for gone: float in _reserve_goes(0.0).values():
		assert_true(gone < AFIELD, "the rules keep it by the keep: %d px" % gone)
	assert_false(_answered)
	var away := 0
	var went := _reserve_goes(50.0)
	for gone: float in went.values():
		away += int(gone > AFIELD)
	assert_true(away >= 1, "nobody went")
	assert_true(away < went.size(), "nobody stayed")
	assert_true(_breached in [CastleSides.NORTH, CastleSides.SOUTH])
	assert_true(_answered, "it went elsewhere")
