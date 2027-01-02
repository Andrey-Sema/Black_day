class_name StrategicMapStory
extends Node
## Mount the authored dialogue and public decision journal on the actual map.
## Only StrategicCampaign can commit a choice.

var _screen: StrategicMapScreen
var _talk: StrategicTalk
var _journal := preload("res://src/ui/strategic_story_journal.gd").new()
var _owner: StrategicCampaign
var _arrival := StrategicArrivalReport.new()
var _book: StoryEventChapter
var _was_at_goal := false
var _arrived_here := false
var _arrival_shown := false


static func mount(screen: StrategicMapScreen) -> void:
	var binding := StrategicMapStory.new()
	binding.name = "StrategicMapStory"
	binding._screen = screen
	binding._talk = StrategicTalk.new()
	binding._talk.name = "StrategicTalk"
	screen.add_child(binding)
	var host := screen.dialogue_host()
	host.add_child(binding._journal)
	binding._journal.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	host.add_child(binding._arrival)
	binding._arrival.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	host.add_child(binding._talk)
	binding._talk.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	screen.campaign_changed.connect(binding._changed)
	screen.story_journal_requested.connect(binding._open_journal)
	screen._margin.arrival.pressed.connect(binding._open_arrival)
	binding._arrival.dismissed.connect(binding._arrival_closed)
	screen.dialogue_back_requested.connect(binding._back_requested)
	binding._journal.closed.connect(binding._journal_closed)
	binding._talk.choice_committed.connect(screen.refresh_from_campaign)
	binding._talk.exit_requested.connect(binding._exit_after_refusal)


func _changed(campaign: StrategicCampaign) -> void:
	var goal := campaign != null and campaign.at_goal()
	if _owner != campaign:
		_owner = campaign
		_talk.reset()
		_journal.hide()
		_arrival.hide()
		_arrived_here = false
		_arrival_shown = false
	elif goal and not _was_at_goal:
		_arrived_here = true
	_was_at_goal = goal
	if campaign == null:
		_screen._margin.arrival.hide()
		return
	var offers := campaign.story_offers()
	var blocked := _talk.present(offers, campaign.choose_story, campaign.story_words(), campaign)
	if blocked:
		_journal.hide()
		_arrival.hide()
	if goal and _book == null:
		_book = StoryEventChapter.load_default()
	var ready := not blocked and goal and StrategicArrivalReport.eligible(campaign, _book)
	_screen._margin.arrival.visible = ready
	if not ready:
		_arrival.hide()
	_screen.set_dialogue_blocked(blocked or _journal.visible or _arrival.visible)
	# Only a transition observed by this map owner counts as live arrival.
	# A historical completed save gets the explicit action, not a forced modal.
	if ready and _arrived_here and not _arrival_shown:
		_open_arrival()


func _open_arrival() -> void:
	if (
		not _screen._margin.arrival.visible
		or not _screen._paused
		or _screen._elapsed >= 1.0
		or not _screen._can_journal()
		or _talk.visible
		or _journal.visible
		or _arrival.visible
	):
		return
	if _arrival.show_record(_screen.campaign, _book):
		_arrival_shown = true
		_screen.set_dialogue_blocked(true)


func _arrival_closed(destination: String) -> void:
	_changed(_screen.campaign)
	if _screen._dialogue_blocked:
		return
	if destination == "menu":
		_screen.close()
	elif (
		destination == "base"
		and _screen._retinue.base_button.visible
		and not _screen._retinue.base_button.disabled
	):
		_screen._retinue.base_button.pressed.emit()


func _open_journal() -> void:
	if not _screen._can_journal() or _talk.visible or _journal.visible or _arrival.visible:
		return
	if _journal.show_record(_screen.campaign):
		_screen.set_dialogue_blocked(true)


func _back_requested() -> void:
	if _arrival.visible:
		_arrival._dismiss()
	elif _journal.visible:
		_journal._dismiss()
	else:
		_talk.back_preview()


func _exit_after_refusal() -> void:
	# The blocking scene already paused at its committed boundary. Returning to
	# the main menu is not a story decision or a write of the stale owner.
	_owner = null
	_screen.set_dialogue_blocked(false)
	_screen.close()


func _journal_closed() -> void:
	_changed(_screen.campaign)
