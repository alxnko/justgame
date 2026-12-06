class_name RichTextRun
extends RefCounted

## One parsed piece of a rich-text field: either literal text or an inline image.
## Inline images reference a bare filename inside the quiz media folder.

enum Kind {
	TEXT,
	IMAGE,
}

var kind: Kind = Kind.TEXT
var text: String = ""
var file: String = ""
var size: String = "m"


func is_image() -> bool:
	return kind == Kind.IMAGE


func is_text() -> bool:
	return kind == Kind.TEXT


func duplicate_run() -> RichTextRun:
	var copy := RichTextRun.new()
	copy.kind = kind
	copy.text = text
	copy.file = file
	copy.size = size
	return copy
