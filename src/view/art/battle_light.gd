class_name BattleLight
extends RefCounted
## Incident light for objects on the battlefield. Alpha controls the strength of cast shadows.

const SHADOW_INK := Color(0.12, 0.16, 0.12)
const WEATHER: Dictionary[String, Color] = {
	"night": Color(0.64, 0.73, 0.90, 0.64),
	"rain": Color(0.83, 0.89, 0.96, 0.57),
	"fog": Color(0.92, 0.96, 0.92, 0.47),
	"winter": Color(0.94, 0.99, 1.0, 0.82),
}


static func at(front: Battlefront) -> Color:
	return Color.WHITE if front == null else WEATHER.get(front.weather, Color.WHITE)
