class_name ReportDialog
extends ConfirmationDialog
## Asks before a bug report leaves the device and says what it holds. "Send" hands the saved
## report to the outbox (autoload Reports); "Keep on device" leaves it in user://reports.

const TEXT: String = (
	"Send this report to the developer? It holds the battle's replay, the game's logs from the"
	+ " last sessions, your device model and system version. No name, account or files of yours"
	+ " are sent. If there is no connection now, it goes the next time the game starts."
)

var _path: String = ""


func _init() -> void:
	title = "Send report"
	ok_button_text = "Send"
	cancel_button_text = "Keep on device"
	dialog_text = TEXT
	dialog_autowrap = true
	exclusive = true
	confirmed.connect(_send)
	canceled.connect(_keep)


## Offers to send the report saved at [param path].
func offer(path: String) -> void:
	_path = path
	popup_centered_clamped(Vector2i(560, 220), 0.92)


func _send() -> void:
	if not _path.is_empty():
		Reports.send(_path)
	_path = ""


func _keep() -> void:
	_path = ""
