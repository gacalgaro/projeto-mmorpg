extends Node

var api_base := "http://localhost:8080"
var token := ""
var email := ""
var selected_character: Dictionary = {}

func get_ws_url() -> String:
	var base := api_base.strip_edges().trim_suffix("/")
	if base.begins_with("https://"):
		return "wss://" + base.substr(8)
	if base.begins_with("http://"):
		return "ws://" + base.substr(7)
	return base

func clear() -> void:
	token = ""
	email = ""
	selected_character = {}
