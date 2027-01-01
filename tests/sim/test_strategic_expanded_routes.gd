extends TestCase
## Authored content consistency, not an AI balance prediction. Nominal calendar
## includes every listed operation's window but excludes optional waiting/scouts
## and player detours; actual native survey measures end-to-end routes separately.

const NORTH := [
	"west_fork",
	"north_track",
	"river_post",
	"north_ridge",
	"quarry_post",
	"west_road",
	"reinhard_lands"
]
const SOUTH := [
	"west_fork",
	"south_track",
	"river_mill",
	"south_bank",
	"quarry_post",
	"west_road",
	"reinhard_lands"
]


func test_northern_route_trades_more_battles_for_earlier_calendar_arrival() -> void:
	var chapter := StrategicChapter.load_default(GameDB.load_default(SimWorld.TICK_RATE), true)
	assert_empty(chapter.errors)
	if not chapter.valid():
		return
	var opening := chapter.open("qa_expanded_routes", "nominal")
	if opening == null:
		fail("authored chapter did not open")
		return
	var permits := opening.estate.permits.write()
	var north := _itinerary(chapter, permits, NORTH)
	var south := _itinerary(chapter, permits, SOUTH)
	# Authored calendar contract: north is riskier, but actually faster even
	# after its extra mandatory operation, rather than only a shorter walk.
	assert_eq(north["battles"], 5)
	assert_eq(south["battles"], 4)
	assert_eq(north["walk"], 2280)
	assert_eq(south["walk"], 4500)
	assert_eq(north["total"], 7080)
	assert_eq(south["total"], 7620)
	assert_eq(north["day"], 5)
	assert_eq(south["day"], 6)
	assert_true(DataConvert.to_int(north["total"]) < DataConvert.to_int(south["total"]))
	assert_true(DataConvert.to_int(south["total"]) < StrategicTurn.WEEK_MINUTES)
	var escort: Dictionary = permits["road_escort"]
	var mills := (
		chapter.roads.road_minutes("west_fork", "south_track")
		+ chapter.roads.road_minutes("south_track", "river_mill")
		+ DataConvert.to_int(escort["minutes"])
	)
	# Preserve contact before the pursuer's actual authored departure; the
	# detour changes only the downstream bank edges, not the opening escort.
	var order: Dictionary = opening.turn.write()["orders"][0]
	assert_eq(order["id"], "riders_follow")
	assert_true(mills < DataConvert.to_int(order["minute"]))
	assert_eq(chapter.mission_at("river_mill"), "")


func _itinerary(chapter: StrategicChapter, permits: Dictionary, path: Array) -> Dictionary:
	var walking := 0
	var windows := 0
	var battles := 0
	for i: int in range(1, path.size()):
		var edge := chapter.roads.road_minutes(str(path[i - 1]), str(path[i]))
		assert_true(edge > 0, "itinerary skips a non-existent road")
		walking += edge
		var mission := chapter.mission_at(str(path[i]))
		if mission.is_empty():
			continue
		battles += 1
		windows += DataConvert.to_int((permits[mission] as Dictionary)["minutes"])
	var total := walking + windows
	return {
		"walk": walking,
		"battles": battles,
		"total": total,
		"day": total / StrategicTurn.DAY_MINUTES + 1
	}
