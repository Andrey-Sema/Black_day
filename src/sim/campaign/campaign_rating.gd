class_name CampaignRating
extends RefCounted
## Victory premium in gold, independent of loot, doctrines and other multipliers.

const GOLD: Array[int] = [175, 250, 350]


static func gold(grade: int) -> int:
	return GOLD[grade]
