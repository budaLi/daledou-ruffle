class_name JsonRepair
extends RefCounted


static func extract_first_object(text: String) -> String:
	var start := text.find("{")
	if start < 0:
		return text

	var depth := 0
	var in_string := false
	var escaped := false
	for index in range(start, text.length()):
		var character := text.substr(index, 1)
		if in_string:
			if escaped:
				escaped = false
			elif character == "\\":
				escaped = true
			elif character == "\"":
				in_string = false
			continue

		if character == "\"":
			in_string = true
		elif character == "{":
			depth += 1
		elif character == "}":
			depth -= 1
			if depth == 0:
				return text.substr(start, index - start + 1)

	return text.substr(start)


static func repair(text: String) -> String:
	var output := ""
	var index := 0
	var in_string := false
	var escaped := false

	while index < text.length():
		var character := text.substr(index, 1)
		if in_string:
			output += character
			if escaped:
				escaped = false
			elif character == "\\":
				var next_character := text.substr(index + 1, 1)
				if _is_legal_escape(next_character):
					escaped = true
				else:
					output += "\\"
			elif character == "\"":
				in_string = false
			index += 1
			continue

		if character == "\"":
			in_string = true
			output += character
		elif character == ",":
			var next_index := index + 1
			while next_index < text.length() and text.substr(next_index, 1).strip_edges().is_empty():
				next_index += 1
			var next_character := text.substr(next_index, 1)
			if next_character != "}" and next_character != "]":
				output += character
		else:
			output += character
		index += 1

	return output


static func _is_legal_escape(character: String) -> bool:
	return character != "" and "\"\\/bfnrtu".contains(character)

