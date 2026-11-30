extends Node
## [ours] One-time move of the PC user data folder after the rename "FTL Proto" -> "Vortex" (autoload
## `UserDataMigration`, FIRST in project.godot so it runs before anything reads user://).
##
## Godot derives the desktop user:// folder from application/config/name: %APPDATA%\Godot\app_userdata\<name>. The
## project was called "FTL Proto", so the player's profiles, saves, options, mods, wallpaper and extracted FTL data
## live in the sibling folder `app_userdata\FTL Proto`. At startup (`_init`) `migrate(old, new)`:
##   - does nothing when the old folder is missing / holds nothing of the player's, or when the new folder already
##     holds data of its own (`has_data`: anything but engine output and test leftovers, see IGNORED);
##   - otherwise moves the old folder: one rename of the whole folder when the new one does not exist yet, else
##     (the usual case: the engine has already created `<new>/logs` for this session's log) every entry of the old
##     folder is renamed into the new one. An entry that cannot be renamed is copied to `<name>.partial`, every file
##     compared (size + MD5), and only then renamed into place and its source files deleted. An entry whose copy
##     fails stays where it was (the half copy keeps its `.partial` name). Entries the new folder already has, and
##     the engine folders (IGNORED), are never moved: nothing is ever overwritten;
##   - when something was moved, writes NOTICE_FILE ([notice] pending=true) in the new folder: the main menu shows
##     "Your data was moved ..." once (title.gd, text `data_migrated_notice`) and calls `mark_notice_shown`.
## Desktop only (OS feature `pc`, not web): on Android user:// is the app's private folder, which the rename does not
## change (the package name stays org.ftlproto.game). Skipped for test scenes (res://tests/ on the command line),
## headless runs, `--demo-profile` (screenshots: never touch the player's data) and `--no-data-migration`.

const OLD_NAME := "FTL Proto"
const NOTICE_FILE := "data_migration.cfg"
## Engine output, never player data: not counted by `has_data` and never moved (the old ones stay behind).
const IGNORED := ["logs", "shader_cache", "vulkan", "objectdb_snapshots"]
## Test leftovers (user://test_*) are not counted as data either: a test run with the new name must not block the
## player's move.
const TEST_PREFIX := "test_"
const PARTIAL := ".partial"

## migrate() results
const MOVED := "moved"  # everything was moved (renamed, or copied + verified)
const PARTLY := "partly"  # some entries could not be moved (they stay in the old folder)
const NO_OLD := "no_old"  # no old folder, or nothing in it to move
const NEW_HAS_DATA := "new_has_data"  # both exist and the new one has data: untouched
const FAILED := "failed"

## The notice file the main menu reads ("" = none: tests, demo profile, mobile). Tests point it elsewhere.
var notice_path := ""
var result := {}  # last migrate() result of this process (debug)


func _init() -> void:
	if not should_run(OS.get_cmdline_args(), OS.get_cmdline_user_args()):
		return
	var new_dir := OS.get_user_data_dir()
	notice_path = new_dir.path_join(NOTICE_FILE)
	result = migrate(old_dir_for(new_dir), new_dir)
	if result.result in [PARTLY, FAILED]:
		push_warning("User data migration from '%s': %s %s" % [old_dir_for(new_dir), result.result, result.errors])


## True when this process may move the player's data (see the header).
static func should_run(args: PackedStringArray, user_args: PackedStringArray) -> bool:
	if not OS.has_feature("pc") or OS.has_feature("web") or Engine.is_editor_hint():
		return false
	if DisplayServer.get_name() == "headless":
		return false
	for a in args:
		if String(a).begins_with("res://tests/"):
			return false
	return not user_args.has("--demo-profile") and not user_args.has("--no-data-migration")


## The old data folder: the sibling of `new_dir` named OLD_NAME ("" when `new_dir` is that folder itself).
static func old_dir_for(new_dir: String) -> String:
	var old := new_dir.get_base_dir().path_join(OLD_NAME)
	return "" if old == new_dir else old


## Entries of `dir` (files and folders, hidden ones included; no "." / "..").
static func entries(dir: String) -> PackedStringArray:
	var out := PackedStringArray()
	var d := DirAccess.open(dir)
	if d == null:
		return out
	d.include_hidden = true
	d.list_dir_begin()
	var n := d.get_next()
	while n != "":
		if n != "." and n != "..":
			out.append(n)
		n = d.get_next()
	d.list_dir_end()
	out.sort()
	return out


static func _is_engine(name: String) -> bool:
	return IGNORED.has(name)


## True when `dir` holds anything of the player's (engine output and test leftovers do not count).
static func has_data(dir: String) -> bool:
	for n in entries(dir):
		if not _is_engine(n) and not n.begins_with(TEST_PREFIX):
			return true
	return false


