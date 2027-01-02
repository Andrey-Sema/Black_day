class_name StrategicMapStory
extends Node
## Mount the authored dialogue and public decision journal on the actual map.
## Only StrategicCampaign can commit a choice.

var _screen: StrategicMapScreen
var _talk: StrategicTalk
var _journal := preload("res://src/ui/strategic_story_journal.gd").new()
var _owner: StrategicCampaign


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
	host.add_child(binding._talk)
	binding._talk.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	screen.campaign_changed.connect(binding._changed)
	screen.story_journal_requested.connect(binding._open_journal)
	screen.dialogue_back_requested.connect(binding._back_requested)
	binding._journal.closed.connect(binding._journal_closed)
	binding._talk.choice_committed.connect(screen.refresh_from_campaign)
	binding._talk.exit_requested.connect(binding._exit_after_refusal)


func _changed(campaign: StrategicCampaign) -> void:
	if _owner != campaign:
		_owner = campaign
		_talk.reset()
		_journal.hide()
	if campaign == null:
		return
	var offers := campaign.story_offers()
	var blocked := _talk.present(offers, campaign.choose_story, campaign.story_words(), campaign)
	if blocked:
		_journal.hide()
	_screen.set_dialogue_blocked(blocked or _journal.visible)


func _open_journal() -> void:
	if not _screen._can_journal() or _talk.visible or _journal.visible:
		return
	if _journal.show_record(_screen.campaign):
		_screen.set_dialogue_blocked(true)


func _back_requested() -> void:
	if _journal.visible:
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
