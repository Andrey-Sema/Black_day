class_name PowderOutlook
extends Label
## The coloured powder forecast row underneath the treasury and stocks.


func _init() -> void:
	tooltip_text = "Estimate at your measured rate of fire, before any resupply."
	mouse_filter = Control.MOUSE_FILTER_PASS


func refresh(state: CampaignState, world: SimWorld) -> void:
	visible = (
		not state.story_assault
		and world.siege != null
		and (
			state.phase
			in [CampaignState.Phase.MORNING, CampaignState.Phase.ASSAULT, CampaignState.Phase.RAID]
		)
	)
	if not visible:
		return
	var forecast := PowderForecast.campaign(state, world)
	var seconds := forecast.y / SimWorld.TICK_RATE
	var caption := "Powder outlook: no firing data yet"
	var tint := Color("bbc3ce")
	match forecast.x:
		PowderForecast.Status.SAFE:
			caption = "Powder outlook: enough with reserve (%d s)"
			tint = Color("a7e3a6")
		PowderForecast.Status.TIGHT:
			caption = "Powder outlook: tight (%d s)"
			tint = Color("f3da7f")
		PowderForecast.Status.LOW:
			caption = "Powder outlook: low reserves (%d s)"
			tint = Color("ffa357")
		PowderForecast.Status.CRITICAL:
			caption = "Powder outlook: critical shortage (%d s)"
			tint = Color("ff8279")
	text = (tr(caption) if forecast.x == PowderForecast.Status.UNKNOWN else tr(caption) % seconds)
	add_theme_color_override("font_color", tint)
