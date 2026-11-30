extends Node
## [ours] UserDataMigration (scripts/run/user_data_migration.gd): the one-time move of the PC user data folder
## "FTL Proto" -> "Vortex" after the rename. Everything runs on scratch folders under
## user://test_data_migration/ (never the player's real app_userdata folders): the old folder is moved when the new
## one is missing or holds only engine output / test leftovers, left untouched when the new one has data, the copy
## fallback verifies before deleting, the notice flag is written once and cleared, and the main menu shows the
## notice and marks it shown. Also: this test process itself never migrates (test scenes are skipped). Run:
##   godot --headless --path godot res://tests/test_data_migration.tscn

const Harness := preload("res://tests/harness.gd")
const M := preload("res://scripts/run/user_data_migration.gd")

var fails := 0
var base := ""


func check(name: String, got, want) -> void:
	if got == want:
		print("  ok   ", name, " = ", got)
	else:
		fails += 1
		print("  FAIL ", name, ": got ", got, ", expected ", want)


func _ready() -> void:
	Harness.run(self, _run)


func _run() -> void:
	base = OS.get_user_data_dir().path_join("test_data_migration")
	assert(base.get_file() == "test_data_migration")
	_rm(base)
	DirAccess.make_dir_recursive_absolute(base)
	_test_guards()
	_test_new_missing()
	_test_new_only_engine_output()
	_test_new_has_data()
	_test_nothing_to_move()
	_test_copy_fallback()
	_test_notice_flag()
	await _test_menu_notice()
	_rm(base)


# ---------------------------------------------------------------- helpers

func _write(path: String, text: String) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(text)


## {relative path: content} of every file under `dir` (sorted keys).
func _tree(dir: String, rel := "") -> Dictionary:
	var out := {}
	for n in M.entries(dir.path_join(rel) if rel != "" else dir):
		var r := rel.path_join(n) if rel != "" else n
		var p := dir.path_join(r)
		if DirAccess.dir_exists_absolute(p):
			out.merge(_tree(dir, r))
		else:
			out[r] = FileAccess.get_file_as_string(p)
	return out


## Removes a scratch folder (only ever under `base`).
func _rm(dir: String) -> void:
	if not dir.begins_with(OS.get_user_data_dir().path_join("test_data_migration")):
		push_error("refusing to remove " + dir)
		return
	if FileAccess.file_exists(dir):
		DirAccess.remove_absolute(dir)
		return
	if not DirAccess.dir_exists_absolute(dir):
		return
	for n in M.entries(dir):
		_rm(dir.path_join(n))
	DirAccess.remove_absolute(dir)


## A fresh case folder with an "app_userdata" holding the old "FTL Proto" folder (player data + engine logs).
func _case(name: String) -> Dictionary:
	var root := base.path_join(name).path_join("app_userdata")
	var old := root.path_join(M.OLD_NAME)
	_write(old.path_join("profile.sav"), "profile")
	_write(old.path_join("continue.sav"), "run")
	_write(old.path_join("ftl_options.cfg"), "[o]\nx=1\n")
	_write(old.path_join("ftl-data/data/blueprints.xml"), "<blueprint/>")
	_write(old.path_join("ftl-data/.ftlproto_extracted"), "ok")
	_write(old.path_join("logs/godot.log"), "old log")
	return {"old": old, "new": root.path_join("Vortex")}


const PLAYER_FILES := {"continue.sav": "run", "ftl-data/.ftlproto_extracted": "ok",
	"ftl-data/data/blueprints.xml": "<blueprint/>", "ftl_options.cfg": "[o]\nx=1\n", "profile.sav": "profile"}


# ---------------------------------------------------------------- tests

func _test_guards() -> void:
	print("guards")
	check("old dir = sibling FTL Proto", M.old_dir_for("C:/u/AppData/Roaming/Godot/app_userdata/Vortex"),
		"C:/u/AppData/Roaming/Godot/app_userdata/FTL Proto")
	check("no old dir when already the old name", M.old_dir_for("C:/x/app_userdata/FTL Proto"), "")
	check("test scenes never migrate", M.should_run(PackedStringArray(["res://tests/test_x.tscn"]),
		PackedStringArray()), false)
	check("--demo-profile never migrates", M.should_run(PackedStringArray(), PackedStringArray(["--demo-profile"])),
		false)
	check("--no-data-migration", M.should_run(PackedStringArray(), PackedStringArray(["--no-data-migration"])), false)
	check("this test process did not migrate (no notice path)", UserDataMigration.notice_path, "")
	check("this test process: no result", UserDataMigration.result, {})


