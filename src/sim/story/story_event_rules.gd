class_name StoryEventRules
extends RefCounted
## Resolves authored choices at the strategic boundary, never in a battle tick.
## The owner supplies the current actor/trigger/day and publishes an accepted candidate;
## the prior StoryCampaignState is left untouched, including when an effect fails.

enum Status { ACCEPTED, INVALID_CONTEXT, EVENT_UNAVAILABLE, CHOICE_UNAVAILABLE, EFFECT_REJECTED }


class Context:
	var trigger: String
	var actor: String
	var day: int

	func _init(p_trigger: String, p_actor: String, p_day: int) -> void:
		trigger = p_trigger
		actor = p_actor
		day = p_day


class Resolution:
	var status: Status
	var candidate: StoryCampaignState

	func _init(p_status: Status, p_candidate: StoryCampaignState = null) -> void:
		status = p_status
		candidate = p_candidate


class Offer:
	var id: String
	var category: StoryEventCatalog.Category
	var priority: int
	var choices: PackedStringArray
	var title_key: String
	var body_key: String
	var choice_labels: Dictionary[String, String] = {}
	## Presentation metadata only. Never resolves, forces, or consumes another event.
	var requires_attention: bool

	func _init(entry: StoryEventCatalog.Event, options: PackedStringArray) -> void:
		id = entry.id
		category = entry.category
		priority = entry.priority
		choices = options
		requires_attention = category == StoryEventCatalog.Category.MANDATORY
		title_key = entry.title_key
		body_key = entry.body_key
		if not title_key.is_empty():
			for option in options:
				choice_labels[option] = entry.choices[option].label_key


static func offers(
	catalog: StoryEventCatalog, state: StoryCampaignState, context: Context
) -> Array[Offer]:
	var result: Array[Offer] = []
	if not _valid_context(catalog, state, context):
		return result
	for id in catalog.events_for(context.trigger):
		var entry := catalog.event(id)
		if not _eligible(entry, state, context):
			continue
		var options := _matching_choices(entry, state, context.actor)
		if not options.is_empty():
			result.append(Offer.new(entry, options))
	return result


static func available(
	catalog: StoryEventCatalog, state: StoryCampaignState, context: Context
) -> PackedStringArray:
	var result: PackedStringArray = []
	for offer in offers(catalog, state, context):
		result.append(offer.id)
	return result


static func choices(
	catalog: StoryEventCatalog, state: StoryCampaignState, context: Context, event_id: String
) -> PackedStringArray:
	if not _valid_context(catalog, state, context):
		return []
	var entry := catalog.event(event_id)
	if not _eligible(entry, state, context):
		return []
	return _matching_choices(entry, state, context.actor)


static func _matching_choices(
	entry: StoryEventCatalog.Event, state: StoryCampaignState, actor: String
) -> PackedStringArray:
	var result: PackedStringArray = []
	for id in entry.choices:
		if _matches(entry.choices[id].requires, state, actor):
			result.append(id)
	return result


static func resolve(
	catalog: StoryEventCatalog,
	state: StoryCampaignState,
	context: Context,
	event_id: String,
	choice_id: String
) -> Resolution:
	if not _valid_context(catalog, state, context):
		return Resolution.new(Status.INVALID_CONTEXT)
	var entry := catalog.event(event_id)
	if not _eligible(entry, state, context):
		return Resolution.new(Status.EVENT_UNAVAILABLE)
	var choice: StoryEventCatalog.Choice = entry.choices.get(choice_id)
	if choice == null or not _matches(choice.requires, state, context.actor):
		return Resolution.new(Status.CHOICE_UNAVAILABLE)
	var candidate := StoryCampaignState.read(state.to_dict())
	if candidate == null:
		return Resolution.new(Status.EFFECT_REJECTED)
	for effect in choice.effects:
		if not _apply(candidate, effect, context.day, entry.id):
			return Resolution.new(Status.EFFECT_REJECTED)
	if not candidate.record_choice(event_id, choice_id):
		return Resolution.new(Status.EFFECT_REJECTED)
	return Resolution.new(Status.ACCEPTED, candidate)


static func _valid_context(
	catalog: StoryEventCatalog, state: StoryCampaignState, context: Context
) -> bool:
	return (
		catalog != null
		and catalog.errors.is_empty()
		and state != null
		and context != null
		and context.day >= 0
		and context.day <= StoryCampaignState.MAX_DAY
		and StoryCatalog.valid_id(context.actor)
		and StoryCatalog.valid_id(context.trigger)
	)


static func _eligible(
	entry: StoryEventCatalog.Event, state: StoryCampaignState, context: Context
) -> bool:
	return (
		entry != null
		and entry.trigger == context.trigger
		and entry.actor == context.actor
		and entry.from_day <= context.day
		and entry.through_day >= context.day
		and state.choice_for(entry.id).is_empty()
		and _matches(entry.requires, state, context.actor)
	)


static func _matches(
	requires: Array[StoryEventCatalog.Condition], state: StoryCampaignState, actor: String
) -> bool:
	for term in requires:
		match term.kind:
			StoryEventCatalog.Predicate.FACT:
				if not state.has_fact(term.fact) or state.fact(term.fact) != term.value:
					return false
			StoryEventCatalog.Predicate.KNOWS:
				if not state.knows(actor, term.fact):
					return false
			StoryEventCatalog.Predicate.RELATION:
				if state.relation(actor, term.target) != term.relation:
					return false
			StoryEventCatalog.Predicate.REMEMBERS:
				if not state.remembers(actor, term.memory):
					return false
	return true


static func _apply(
	candidate: StoryCampaignState, effect: StoryEventCatalog.Effect, day: int, event_id: String
) -> bool:
	match effect.kind:
		StoryEventCatalog.Mutation.SET_FACT:
			return candidate.set_fact(effect.fact, effect.value)
		StoryEventCatalog.Mutation.OBSERVE:
			return candidate.observe(
				effect.actor, effect.fact, effect.source, effect.grade, day, effect.value
			)
		StoryEventCatalog.Mutation.SET_RELATION:
			return candidate.set_relation(effect.actor, effect.target, effect.relation)
		StoryEventCatalog.Mutation.REMEMBER:
			return candidate.remember(
				effect.actor,
				effect.memory,
				event_id,
				effect.source,
				day,
				effect.memory_tag,
				effect.memory_context
			)
	return false
