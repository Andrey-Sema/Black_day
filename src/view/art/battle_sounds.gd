class_name BattleSounds
extends RefCounted
## What the battle sounds like (view only): the banks of takes, how loud each one
## is, who hears what, and how spatial players are prepared. Single soldiers are heard only
## where the camera is zoomed in; from
## afar the fighting is a distant din. BattleFeedback plays them.

## Battle sounds: real recordings cut by tools/audio/record_sfx.py. A bank holds
## takes of one sound: the voices take them in turn, so a volley does not repeat one take.
const MUSKET: Array[AudioStream] = [
	preload("res://assets/audio/musket_1.ogg"),
	preload("res://assets/audio/musket_2.ogg"),
	preload("res://assets/audio/musket_3.ogg"),
	preload("res://assets/audio/musket_4.ogg"),
]
const BOW: Array[AudioStream] = [
	preload("res://assets/audio/bow_1.ogg"),
	preload("res://assets/audio/bow_2.ogg"),
	preload("res://assets/audio/bow_3.ogg"),
	preload("res://assets/audio/bow_4.ogg"),
]
const ARROW_HIT: Array[AudioStream] = [
	preload("res://assets/audio/arrow_hit_1.ogg"),
	preload("res://assets/audio/arrow_hit_2.ogg"),
	preload("res://assets/audio/arrow_hit_3.ogg"),
	preload("res://assets/audio/arrow_hit_4.ogg"),
]
const CLASH: Array[AudioStream] = [
	preload("res://assets/audio/clash_1.ogg"),
	preload("res://assets/audio/clash_2.ogg"),
	preload("res://assets/audio/clash_3.ogg"),
	preload("res://assets/audio/clash_4.ogg"),
	preload("res://assets/audio/clash_5.ogg"),
	preload("res://assets/audio/clash_6.ogg"),
	preload("res://assets/audio/clash_7.ogg"),
	preload("res://assets/audio/clash_8.ogg"),
	preload("res://assets/audio/clash_9.ogg"),
	preload("res://assets/audio/clash_10.ogg"),
	preload("res://assets/audio/clash_11.ogg"),
	preload("res://assets/audio/clash_12.ogg"),
]
const HEAVY_HIT: Array[AudioStream] = [
	preload("res://assets/audio/heavy_hit_1.ogg"),
	preload("res://assets/audio/heavy_hit_2.ogg"),
	preload("res://assets/audio/heavy_hit_3.ogg"),
	preload("res://assets/audio/heavy_hit_4.ogg"),
	preload("res://assets/audio/heavy_hit_5.ogg"),
]
const SPLINTER: Array[AudioStream] = [
	preload("res://assets/audio/splinter_1.ogg"),
	preload("res://assets/audio/splinter_2.ogg"),
	preload("res://assets/audio/splinter_3.ogg"),
	preload("res://assets/audio/splinter_4.ogg"),
]
const DEATH: Array[AudioStream] = [
	preload("res://assets/audio/death_1.ogg"),
	preload("res://assets/audio/death_2.ogg"),
	preload("res://assets/audio/death_3.ogg"),
	preload("res://assets/audio/death_4.ogg"),
	preload("res://assets/audio/death_5.ogg"),
	preload("res://assets/audio/death_6.ogg"),
	preload("res://assets/audio/death_7.ogg"),
	preload("res://assets/audio/death_8.ogg"),
]
const CANNON: Array[AudioStream] = [
	preload("res://assets/audio/cannon_1.ogg"),
	preload("res://assets/audio/cannon_2.ogg"),
	preload("res://assets/audio/cannon_3.ogg"),
]
const CATAPULT: Array[AudioStream] = [
	preload("res://assets/audio/catapult_1.ogg"),
	preload("res://assets/audio/catapult_2.ogg"),
	preload("res://assets/audio/catapult_3.ogg"),
]
const IMPACT: Array[AudioStream] = [
	preload("res://assets/audio/impact_1.ogg"),
	preload("res://assets/audio/impact_2.ogg"),
	preload("res://assets/audio/impact_3.ogg"),
	preload("res://assets/audio/impact_4.ogg"),
]
const DRAGON_FIRE: Array[AudioStream] = [
	preload("res://assets/audio/dragon_fire_1.ogg"),
	preload("res://assets/audio/dragon_fire_2.ogg"),
]
const ALARM: Array[AudioStream] = [preload("res://assets/audio/alarm.ogg")]
## Loudness of each bank (dB), set against the others by ear.
const LOUDNESS: Dictionary[String, float] = {
	"musket": -4.0,
	"bow": -10.0,
	"arrow_hit": -9.0,
	"clash": -5.0,
	"heavy_hit": -4.0,
	"splinter": -5.0,
	"death": -8.0,
	"cannon": -3.0,
	"catapult": -5.0,
	"impact": -5.0,
	"dragon_fire": -4.0,
	"alarm": -6.0,
}
## Sounds of single soldiers: heard only from what the camera is zoomed in on. From afar the
## fighting is a distant din (DIN) instead of a rattle of every blow on the field. "voice" is
## the mumbled chatter (Babble): it has no bank, its voices are synthesized.
const LOCAL_SOUNDS: Array[String] = [
	"musket", "bow", "arrow_hit", "clash", "heavy_hit", "splinter", "death", "voice"
]
## Zoom where single soldiers start to be heard, and where they are heard in full.
const NEAR_FROM: float = 1.15
const NEAR_FULL: float = 1.9
## Loud sounds (engines, blasts, the alarm) at the widest zoom: this share of their loudness.
const FAR_SHARE: float = 0.35
## The fighting heard from afar: rises with blows and deaths, fades as the camera zooms in.
const DIN := preload("res://assets/audio/battle_din.ogg")
const DIN_DB: float = -10.0


