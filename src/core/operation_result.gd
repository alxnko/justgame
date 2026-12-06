class_name OperationResult
extends RefCounted

## Small value object used by services that can fail without throwing.
## UI code can show `message` directly; tests can check `ok`.

var ok: bool = true
var message: String = ""


static func success(p_message: String = "") -> OperationResult:
	var result := OperationResult.new()
	result.ok = true
	result.message = p_message
	return result


static func failure(p_message: String) -> OperationResult:
	var result := OperationResult.new()
	result.ok = false
	result.message = p_message
	return result
