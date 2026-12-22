class_name CampaignRating
extends RefCounted
## Victory premium in gold, independent of loot, doctrines and other multipliers.

const GOLD: Array[int] = [440, 625, 875]


static func gold(grade: int) -> int:
	return GOLD[grade]
