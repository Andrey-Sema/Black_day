class_name BattleLight
extends RefCounted
## Incident light for objects on the battlefield. Alpha controls the strength of cast shadows.
## The colour of night, rain, fog and snow comes from BattleAtmosphere, which grades the ground
## and everything standing on it together; tinting objects here as well darkened soldiers and
## towers twice against the ground. So the weather only softens shadows.

const SHADOW_INK := Color(0.12, 0.16, 0.12)
const WEATHER: Dictionary[String, float] = {
	"night": 0.64,
	"rain": 0.57,
	"fog": 0.47,
	"winter": 0.82,
}


static func at(front: Battlefront) -> Color:
	var strength: float = 1.0 if front == null else WEATHER.get(front.weather, 1.0)
	return Color(1, 1, 1, strength)
