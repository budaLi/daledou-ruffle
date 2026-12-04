class_name GbkDecoder
extends RefCounted

const TABLE_PATH := "res://data/gbk_table.bin"
const TRAIL_COUNT := 190
const REPLACEMENT_CHARACTER := 0xFFFD

static var _table := PackedByteArray()


static func decode(bytes: PackedByteArray) -> String:
	_ensure_table()
	var result := ""
	var index := 0

	while index < bytes.size():
		var lead := bytes[index]
		if lead <= 0x7F:
			result += String.chr(lead)
			index += 1
			continue

		# Windows CP936 commonly maps 0x80 to the euro sign.
		if lead == 0x80:
			result += "€"
			index += 1
			continue

		if lead < 0x81 or lead > 0xFE or index + 1 >= bytes.size():
			result += String.chr(REPLACEMENT_CHARACTER)
			index += 1
			continue

		var trail := bytes[index + 1]
		if trail < 0x40 or trail > 0xFE or trail == 0x7F:
			result += String.chr(REPLACEMENT_CHARACTER)
			index += 1
			continue

		var trail_index := trail - 0x40
		if trail > 0x7F:
			trail_index -= 1
		var table_index := (lead - 0x81) * TRAIL_COUNT + trail_index
		var offset := table_index * 2
		var codepoint := 0
		if offset + 1 < _table.size():
			codepoint = (_table[offset] << 8) | _table[offset + 1]

		if codepoint == 0:
			result += String.chr(REPLACEMENT_CHARACTER)
		else:
			result += String.chr(codepoint)
		index += 2

	return result


static func _ensure_table() -> void:
	if not _table.is_empty():
		return
	_table = FileAccess.get_file_as_bytes(TABLE_PATH)
	if _table.size() != 126 * TRAIL_COUNT * 2:
		push_error("GBK 解码表缺失或长度不正确：%s" % TABLE_PATH)

