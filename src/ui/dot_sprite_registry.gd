class_name DotSpriteRegistry
extends RefCounted
## Hyper Dot Editor (dot_editor) の強制低画素制約（<=16x16=256px）＆ dtEd検証付きテクスチャ管理

const FORCED_MAX_SIDE: int = 16
const FORCED_MAX_PIXELS: int = 256
const FACILITY_MAX_SIDE: int = 32
const FACILITY_MAX_PIXELS: int = 1024
const VIEWS: Array = ["front", "back", "left", "right", "top", "bottom"]

const PngScript = preload("res://addons/dot_editor/core/dot_art_png.gd")
const DotEditorScript = preload("res://addons/dot_editor/core/dot_art_editor.gd")

const UNIT_IDS: Array = [
	"king_slime",
	"green_slime", "blue_slime", "carrier_slime", "fire_knight", "heal_slime",
	"thunder_slime", "shadow_slime", "king_carrier", "metal_slime",
	"golden_slime", "ancient_slime", "prism_slime",
	"goblin", "cave_bat", "orc_warrior", "stone_golem", "flame_drake", "abyss_lord",
]

const ITEM_IDS: Array = [
	"seed", "herb", "branch", "stone", "iron_ore", "ice_crystal", "fire_ore",
	"big_log", "magic_crystal", "royal_crest", "catalyst", "magic_alloy",
	"elixir_drop", "return_crystal",
]

const FACILITY_IDS: Array = [
	"house", "farm", "mine", "lumber", "smithy", "shop", "barrack",
	"throne", "board", "storage", "plaza",
]

var _tex_cache: Dictionary = {} # res_path -> ImageTexture
var _meta_cache: Dictionary = {} # res_path -> Dictionary (dtEd info)
var _custom_unit_tex: Dictionary = {} # "unit_id:view" -> ImageTexture
var _crc_ready: bool = false
var _crc_table := PackedInt64Array()

static func validate_forced_pixel_budget(w: int, h: int) -> bool:
	return w >= 1 and h >= 1 and w <= FORCED_MAX_SIDE and h <= FORCED_MAX_SIDE and (w * h) <= FORCED_MAX_PIXELS

static func validate_facility_pixel_budget(w: int, h: int) -> bool:
	return w >= 1 and h >= 1 and w <= FACILITY_MAX_SIDE and h <= FACILITY_MAX_SIDE and (w * h) <= FACILITY_MAX_PIXELS

func _ensure_crc() -> void:
	if _crc_ready:
		return
	_crc_table.resize(256)
	for n in range(256):
		var c: int = n
		for _k in range(8):
			if c & 1:
				c = 0xEDB88320 ^ (c >> 1)
			else:
				c = c >> 1
		_crc_table[n] = c
	_crc_ready = true

func _crc32(data: PackedByteArray) -> int:
	_ensure_crc()
	var c: int = 0xFFFFFFFF
	for b in data:
		c = _crc_table[(c ^ b) & 0xFF] ^ (c >> 8)
	return c ^ 0xFFFFFFFF

func parse_dted_chunk(png_bytes: PackedByteArray, max_side: int = FORCED_MAX_SIDE, max_pixels: int = FORCED_MAX_PIXELS) -> Dictionary:
	## PNGバイナリ内の dtEd チャンク（CRC32・format_version・画素数上限）を厳格検証
	var sig := [137, 80, 78, 71, 13, 10, 26, 10]
	if png_bytes.size() < 8 or Array(png_bytes.slice(0, 8)) != sig:
		return {"ok": false, "error": "invalid_png"}
	var pos: int = 8
	while pos + 12 <= png_bytes.size():
		var length: int = (int(png_bytes[pos]) << 24) | (int(png_bytes[pos + 1]) << 16) | (int(png_bytes[pos + 2]) << 8) | int(png_bytes[pos + 3])
		if length < 0 or pos + 12 + length > png_bytes.size():
			return {"ok": false, "error": "corrupt_chunk"}
		var ctype_bytes := png_bytes.slice(pos + 4, pos + 8)
		var ctype: String = ctype_bytes.get_string_from_ascii()
		var data := png_bytes.slice(pos + 8, pos + 8 + length)
		var crc_pos: int = pos + 8 + length
		var crc_expected: int = (int(png_bytes[crc_pos]) << 24) | (int(png_bytes[crc_pos + 1]) << 16) | (int(png_bytes[crc_pos + 2]) << 8) | int(png_bytes[crc_pos + 3])
		var body := ctype_bytes.duplicate()
		body.append_array(data)
		if _crc32(body) != crc_expected:
			return {"ok": false, "error": "crc_mismatch"}
		if ctype == "dtEd":
			var text: String = data.get_string_from_utf8()
			var parsed = JSON.parse_string(text)
			if typeof(parsed) != TYPE_DICTIONARY:
				return {"ok": false, "error": "invalid_dted_json"}
			var ver: int = int(parsed.get("format_version", 0))
			var w: int = int(parsed.get("width", 0))
			var h: int = int(parsed.get("height", 0))
			var pal: Array = parsed.get("palette", [])
			if ver != 1 or w < 1 or h < 1 or w > max_side or h > max_side or (w * h) > max_pixels:
				return {"ok": false, "error": "budget_violation", "width": w, "height": h}
			return {
				"ok": true,
				"format_version": ver,
				"width": w,
				"height": h,
				"scale": int(parsed.get("scale", 1)),
				"palette_count": pal.size(),
			}
		pos += 12 + length
	return {"ok": false, "error": "missing_dted"}

