extends SceneTree
## A hero alone against a full squad of every tier-5 unit the player can field (and a few
## more): who wins, the hero's health left, and how long it took. Heroes are at level 1 with
## no doctrine (0.18.0 target: a hero beats a full tier-5 squad losing at most 40 % health).
## Usage: godot --headless -s res://tools/hero_duel.gd -- [--heroes=captain,marshal] [--seeds=3]


func _initialize() -> void:
	var heroes: PackedStringArray = ["captain", "marshal", "warden"]
	var seeds := 3
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--heroes="):
			heroes = arg.trim_prefix("--heroes=").split(",", false)
		elif arg.begins_with("--seeds="):
			seeds = maxi(1, arg.trim_prefix("--seeds=").to_int())
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	for hero: String in heroes:
		for foe: StringName in HeroDuel.foes(db):
			var line := "%-8s vs %-12s" % [hero, foe]
			for s in seeds:
				var result := HeroDuel.fight(db, StringName(hero), foe, s + 1)
				line += (
					"  %s %3d%% %3ds"
					% ["won " if result.won else "LOST", result.health_percent, result.seconds]
				)
			print(line)
	quit()