func _test_new_missing() -> void:
	print("new folder missing: the whole old folder is renamed")
	var c := _case("missing")
	var r := M.migrate(c.old, c.new)
	check("result", r.result, M.MOVED)
	check("old folder gone (renamed)", DirAccess.dir_exists_absolute(c.old), false)
	var t := _tree(c.new)
	t.erase(M.NOTICE_FILE)
	t.erase("logs/godot.log")
	check("player files in the new folder", t, PLAYER_FILES)
	check("notice pending", M.notice_pending_at(c.new.path_join(M.NOTICE_FILE)), true)


func _test_new_only_engine_output() -> void:
	print("new folder holds only engine output / test leftovers: entries moved one by one")
	var c := _case("logs_only")
	_write(c.new.path_join("logs/godot.log"), "this session's log")
	_write(c.new.path_join("shader_cache/x.bin"), "cache")
	_write(c.new.path_join("test_profile.sav"), "new test leftover")
	_write(c.old.path_join("test_profile.sav"), "old test leftover")
	check("has_data ignores logs / caches / test_*", M.has_data(c.new), false)
	var r := M.migrate(c.old, c.new)
	check("result", r.result, M.MOVED)
	check("moved", r.moved, ["continue.sav", "ftl-data", "ftl_options.cfg", "profile.sav"])
	check("skipped (already in new)", r.skipped, ["test_profile.sav"])
	var t := _tree(c.new)
	for k in PLAYER_FILES:
		check("new has " + k, t.get(k), PLAYER_FILES[k])
	check("new log untouched", t.get("logs/godot.log"), "this session's log")
	check("new test file not overwritten", t.get("test_profile.sav"), "new test leftover")
	check("old keeps its log and the skipped file", _tree(c.old),
		{"logs/godot.log": "old log", "test_profile.sav": "old test leftover"})
	check("notice pending", M.notice_pending_at(c.new.path_join(M.NOTICE_FILE)), true)


func _test_new_has_data() -> void:
	print("both exist and the new one has data: nothing touched")
	var c := _case("both")
	_write(c.new.path_join("profile.sav"), "new profile")
	_write(c.new.path_join("logs/godot.log"), "log")
	var old_before := _tree(c.old)
	var new_before := _tree(c.new)
	var r := M.migrate(c.old, c.new)
	check("result", r.result, M.NEW_HAS_DATA)
	check("old untouched", _tree(c.old), old_before)
	check("new untouched", _tree(c.new), new_before)
	check("no notice", FileAccess.file_exists(c.new.path_join(M.NOTICE_FILE)), false)


func _test_nothing_to_move() -> void:
	print("nothing to move")
	var none := base.path_join("none/app_userdata")
	check("no old folder", M.migrate(none.path_join(M.OLD_NAME), none.path_join("Vortex")).result, M.NO_OLD)
	check("no new folder created", DirAccess.dir_exists_absolute(none.path_join("Vortex")), false)
	var logs := base.path_join("old_logs_only/app_userdata")
	_write(logs.path_join(M.OLD_NAME).path_join("logs/godot.log"), "log")
	check("old holds only logs", M.migrate(logs.path_join(M.OLD_NAME), logs.path_join("Vortex")).result, M.NO_OLD)
	check("old logs stay", FileAccess.file_exists(logs.path_join(M.OLD_NAME).path_join("logs/godot.log")), true)
	check("same folder", M.migrate(logs.path_join("Vortex"), logs.path_join("Vortex")).result, M.NO_OLD)


