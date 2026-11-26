class_name SiegeTutorial
extends PanelContainer

const LESSONS: Array[String] = [
	"Prepare the keep • Buy powder and choose a building. Start the assault when ready.",
	"Give an order • Left-click to select a squad. Right-click to move or attack.",
	"Keep the gate standing • Select a sapper and use Repair. Target engines from the threat list.",
	"Spend the night • Repair, ransom prisoners and buy supplies. Next morning saves your progress.",
]
var _text := Label.new()
var _step: int = 0
var _skip: bool = false


func _ready() -> void:
	var row := HBoxContainer.new()
	add_child(row)
	_text.custom_minimum_size.x = 590.0
	_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	row.add_child(_text)
	var next := Button.new()
	next.text = "Next tip"
	next.pressed.connect(_next)
	row.add_child(next)
	var close := Button.new()
	close.text = "Hide tips"
	close.pressed.connect(func() -> void: _skip = true)
	row.add_child(close)


func update_lesson(state: CampaignState) -> void:
	visible = state != null and state.day == 1 and not _skip
	if not visible:
		return
	if state.phase == CampaignState.Phase.NIGHT:
		_step = 3
	elif state.phase == CampaignState.Phase.ASSAULT:
		_step = maxi(1, _step)
	_text.text = tr(LESSONS[_step])


func _next() -> void:
	if _step == LESSONS.size() - 1:
		_skip = true
	else:
		_step += 1
