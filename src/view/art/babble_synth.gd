class_name BabbleSynth
extends RefCounted
## Made-up syllables of one chatter voice (view only, Babble speaks them). A syllable is a
## consonant onset (a click, a hiss or a hum) and a vowel: a buzzing throat (a sawtooth at the
## voice's pitch, with breath, rasp and shaking) through two resonances of the vowel (a, e, i,
## o, u). Each syllable is baked once, on first use, at one of three pitch levels (the
## intonation); an utterance is its syllables laid end to end, so speaking costs no synthesis.

enum Onset { NONE, PLOSIVE, FRICATIVE, NASAL }

const MIX_RATE: int = 22050
const VOWELS: int = 5
const ONSETS: int = 4
const LEVELS: int = 3
## Lengths of a syllable (share of a beat): normal, short (a laugh's "ha"), long ("aah").
const LENGTHS: Array[float] = [1.0, 0.55, 2.2]
## A pause between words in the plan (an utterance code).
const GAP: int = -1
## Vowel resonances (Hz) of a, e, i, o, u for a grown man's throat (VoiceCatalog formant 1).
const F1: Array[float] = [730.0, 530.0, 300.0, 570.0, 330.0]
const F2: Array[float] = [1090.0, 1840.0, 2200.0, 840.0, 870.0]
## Seconds of each onset, and a pause between words (in syllables).
const ONSET_SECONDS: Array[float] = [0.0, 0.022, 0.05, 0.045]
const WORD_GAP: float = 0.45
const PEAK: float = 0.85

var voice: VoiceCatalog.Voice
## Syllables baked so far (for tests and profiling).
var baked: int = 0
var _cache: Dictionary[int, PackedByteArray] = {}
## Syllables to bake a little each frame (warm), so a line never waits on synthesis.
var _wanted: PackedInt32Array = PackedInt32Array()
var _wanted_all: bool = false


func _init(p_voice: VoiceCatalog.Voice) -> void:
	voice = p_voice


## The plan code of a syllable: vowel 0..4 (a e i o u), onset (Onset), level 0 low .. 2 high,
## length (LENGTHS).
static func code(vowel: int, onset: int, level: int, length: int = 0) -> int:
	return vowel + onset * VOWELS + level * VOWELS * ONSETS + length * VOWELS * ONSETS * LEVELS


static func vowel_of(syllable: int) -> int:
	return syllable % VOWELS


static func onset_of(syllable: int) -> int:
	return floori(float(syllable % (VOWELS * ONSETS)) / VOWELS)


static func level_of(syllable: int) -> int:
	return floori(float(syllable % (VOWELS * ONSETS * LEVELS)) / (VOWELS * ONSETS))


static func length_of(syllable: int) -> int:
	return floori(float(syllable) / (VOWELS * ONSETS * LEVELS))


static func with_level(syllable: int, level: int) -> int:
	return code(vowel_of(syllable), onset_of(syllable), level, length_of(syllable))


## Seconds [param plan] lasts in [param p_voice] at pitch scale 1.
static func seconds_of(plan: PackedInt32Array, p_voice: VoiceCatalog.Voice) -> float:
	var beats := 0.0
	for syllable in plan:
		beats += WORD_GAP if syllable == GAP else LENGTHS[length_of(syllable)]
	return beats / p_voice.rate


## The sound of [param plan] (codes and GAPs).
func utterance(plan: PackedInt32Array) -> AudioStreamWAV:
	var data := PackedByteArray()
	var gap := PackedByteArray()
	gap.resize(int(MIX_RATE * WORD_GAP / voice.rate) * 2)
	gap.fill(0)
	for syllable in plan:
		data.append_array(gap if syllable == GAP else bake(syllable))
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = MIX_RATE
	stream.stereo = false
	stream.data = data
	return stream


## Wants every syllable of the voice baked (mid pitch first: most syllables are mid).
func want_all() -> void:
	if _wanted_all:
		return
	_wanted_all = true
	for level: int in [1, 2, 0]:
		for onset in ONSETS:
			for vowel in VOWELS:
				var syllable := code(vowel, onset, level)
				if not _cache.has(syllable):
					_wanted.append(syllable)


