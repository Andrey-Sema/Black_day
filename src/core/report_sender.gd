class_name ReportSender
extends Node
## Autoload "Reports": sends bug reports to the developer through the report relay
## (tools/report_relay, docs/release/REPORTS.md), and only after the player agreed (ReportDialog).
## The game holds no GitHub token: the relay does, and it only accepts small gzip'd bundles.
## A report that cannot go now (no network, relay busy) waits in an outbox and is retried on the
## next start and after the next send: at most MAX_QUEUE reports, for MAX_AGE_DAYS days.

signal finished(sent: bool)

const ENDPOINT_SETTING: String = "black_day/reports/endpoint"
const KEY_SETTING: String = "black_day/reports/app_key"
const OUTBOX_PATH: String = "user://reports/outbox.json"
const MAX_QUEUE: int = 10
const MAX_AGE_DAYS: int = 14
## Reports sent per day at most (the relay limits each address too).
const DAILY_LIMIT: int = 10
const TIMEOUT_SECONDS: float = 30.0
## A report left from an earlier session waits this long after start: the game loads first.
const RETRY_DELAY_SECONDS: float = 8.0

## The relay's https address; empty turns sending off and reports stay on the device.
var endpoint: String = ""
## Not a secret (it ships inside the game): it only keeps stray traffic off the relay.
var app_key: String = ""
## The latest outcome for the status line; read it with take_notice().
var notice: String = ""
var outbox_path: String = OUTBOX_PATH

var _queue: PackedStringArray = []
var _day: String = ""
var _sent_today: int = 0
var _sending: String = ""
var _http: HTTPRequest


func _ready() -> void:
	endpoint = str(ProjectSettings.get_setting(ENDPOINT_SETTING, "")).strip_edges()
	app_key = str(ProjectSettings.get_setting(KEY_SETTING, ""))
	load_outbox()
	if is_configured() and not _queue.is_empty():
		get_tree().create_timer(RETRY_DELAY_SECONDS).timeout.connect(pump)


func is_configured() -> bool:
	return endpoint.begins_with("https://")


## The reports waiting to be sent, oldest first.
func pending() -> PackedStringArray:
	return _queue.duplicate()


## Queues the report at [param path] and starts sending it. The player has agreed.
func send(path: String) -> void:
	if path.is_empty() or not FileAccess.file_exists(path):
		return
	if not _queue.has(path):
		_queue.append(path)
	while _queue.size() > MAX_QUEUE:
		_queue.remove_at(0)
	save_outbox()
	notice = "Sending report…"
	pump()


## The latest outcome, once: the status line shows it and forgets it.
func take_notice() -> String:
	var text := notice
	notice = ""
	return text


## Sends the oldest waiting report, if sending is on and no other report is on its way.
func pump() -> void:
	if not is_configured() or not _sending.is_empty():
		return
	forget_stale()
	if _queue.is_empty():
		return
	_roll_day()
	if _sent_today >= DAILY_LIMIT:
		notice = "Daily report limit reached: the report will be sent tomorrow"
		return
	var path := _queue[0]
	var body := ReportBundle.pack(ReportBundle.build(path))
	if body.is_empty():
		_drop(path, "too big or unreadable")
		notice = "The report could not be sent"
		pump()
		return
	if _http == null:
		_http = HTTPRequest.new()
		_http.use_threads = true
		_http.timeout = TIMEOUT_SECONDS
		_http.request_completed.connect(_on_completed)
		add_child(_http)
	var version := BugReport.build_version()
	var headers := PackedStringArray()
	headers.append("Content-Type: application/gzip")
	headers.append("User-Agent: BlackDay/" + version)
	headers.append("X-Black-Day-Build: " + version)
	headers.append("X-Black-Day-Key: " + app_key)
	var error := _http.request_raw(endpoint, headers, HTTPClient.METHOD_POST, body)
	if error != OK:
		Log.warn("report", "cannot start sending %s (%s)" % [path.get_file(), error_string(error)])
		notice = "No connection: the report will be sent later"
		return
	_sending = path


## What a relay answer means: "sent" (2xx), "later" (no network, timeout, 408, 429, 5xx: the
## report stays in the outbox) or "refused" (any other answer: the report is dropped).
static func classify(result: int, code: int) -> StringName:
	if result != HTTPRequest.RESULT_SUCCESS:
		return &"later"
	if code >= 200 and code < 300:
		return &"sent"
	if code == 408 or code == 429 or code >= 500:
		return &"later"
	return &"refused"


## Drops queued reports whose file is gone or older than MAX_AGE_DAYS.
func forget_stale(now: float = Time.get_unix_time_from_system()) -> void:
	var kept := PackedStringArray()
	for path: String in _queue:
		if not FileAccess.file_exists(path):
			continue
		if now - FileAccess.get_modified_time(path) < MAX_AGE_DAYS * 86400:
			kept.append(path)
	if kept.size() != _queue.size():
		_queue = kept
		save_outbox()


func load_outbox() -> void:
	_queue.clear()
	var file := FileAccess.open(outbox_path, FileAccess.READ)
	if file == null or file.get_length() > 64 * 1024:
		return
	var parsed: Variant = DataConvert.parse_json(file.get_as_text())
	if not parsed is Dictionary:
		return
	var data: Dictionary = parsed
	var queue: Variant = data.get("queue")
	if queue is Array:
		var entries: Array = queue
		for entry: Variant in entries:
			var path := str(entry)
			if path.begins_with("user://reports/") and _queue.size() < MAX_QUEUE:
				_queue.append(path)
	_day = str(data.get("day", ""))
	_sent_today = DataConvert.to_int(data.get("sent"))


func save_outbox() -> void:
	DirAccess.make_dir_recursive_absolute(outbox_path.get_base_dir())
	var file := FileAccess.open(outbox_path, FileAccess.WRITE)
	if file == null:
		Log.warn("report", "cannot write the report outbox %s" % outbox_path)
		return
	file.store_string(JSON.stringify({"queue": Array(_queue), "day": _day, "sent": _sent_today}))


func _on_completed(
	result: int, code: int, _headers: PackedStringArray, body: PackedByteArray
) -> void:
	var path := _sending
	_sending = ""
	var answer := body.get_string_from_utf8().left(300)
	match classify(result, code):
		&"sent":
			_remove(path)
			_sent_today += 1
			save_outbox()
			notice = "Report sent to the developer"
			Log.info("report", "sent %s: %s" % [path.get_file(), answer])
			finished.emit(true)
			pump()
		&"refused":
			_drop(path, "refused with HTTP %d: %s" % [code, answer])
			notice = "The report could not be sent"
			finished.emit(false)
			pump()
		_:
			Log.warn("report", "%s waits for a retry (result %d, HTTP %d)" % [path, result, code])
			notice = "No connection: the report will be sent later"
			finished.emit(false)


func _drop(path: String, reason: String) -> void:
	Log.warn("report", "dropped %s: %s" % [path.get_file(), reason])
	_remove(path)
	save_outbox()


func _remove(path: String) -> void:
	var at := _queue.find(path)
	if at >= 0:
		_queue.remove_at(at)


func _roll_day() -> void:
	var today := Time.get_date_string_from_system(true)
	if today != _day:
		_day = today
		_sent_today = 0
