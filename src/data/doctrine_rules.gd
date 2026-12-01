class_name DoctrineRules
extends RefCounted
## The economy of mana crystals and doctrines (0.18.0, Doctrine, data/doctrine.json). The
## "doctrine" section of rules.json, read by RulesCatalog.

## Crystals each rank costs (rank 1..10 of any branch).
var rank_cost: Array[int] = []
## Crystals a new campaign (or the story's first scene) opens with; the most a keep holds.
var start_crystals: int
var crystal_cap: int
## Crystals for a battle won, by rating (normal, good, excellent); more when the scene had a
## boss; the story's "mana" reward between scenes.
var victory_crystals: Array[int] = []
var boss_crystals: int
var relic_crystals: int
## Crystals for every enemy mage and flyer killed, at most kill_crystal_cap a battle.
var mage_crystals: int
var flyer_crystals: int
var kill_crystal_cap: int
## The market sells market_pack crystals for market_price gold, market_daily times a day by
## the market's rank (1, 2); the second rank sells market_rank_percent cheaper. A guild brings
## guild_crystals every morning. Crystals are never sold anywhere else.
var market_pack: int
var market_price: int
var market_rank_percent: int
var market_daily: Array[int] = []
var guild_crystals: int