## Wants [param syllables] baked (exclamations: few, but heard at once).
func want(syllables: PackedInt32Array) -> void:
	for syllable in syllables:
		if syllable != GAP and not _cache.has(syllable) and syllable not in _wanted:
			_wanted.append(syllable)


## Bakes wanted syllables until [param deadline] (Time.get_ticks_usec); true when all are.
func warm(deadline: int) -> bool:
	while not _wanted.is_empty():
		if Time.get_ticks_usec() >= deadline:
			return false
		var syllable := _wanted[0]  # in the order wanted
		_wanted.remove_at(0)
		bake(syllable)
	return true


func has(syllable: int) -> bool:
	return _cache.has(syllable)


## [param plan] ready to play now: at most [param bake_now] missing syllables are baked, the
## other missing ones stand in for by a baked one like them (same pitch and vowel, else same
## pitch, else any) and are wanted for later.
func ready(plan: PackedInt32Array, bake_now: int) -> PackedInt32Array:
	var result := plan.duplicate()
	for i in result.size():
		var syllable := result[i]
		if syllable == GAP or _cache.has(syllable):
			continue
		if bake_now > 0 or _cache.is_empty():
			bake(syllable)
			bake_now -= 1
			continue
		if syllable not in _wanted:
			_wanted.append(syllable)
		result[i] = _stand_in(syllable)
	return result


func _stand_in(syllable: int) -> int:
	var best := -1
	var best_score := -1
	for known: int in _cache:
		var score := 0
		if length_of(known) == length_of(syllable):
			score += 4
		if level_of(known) == level_of(syllable):
			score += 2
		if vowel_of(known) == vowel_of(syllable):
			score += 1
		if score > best_score:
			best = known
			best_score = score
	return best


## 16-bit samples of one syllable (baked on first use).
func bake(syllable: int) -> PackedByteArray:
	var known: PackedByteArray = _cache.get(syllable, PackedByteArray())
	if not known.is_empty():
		return known
	var samples := _synthesize(
		vowel_of(syllable), onset_of(syllable), level_of(syllable), length_of(syllable)
	)
	var bytes := PackedByteArray()
	bytes.resize(samples.size() * 2)
	for i in samples.size():
		bytes.encode_s16(i * 2, int(samples[i] * 32767.0))
	_cache[syllable] = bytes
	baked += 1
	return bytes


