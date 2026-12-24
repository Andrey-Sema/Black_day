class_name SiegeProfile
extends RefCounted
## Read-only statistics shared by a siege device, defensive emplacement or trap.

var id: StringName
var title: String
var mode: StringName
var hp: int
var speed: float
var reach: float
var damage: int
var period: int
var cover: float = 1.0
var wood: bool
var splash: float
var flight: int
## Campaign gold price of a tower or trap (0 for engines).
var cost: int
## Towers: share of a soldier's armour the shot ignores (1.0: armour does not matter).
var pierce: float = 1.0
## Towers: damage multiplier against soldiers carrying a tag, the strongest one applies
## (like units' bonus_vs), e.g. {&"undead": 1.5}.
var bonus_vs: Dictionary[StringName, float] = {}
## Towers: shock a hit adds to the victim's squad (gunfire breaks nerves), 0 for most.
var shock: int = 0
## Towers: whether the player may build it into a castle wall; the rest stand on the ground.
var in_wall: bool = false
## Engines: damage of a shot that hits a tower (machines' "tower_damage", else damage).
var tower_damage: int = 0
## Towers: width of the field of fire in degrees (0.21.0, a playtest: ballista, catapult and
## cannon towers covered the whole field around them). 0 shoots all round; a sector tower hits
## only what lies within arc / 2 of where it points (SiegeTower.aim), the rest is blind.
var arc: float = 0.0
## Cosine of half the arc: a target is in the sector when the cosine of its angle off the aim
## is at least this.
var arc_cos: float = -1.0
