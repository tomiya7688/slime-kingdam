class_name ArmyPanel
extends PanelContainer
## 1000体規模の軍団管理・隊列編集パネル（仮想スクロール・複数選択・編成プリセット1〜3 §26, §27）

signal formation_changed(msg: String)

const VISIBLE_ROWS: int = 12

var state: GameState
var dungeon: DungeonManager
var name_edit: LineEdit
var species_edit: LineEdit
var color_opt: OptionButton
var role_opt: OptionButton
var state_opt: OptionButton
var rarity_opt: OptionButton
var sort_opt: OptionButton
var sort_asc_btn: CheckButton
var count_label: Label
var vscroll: VScrollBar
var row_nodes: Array = []
var filtered_units: Array = []
var selected_uids: Dictionary = {} # uid -> true
var scroll_offset: int = 0

func _init(game_state: GameState, dungeon_mgr: DungeonManager) -> void:
	state = game_state
	dungeon = dungeon_mgr
	visible = false
	custom_minimum_size = Vector2(960, 600)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.08, 0.11, 0.16, 0.97)
	style.border_color = Color(0.45, 0.72, 0.95, 1.0)
	style.set_border_width_all(2)
	style.set_corner_radius_all(8)
	style.set_content_margin_all(10)
	add_theme_stylebox_override("panel", style)
	_build_ui()