func load_verified_texture(res_path: String, max_side: int = FORCED_MAX_SIDE, max_pixels: int = FORCED_MAX_PIXELS) -> ImageTexture:
	if _tex_cache.has(res_path):
		return _tex_cache[res_path]
	if not FileAccess.file_exists(res_path):
		return null
	var bytes := FileAccess.get_file_as_bytes(res_path)
	var dted := parse_dted_chunk(bytes, max_side, max_pixels)
	if not bool(dted.get("ok", false)):
		return null
	var decoded: Dictionary = PngScript.decode(bytes)
	if String(decoded.get("error", "")) != "":
		return null
	var w: int = int(decoded["width"])
	var h: int = int(decoded["height"])
	if w < 1 or h < 1 or w > max_side or h > max_side or (w * h) > max_pixels:
		return null
	var img := Image.create_from_data(w, h, false, Image.FORMAT_RGBA8, decoded["rgba"])
	var tex := ImageTexture.create_from_image(img)
	_tex_cache[res_path] = tex
	_meta_cache[res_path] = dted
	return tex

func get_metadata(res_path: String) -> Dictionary:
	if not _meta_cache.has(res_path):
		if res_path.contains("/facilities/"):
			load_verified_texture(res_path, FACILITY_MAX_SIDE, FACILITY_MAX_PIXELS)
		else:
			load_verified_texture(res_path)
	return _meta_cache.get(res_path, {})

func get_unit_texture(archetype_id: String, view: String) -> ImageTexture:
	var v: String = view if VIEWS.has(view) else "front"
	var custom_key: String = "%s:%s" % [archetype_id, v]
	if _custom_unit_tex.has(custom_key):
		return _custom_unit_tex[custom_key]
	var path: String = "res://assets/sprites/units/%s_%s.png" % [archetype_id, v]
	var tex := load_verified_texture(path)
	if tex != null:
		return tex
	return load_verified_texture("res://assets/sprites/units/green_slime_%s.png" % v)

func get_item_texture(item_id: String, view: String) -> ImageTexture:
	var v: String = view if VIEWS.has(view) else "front"
	return load_verified_texture("res://assets/sprites/items/%s_%s.png" % [item_id, v])

func get_facility_texture(facility_id: String, view: String) -> ImageTexture:
	var v: String = view if VIEWS.has(view) else "front"
	return load_verified_texture("res://assets/sprites/facilities/%s_%s.png" % [facility_id, v], FACILITY_MAX_SIDE, FACILITY_MAX_PIXELS)

func get_tile_texture(tile_id: String) -> ImageTexture:
	return load_verified_texture("res://assets/sprites/tiles/%s.png" % tile_id)

func create_constrained_editor(w: int = 16, h: int = 16):
	## 強制画素数上限（16x16=256px）以内でのみ dot_editor インスタンスを生成
	if not validate_forced_pixel_budget(w, h):
		return null
	var ed = DotEditorScript.new()
	var err: String = ed.new_document(w, h)
	if err != "":
		return null
	return ed

func create_editor_from_unit_sprite(unit_id: String, view: String):
	var path: String = "res://assets/sprites/units/%s_%s.png" % [unit_id, view]
	if not FileAccess.file_exists(path):
		return create_constrained_editor(16, 16)
	var bytes := FileAccess.get_file_as_bytes(path)
	var decoded: Dictionary = PngScript.decode(bytes)
	if String(decoded.get("error", "")) != "":
		return create_constrained_editor(16, 16)
	var w: int = int(decoded["width"])
	var h: int = int(decoded["height"])
	var ed = create_constrained_editor(w, h)
	if ed == null:
		return null
	var rgba: PackedByteArray = decoded["rgba"]
	for y in range(h):
		for x in range(w):
			var i: int = (y * w + x) * 4
			ed.paint(x, y, [rgba[i], rgba[i + 1], rgba[i + 2], rgba[i + 3]])
	return ed

func set_custom_unit_texture(unit_id: String, view: String, editor) -> bool:
	if editor == null:
		return false
	var doc = editor.active_document()
	if doc == null or not validate_forced_pixel_budget(doc.width, doc.height):
		return false
	var rgba := PackedByteArray()
	rgba.resize(doc.width * doc.height * 4)
	for y in range(doc.height):
		for x in range(doc.width):
			var px: Array = editor.composite_pixel(x, y)
			var i: int = (y * doc.width + x) * 4
			rgba[i] = int(px[0])
			rgba[i + 1] = int(px[1])
			rgba[i + 2] = int(px[2])
			rgba[i + 3] = int(px[3])
	var img := Image.create_from_data(doc.width, doc.height, false, Image.FORMAT_RGBA8, rgba)
	var tex := ImageTexture.create_from_image(img)
	_custom_unit_tex["%s:%s" % [unit_id, view]] = tex
	return true
