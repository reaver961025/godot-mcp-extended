@tool
class_name MCPToolOptions
extends RefCounted
## Fluent options builder for tool registration, in the spirit of
## NPGameDev's godot-mcp-toolkit. Chain calls, then pass to
## MCPToolRegistry.add().


var description := ""
var schema: Dictionary = {}
var group := ""
var group_description := ""
var group_keywords: Array = []
var read_only := false
var destructive := false
var idempotent := false


func with_description(text: String) -> MCPToolOptions:
	description = text
	return self


func with_schema(json_schema: Dictionary) -> MCPToolOptions:
	schema = json_schema
	return self


func with_group(name: String, desc: String = "", keywords: Array = []) -> MCPToolOptions:
	group = name
	group_description = desc
	group_keywords = keywords
	return self


func mark_read_only() -> MCPToolOptions:
	read_only = true
	return self


func mark_destructive() -> MCPToolOptions:
	destructive = true
	return self


func mark_idempotent() -> MCPToolOptions:
	idempotent = true
	return self


func to_dict() -> Dictionary:
	var d := {
		"description": description,
		"schema": schema,
		"group": group,
		"annotations": {
			"readOnly": read_only,
			"destructive": destructive,
			"idempotent": idempotent,
		},
	}
	if group != "":
		d["group_description"] = group_description
		d["group_keywords"] = group_keywords
	return d