func _build_ui() -> void:
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 6)
	add_child(root)

	var header := HBoxContainer.new()
	var title := Label.new()
	title.text = "軍団管理・隊列編集（表示ソートと実隊列は独立 / 変更後は自律整列）"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_font_size_override("font_size", 16)
	header.add_child(title)
	var close_btn := Button.new()
	close_btn.text = "閉じる"
	close_btn.pressed.connect(func(): visible = false)
	header.add_child(close_btn)
	root.add_child(header)

	# 検索・フィルターバー
	var filter_row := HBoxContainer.new()
	filter_row.add_theme_constant_override("separation", 4)
	name_edit = LineEdit.new()
	name_edit.placeholder_text = "名前検索"
	name_edit.custom_minimum_size = Vector2(120, 0)
	name_edit.text_changed.connect(func(_t): refresh())
	filter_row.add_child(name_edit)

	species_edit = LineEdit.new()
	species_edit.placeholder_text = "種族検索"
	species_edit.custom_minimum_size = Vector2(110, 0)
	species_edit.text_changed.connect(func(_t): refresh())
	filter_row.add_child(species_edit)

	color_opt = OptionButton.new()
	color_opt.add_item("全色", 0)
	var colors := ["green", "red", "blue", "yellow", "white", "black", "silver", "gold"]
	for i in range(colors.size()):
		color_opt.add_item(GameCatalog.get_color_label(colors[i]), i + 1)
		color_opt.set_item_metadata(i + 1, colors[i])
	color_opt.item_selected.connect(func(_i): refresh())
	filter_row.add_child(color_opt)

	role_opt = OptionButton.new()
	for lbl in ["全役割", "戦闘", "回復", "運搬"]:
		role_opt.add_item(lbl)
	role_opt.item_selected.connect(func(_i): refresh())
	filter_row.add_child(role_opt)

	state_opt = OptionButton.new()
	state_opt.add_item("全状態", 0)
	state_opt.set_item_metadata(0, "")
	var sts := [["同行中", "PARTY"], ["仕事配置", "WORK"], ["待機", "WAIT"]]
	for i in range(sts.size()):
		state_opt.add_item(sts[i][0], i + 1)
		state_opt.set_item_metadata(i + 1, sts[i][1])
	state_opt.item_selected.connect(func(_i): refresh())
	filter_row.add_child(state_opt)

	rarity_opt = OptionButton.new()
	rarity_opt.add_item("全希少度", 0)
	rarity_opt.set_item_metadata(0, "")
	var rars := [["無制限", "UNLIMITED"], ["有限", "FINITE"], ["一度限り", "UNIQUE"]]
	for i in range(rars.size()):
		rarity_opt.add_item(rars[i][0], i + 1)
		rarity_opt.set_item_metadata(i + 1, rars[i][1])
	rarity_opt.item_selected.connect(func(_i): refresh())
	filter_row.add_child(rarity_opt)

	sort_opt = OptionButton.new()
	var sorts := [["隊列順", "party"], ["Lv", "level"], ["HP", "hp"], ["攻撃", "atk"], ["種族", "species"], ["名前", "name"]]
	for i in range(sorts.size()):
		sort_opt.add_item("ソート:" + sorts[i][0], i)
		sort_opt.set_item_metadata(i, sorts[i][1])
	sort_opt.item_selected.connect(func(_i): refresh())
	filter_row.add_child(sort_opt)

	sort_asc_btn = CheckButton.new()
	sort_asc_btn.text = "昇順"
	sort_asc_btn.button_pressed = true
	sort_asc_btn.toggled.connect(func(_v): refresh())
	filter_row.add_child(sort_asc_btn)
	root.add_child(filter_row)

	# 複数選択・プリセットバー
	var preset_row := HBoxContainer.new()
	preset_row.add_theme_constant_override("separation", 5)
	var b_sel_all := Button.new()
	b_sel_all.text = "表示全選択"
	b_sel_all.pressed.connect(func():
		for u in filtered_units:
			selected_uids[u.uid] = true
		refresh()
	)
	preset_row.add_child(b_sel_all)
	var b_sel_clr := Button.new()
	b_sel_clr.text = "選択解除"
	b_sel_clr.pressed.connect(func():
		selected_uids.clear()
		refresh()
	)
	preset_row.add_child(b_sel_clr)
	var sep := Control.new()
	sep.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	preset_row.add_child(sep)
	for pk in ["1", "2", "3"]:
		var key_s: String = pk
		var bs := Button.new()
		bs.text = "P%s保存" % key_s
		bs.pressed.connect(func():
			state.save_party_preset(key_s)
			formation_changed.emit("現在の隊列をプリセット%sに保存しました" % key_s)
		)
		preset_row.add_child(bs)
		var bl := Button.new()
		bl.text = "P%s読込" % key_s
		bl.pressed.connect(func():
			var r := state.load_party_preset(key_s)
			dungeon.rebuild_occ_grid()
			refresh()
			formation_changed.emit(String(r["msg"]))
		)
		preset_row.add_child(bl)
	root.add_child(preset_row)

	# 一括編成操作バー（選択中があれば選択対象のみ、未選択なら表示対象全体）
	var bulk_row := HBoxContainer.new()
	bulk_row.add_theme_constant_override("separation", 6)
	count_label = Label.new()
	count_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bulk_row.add_child(count_label)
	var b_apply := Button.new()
	b_apply.text = "表示順を隊列適用"
	b_apply.pressed.connect(func(): _bulk("APPLY_ORDER", "表示順を実隊列へ適用（自律整列開始）", false))
	bulk_row.add_child(b_apply)
	var b_front := Button.new()
	b_front.text = "先頭へ"
	b_front.pressed.connect(func(): _bulk("MOVE_FRONT", "対象を隊列先頭へ移動", true))
	bulk_row.add_child(b_front)
	var b_back := Button.new()
	b_back.text = "最後尾へ"
	b_back.pressed.connect(func(): _bulk("MOVE_BACK", "対象を隊列最後尾へ移動", true))
	bulk_row.add_child(b_back)
	var b_join := Button.new()
	b_join.text = "一括同行"
	b_join.pressed.connect(func(): _bulk("JOIN_PARTY", "対象を同行設定", true))
	bulk_row.add_child(b_join)
	var b_leave := Button.new()
	b_leave.text = "一括待機"
	b_leave.pressed.connect(func(): _bulk("LEAVE_PARTY", "対象を待機設定", true))
	bulk_row.add_child(b_leave)
	root.add_child(bulk_row)

	# 仮想スクロール一覧領域（ノード固定12行で1000体超でも高速）
	var list_hbox := HBoxContainer.new()
	list_hbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var rows_vbox := VBoxContainer.new()
	rows_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rows_vbox.add_theme_constant_override("separation", 3)
	for i in range(VISIBLE_ROWS):
		var row := _create_row_widget(i)
		row_nodes.append(row)
		rows_vbox.add_child(row["root"])
	list_hbox.add_child(rows_vbox)

	vscroll = VScrollBar.new()
	vscroll.min_value = 0
	vscroll.value_changed.connect(func(v):
		scroll_offset = int(v)
		_render_visible_rows()
	)
	list_hbox.add_child(vscroll)
	root.add_child(list_hbox)

