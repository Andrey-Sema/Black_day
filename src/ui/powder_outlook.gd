class_name PowderOutlook
extends Label
## The coloured powder forecast row underneath the treasury and stocks.

var _campaign: CampaignState
var _day: int = -1
var _forecast := Vector2i.ZERO


func _init() -> void:
	tooltip_text = "Morning estimate: starting stock and powder spent in the last daytime assault."
	mouse_filter = Control.MOUSE_FILTER_PASS


func refresh(state: CampaignState, world: SimWorld) -> void:
	visible = (
		state.phase == CampaignState.Phase.MORNING
		and not state.story_assault
		and world.siege != null
		and world.supplies != null
	)
	if not visible or (_campaign == state and _day == state.day):
		return
	_campaign = state
	_day = state.day
	_forecast = PowderForecast.campaign(state, world)
	_render(_forecast)


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and _day >= 0:
		_render(_forecast)


func _render(forecast: Vector2i) -> void:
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
