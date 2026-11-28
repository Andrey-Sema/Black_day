class_name TalkRules
extends RefCounted
## Battle chatter (0.15.0): the "talk" section of rules.json, read by RulesCatalog. Lines and
## conversations live in data/talk.json (TalkCatalog); the simulation side is BattleTalk.

## A squad starts (or joins) talking at most once per [member cooldown_ticks].
var cooldown_ticks: int
## Lines spoken in the whole battle per second at most (a token bucket: a big battle does not
## turn into a choir), and the size of the bucket.
var lines_per_second: float
var burst: int
## Reach of a line's effect, and how close another squad must stand to answer.
var effect_range: float
var reply_range: float
## Time between the lines of a conversation.
var step_ticks: int
## Speakers of rank [member rank_threshold] or higher (veterans, heroes, captains) reach
## [member rank_factor] times further and their words weigh that much more, once.
var rank_threshold: int
var rank_factor: float
## Effects: heart (temporary resolve) a cheer gives allies, shock an officer takes off his
## allies, shock a frightened line spreads to allies, shock a taunt puts on enemies (times
## [member enemy_factor]: words reach the enemy weaker than friends).
var cheer_heart: int
var steady_shock: int
var fear_shock: int
var taunt_shock: int
var enemy_factor: float
## Heart is capped, fades by [member heart_decay] each morale check, and repeated words reach a
## squad weaker: each effect within [member heat_ticks] of the last one divides the next by one
## more. At most [member max_recipients] squads hear one line.
var heart_cap: int
var heart_decay: int
var heat_ticks: int
var max_recipients: int
## Per mille of lines in a joking tone, and of lines that wink at the player (meta); the rest
## are serious.
var humor_permille: int
var meta_permille: int
## A squad with nothing to do this long says so; quiet periods are checked this often.
var idle_ticks: int
var sweep_ticks: int
## Self-awareness: chance per strange moment that a squad's awareness grows a stage, how many
## squads of a battle may fully awaken, and the reaction shares at the last stage (percent;
## the rest is neutral).
var aware_permille: int
var aware_max: int
var aware_positive: int
var aware_negative: int
## Orders to the same squad within [member order_window_ticks] that count as dithering.
var order_spam: int
var order_window_ticks: int
