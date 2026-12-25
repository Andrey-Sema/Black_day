extends TestCase
## The gate of docs/CORE_STABILITY.md: in the castles of Act 1 the C++ owner takes every plain
## order or the player is told why not, and a squad sent across the field gets there. All seven
## castles: tools/order_census.gd (and with --march); here two of the most different ones.


func _native() -> bool:
	return NativeBridge.enabled and NativeBridge.available()


func test_every_refusal_has_a_reason_at_the_raven_keep() -> void:
	if _native():
		assert_eq(OrderCensus.survey("raven_keep"), 0)


func test_every_refusal_has_a_reason_at_the_white_mill() -> void:
	if _native():
		assert_eq(OrderCensus.survey("white_mill"), 0)


func test_squads_reach_every_part_of_the_field_of_the_white_mill() -> void:
	if _native():
		assert_eq(OrderCensus.marches("white_mill"), 0)


func test_squads_reach_every_part_of_the_field_of_the_linden_gate() -> void:
	if _native():
		assert_eq(OrderCensus.marches("linden_gate"), 0)


func test_every_refusal_has_a_reason_on_a_worn_fort() -> void:
	if _native():
		assert_eq(OrderCensus.survey("white_mill", 2), 0)


## A work far out in the field, seen through a breach, froze whoever was to go round it.
func test_squads_go_out_by_a_breach_past_the_works_on_the_field() -> void:
	if _native():
		assert_eq(OrderCensus.marches("white_mill", 2), 0)
