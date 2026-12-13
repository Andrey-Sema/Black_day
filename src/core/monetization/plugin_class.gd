class_name PluginClass
extends RefCounted
## Finds the GDScript classes of an optional Android plugin by their global name. The billing
## and AdMob plugins live in addons/ only in a store build: referring to their classes by name
## would not compile without them (desktop, CI), so the game looks them up at run time and
## treats a missing class or method as "plugin not installed".


## The script registered under [param class_id] (a class_name), or null.
static func find(class_id: String) -> GDScript:
	for entry: Dictionary in ProjectSettings.get_global_class_list():
		if str(entry.get("class", "")) == class_id:
			var script := load(str(entry.get("path", ""))) as GDScript
			if script != null and script.can_instantiate():
				return script
	return null


## True when [param script] declares every function in [param names] (static or not).
static func has_functions(script: GDScript, names: PackedStringArray) -> bool:
	if script == null:
		return false
	var declared := {}
	for method: Dictionary in script.get_script_method_list():
		declared[str(method.get("name", ""))] = true
	for wanted in names:
		if not declared.has(wanted):
			return false
	return true


## The value of [param key] in the enum [param enum_name] of [param script], or
## [param fallback] when the plugin does not declare it.
static func enum_value(script: GDScript, enum_name: String, key: String, fallback: int) -> int:
	if script == null:
		return fallback
	var values: Variant = script.get_script_constant_map().get(enum_name)
	if values is Dictionary:
		return DataConvert.to_int((values as Dictionary).get(key), fallback)
	return fallback


## A new object of [param script] with [param properties] set (callbacks of the AdMob plugin
## are objects with Callable fields); null when a property is missing.
static func make(script: GDScript, properties: Dictionary = {}) -> Object:
	if script == null:
		return null
	var made: Object = script.new()
	for property: Variant in properties:
		if not str(property) in made:
			return null
		made.set(str(property), properties[property])
	return made