func _create_row_widget(slot_idx: int) -> Dictionary:
	var h := HBoxContainer.new()
	h.custom_minimum_size = Vector2(0, 32)
	h.add_theme_constant_override("separation", 4)
	var chk := CheckBox.new()
	chk.toggled.connect(func(pressed: bool):
		var u := _get_unit_at_row(slot_idx)
		if u == null:
			return
		if pressed:
			selected_uids[u.uid] = true
		else:
			selected_uids.erase(u.uid)
		_update_count_label()
	)
	h.add_child(chk)

	var info := Label.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.clip_text = true
	h.add_child(info)

	var btn_top := Button.new()
	btn_top.text = "先頭"
	btn_top.pressed.connect(func(): _row_move(slot_idx, -9999))
	h.add_child(btn_top)

	var btn_up := Button.new()
	btn_up.text = "↑"
	btn_up.pressed.connect(func(): _row_move(slot_idx, -1))
	h.add_child(btn_up)

	var btn_dn := Button.new()
	btn_dn.text = "↓"
	btn_dn.pressed.connect(func(): _row_move(slot_idx, 1))
	h.add_child(btn_dn)

	var btn_bot := Button.new()
	btn_bot.text = "尾"
	btn_bot.pressed.connect(func(): _row_move(slot_idx, 9999))
	h.add_child(btn_bot)

	var btn_party := Button.new()
	btn_party.text = "同行"
	btn_party.pressed.connect(func(): _row_toggle_party(slot_idx))
	h.add_child(btn_party)

	var btn_work := Button.new()
	btn_work.text = "配置"
	btn_work.pressed.connect(func(): _row_cycle_work(slot_idx))
	h.add_child(btn_work)

	var btn_home := Button.new()
	btn_home.text = "住居"
	btn_home.pressed.connect(func(): _row_toggle_home(slot_idx))
	h.add_child(btn_home)

	return {
		"root": h, "chk": chk, "info": info, "party": btn_party, "work": btn_work,
		"home": btn_home, "top": btn_top, "up": btn_up, "dn": btn_dn, "bot": btn_bot,
	}

func open_panel() -> void:
	visible = true
	scroll_offset = 0
	refresh()

func refresh() -> void:
	var filters: Dictionary = {
		"name": name_edit.text,
		"species": species_edit.text,
		"color": String(color_opt.get_selected_metadata()) if color_opt.selected > 0 else "",
		"role": "" if role_opt.selected == 0 else role_opt.get_item_text(role_opt.selected),
		"state": String(state_opt.get_selected_metadata()),
		"rarity": String(rarity_opt.get_selected_metadata()),
	}
	var sort_key: String = String(sort_opt.get_selected_metadata())
	filtered_units = state.query_slimes(filters, sort_key, sort_asc_btn.button_pressed)
	_update_count_label()
	var max_off: int = maxi(0, filtered_units.size() - VISIBLE_ROWS)
	scroll_offset = clampi(scroll_offset, 0, max_off)
	vscroll.max_value = maxi(0, filtered_units.size())
	vscroll.page = VISIBLE_ROWS
	vscroll.value = scroll_offset
	_render_visible_rows()

func _update_count_label() -> void:
	var eff_count: int = state.get_effective_party().size()
	count_label.text = "該当 %d体 / 選択 %d体 / 生存 %d体 / 同行 %d体" % [filtered_units.size(), selected_uids.size(), _count_alive(), eff_count]

func _count_alive() -> int:
	var c: int = 0
	for u in state.slimes:
		if u.alive:
			c += 1
	return c

