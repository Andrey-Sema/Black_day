class_name PrologueOffer
extends VBoxContainer
## The story map's words about the scenes before the campaign (StoryCatalog.prologue): the way
## back to them from the map, and Bruno's exercise, which can be refused, though he asks twice.

signal music_cue(id: StringName)
signal declined
signal chosen(id: String)

const INSISTS: String = (
	"My lord, I insist. One hour of play today may save a hundred lives tomorrow."
	+ " But the word is yours."
)

var insisted: bool = false
var decline := Button.new()
var back := Button.new()
var _before: String = ""
var _drill: bool = false


func _init() -> void:
	add_theme_constant_override("separation", 8)
	decline.pressed.connect(_refused)
	back.pressed.connect(func() -> void: chosen.emit(_before))
	add_child(decline)
	add_child(back)


## The first refusal only makes Bruno insist.
func _refused() -> void:
	if insisted or not _drill:
		insisted = false
		declined.emit()
	else:
		insisted = true
		music_cue.emit(&"oops")
		chosen.emit(_before)


## Shows what [param selected] allows; true when the player may refuse it.
func offer(catalog: StoryCatalog, profile: StoryProfile, selected: String, active: String) -> bool:
	_before = profile.prologue_scene(catalog) if active.is_empty() else ""
	var here := not _before.is_empty() and _before == selected
	back.visible = not _before.is_empty() and not here
	if back.visible:
		var name := UiText.mission(_before, str(catalog.nodes[_before]["name"]))
		back.text = tr("Before the campaign: %s") % name
	decline.visible = here and catalog.refusable(selected)
	_drill = here and DataConvert.to_bool(catalog.nodes[selected].get("drill"))
	insisted = insisted and _drill
	decline.text = tr("Send the captain instead")
	if _drill:
		decline.text = tr("Refuse all the same") if insisted else tr("Refuse the exercise")
	return decline.visible
