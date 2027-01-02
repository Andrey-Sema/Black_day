extends RefCounted
## One visual trail per directed road. Marker, selected route, links and scout
## sighting strokes use the same chart-registered points, independent of travel time.

const GEO = preload("res://src/view/strategic_route_geometry.gd")
const LOOK = preload("res://src/ui/strategic_map_look.gd")

var _chapter: StrategicChapter
var _expanded := false
var _registered := false
var _rect := Rect2()
var _logical: Dictionary[String, PackedVector2Array] = {}
var _projected: Dictionary[String, PackedVector2Array] = {}


func bind(chapter: StrategicChapter, chart: Texture2D) -> void:
	var expanded := chapter.places().size() > 5
	var expected := LOOK.EXPANDED_CHART if expanded else LOOK.CHART
	var registered := chart != null and chart.resource_path == expected
	if chapter == _chapter and registered == _registered:
		return
	_chapter = chapter
	_expanded = expanded
	_registered = registered
	_logical.clear()
	_projected.clear()


func resize(rect: Rect2) -> void:
	if rect != _rect:
		_rect = rect
		_projected.clear()


func edge(a: String, b: String) -> PackedVector2Array:
	var key := "%s>%s" % [a, b]
	if not _projected.has(key):
		if not _logical.has(key):
			var from := _chapter.point(a)
			var to := _chapter.point(b)
			# Pursuit intel may name a distant destination, not a known direct
			# edge. Keep the old straight direction cue instead of inventing a road.
			_logical[key] = (
				GEO.path(_chapter.id, _expanded, a, b, from, to)
				if _registered and _chapter.roads.road_minutes(a, b) > 0
				else PackedVector2Array([from, to])
			)
		_projected[key] = GEO.project(_logical[key], _rect)
	return _projected[key]


func at(a: String, b: String, fraction: float) -> Vector2:
	return GEO.sample(edge(a, b), fraction)


func paint_route(
	layer: Control,
	path: PackedStringArray,
	forecast: PackedStringArray,
	solid_steps: int,
	width: float
) -> void:
	if solid_steps > 0 and forecast.size() > solid_steps:
		for i in range(solid_steps, forecast.size()):
			dashed(
				layer,
				edge(forecast[i - 1], forecast[i]),
				Color(LOOK.GOLD, 0.62),
				width * 0.7,
				width * 2.5
			)
	for i in range(1, path.size()):
		var points := edge(path[i - 1], path[i])
		layer.draw_polyline(points, LOOK.TRACK, width + 4.0, true)
		layer.draw_polyline(points, LOOK.GOLD, width, true)
		_arrow(layer, points, width)


static func _arrow(layer: Control, points: PackedVector2Array, width: float) -> void:
	var direction := (GEO.sample(points, 0.61) - GEO.sample(points, 0.57)).normalized()
	if direction.is_zero_approx():
		return
	var middle := GEO.sample(points, 0.59)
	var side := direction.orthogonal() * (width + 2.0)
	var tip := middle + direction * (width + 4.0)
	layer.draw_colored_polygon(
		PackedVector2Array(
			[tip, middle - direction * width + side, middle - direction * width - side]
		),
		LOOK.GOLD
	)


## Keep the dash phase across bends. Restarting dashes on each tiny segment
## would make a curved forecast look like a solid path or a string of dots.
static func dashed(
	layer: Control, points: PackedVector2Array, tint: Color, width: float, dash: float
) -> void:
	var remaining := maxf(dash, 0.1)
	var colored := true
	for i in range(1, points.size()):
		var a := points[i - 1]
		var b := points[i]
		var length := a.distance_to(b)
		if length <= 0.001:
			continue
		var direction := (b - a) / length
		var offset := 0.0
		while offset < length - 0.001:
			var step := minf(length - offset, remaining)
			if colored:
				layer.draw_line(
					a + direction * offset, a + direction * (offset + step), tint, width, true
				)
			offset += step
			remaining -= step
			if remaining <= 0.001:
				colored = not colored
				remaining = maxf(dash, 0.1)
