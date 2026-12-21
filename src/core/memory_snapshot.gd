class_name MemorySnapshot
extends RefCounted
## Read only when saving a diagnostic report. Unavailable metrics are JSON null, never zero.


static func capture() -> Dictionary:
	var ram := _process_ram()
	var vram := 0
	var textures := 0
	var buffers := 0
	var renderer := ""
	if DisplayServer.get_name() != "headless":
		renderer = RenderingServer.get_current_rendering_method()
	# These utility counters aren't routed through the server command queue like viewport getters.
	if not renderer.is_empty() and RenderingServer.is_on_render_thread():
		vram = RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED)
		textures = RenderingServer.get_rendering_info(
			RenderingServer.RENDERING_INFO_TEXTURE_MEM_USED
		)
		buffers = RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_BUFFER_MEM_USED)
	return {
		"process_ram_bytes": ram.get("process_ram_bytes"),
		"process_ram_peak_bytes": ram.get("process_ram_peak_bytes"),
		"ram_source": ram.get("ram_source", "unavailable"),
		"renderer": renderer,
		"renderer_vram_bytes": vram if vram > 0 else null,
		"renderer_texture_bytes": textures if textures > 0 else null,
		"renderer_buffer_bytes": buffers if buffers > 0 else null,
		"vram_source": "godot_rendering_server" if vram > 0 else "unavailable",
	}


static func _process_ram() -> Dictionary:
	match OS.get_name():
		"Windows":
			# The separately distributed legacy DLL can load without this newer class.
			var diagnostics := &"NativeDiagnostics"
			if ClassDB.class_exists(diagnostics) and ClassDB.can_instantiate(diagnostics):
				var native: Object = ClassDB.instantiate(diagnostics)
				var result: Dictionary = native.call(&"process_memory")
				if not result.is_empty():
					result["ram_source"] = "windows_working_set"
				return result
		"Linux", "Android":
			var file := FileAccess.open("/proc/self/status", FileAccess.READ)
			if file == null:
				return {}
			var lines := PackedStringArray()
			for i in range(128):
				if file.eof_reached():
					break
				lines.append(file.get_line())
			var result := parse_proc_status("\n".join(lines))
			if not result.is_empty():
				result["ram_source"] = "proc_self_status"
			return result
	return {}


static func parse_proc_status(body: String) -> Dictionary:
	var result := {}
	for line in body.split("\n", false):
		var key := ""
		if line.begins_with("VmRSS:"):
			key = "process_ram_bytes"
		elif line.begins_with("VmHWM:"):
			key = "process_ram_peak_bytes"
		else:
			continue
		var parts := line.get_slice(":", 1).strip_edges().split(" ", false)
		if parts.size() != 2 or parts[1] != "kB" or not parts[0].is_valid_int():
			continue
		var kib := parts[0].to_int()
		if kib > 0 and kib <= 9_007_199_254_740:
			result[key] = kib * 1024
	return result
