class_name TownRules
extends RefCounted
## The townsfolk's daily life (0.17.0): the "town" section of rules.json. Townsfolk pay a small
## tax every morning and eat; the market buys their food and the garrison's, and without it the
## houses empty and the soldiers go hungry. The market's second rank opens a stall of rare
## goods; the cathedral steadies the garrison; the armory forges weapon kits that make hiring
## cheaper; the mercenary camp sells dear soldiers past the tier requirements.
## See src/sim/campaign/town_life.gd (between battles) and town_drill.gd (in battle).

const LIMITS: Dictionary[String, Vector2] = {
	"town.tax_low": Vector2(0, 50),
	"town.tax_high": Vector2(0, 50),
	"town.tax_top": Vector2(0, 50),
	"town.food_tenths": Vector2(0, 50),
	"town.market_growth_percent": Vector2(0, 500),
	"town.hungry_loss_min": Vector2(0, 30),
	"town.hungry_loss_max": Vector2(0, 30),
	"town.hunger_percent": Vector2(0, 60),
	"town.market_upgrade_cost": Vector2(0, 5000),
	"town.stall_offers": Vector2(0, 6),
	"town.stall_basic_offers": Vector2(0, 6),
	"town.smithy_crew_cap": Vector2(2, 2),
	"town.smithy_upgrade_cost": Vector2(1, 5000),
	"town.smithy_metal_one": Vector2(0, 100),
	"town.smithy_metal_full": Vector2(0, 100),
	"town.smithy_metal_upgrade": Vector2(0, 100),
	"town.smithy_gold_min": Vector2(0, 100),
	"town.smithy_gold_max": Vector2(0, 100),
	"town.smithy_gold_upgrade_min": Vector2(0, 100),
	"town.smithy_gold_upgrade_max": Vector2(0, 100),
	"town.metal_cap": Vector2(3, 999),
	"town.metal_price": Vector2(1, 10000),
	"town.metal_shipment": Vector2(1, 100),
	"town.armor_kit_metal": Vector2(1, 100),
	"town.tower_metal": Vector2(1, 100),
	"town.stall_powder_price": Vector2(1, 10000),
	"town.stall_powder_shipment": Vector2(1, 1000),
	"town.voucher_min_percent": Vector2(1, 90),
	"town.voucher_max_percent": Vector2(1, 90),
	"town.voucher_price_percent": Vector2(1, 100),
	"town.book_price": Vector2(1, 5000),
	"town.book_percent": Vector2(0, 100),
	"town.book_ward_percent": Vector2(0, 90),
	"town.cathedral_morale_percent": Vector2(0, 100),
	"town.cathedral_undead_ward_percent": Vector2(0, 90),
	"town.cathedral_top_tax_percent": Vector2(0, 100),
	"town.cathedral_traitor_percent": Vector2(0, 100),
	"town.armory_daily_kits": Vector2(0, 30),
	"town.armory_kit_cap": Vector2(0, 30),
	"town.armory_kit_percent": Vector2(0, 90),
	"town.mercenary_daily_hires": Vector2(0, 10),
	"town.mercenary_flee_percent": Vector2(1, 100),
}

## Every townsman pays tax_low or tax_high gold each morning (even odds), with a cathedral
## tax_top gold with [member cathedral_top_tax_percent] percent chance.
var tax_low: int
var tax_high: int
var tax_top: int
## Food: [member food_tenths] tenths of a gold a day for every townsman and every soldier,
## bought at the market each morning.
var food_tenths: int
## With a working market the houses' daily growth (settlement.house_daily_reserve) is this
## many percent faster; without one they lose hungry_loss_min..hungry_loss_max townsfolk a day.
var market_growth_percent: int
var hungry_loss_min: int
var hungry_loss_max: int
## A garrison that went a morning without food (no market, or no gold for it) fights that day
## with this many percent less damage, health and resolve.
var hunger_percent: int
## The market's second rank (its stall) costs this much.
var market_upgrade_cost: int
## The stall: offers a day, each bought once. Powder: a shipment of
## [member stall_powder_shipment] for [member stall_powder_price]. Mason's voucher: one
## building voucher_min..voucher_max percent cheaper once, for voucher_price_percent percent of
## what it saves. Book of the art of war: a branch's squads get book_percent percent more of
## two of their qualities and shrug off book_ward_percent percent of every blow to their resolve.
var stall_offers: int
var stall_basic_offers: int
var smithy_crew_cap: int
var smithy_upgrade_cost: int
var smithy_metal_one: int
var smithy_metal_full: int
var smithy_metal_upgrade: int
var smithy_gold_min: int
var smithy_gold_max: int
var smithy_gold_upgrade_min: int
var smithy_gold_upgrade_max: int
var metal_cap: int
var metal_price: int
var metal_shipment: int
var armor_kit_metal: int
var tower_metal: int
var stall_powder_price: int
var stall_powder_shipment: int
var voucher_min_percent: int
var voucher_max_percent: int
var voucher_price_percent: int
var book_price: int
var book_percent: int
var book_ward_percent: int
## Cathedral: the garrison's resolve + this many percent of its morale, blows and dread of the
## undead this many percent weaker, and the fallen weigh this many percent less on the
## traitors' chance.
var cathedral_morale_percent: int
var cathedral_undead_ward_percent: int
var cathedral_top_tax_percent: int
var cathedral_traitor_percent: int
## Armory: forges [member armory_daily_kits] weapon kits every morning (as many when built),
## stores [member armory_kit_cap]; every regular squad hired takes a kit and costs
## [member armory_kit_percent] percent less.
var armory_daily_kits: int
var armory_kit_cap: int
var armory_kit_percent: int
## Mercenary camp: squads tagged "mercenary" a day; a mercenary squad that lost more than
## [member mercenary_flee_percent] percent of its men leaves the field for good.
var mercenary_daily_hires: int
var mercenary_flee_percent: int