## Samples (-1..1) of a syllable.
func _synthesize(vowel: int, onset: int, level: int, length: int) -> PackedFloat32Array:
	var rate := float(MIX_RATE)
	var total := int(rate / voice.rate * LENGTHS[length])
	var onset_end := mini(int(ONSET_SECONDS[onset] * rate), int(total * 0.4))
	var release_from := onset_end + int((total - onset_end) * 0.6)
	var attack := maxi(1, int(0.012 * rate))
	var span := float(total) / rate  # the pitch sags a little over a syllable
	var f0 := voice.pitch * (1.0 + voice.swing * float(level - 1))
	var breath := voice.breath
	var growl := voice.growl
	# Band-pass resonators (constant peak gain): the two vowel formants and the onset band.
	var c1 := _band(F1[vowel] * voice.formant, 6.0)
	var c2 := _band(F2[vowel] * voice.formant, 10.0)
	var band := 4200.0 * voice.formant if onset == Onset.FRICATIVE else 280.0 * voice.formant
	var c3 := _band(minf(band, rate * 0.45), 2.5)
	var a1x1 := 0.0
	var a1x2 := 0.0
	var a1y1 := 0.0
	var a1y2 := 0.0
	var a2x1 := 0.0
	var a2x2 := 0.0
	var a2y1 := 0.0
	var a2y2 := 0.0
	var a3x1 := 0.0
	var a3x2 := 0.0
	var a3y1 := 0.0
	var a3y2 := 0.0
	# A one-pole low-pass on the throat: with the sawtooth's own slope the buzz falls 12 dB an
	# octave, as a real voice does, instead of rasping up to the treble.
	var soften := 1.0 - exp(-TAU * 900.0 * voice.formant / rate)
	var soft := 0.0
	var noise_state := (
		1 + vowel * 977 + onset * 131 + level * 7 + length * 3 + int(voice.pitch * 13.0)
	)
	var phase := 0.0
	var cycle := 0
	var out := PackedFloat32Array()
	out.resize(total)
	for i in total:
		var t := float(i) / rate
		noise_state = (noise_state * 1103515245 + 12345) & 0x7fffffff
		var noise := float(noise_state) / 1073741823.5 - 1.0
		var shake := 1.0 + voice.tremble * sin(TAU * 6.5 * t) + 0.004 * noise - 0.04 * t / span
		phase += f0 * shake / rate
		if phase >= 1.0:
			phase -= 1.0
			cycle += 1
		var throat := 2.0 * phase - 1.0
		if cycle % 2 == 1:
			throat *= 1.0 - growl * 0.7  # rasp: every other glottal pulse weaker
		throat *= 1.0 - growl * 0.35 * (0.5 + 0.5 * sin(TAU * 28.0 * t))
		soft += (throat - soft) * soften
		throat = soft
		var excite := throat * (1.0 - breath * 0.7) + noise * breath
		# Vowel formants.
		var y1 := c1.x * (excite - a1x2) - c1.y * a1y1 - c1.z * a1y2
		a1x2 = a1x1
		a1x1 = excite
		a1y2 = a1y1
		a1y1 = y1
		var y2 := c2.x * (excite - a2x2) - c2.y * a2y1 - c2.z * a2y2
		a2x2 = a2x1
		a2x1 = excite
		a2y2 = a2y1
		a2y1 = y2
		var vowel_sound := y1 + 1.2 * y2
		var source := throat if onset == Onset.NASAL else noise
		var y3 := c3.x * (source - a3x2) - c3.y * a3y1 - c3.z * a3y2
		a3x2 = a3x1
		a3x1 = source
		a3y2 = a3y1
		a3y1 = y3
		var sample := 0.0
		if i < onset_end:
			var share := float(i) / onset_end
			match onset:
				Onset.PLOSIVE:  # a click, then a breath of silence
					sample = noise * 0.3 * maxf(0.0, 1.0 - share * 2.5)
				Onset.FRICATIVE:  # a hiss
					sample = y3 * 0.4 * sin(PI * share)
				Onset.NASAL:  # a hum that opens into the vowel
					sample = y3 * 0.8 + vowel_sound * share * 0.5
		else:
			var envelope := minf(1.0, float(i - onset_end) / attack)
			if i >= release_from:
				envelope *= 0.5 + 0.5 * cos(PI * float(i - release_from) / (total - release_from))
			sample = vowel_sound * envelope
		out[i] = sample
	_echo(out, int(0.011 * rate), voice.echo * 0.5)
	_echo(out, int(0.07 * rate), voice.echo)
	var fade := mini(total, int(0.004 * rate))  # the echo's tail must not click at the cut
	for i in fade:
		out[total - 1 - i] *= float(i) / fade
	var peak := 0.0001
	for value in out:
		peak = maxf(peak, absf(value))
	var gain := PEAK / peak
	for i in total:
		out[i] *= gain
	return out


## A copy of the sound [param delay] samples later, [param share] as loud.
static func _echo(samples: PackedFloat32Array, delay: int, share: float) -> void:
	if share <= 0.0 or delay <= 0:
		return
	for i in range(samples.size() - 1, delay - 1, -1):
		samples[i] += samples[i - delay] * share


## Band-pass biquad at [param frequency] with quality [param q], normalized by a0:
## (b0 = -b2, a1, a2); y = b0 * (x - x2) - a1 * y1 - a2 * y2.
static func _band(frequency: float, q: float) -> Vector3:
	var w := TAU * frequency / MIX_RATE
	var alpha := sin(w) / (2.0 * q)
	var a0 := 1.0 + alpha
	return Vector3(alpha / a0, -2.0 * cos(w) / a0, (1.0 - alpha) / a0)
