class_name OrderRules
extends RefCounted
## The holy orders (0.26.0): the "orders" section of rules.json, read by RulesCatalog.
## Units tagged "order" (Sword of Faith, Bolts of Badh-Rodakh, the Patriarch) are a secret:
## while [member open] is 0 they are hidden everywhere, even from the locked hires. Tagged
## "steadfast", they never break and the undead do not frighten them (HolyOrders).

## 1: the orders can be hired like any squad of their tier; 0: hidden from the player.
var open: int
## Most squads of each order (unit id) the player may have on the field at once.
var field_caps: Dictionary[String, int] = {}
## Most order squads of all kinds on the field at once.
var field_total: int
## Each order's blessing (unit id): allied squads within aura_range px of its squad gain
## aura_percent of their steady resolve. Blessings of several order squads add up.
var aura_range: Dictionary[String, int] = {}
var aura_percent: Dictionary[String, int] = {}
## The Patriarch: soldiers he heals in one action (each by magic.heal_amount), the fireballs
## of one attack and the wait between two healing actions.
var patriarch_heal_targets: int
var patriarch_volley: int
var patriarch_heal_interval_ticks: int
## Percent of ordinary fire splash (including warded splash); not the direct hit.
var patriarch_splash_percent: int
## Frozen base stats for recordings without the Patriarch rebalance marker.
var legacy_patriarch_max_hp: int
var legacy_patriarch_damage: int
var legacy_patriarch_melee_damage: int
var legacy_patriarch_cost_gold: int