## Moves the data of `old_dir` into `new_dir` (rules in the header). Returns {result, moved: [names],
## skipped: [names already in new_dir], errors: [text]}. Never deletes anything that was not copied and verified.
static func migrate(old_dir: String, new_dir: String) -> Dictionary:
	var out := {"result": NO_OLD, "moved": [], "skipped": [], "errors": []}
	if old_dir == "" or old_dir == new_dir or not DirAccess.dir_exists_absolute(old_dir):
		return out
	var todo: Array[String] = []
	for n in entries(old_dir):
		if not _is_engine(n):
			todo.append(n)
	if todo.is_empty():
		return out
	if DirAccess.dir_exists_absolute(new_dir) and has_data(new_dir):
		out.result = NEW_HAS_DATA
		return out
	if not DirAccess.dir_exists_absolute(new_dir):
		if DirAccess.rename_absolute(old_dir, new_dir) == OK:
			out.moved = Array(todo)
			out.result = MOVED
			_write_notice(new_dir, old_dir)
			return out
		if DirAccess.make_dir_recursive_absolute(new_dir) != OK:
			out.result = FAILED
			out.errors.append("cannot create " + new_dir)
			return out
	for n in todo:
		var src := old_dir.path_join(n)
		var dst := new_dir.path_join(n)
		if FileAccess.file_exists(dst) or DirAccess.dir_exists_absolute(dst):
			out.skipped.append(n)
			continue
		if DirAccess.rename_absolute(src, dst) == OK or _copy_verified(src, dst, out.errors):
			out.moved.append(n)
	if not out.moved.is_empty():
		_write_notice(new_dir, old_dir)
	if out.errors.is_empty():
		out.result = MOVED if not out.moved.is_empty() else NO_OLD
	else:
		out.result = PARTLY if not out.moved.is_empty() else FAILED
	return out


## Fallback when a rename fails: copies `src` (file or folder) to `dst`.partial, compares every file (size + MD5),
## renames it to `dst`, then deletes the source files (and the then-empty source folders). False (source untouched)
## when any step before the rename fails.
static func _copy_verified(src: String, dst: String, errors: Array) -> bool:
	var tmp := dst + PARTIAL
	if FileAccess.file_exists(tmp) or DirAccess.dir_exists_absolute(tmp):
		errors.append("%s: %s already exists" % [src.get_file(), tmp.get_file()])
		return false
	var files: Array[String] = []  # relative paths of the copied files
	if not _copy_tree(src, tmp, "", files):
		errors.append(src.get_file() + ": copy failed")
		return false
	for rel in files:
		var a := src.path_join(rel) if rel != "" else src
		var b := tmp.path_join(rel) if rel != "" else tmp
		if not _same_file(a, b):
			errors.append("%s: copy differs (%s)" % [src.get_file(), rel])
			return false
	if DirAccess.rename_absolute(tmp, dst) != OK:
		errors.append(src.get_file() + ": cannot rename the verified copy")
		return false
	# Verified and in place: only now remove the source (files first, then the empty folders, deepest first).
	for rel in files:
		DirAccess.remove_absolute(src.path_join(rel) if rel != "" else src)
	if DirAccess.dir_exists_absolute(src):
		_remove_empty_dirs(src)
	return true


## Copies `src` to `dst` (a file, or a folder recursively). `files` gets each copied file's path relative to the
## top `src` ("" when `src` is a single file).
static func _copy_tree(src: String, dst: String, rel: String, files: Array[String]) -> bool:
	if FileAccess.file_exists(src):
		if DirAccess.copy_absolute(src, dst) != OK:
			return false
		files.append(rel)
		return true
	if not DirAccess.dir_exists_absolute(src) or DirAccess.make_dir_recursive_absolute(dst) != OK:
		return false
	for n in entries(src):
		if not _copy_tree(src.path_join(n), dst.path_join(n), rel.path_join(n) if rel != "" else n, files):
			return false
	return true


static func _same_file(a: String, b: String) -> bool:
	var fa := FileAccess.open(a, FileAccess.READ)
	var fb := FileAccess.open(b, FileAccess.READ)
	if fa == null or fb == null or fa.get_length() != fb.get_length():
		return false
	fa = null
	fb = null
	return FileAccess.get_md5(a) == FileAccess.get_md5(b)


## Removes `dir` and its sub-folders when they hold no files (a folder with a file left in it stays).
static func _remove_empty_dirs(dir: String) -> void:
	for n in entries(dir):
		if DirAccess.dir_exists_absolute(dir.path_join(n)):
			_remove_empty_dirs(dir.path_join(n))
	if entries(dir).is_empty():
		DirAccess.remove_absolute(dir)


static func _write_notice(new_dir: String, old_dir: String) -> void:
	var c := ConfigFile.new()
	c.set_value("notice", "pending", true)
	c.set_value("notice", "from", old_dir)
	c.set_value("notice", "date", Time.get_datetime_string_from_system())
	c.save(new_dir.path_join(NOTICE_FILE))


## True when the "data moved" notice at `path` has not been shown yet.
static func notice_pending_at(path: String) -> bool:
	if path == "" or not FileAccess.file_exists(path):
		return false
	var c := ConfigFile.new()
	return c.load(path) == OK and c.get_value("notice", "pending", false) == true


## Marks the notice at `path` as shown (the file stays as a record of the move).
static func mark_shown_at(path: String) -> void:
	var c := ConfigFile.new()
	if path == "" or c.load(path) != OK:
		return
	c.set_value("notice", "pending", false)
	c.save(path)


func notice_pending() -> bool:
	return notice_pending_at(notice_path)


func mark_notice_shown() -> void:
	mark_shown_at(notice_path)
