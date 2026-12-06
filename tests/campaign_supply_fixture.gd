class_name CampaignSupplyFixture
extends RefCounted
## Legal resources for tests about walls, UI and other systems, not about supply itself.


static func stock(db: GameDB, state: CampaignState, lots: int = 1) -> void:
	if not state.buildings.has("market"):
		state.build(db, "market")
	for index in lots:
		state.stock("metal")


static func commission(db: GameDB, state: CampaignState) -> void:
	if not state.buildings.has("market"):
		state.build(db, "market")
	if state.reserve == 0 and state.building_count("house") == 0:
		state.build(db, "house")
	if not state.buildings.has("smithy"):
		state.build(db, "smithy")
	for index in range(state.smithy_crew, 2):
		if not CampaignSmithy.crew(state, 1).is_empty():
			break
