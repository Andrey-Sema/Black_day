extends TestCase

const Probe = preload("res://src/core/render_probe.gd")


class FakeRender:
	var queue: Array[Callable] = []
	var clock: int = 0
	var reads: int = 0

	func enqueue(job: Callable) -> void:
		queue.append(job)

	func read(_viewport: RID) -> Probe.Sample:
		reads += 1
		return Probe.Sample.new(clock, 1.25, 0.0, 1470)

	func run_one() -> void:
		var task: Callable = queue.pop_front()
		task.call()


func test_bounded_until_main_receives_and_no_catchup() -> void:
	var fake := FakeRender.new()
	var probe := Probe.new(tree.root.get_viewport_rid(), fake.enqueue, fake.read)
	probe.request(10)
	probe.request(300_000)
	assert_eq(fake.queue.size(), 1)
	assert_eq(fake.reads, 0, "request runs no renderer getters")
	fake.clock = 310_000
	fake.run_one()
	assert_eq(fake.reads, 1)
	assert_eq(probe.take(310_000), null, "render does not publish to main directly")
	probe.request(310_000)
	assert_eq(fake.queue.size(), 0)
	await frames(2)
	var sample := probe.take(311_000)
	assert_true(sample != null, "deferred receipt delivered")
	if sample != null:
		assert_eq(sample.cpu_ms, 1.25)
		assert_eq(sample.gpu_ms, -1.0, "not measured, not zero GPU time")
		assert_eq(sample.draw_calls, 1470)
	assert_eq(probe.take(311_000), null)
	assert_eq(probe.info(311_000).latest_read_age_ms, 1.0)
	probe.request(500_000)
	probe.request(500_001)
	assert_eq(fake.queue.size(), 1, "no catchup")
	fake.clock = 700_000
	fake.run_one()
	await frames(2)
	probe.request(699_999)
	assert_eq(fake.queue.size(), 0, "cadence still limited")
	assert_eq(probe.info(1_800_001).latest_draw_calls, null, "stale result hidden")


func test_reset_and_close_never_adopt_an_old_receipt() -> void:
	var fake := FakeRender.new()
	var probe := Probe.new(tree.root.get_viewport_rid(), fake.enqueue, fake.read)
	probe.request(0)
	probe.reset()
	probe.request(400_000)
	assert_eq(fake.queue.size(), 1, "reset does not schedule a second request")
	fake.clock = 400_000
	fake.run_one()
	await frames(2)
	assert_eq(probe.take(400_001), null)
	assert_eq(probe.info(400_001).latest_draw_calls, null)
	probe.request(400_001)
	assert_eq(fake.queue.size(), 1)
	probe.close()
	fake.run_one()
	await frames(2)
	probe.request(800_000)
	assert_eq(fake.queue.size(), 0)
	assert_eq(probe.take(800_000), null)


func test_closing_scene_drops_deferred_receipt_without_touching_successor() -> void:
	var fake := FakeRender.new()
	var old := Probe.new(tree.root.get_viewport_rid(), fake.enqueue, fake.read)
	old.request(0)
	fake.run_one()  # The old render command is done, only its deferred receipt remains.
	old.close()
	var successor := Probe.new(tree.root.get_viewport_rid(), fake.enqueue, fake.read)
	successor.request(400_000)
	await frames(2)
	assert_eq(old.take(400_000), null)
	assert_eq(successor.take(400_000), null)
	successor.request(800_000)  # The old receipt didn't release the successor's slot.
	assert_eq(fake.queue.size(), 1)
	fake.clock = 800_000
	fake.run_one()
	await frames(2)
	assert_true(successor.take(800_001) != null)


func test_invalid_root_and_unpaired_draw_spans_are_reported_as_missing() -> void:
	var fake := FakeRender.new()
	var probe := Probe.new(RID(), fake.enqueue, fake.read)
	probe.request(0)
	assert_eq(fake.queue.size(), 0)
	assert_eq(probe.info(0).viewport, "unavailable")
	var history := FrameHistory.new()
	history.use_separate_render()
	history.observe(100)
	history.view(1.0, Vector2.ONE, 0, history.per_frame_draw_calls(), false)
	history.pre_draw(200)
	history.post_draw(300)  # can be a different submission in Separate, even when ordered
	history.observe(400)
	history.observe_render(RID())
	var snapshot := history.snapshot(400)
	assert_eq(snapshot.render_capture.latest_draw_calls, null)
	var partial: Dictionary = snapshot.partial
	assert_eq(partial.draw_calls, null)
	assert_eq(partial.frame_spans.valid, 0)
	assert_eq(partial.frame_spans.missing, 1)
	assert_false(partial.has("render_gpu_ms"))