func _render_visible_rows() -> void:
	for i in range(VISIBLE_ROWS):
		var idx: int = scroll_offset + i
		var rw: Dictionary = row_nodes[i]
		if idx >= filtered_units.size():
			rw["root"].visible = false
			continue
		rw["root"].visible = true
		var u: GameModels.SlimeUnit = filtered_units[idx]
		rw["chk"].set_pressed_no_signal(bool(selected_uids.get(u.uid, false)))
		var rank: int = state.get_party_rank(u.uid)
		var rank_s: String = "#%d" % (rank + 1) if rank >= 0 else "-"
		var work_s: String = ""
		if u.work_facility_id != "":
			work_s = " [仕事:%s(優先)]" % GameCatalog.FACILITIES[u.work_facility_id]["name"]
		elif u.can_accompany():
			work_s = " [同行]"
		else:
			work_s = " [待機]"
		var home_s: String = " [住]" if u.home_facility_id == "house" else ""
		var item_s: String = ""
		if u.has_items():
			var s0: Dictionary = u.inventory[0]
			item_s = " 持:%s x%d" % [GameCatalog.get_item_name(String(s0["item_id"])), int(s0["count"])]
		rw["info"].text = "%s %s (%s/%s/%s) Lv%d HP%d/%d%s%s%s" % [
			rank_s, u.name, GameCatalog.get_color_label(u.color),
			GameCatalog.get_species_label(u.species), u.get_role_label(),
			u.level, u.hp, u.max_hp, home_s, work_s, item_s,
		]
		rw["party"].text = "外す" if u.in_party else "同行"
		rw["work"].disabled = not dungeon.is_in_kingdom()
		rw["home"].text = "退居" if u.home_facility_id == "house" else "住居"

func _get_unit_at_row(slot_idx: int) -> GameModels.SlimeUnit:
	var idx: int = scroll_offset + slot_idx
	if idx < 0 or idx >= filtered_units.size():
		return null
	return filtered_units[idx]

func _row_move(slot_idx: int, delta: int) -> void:
	var u := _get_unit_at_row(slot_idx)
	if u == null:
		return
	state.move_party_unit(u.uid, delta)
	refresh()
	formation_changed.emit("%sの隊列を変更（マップ上では自律整列）" % u.name)

func _row_toggle_party(slot_idx: int) -> void:
	var u := _get_unit_at_row(slot_idx)
	if u == null:
		return
	state.set_in_party(u.uid, not u.in_party)
	dungeon.rebuild_occ_grid()
	refresh()
	formation_changed.emit("%sの同行状態を切替" % u.name)

func _row_toggle_home(slot_idx: int) -> void:
	var u := _get_unit_at_row(slot_idx)
	if u == null:
		return
	var next_h: String = "" if u.home_facility_id == "house" else "house"
	state.assign_home(u.uid, next_h)
	state.apply_home_rest_bonuses(false)
	refresh()
	formation_changed.emit("%sを民家に%s" % [u.name, "居住登録" if next_h != "" else "退居"])

func _row_cycle_work(slot_idx: int) -> void:
	var u := _get_unit_at_row(slot_idx)
	if u == null or not dungeon.is_in_kingdom():
		return
	var cycle := ["", "farm", "mine", "lumber", "smithy", "barrack"]
	var cur := cycle.find(u.work_facility_id)
	var next_fid: String = cycle[(cur + 1) % cycle.size()]
	state.assign_work(u.uid, next_fid)
	dungeon.rebuild_occ_grid()
	refresh()
	var fname: String = "解除" if next_fid == "" else String(GameCatalog.FACILITIES[next_fid]["name"])
	formation_changed.emit("%sの仕事配置: %s（配置は同行より優先）" % [u.name, fname])

func _bulk(mode: String, msg: String, prefer_selected: bool) -> void:
	var uids: Array = []
	if prefer_selected and not selected_uids.is_empty():
		for k in selected_uids.keys():
			uids.append(int(k))
	else:
		for u in filtered_units:
			uids.append(u.uid)
	state.reorder_party_bulk(mode, uids)
	dungeon.rebuild_occ_grid()
	refresh()
	formation_changed.emit("%s (%d体)" % [msg, uids.size()])
