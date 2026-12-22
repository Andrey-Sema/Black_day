extends TestCase

var _ids := PackedInt32Array([7, 3, 4, 9])
var _positions := PackedVector2Array([Vector2(1, 2), Vector2(4, 2), Vector2(12, 1), Vector2(20, 3)])
var _heights := PackedFloat64Array([0, 0, 0, 0])
var _batches := PackedInt32Array([0, 0, 0, 1])


func _pick(kernel: Object, left: float, limit: int, count: int = 2, advance: bool = false) -> Array:
	var result: Array = kernel.call(
		&"regroup",
		_ids,
		_positions,
		_heights,
		_positions,
		_heights,
		_heights,
		_heights,
		_batches,
		Rect2(left, 0, 12, 8),
		count,
		limit,
		advance,
		false
	)
	return result


func test_pan_preserves_order_and_invalidates_changed_columns() -> void:
	if not NativeBridge.available() or not NativeBridge.enabled:
		return
	var kernel: Object = ClassDB.instantiate(&"NativeSprites")
	var empty := PackedInt32Array()
	assert_eq(_pick(kernel, 0, 0, 2, true), [empty, empty])
	assert_eq(_pick(kernel, 0, 2), [PackedInt32Array([1, 0]), empty])
	assert_eq(_pick(kernel, 1, 2), [PackedInt32Array([2, 1]), empty])
	assert_eq(_pick(kernel, 20, 2), [empty, PackedInt32Array([3])])
	assert_eq(_pick(kernel, 1, 3), [PackedInt32Array([2, 1, 0]), empty])
	_heights[2] = 100
	assert_eq(_pick(kernel, 1, 3), [PackedInt32Array([1, 0]), empty])
	_positions[0] = Vector2(4, 1)
	assert_eq(_pick(kernel, 1, 3), [PackedInt32Array([0, 1]), empty])
	_batches[0] = 1
	assert_eq(_pick(kernel, 1, 3, 1), [PackedInt32Array([1])])
	assert_eq(_pick(kernel, 1, 3), [PackedInt32Array([1]), PackedInt32Array([0])])
	kernel.call(&"setup", Transform2D(0, Vector2(80, 0)), 1.0, 1.0, 1.0, 1.0, 1, 1.0, 1.0, 1, 1)
	assert_eq(_pick(kernel, 1, 3), [empty, empty])
	kernel.call(&"reset")
	assert_eq(_pick(kernel, 81, 3), [PackedInt32Array([1]), PackedInt32Array([0])])
