from pathlib import Path
import sys, textwrap
base=Path(sys.argv[1]); cand=Path(sys.argv[2]); packing=Path(sys.argv[3])
bench=Path("matrix.gd").read_text()
def part(source, begin, end=None):
    left=source.index(begin)
    right=source.index(end,left) if end else len(source)
    return source[left:right].rstrip()
def ind(s):
    return textwrap.indent(s,'\t')
a=(base/"src/sim/ai/battle_morale.gd").read_text()
c=(cand/"src/sim/ai/battle_morale.gd").read_text()
b=(packing/"src/sim/native_bridge.gd").read_text()
leader=(base/"src/sim/army/leadership.gd").read_text()
holy=(cand/"src/sim/army/holy_orders.gd").read_text()

classes="""class Probe extends BattleMorale:
	var last_us := 0
	func update(world: SimWorld) -> void:
		var started := Time.get_ticks_usec()
		super.update(world)
		last_us = Time.get_ticks_usec() - started


class Original extends Probe:
"""+ind(part(a,"func update(","## Leaders who fell").replace("var period := world.db.rules.morale.check_ticks","var started := Time.get_ticks_usec()\n\tvar period := world.db.rules.morale.check_ticks").replace("Leadership.led(world, squad)","_old_led(world, squad)").replace("assess(world, squad)\n","assess(world, squad)\n\tlast_us = Time.get_ticks_usec() - started\n")+"\n\n"+part(leader,"static func led(","## [param damage]").replace("static func led(","static func _old_led("))+"""


class Adjacent extends NativeBridge:
	var calls := 0
"""+ind(part(b,'func separation_pushes(').replace("var count := _pack_bodies(world)", "calls += 1\n\tvar count := _pack_bodies(world)"))+"""


"""
body=bench[:bench.index('func _measure(')].replace('var _at := 0',classes+'var _at := 0')
body+='''func _measure(db: GameDB, n: int, layout: String, mode: String) -> Dictionary:
	NativeBridge.enabled = true
	NativeBridge.separation_execution = 0
	SoldierBatch.enabled = true
	TargetMirror.enabled = false
	var worlds: Array[SimWorld] = []
	var elapsed: Array[PackedInt64Array] = []
	var phases: Array[PackedInt64Array] = []
	var movements: Array[PackedInt64Array] = []
	var hashes: Array[HashingContext] = []
	var k := mode.length()
	var hook := Callable(self, "_probe")
	for j in k:
		var label := mode.substr(j, 1)
		var world := _ridge(db, n) if layout == "ridge" else MATRIX.fixture(db, n, layout)
		if world == null or world.native == null or (n > 0 and world.units.size() != n):
			push_error("Unmatched fixture")
			return {}
		if world.morale != null:
			var replacement: Probe = Original.new() if label in ["a", "b"] else Probe.new()
			replacement.escaped = world.morale.escaped
			world.morale = replacement
		if label in ["b", "d"]:
			var bridge := Adjacent.new()
			bridge._kernels = world.native._kernels
			world.native = bridge
		worlds.append(world)
		elapsed.append(PackedInt64Array())
		phases.append(PackedInt64Array())
		movements.append(PackedInt64Array())
		var digest := HashingContext.new()
		digest.start(HashingContext.HASH_SHA256)
		hashes.append(digest)
		if worlds[0].checksum() != world.checksum():
			push_error("Starts differ")
			return {}
	var initial := worlds[0].checksum()
	for i in _warmup + _ticks:
		for slot in k:
			var j := (slot + i) % k
			var world := worlds[j]
			if world.get_winner() != SimWorld.NO_WINNER:
				push_error("Inactive match")
				return {}
			if i < _warmup or _proof:
				world.step()
			else:
				var start := Time.get_ticks_usec()
				_at = start
				world.step(hook)
				elapsed[j].append(Time.get_ticks_usec() - start)
				movements[j].append(_move)
				if world.morale != null:
					phases[j].append((world.morale as Probe).last_us)
			if _proof:
				_sign(world, hashes[j])
	var rows: Array = []
	var digest_text := ""
	for j in k:
		var world := worlds[j]
		if worlds[0].checksum() != world.checksum() or not world.validate().is_empty() or world.diagnostics != worlds[0].diagnostics:
			push_error("State/invariant mismatch")
			return {}
		var calls := (world.native as Adjacent).calls if world.native is Adjacent else 0
		if _proof:
			var actual := hashes[j].finish().hex_encode()
			if not digest_text.is_empty() and digest_text != actual:
				push_error("Event/state mismatch")
				return {}
			digest_text = actual
		else:
			rows.append({
				"label":mode.substr(j,1), "step":MATRIX._stats(elapsed[j]),
				"morale":MATRIX._stats(phases[j]) if not phases[j].is_empty() else {},
				"move":MATRIX._stats(movements[j]), "adjacent_calls":calls
			})
	return {"n":n,"layout":layout,"mode":mode,"warmup":_warmup,"ticks":_ticks,
		"initial":initial,"checksum":worlds[0].checksum(),"rows":rows,"digest":digest_text}


func _sign(world: SimWorld, digest: HashingContext) -> void:
'''+textwrap.indent(textwrap.dedent(part(bench,'var events: Array = []','var mirror := world.grid.target_mirror')).replace('\n\t\t\t','\n'),'\t')+'\n\n\n'+bench[bench.index('func _ridge('):]
body=body.replace('var events: Array = []\n\t\tfor','var events: Array = []\n\tfor')
Path('candidate.gd').write_text(body)