func _test_copy_fallback() -> void:
	print("copy fallback (a rename that failed): copy, verify, then delete the source")
	var c := _case("copy")
	var src: String = c.old.path_join("ftl-data")
	DirAccess.make_dir_recursive_absolute(c.new)
	var errors := []
	check("folder copied", M._copy_verified(src, c.new.path_join("ftl-data"), errors), true)
	check("no errors", errors, [])
	check("copy complete", _tree(c.new.path_join("ftl-data")),
		{".ftlproto_extracted": "ok", "data/blueprints.xml": "<blueprint/>"})
	check("source removed after the verified copy", DirAccess.dir_exists_absolute(src), false)
	check("no .partial left", DirAccess.dir_exists_absolute(c.new.path_join("ftl-data" + M.PARTIAL)), false)
	check("single file copied", M._copy_verified(c.old.path_join("profile.sav"), c.new.path_join("profile.sav"),
		errors), true)
	check("file content", FileAccess.get_file_as_string(c.new.path_join("profile.sav")), "profile")
	check("source file removed", FileAccess.file_exists(c.old.path_join("profile.sav")), false)
	# A leftover .partial (an earlier failed copy) is never overwritten: the source stays.
	_write(c.new.path_join("continue.sav" + M.PARTIAL), "half")
	check("refused over a .partial", M._copy_verified(c.old.path_join("continue.sav"),
		c.new.path_join("continue.sav"), errors), false)
	check("source kept", FileAccess.get_file_as_string(c.old.path_join("continue.sav")), "run")
	check("error reported", errors.size(), 1)
	check("same_file: equal", M._same_file(c.old.path_join("continue.sav"), c.old.path_join("continue.sav")), true)
	check("same_file: different", M._same_file(c.old.path_join("continue.sav"),
		c.new.path_join("continue.sav" + M.PARTIAL)), false)


func _test_notice_flag() -> void:
	print("notice flag")
	var p := base.path_join("notice/" + M.NOTICE_FILE)
	check("missing file: not pending", M.notice_pending_at(p), false)
	check("empty path: not pending", M.notice_pending_at(""), false)
	DirAccess.make_dir_recursive_absolute(p.get_base_dir())
	M._write_notice(p.get_base_dir(), "C:/old")
	check("written: pending", M.notice_pending_at(p), true)
	M.mark_shown_at(p)
	check("marked shown: not pending", M.notice_pending_at(p), false)
	check("file kept as a record", FileAccess.file_exists(p), true)


func _test_menu_notice() -> void:
	print("main menu notice")
	check("text", FtlData.tr_id("data_migrated_notice"), "Your data was moved from 'FTL Proto' to 'Vortex'.")
	var p := base.path_join("menu/" + M.NOTICE_FILE)
	DirAccess.make_dir_recursive_absolute(p.get_base_dir())
	M._write_notice(p.get_base_dir(), "C:/old")
	var keep_profile := PlayerProfile.path
	var keep_save := SaveGame.path
	PlayerProfile.path = "user://test_migration_profile.sav"  # never the player's real profile / run save
	SaveGame.path = "user://test_migration_continue.sav"
	PlayerProfile.reset_current(PlayerProfile.new())
	UserDataMigration.notice_path = p
	var sc: Node = load("res://title.tscn").instantiate()
	add_child(sc)
	await get_tree().process_frame
	check("notice shown", sc.notice_layer.visible, true)
	check("one CONFIRM button", sc.notice.button_rects().size(), 1)
	check("tap outside: stays", sc.notice.click(Vector2(5, 5)), -1)
	check("still shown", sc.notice_layer.visible, true)
	check("CONFIRM", sc.notice.click((sc.notice.button_rects()[0] as Rect2).get_center()), 1)
	check("closed", sc.notice_layer.visible, false)
	check("marked shown", M.notice_pending_at(p), false)
	sc.queue_free()
	await get_tree().process_frame
	var sc2: Node = load("res://title.tscn").instantiate()
	add_child(sc2)
	await get_tree().process_frame
	check("not shown again", sc2.notice_layer.visible, false)
	sc2.queue_free()
	await get_tree().process_frame
	UserDataMigration.notice_path = ""
	var sc3: Node = load("res://title.tscn").instantiate()
	add_child(sc3)
	await get_tree().process_frame
	check("no notice path: hidden", sc3.notice_layer.visible, false)
	sc3.queue_free()
	await get_tree().process_frame
	PlayerProfile.path = keep_profile
	SaveGame.path = keep_save
	PlayerProfile.reset_current()
	for f in ["user://test_migration_profile.sav", "user://test_migration_continue.sav"]:
		if FileAccess.file_exists(f):
			DirAccess.remove_absolute(f)
