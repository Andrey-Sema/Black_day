class_name TownRules
extends RefCounted
## The townsfolk's daily life (0.17.0): the "town" section of rules.json. Townsfolk pay a small
## tax every morning and eat; the market buys their food and the garrison's, and without it the
## houses empty and the soldiers go hungry. The market's second rank opens a stall of rare
## goods; the cathedral steadies the garrison; the armory forges weapon kits that make hiring
## cheaper; the mercenary camp sells dear soldiers past the tier requirements.
## See src/sim/campaign/town_life.gd (between battles) and town_drill.gd (in battle).

## Every townsman pays tax_low or tax_high gold each morning (even odds); a working sanctuary
## adds a chance to pay tax_top gold instead.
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
## Sanctuaries improve resolve, ward against the undead, tax and betrayal. The strongest
## working building supplies all four percentages; chapel and cathedral never stack.
var chapel_morale_percent: int
var chapel_undead_ward_percent: int
var chapel_top_tax_percent: int
var chapel_traitor_percent: int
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
