extends TestCase

const Runner := preload("res://tests/run_tests.gd")


class Probe:
	extends TestCase

	var steps: PackedStringArray = []
	var fail_in_body: bool = false

	func before_each() -> void:
		steps.append("before")

	func body() -> void:
		steps.append("body")
		if fail_in_body:
			fail("body failure")
			return

	func after_each() -> void:
		steps.append("cleanup started")
		await frames(1)
		steps.append("cleanup finished")
		if fail_in_body:
			fail("cleanup failure")


func test_runner_waits_for_teardown_before_reading_the_result() -> void:
	var probe := Probe.new()
	probe.tree = tree
	await Runner._run_case(probe, &"body")
	assert_eq(
		probe.steps, PackedStringArray(["before", "body", "cleanup started", "cleanup finished"])
	)
	assert_empty(probe.failures)


func test_failed_case_is_cleaned_and_teardown_failures_are_counted() -> void:
	var probe := Probe.new()
	probe.tree = tree
	probe.fail_in_body = true
	await Runner._run_case(probe, &"body")
	assert_eq(probe.steps[-1], "cleanup finished")
	assert_eq(probe.failures, PackedStringArray(["body failure", "cleanup failure"]))
