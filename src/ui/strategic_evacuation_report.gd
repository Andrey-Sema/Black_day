extends VBoxContainer
## The original verified departure, never a readout of today's purse or living roster.
## A closed report adds one ordinary chart button and owns no campaign actions.

const LOOK = preload("res://src/ui/strategic_map_look.gd")

var toggle := Button.new()
var summary := Label.new()


func _init() -> void:
	name = "EvacuationReport"
	add_theme_constant_override("separation", 6)
	toggle.name = "EvacuationReportToggle"
	toggle.toggle_mode = true
	LOOK.setup_button(toggle, self, "Evacuation report", false)
	toggle.toggled.connect(func(expanded: bool) -> void: summary.visible = expanded and visible)
	summary.name = "EvacuationReportSummary"
	LOOK.setup_label(summary, self, 17, LOOK.INK)
	summary.hide()
	hide()


func reset() -> void:
	toggle.set_pressed_no_signal(false)
	summary.hide()
	summary.text = ""
	hide()


func bind(campaign: StrategicCampaign) -> void:
	var report := campaign.snapshot.evacuation if campaign != null else null
	if report == null:
		reset()
		return
	# Values are already validated with the snapshot; don't repeatedly decode or sign
	# its large immutable manifest on every clock refresh.
	var gold: Dictionary = report.cargo["gold"]
	var powder: Dictionary = report.cargo["powder"]
	var words := PackedStringArray(
		[
			(
				tr("Evacuation on day %d: %d people, including %d civilians")
				% [report.source_day, report.people, report.civilians]
			),
			tr("Gold · loaded %d / delivered %d") % [gold["load"], gold["delivered"]],
			tr("Powder · loaded %d / delivered %d") % [powder["load"], powder["delivered"]],
			tr("Original evacuation report, not today's stocks."),
		]
	)
	var text_value := "\n".join(words)
	if summary.text != text_value:
		summary.text = text_value
	show()
	summary.visible = toggle.button_pressed