## How near the camera is to the soldiers (0 at the battle view, 1 zoomed in on a squad).
static func nearness(zoom: float) -> float:
	return smoothstep(NEAR_FROM, NEAR_FULL, zoom)


## The share of its loudness [param sound] is played with at [param zoom] (0: not heard).
static func level(sound: String, zoom: float) -> float:
	if sound in LOCAL_SOUNDS:
		return nearness(zoom)
	return lerpf(FAR_SHARE, 1.0, smoothstep(BattleCamera.MIN_ZOOM, 1.0, zoom))


## Single soldiers are heard only on the screen, zoomed in; loud sounds a little past its
## edges (a cannon behind the hill is still heard).
static func heard(sound: String, point: Vector2, shown: Rect2, zoom: float) -> bool:
	if level(sound, zoom) <= 0.0:
		return false
	if sound in LOCAL_SOUNDS:
		return shown.has_point(point)
	return shown.grow(maxf(shown.size.x, shown.size.y) * 0.5).has_point(point)


## The bank a blow sounds with: an arrow striking, steel on steel, a heavy crash for a
## critical hit or a charge, pike shafts splintering when a charge breaks on them.
static func sound_of_blow(event: SimEvent) -> String:
	if event.type == SimEvent.Type.BRACED:
		return "splinter"
	if event.type == SimEvent.Type.CHARGE or event.critical:
		return "heavy_hit"
	return "arrow_hit" if event.ranged else "clash"


## The bank of [param sound] (a key of LOUDNESS).
static func bank(sound: String) -> Array[AudioStream]:
	match sound:
		"musket":
			return MUSKET
		"bow":
			return BOW
		"arrow_hit":
			return ARROW_HIT
		"clash":
			return CLASH
		"heavy_hit":
			return HEAVY_HIT
		"splinter":
			return SPLINTER
		"death":
			return DEATH
		"cannon":
			return CANNON
		"catapult":
			return CATAPULT
		"impact":
			return IMPACT
		"dragon_fire":
			return DRAGON_FIRE
	return ALARM


static func sound_of_launch(shot: SiegeShot) -> String:
	if shot.bounces:
		return "cannon"
	if shot.lob:
		return "catapult"
	return "bow"


## The distant din (dB): loud when the fighting is fierce and the camera far, nearly gone
## zoomed in on a squad, where single blows are heard instead.
static func din_volume(heat: float, zoom: float) -> float:
	var share := heat * (1.0 - 0.8 * nearness(zoom))
	return DIN_DB + linear_to_db(maxf(share, 0.0001))


## The caption for a sound heard by the player (empty for an unremarkable blow).
static func caption(sound: String) -> String:
	match sound:
		"alarm":
			return "Alarm: ram at the gate"
		"impact":
			return "Artillery impact"
		"musket":
			return "Gunfire"
		"death":
			return "A soldier falls"
		"dragon_fire":
			return "Dragon fire"
	return ""


## Prepare and play the next take in a spatial bank. The caller owns the voices and decides
## whether the battle is exposed; this method does not change the music or global audio buses.
static func play_take(
	voice: AudioStreamPlayer2D, sound: String, point: Vector2, accent: bool, zoom: float, turn: int
) -> void:
	var takes := bank(sound)
	voice.stop()
	voice.stream = takes[turn % takes.size()]
	voice.position = point
	voice.pitch_scale = 0.92 + float(turn % 5) * 0.044
	voice.volume_db = LOUDNESS[sound] + linear_to_db(level(sound, zoom))
	# Fades towards the screen's edge: half its width is about the distance heard.
	voice.max_distance = maxf(400.0, 900.0 / maxf(zoom, 0.1))
	if sound == "alarm":  # a warning: heard wherever the camera is
		voice.max_distance = 100000.0
	if accent:
		voice.pitch_scale *= 1.15
		voice.volume_db += 3.0
	voice.play()


## Restore a released loop the first frame on which the battle owns the soundscape again.
static func keep_loop(player: AudioStreamPlayer, stream: AudioStream) -> void:
	if player.stream == null:
		player.stream = stream
	if not player.playing:
		player.play()
