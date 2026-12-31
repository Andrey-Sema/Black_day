class_name StrategicMapStory
extends Node
## Mount the authored dialogue on the actual experimental menu screen, not in the
## isolated map preview/harness. Choices always go through StrategicCampaign.

var _screen: StrategicMapScreen
var _talk: StrategicTalk


static func mount(screen: StrategicMapScreen) -> void:
	var binding := StrategicMapStory.new()
	binding._screen = screen
	binding._talk = StrategicTalk.new()
	binding._talk.name = "StrategicTalk"
	screen.add_child(binding)
	screen.dialogue_host().add_child(binding._talk)
	binding._talk.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	screen.campaign_changed.connect(binding._changed)
	binding._talk.choice_committed.connect(screen.refresh_from_campaign)


func _changed(campaign: StrategicCampaign) -> void:
	var blocked := _talk.present(
		campaign.story_offers(), campaign.choose_story, campaign.story_words()
	)
	_screen.set_dialogue_blocked(blocked)
