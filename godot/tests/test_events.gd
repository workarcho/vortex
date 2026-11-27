extends Node
## Tests for rules/events.md (list resolution, OVERRIDE_ lists with AE, unique events, text lists, autoReward /
## item_modify math incl. difficulty, choice filtering by req / max_group / affordability, choice application).
## Small project-made event XML strings (not FTL text) plus checks on the user's data. Run:
##   godot --headless --path godot res://tests/test_events.tscn

const Harness := preload("res://tests/harness.gd")

var fails := 0


func check(name: String, got, want) -> void:
	if got == want:
		print("  ok   ", name, " = ", got)
	else:
		fails += 1
		print("  FAIL ", name, ": got ", got, ", expected ", want)


const SRC := """
<FTL>
<eventList name="L"><event load="A"/><event load="B"/></eventList>
<eventList name="OVERRIDE_L"><event load="C"/></eventList>
<eventList name="LU"><event load="U"/><event load="V"/></eventList>
<eventList name="LI"><event><text>inline one</text></event></eventList>
<event name="A"><text>a</text></event>
<event name="B"><text>b</text></event>
<event name="C"><text>c</text></event>
<event name="U" unique="true"><text>u</text></event>
<event name="V"><text>v</text></event>
<textList name="T"><text>t1</text><text>t2</text></textList>
<event name="TXT"><text load="T"/></event>
<event name="STD"><text>x</text><autoReward level="LOW">standard</autoReward></event>
<event name="FUELH"><text>x</text><autoReward level="HIGH">fuel</autoReward></event>
<event name="RANDLV"><text>x</text><autoReward level="MEDIUM">scrap_only</autoReward></event>
<event name="UNKNOWN"><text>x</text><autoReward level="LOW">scrap</autoReward></event>
<event name="OVERWRITE"><text>x</text><item_modify><item type="scrap" min="100" max="100"/><item type="fuel" min="5" max="5"/></item_modify><autoReward level="LOW">fuel_only</autoReward></event>
<event name="MOD"><text>x</text><item_modify><item type="fuel" min="-3" max="-3"/><item type="scrap" min="10" max="10"/></item_modify></event>
<event name="ITEMR"><text>x</text><autoReward level="MED">item</autoReward></event>
<event name="WEAPR"><text>x</text><autoReward level="LOW">weapon</autoReward></event>
<event name="STDM"><text>The ship explodes.</text><autoReward level="MED">standard</autoReward></event>
<event name="HAS_ITEM"><text>x</text><weapon name="LASER_BURST_1"/><autoReward level="LOW">weapon</autoReward></event>
<event name="CHOICES">
	<text>pick</text>
	<choice><text>plain</text><event><text>next</text><item_modify><item type="scrap" min="7" max="7"/></item_modify></event></choice>
	<choice req="shields" lvl="3"><text>needs shields 3</text><event/></choice>
	<choice req="shields" lvl="1"><text>shields ok</text><event/></choice>
	<choice req="shields" lvl="1" max_lvl="1"><text>max 1</text><event/></choice>
	<choice req="shields" max_group="0"><text>group first</text><event/></choice>
	<choice req="engines" max_group="0"><text>group last</text><event/></choice>
	<choice><text>too expensive</text><event><item_modify><item type="fuel" min="-50" max="-50"/></item_modify></event></choice>
	<choice><text>steal</text><event><item_modify steal="true"><item type="fuel" min="-50" max="-50"/></item_modify></event></choice>
	<choice><text>close</text><event/></choice>
</event>
<event name="REFUSE">
	<text>hand one over</text>
	<choice><text>never</text><event><ship hostile="true"/></event></choice>
	<choice><text>trade</text><event><item_modify><item type="fuel" min="4" max="4"/></item_modify></event></choice>
	<choice><text>talk</text><event><text>they listen</text><ship hostile="true"/></event></choice>
</event>
<event name="TIMING">
	<text>found</text>
	<item_modify><item type="scrap" min="12" max="12"/><item type="fuel" min="-2" max="-2"/></item_modify>
	<weapon name="LASER_BURST_1"/>
	<damage amount="3"/>
	<choice><text>buy</text><event><text>bought</text><item_modify><item type="scrap" min="-20" max="-20"/></item_modify></event></choice>
	<choice><text>leave</text><event/></choice>
</event>
<event name="ALLGREY">
	<text>poor</text>
	<choice><text>a</text><event><item_modify><item type="scrap" min="-999" max="-999"/></item_modify></event></choice>
	<choice><text>b</text><event><item_modify><item type="scrap" min="-999" max="-999"/></item_modify></event></choice>
</event>
</FTL>
"""


func make_db() -> EventDB:
	var db := EventDB.new()
	db.add_source(SRC)
	db.rarity = EventDB.shared().rarity
	return db


func eng(db: EventDB, seed: int) -> EventEngine:
	var e := EventEngine.new(db)
	e.rng.seed = seed
	return e


func _ready() -> void:
	Harness.run(self, _run)


func _run() -> void:
	var db := make_db()
	check("parsed events", db.events.size(), 20)
	check("parsed lists", db.lists.size(), 4)

	# --- list resolution (uniform pick), AE OVERRIDE_
	var seen := {}
	var seen_ae := {}
	for s in 200:
		var e := eng(db, s)
		e.ae = false
		seen[e.base_event("L").text] = true
		var e2 := eng(db, s)
		seen_ae[e2.base_event("L").text] = true
	check("list L resolves to A or B (no AE)", seen.keys().size() == 2 and seen.has("a") and seen.has("b"), true)
	check("AE: OVERRIDE_L replaces L", seen_ae.keys(), ["c"])
	check("inline list entry", eng(db, 1).base_event("LI").text, "inline one")

	# --- unique: once created, gone until clear_sector
	var e := eng(db, 3)
	var got := {}
	for i in 60:
		got[e.base_event("LU").text] = got.get(e.base_event("LU").text, 0) + 1
	var e3 := eng(db, 3)
	var us := 0
	for i in 60:
		if e3.base_event("LU").text == "u":
			us += 1
	check("unique event created at most once per sector", us, 1)
	e3.clear_sector()
	var again := 0
	for i in 60:
		if e3.base_event("LU").text == "u":
			again += 1
	check("unique available again after clear_sector", again, 1)

	# --- text list: without replacement
	var et := eng(db, 9)
	var t1: String = et.base_event("TXT").text
	var t2: String = et.base_event("TXT").text
	var t3: String = et.base_event("TXT").text
	check("text list draws differ", t1 != t2 and t1 in ["t1", "t2"] and t2 in ["t1", "t2"], true)
	check("text list runs out", t3, "")

	# --- rewards (rules/events.md §4.1)
	var bad := {}
	for s in 300:
		var en := eng(db, s)
		en.level = 0
		var ev := en.base_event("STD")
		var res: Dictionary = ev.res
		if ev.weapon == "" and ev.drone == "" and ev.augment == "":
			if res.scrap < 7 or res.scrap > 10:
				bad["standard LOW scrap in [7, 10] at L0"] = res.scrap
			var nz := ["fuel", "missiles", "drones"].filter(func(k): return res[k] != 0)
			if nz.size() != 2:
				bad["standard: two different resources"] = res
			if res.fuel != 0 and (res.fuel < 1 or res.fuel > 3):
				bad["standard fuel LOW 1-3"] = res.fuel
			if res.missiles != 0 and (res.missiles < 1 or res.missiles > 2):
				bad["standard missiles LOW 1-2"] = res.missiles
		var fh := eng(db, s).base_event("FUELH")
		if fh.res.fuel < 3 or fh.res.fuel > 6 or fh.res.scrap < int(1.3 * 15) or fh.res.scrap > int(1.55 * 15):
			bad["fuel HIGH: fuel 3-6, scrap 19-23"] = fh.res
		var easy := eng(db, s)
		easy.difficulty = EventEngine.Difficulty.EASY
		var es := easy.base_event("STD")
		if es.weapon == "" and es.drone == "" and es.augment == "" and (es.res.scrap < 10 or es.res.scrap > 14):
			bad["easy: scrap uses L+1 (10-14)"] = es.res.scrap
		var hard := eng(db, s)
		hard.difficulty = EventEngine.Difficulty.HARD
		hard.level = 2
		var hs := hard.base_event("STD")
		if hs.weapon == "" and hs.drone == "" and hs.augment == "" and (hs.res.scrap < 10 or hs.res.scrap > 14):
			bad["hard: scrap uses L-1 (L2 -> 10-14)"] = hs.res.scrap
		var rl := eng(db, s).base_event("RANDLV")
		if not int(rl.auto_reward[1]) in [0, 1, 2]:
			bad["MEDIUM = RANDOM level"] = rl.auto_reward
	check("reward ranges over 300 seeds (failures)", bad, {})
	var levels := {}
	for s in 60:
		levels[int(eng(db, s).base_event("RANDLV").auto_reward[1])] = true
	check("level 'MEDIUM' is RANDOM (all 3 tiers seen)", levels.size(), 3)
	var unk := eng(db, 1).base_event("UNKNOWN")
	check("unknown reward type gives nothing", [unk.res.scrap, unk.res.fuel, unk.weapon], [0, 0, ""])
	var ow := eng(db, 1).base_event("OVERWRITE")
	check("autoReward fuel_only overwrites fuel, keeps item_modify scrap", [ow.res.scrap, ow.res.fuel >= 1
		and ow.res.fuel <= 3], [100, true])
	check("item_modify values", [eng(db, 1).base_event("MOD").res.fuel, eng(db, 1).base_event("MOD").res.scrap],
		[-3, 10])
	check("explicit weapon: reward item step skipped", eng(db, 1).base_event("HAS_ITEM").weapon, "LASER_BURST_1")
	_auto_reward_item_checks(db)
	var w := eng(db, 5)
	var item := w.random_item("weapon")
	check("random weapon has rarity > 0", int(db.rarity.weapon.get(item, 0)) > 0, true)

	# --- choice filtering and application (RunState over a custom engine)
	var r := RunState.new()
	r.engine = eng(db, 11)
	r.ship = ShipState.new("PLAYER_SHIP_HARD", true)
	r.ship.fuel = 16
	r.ship.scrap = 30
	r.show_event(r.engine.base_event("CHOICES"))
	var texts := r.dialog_choices.map(func(v): return v.text)
	check("req lvl 3 removed (Kestrel shields 2)", "needs shields 3" in texts, false)
	check("req met kept", "shields ok" in texts, true)
	check("max_lvl below level removed", "max 1" in texts, false)
	check("max_group: last qualifying wins", ["group first" in texts, "group last" in texts], [false, true])
	var by := {}
	for v in r.dialog_choices:
		by[v.text] = v
	check("met req is blue", by["shields ok"].blue, true)
	check("plain choice not blue", by["plain"].blue, false)
	check("unaffordable greyed", by["too expensive"].enabled, false)
	check("steal never greyed", by["steal"].enabled, true)
	check("preview shown", by["plain"].preview, "[Scrap: +7]")
	check("preview as ResourceBox amounts", by["plain"].preview_res, {"scrap": 7})
	check("ResourceBox: 32 px icon + number, advance 45 / 50 (+5 negative)",
		[ResourceBox.advance(7), ResourceBox.advance(15), ResourceBox.advance(-15)], [45, 50, 55])
	check("ResourceBox size for +7 scrap", ResourceBox.measure({"scrap": 7}), Vector2(55, 32))
	_reward_box_checks()
	var idx: int = r.dialog_choices.find(by["too expensive"])
	check("greyed choice refused", r.choose(idx), false)
	var scrap0 := r.ship.scrap
	check("choose plain", r.choose(r.dialog_choices.find(by["plain"])), true)
	check("sub-event shown", r.dialog.text, "next")
	check("sub-event reward listed, not applied while its box is open", [r.dialog_rewards, r.ship.scrap - scrap0],
		[[["scrap", 7]], 0])
	r.choose(0)  # continue
	check("continue applies it (PauseLoop -> ModifyResources)", r.ship.scrap - scrap0, 7)
	check("empty event closes the box", r.phase, RunState.Phase.IDLE)
	_timing_checks(db)
	r.ship.scrap = 0
	r.show_event(r.engine.base_event("ALLGREY"))
	check("all greyed -> first enabled", r.dialog_choices.map(func(v): return v.enabled), [true, false])
	_no_text_checks(r)
	_boarder_checks(r)

	_crew_choice_preview()
	_status_clear_checks()

	# --- the user's data
	var real := EventDB.shared()
	check("data: START_GAME, DESTROYED_DEFAULT, PIRATE ship", [real.events.has("START_GAME"),
		real.lists.has("DESTROYED_DEFAULT"), real.ships.has("PIRATE")], [true, true, true])
	check("data: dlcEventsOverwrite OVERRIDE_ lists loaded (%d events)" % real.events.size(), real.lists.has("OVERRIDE_HOSTILE_PIRATE") and real.events.size() > 400, true)
	var re := EventEngine.new(real)
	re.rng.seed = 4
	var dd := re.base_event("DESTROYED_DEFAULT")
	check("DESTROYED_DEFAULT: MED standard reward", dd.auto_reward.size() == 2 and dd.auto_reward[0] == "standard"
		and dd.auto_reward[1] == 1, true)
	var seeded_a := re.base_event("DESTROYED_DEFAULT", 777)
	var seeded_b := re.base_event("DESTROYED_DEFAULT", 777)
	check("ship-seeded outcome event reproducible", seeded_a.res, seeded_b.res)
	var ships := 0
	for s in 40:
		re.rng.seed = s
		var h := re.base_event("HOSTILE1")
		if not h.ship.is_empty():
			ships += 1
	check("HOSTILE1 events bring ships (%d/40)" % ships, ships > 10, true)



## When the effects apply (rules/events.md §3.4): UpdateLocation's (hull damage, ...) when the box opens,
## ModifyResources' (resources, items, ...) when a choice is picked; the reward box lists the event before it is
## applied (raw amounts); the next box's affordability sees the totals after the parent's resources.
## GenerateReward (005bbae0) item rewards: every item step comes with scrap@level (drawn after the item); a
## standard / stuff that turns into `item` (3% / 6%) keeps its two resources and re-rolls the scrap at the level;
## an event that already grants an item stops before the item step (no scrap from a `weapon` reward). The reward box
## lists the scrap with the item, and Continue applies it once.
func _auto_reward_item_checks(db: EventDB) -> void:
	print("autoReward item rewards")
	var bad := {}
	for s in 100:
		var it := eng(db, s).base_event("ITEMR")
		var kinds := ["weapon", "drone", "augment"].filter(func(k): return String(it[k]) != "")
		if kinds.size() != 1 or it.res.scrap < int(0.8 * 15) or it.res.scrap > int(1.3 * 15):
			bad["item MED: one item + scrap 12-19"] = [kinds, it.res]
		var wr := eng(db, s).base_event("WEAPR")
		if wr.weapon == "" or wr.res.scrap < int(0.5 * 15) or wr.res.scrap > int(0.7 * 15):
			bad["weapon LOW: weapon + scrap 7-10"] = [wr.weapon, wr.res]
	check("item / weapon rewards carry scrap (100 seeds, failures)", bad, {})
	var hi := eng(db, 1).base_event("HAS_ITEM")
	check("explicit weapon: weapon reward stops before the item step (no scrap)", [hi.weapon, hi.res.scrap],
		["LASER_BURST_1", 0])
	# standard -> item (3%): find a seed, check scrap + two resources + one item.
	var seed := -1
	var ev := {}
	for s in 2000:
		var e := eng(db, s).base_event("STDM")
		if e.weapon != "" or e.drone != "" or e.augment != "":
			seed = s
			ev = e
			break
	check("standard -> item happens (seed found)", seed >= 0, true)
	if seed < 0:
		return
	var nz := ["fuel", "missiles", "drones"].filter(func(k): return int(ev.res[k]) != 0)
	check("standard -> item: scrap@MED kept (12-19)", ev.res.scrap >= 12 and ev.res.scrap <= 19, true)
	check("standard -> item: two LOW resources kept", nz.size(), 2)
	var kind := "weapon" if ev.weapon != "" else ("drone" if ev.drone != "" else "augment")
	var r := RunState.new()
	r.engine = eng(db, 3)
	r.ship = ShipState.new("PLAYER_SHIP_HARD", true)
	r.ship.scrap = 10
	var scrap0 := r.ship.scrap
	r.show_event(ev)
	var listed := r.dialog_rewards.filter(func(x): return x[0] == "scrap")
	check("box lists the scrap with the item", [listed, r.dialog_rewards.any(func(x): return x[0] == kind)],
		[[["scrap", int(ev.res.scrap)]], true])
	check("scrap pending while the box is open", r.ship.scrap, scrap0)
	r.choose(0)
	check("Continue applies the scrap once", r.ship.scrap - scrap0, int(ev.res.scrap))
	check("box closed", r.phase, RunState.Phase.IDLE)
	# The user's data: DESTROYED_DEFAULT (MED standard) turned into an item keeps its scrap.
	var re := EventEngine.new(EventDB.shared())
	var found := false
	for s in 3000:
		re.rng.seed = s
		var dd := re.base_event("DESTROYED_DEFAULT")
		if dd.weapon != "" or dd.drone != "" or dd.augment != "":
			found = true
			check("data: DESTROYED_DEFAULT item outcome also gives scrap (seed %d)" % s, int(dd.res.scrap) > 0, true)
			break
	check("data: DESTROYED_DEFAULT item outcome found", found, true)


func _timing_checks(db: EventDB) -> void:
	print("Effect timing: box open vs choice")
	var r := RunState.new()
	r.engine = eng(db, 3)
	r.ship = ShipState.new("PLAYER_SHIP_HARD", true)
	r.ship.fuel = 5
	r.ship.scrap = 10
	AugmentRule.add(r.ship, "SCRAP_COLLECTOR")
	var hull0 := r.ship.hull
	var w0 := r.ship.weapons.size() + r.cargo.filter(func(n): return n != "").size()
	r.show_event(r.engine.base_event("TIMING"))
	check("open: hull damage applied (UpdateLocation)", r.ship.hull, hull0 - 3)
	check("open: resources / weapon pending", [r.ship.scrap, r.ship.fuel,
		r.ship.weapons.size() + r.cargo.filter(func(n): return n != "").size()], [10, 5, w0])
	check("open: reward box = the event's raw amounts (no augment bonus)", r.dialog_rewards,
		[["fuel", -2], ["scrap", 12], ["weapon", "LASER_BURST_1"], ["hull", -3]])
	check("open: 'buy' (20 scrap) greyed on the pre-reward total", r.dialog_choices[0].enabled, false)
	check("greyed: refused", r.choose(0), false)
	r.choose(1)  # leave -> empty event: no box
	check("choice: resources applied once (scrap +12 x 1.1 = 13)", [r.ship.scrap, r.ship.fuel], [23, 3])
	check("choice: weapon received", r.ship.weapons.size() + r.cargo.filter(func(n): return n != "").size(), w0 + 1)
	check("choice: hull not hit twice", r.ship.hull, hull0 - 3)
	check("closed", r.phase, RunState.Phase.IDLE)
	# A box whose only choice is Continue: the pending resources apply on Continue.
	r.show_event(r.engine.base_event("MOD"))
	check("single continue: pending while open", [r.dialog_choices.size(), r.ship.fuel], [1, 3])
	r.choose(0)
	check("single continue: applied on Continue", [r.ship.fuel, r.phase], [0, RunState.Phase.IDLE])


## An event (choice outcome) whose main text is empty opens no box (ChoiceBox::SetChoices 004edfb0: bOpen = false
## for mainText ""); its effects still apply. Then the user's data: every outcome our engine resolves to an empty
## text has no <text> in the XML (no unresolved id / list) and no choices of its own.
func _no_text_checks(r: RunState) -> void:
	print("Outcome events without text (no box)")
	r.enemy = {"hostile": false, "done": false}
	r.show_event(r.engine.base_event("REFUSE"))
	check("refuse: box with 3 choices", [r.phase, r.dialog_choices.size()], [RunState.Phase.DIALOG, 3])
	check("never: no text, no box", [r.choose(0), r.phase, r.dialog.is_empty()], [true, RunState.Phase.IDLE, true])
	check("never: the ship turns hostile", r.enemy.hostile, true)
	r.enemy = {"hostile": false, "done": false}
	r.show_event(r.engine.base_event("REFUSE"))
	var fuel0 := r.ship.fuel
	r.choose(1)
	check("trade: no box, fuel applied", [r.phase, r.ship.fuel - fuel0], [RunState.Phase.IDLE, 4])
	r.show_event(r.engine.base_event("REFUSE"))
	r.choose(2)
	check("talk: text -> box with one continue", [r.phase, r.dialog.text, r.dialog_choices.size(),
		r.enemy.hostile], [RunState.Phase.DIALOG, "they listen", 1, true])
	r.choose(0)
	r.enemy = {}
	var real := EventDB.shared()
	var re := EventEngine.new(real)
	re.rng.seed = 7
	var slaver := re.base_event("PIRATE_SLAVER")
	var refuse: Dictionary = slaver.choices[1].event
	check("data: PIRATE_SLAVER refuse outcome has no text, only the hostile flip", [refuse.text,
		refuse.ship.get("hostile_only", false), bool(refuse.ship.get("hostile", false))], ["", true, true])
	var bad := []
	var seen := [0]
	for n in real.events:
		re.clear_sector()  # unique events / text lists never run out during the scan
		_scan_outcomes(re, re.base_event(n), String(n), 0, bad, seen)
	check("data: %d text-less outcomes, none with own choices or an unresolved text" % seen[0], bad, [])
	check("data: some text-less hostile outcomes exist", seen[0] > 20, true)


func _scan_outcomes(re: EventEngine, ev: Dictionary, path: String, depth: int, bad: Array, seen: Array) -> void:
	if ev.is_empty() or depth > 6:
		return
	if String(ev.text) == "" and ev.get("content", false):
		seen[0] += 1
		if ev.choices.size() != 1 or not ev.choices[0].event.is_empty():
			bad.append(path + ": choices behind a text-less event")
	elif String(ev.text).begins_with("event_") or String(ev.text).begins_with("text_"):
		bad.append(path + ": unresolved text id " + String(ev.text))
	for i in ev.choices.size():
		_scan_outcomes(re, ev.choices[i].event, "%s/c%d" % [path, i + 1], depth + 1, bad, seen)


## <boarders> (WorldManager::AddBoarders / CompleteShip::AddBoarders) and a choice outcome's <environment>.
func _boarder_checks(r: RunState) -> void:
	r.ship = ShipState.new("PLAYER_SHIP_HARD", true)
	r.hazard = null
	var hull0 := r.ship.hull
	check("boarders: 2 placed", r.add_boarders({"amount": 2, "race": "mantis", "breach": false}), 2)
	var b := r.ship.intruders()
	check("boarders: same room, enemy mantis", [b[0].room == b[1].room, b[0].race, b[0].player_owned],
		[true, "mantis", false])
	check("boarders: teleport-arrive animation, no hull damage", [r.ship.teleporting.has(b[0]),
		r.ship.teleporting.has(b[1]), r.ship.hull], [true, true, hull0])
	check("intruder alarm waits for the arrival animation", CommandHud.intruders_arrived(r.ship), false)
	Combat._update_event_arrivals(r.ship, 0.3)
	check("still materialising at 0.3 s", r.ship.teleporting.has(b[0]), true)
	Combat._update_event_arrivals(r.ship, 0.3)
	check("arrived after 0.5 s -> intruder alarm", [r.ship.teleporting.has(b[0]),
		CommandHud.intruders_arrived(r.ship)], [false, true])
	_later_beacon_checks(r)
	var br := ShipState.new("PLAYER_SHIP_HARD", true)
	r.ship = br
	check("breach boarder placed", r.add_boarders({"amount": 1, "race": "anaerobic", "breach": true}), 1)
	var lan: CrewMember = br.intruders()[0]
	check("breach: no animation, a breach in its room, 1 hull damage", [br.teleporting.is_empty(),
		br.breaches.has(lan.room), br.hull], [true, true, hull0 - 1])
	for i in 14:
		r.add_boarders({"amount": 1, "race": "human", "breach": false})
	check("15 intruders aboard", br.intruders().size(), 15)
	check("no boarders added at 15 intruders", r.add_boarders({"amount": 2, "race": "human"}), 0)
	check("amount 0 adds nothing", r.add_boarders({"amount": 0, "race": "human"}), 0)
	# Super shield: the event text gets the intruder_energy line; the reward box gets the intruder alert.
	r.ship = ShipState.new("PLAYER_SHIP_HARD", true)
	r.ship.super_shield = 3
	var ev := r.engine.new_event("BOARD_TEST")
	ev.text = "boarded"
	ev.content = true
	ev.boarders = {"amount": 2, "race": "ghost", "breach": false}
	ev.environment = HazardRule.Env.ASTEROIDS
	r.show_event(ev)
	check("super shield: intruder_energy appended", r.dialog.text,
		"boarded \n\n" + r.engine.tr_text("intruder_energy"))
	check("boarders listed in the rewards", r.dialog_rewards.has(["boarders", 2]), true)
	check("ghost boarders: 50 HP", r.ship.intruders().map(func(c): return c.max_hp), [50.0, 50.0])
	check("choice outcome environment starts the hazard", r.hazard != null and r.hazard.env == 1, true)
	r.hazard = null


## Event power status lifetime (rules/events.md "Status effects: lifetime"): WorldManager::ClearLocation ->
## ShipManager::ClearStatus() clears every system's status on the jump; WorldManager::OnLoop with no hostile ship
## clears only oxygen / piloting / engines (ClearStatus(2), (6), (1)); the new location's nebula / storm status
## is applied after the clear.
func _status_clear_checks() -> void:
	print("Event status lifetime")
	var r := RunState.new_run(4242)
	for i in 10:
		if r.phase == RunState.Phase.DIALOG:
			r.choose(maxi(r.dialog_choices.find_custom(func(v): return v.enabled), 0))
		elif r.phase == RunState.Phase.MESSAGE:
			r.apply(RunIntent.make(RunIntent.CONTINUE))
	var ps := r.ship
	var wl := ps.sys("weapons").get_level()
	# NEBULA_SLUG_FAKE_STORE_LIST, event 2: a hostile jelly ship, a slug boarder, weapons limited to 0.
	var node: XmlNode = r.engine.db.lists["NEBULA_SLUG_FAKE_STORE_LIST"][1]
	var ev := r.engine.create_event(node, "NEBULA_SLUG_FAKE_STORE_LIST_inline", 0)
	check("  slug fake store #2: limit weapons 0", ev.status, [{"type": "limit", "target": "player",
		"system": "weapons", "amount": 0}])
	r.show_event(ev)
	check("  weapons limited to 0 (all bars lost), hostile ship", [ps.sys("weapons").power_loss,
		ps.sys("weapons").max_power(), r.has_hostile()], [wl, 0, true])
	for i in 10:
		r.tick(0.1)
	check("  still limited during the fight", ps.sys("weapons").max_power(), 0)
	r.enemy.done = true  # the fight is over (ship destroyed / gone)
	r.tick(0.1)
	check("  fight over: weapons are not in the safe partial clear (still limited)", ps.sys("weapons").max_power(), 0)
	var dest := int(r.map.links_of(r.current_beacon)[0])
	var plain := r.engine.new_event("STATUS_TEST_PLAIN")
	plain.text = "nothing"
	plain.content = true
	r.map.beacons[dest].event = plain
	r.map.beacons[dest].nebula = false
	r.jump_to(dest)
	check("  after the jump: weapons limit gone (ClearLocation -> ClearStatus)", [ps.sys("weapons").power_loss,
		ps.sys("weapons").max_power()], [0, wl - ps.sys("weapons").damage])
	check("  weapons are not re-powered by ClearStatus (power 0 kept)", ps.weapons_power_used(), 0)

	# Safe partial clear: oxygen / piloting / engines when no hostile ship, even in a hostile environment.
	if r.phase == RunState.Phase.DIALOG:
		r.choose(0)
	var eng_sys := ps.sys("engines")
	var eng_pow := eng_sys.power
	var lim := r.engine.new_event("STATUS_TEST_LIMITS")
	lim.text = "limits"
	lim.content = true
	for sid in ["engines", "oxygen", "pilot", "shields", "weapons"]:
		lim.status.append({"type": "limit", "target": "player", "system": sid, "amount": 0})
	lim.ship = {"template": "PIRATE", "node": r.engine.db.ships["PIRATE"], "hostile": true, "seed": 3}
	r.show_event(lim)
	var lost := func(): return ["engines", "oxygen", "pilot", "shields", "weapons"].map(
		func(s): return ps.sys(s).power_loss > 0)
	check("  limits applied with a hostile ship", [lost.call(), r.has_hostile()],
		[[true, true, true, true, true], true])
	if r.phase == RunState.Phase.DIALOG:
		r.choose(0)
	r.tick(0.1)
	check("  hostile ship: nothing cleared per frame", lost.call(), [true, true, true, true, true])
	r.hazard = HazardRule.create(HazardRule.Env.SUN, 2, 4, 2)
	r.enemy.hostile = false
	check("  sun beacon: hostile environment, not FTL-safe", [r.hostile_environment(), r.ftl_safe()], [true, false])
	r.tick(0.1)
	check("  no hostile ship -> ClearStatus(2/6/1): oxygen, piloting, engines only", lost.call(),
		[false, false, false, true, true])
	check("  engines re-powered by CheckForRepower", eng_sys.power, eng_pow)
	r.hazard = null
	r.env = -1

	# Nebula / storm status after arrival: applied after the jump's clear.
	var neb := int(r.map.links_of(r.current_beacon)[0])
	r.map.beacons[neb].event = plain.duplicate(true)
	r.map.beacons[neb].nebula = true
	r.map.beacons[neb].visited = 0
	r.jump_to(neb)
	var sl := ps.sys("sensors").get_level() if ps.sys("sensors") else 0
	check("  nebula arrival: sensors lost, old shields / weapons limits gone", [ps.sys("sensors").power_loss if
		ps.sys("sensors") else 0, ps.sys("shields").power_loss, ps.sys("weapons").power_loss], [sl, 0, 0])
	if r.phase == RunState.Phase.DIALOG:
		r.choose(0)
	for i in 5:
		r.tick(0.1)
	check("  safe in the nebula: sensors stay lost (not in the partial clear)", ps.sys("sensors").power_loss if
		ps.sys("sensors") else 0, sl)
	var storm := int(r.map.links_of(r.current_beacon)[0])
	var st_ev := plain.duplicate(true)
	st_ev.environment = HazardRule.Env.STORM
	r.map.beacons[storm].event = st_ev
	r.map.beacons[storm].nebula = false
	r.map.beacons[storm].visited = 0
	r.jump_to(storm)
	check("  storm arrival: reactor divide 2, sensors lost", [ps.reactor_divide, ps.sys("sensors").power_loss if
		ps.sys("sensors") else 0], [2, sl])
	if r.phase == RunState.Phase.DIALOG:
		r.choose(0)
	var calm := int(r.map.links_of(r.current_beacon)[0])
	r.map.beacons[calm].event = plain.duplicate(true)
	r.map.beacons[calm].nebula = false
	r.map.beacons[calm].visited = 0
	r.jump_to(calm)
	check("  leaving the storm: reactor divide and sensors loss cleared", [ps.reactor_divide,
		ps.sys("sensors").power_loss if ps.sys("sensors") else 0], [1, 0])
	# "clear" type: ShipManager::ClearStatus(system) on one system only.
	RunState.apply_status_to(ps, {"type": "limit", "system": "shields", "amount": 0})
	RunState.apply_status_to(ps, {"type": "limit", "system": "doors", "amount": 0})
	RunState.apply_status_to(ps, {"type": "clear", "system": "shields", "amount": 100})
	check("  clear shields: shields back, doors still limited", [ps.sys("shields").power_loss,
		ps.sys("doors").power_loss > 0], [0, true])


## Event boarders at a later beacon (rules/events.md "Ownership and later beacons", crew_ai.md "Retreat"): they are
## enemy-side intruders like any other, but CrewAI::ReadyForEvac tests each intruder's OWN boardingGoal.fHealthLimit
## (event boarders: BoardingGoal(2) = -100), so a new enemy with a teleporter pulls them back only on a forced
## evacuation (RequiredEvac), never because they are hurt.
func _later_beacon_checks(r: RunState) -> void:
	print("Event boarders at a later beacon")
	var ps: ShipState = r.ship
	var eb: Array = ps.intruders()
	check("  event boarders: BoardingGoal(2) limit -100", eb.map(func(c): return c.boarding_health_limit),
		[-100.0, -100.0])
	check("  crew default fHealthLimit 0.25 (CrewMember constructor)", CrewMember.new("human", false)
		.boarding_health_limit, 0.25)
	# The next beacon's enemy: sabotage AI with a teleporter (CrewAI::OnInit gives its crew BoardingGoal(1)).
	var es := ShipState.new("MANTIS_FIGHTER", false)
	es.crew[0].boarding_health_limit = -5.0
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var ai := ShipAI.new(es, rng)
	check("  sabotage ship: CrewAI::OnInit sets its crew to 0.25", es.crew[0].boarding_health_limit, 0.25)
	var fb := ShipState.new("FED_BOMBER", false)
	fb.crew[0].boarding_health_limit = -5.0
	var _fb_ai := ShipAI.new(fb, rng)
	check("  boardingAI 0: crew keep their goal", fb.crew[0].boarding_health_limit, -5.0)
	ai.target = ps
	es.opponent = ps
	ps.opponent = es
	for c in eb:
		c.hp = c.max_hp * 0.1
	check("  hurt event boarders: no retreat room", ShipAI.evac_room(ps, false), -1)
	ai.update_boarding()
	check("  new enemy does not retrieve hurt event boarders", ai.teleport_request >= 0, true)
	check("  ... and GetTeleportCommand does not retrieve", ai.get_teleport_command().get("mode", -1)
		!= TeleporterRule.RETRIEVE, true)
	# One of the new ship's own boarders (limit 0.25) at 20 % HP in another room is pulled back from its room.
	var other := -1
	for rm in ps.layout.rooms:
		if rm.id != eb[0].room:
			other = rm.id
			break
	var own := ps.add_crew("mantis", false, other)
	own.boarding_health_limit = 0.25
	own.hp = own.max_hp * 0.2
	check("  its own hurt boarder: retreat from that room", ShipAI.evac_room(ps, false), own.room)
	ai.update_boarding()
	check("  evac request -1 at that room", [ai.teleport_request, ai.teleport_target], [-1, own.room])
	ps.crew.erase(own)
	# Forced evacuation (surrender): the first intruder in the crew list, the event boarders included.
	ai.teleport_request = 0
	ai.surrendered = true
	check("  forced (RequiredEvac): first intruder's room", ShipAI.evac_room(ps, ai.required_evac()), eb[0].room)
	ai.update_boarding()
	check("  surrendered enemy retrieves from the event boarders' room", [ai.teleport_request, ai.teleport_target],
		[-1, eb[0].room])
	ai.surrendered = false
	ai.teleport_request = 0
	check("  limit not saved (reload: constructor default)", ShipSave.crew_snapshot(eb[0]).p.has(
		"boarding_health_limit"), false)
	for c in eb:
		c.hp = c.max_hp
	ps.opponent = null


## Event reward box items (ChoiceBox::RenderResources): weapon / drone / augment icon + name, alert line.
func _reward_box_checks() -> void:
	print("Reward box items (RenderResources)")
	var lay := ResourceBox.layout({"scrap": 7, "weapon": "MISSILES_2_PLAYER"}, false)
	var kinds := (lay.ops as Array).map(func(o): return o[1])
	check("  weapon: icon + title after the resources", kinds, ["res", "weapon", "text"])
	check("  weapon title is the blueprint title", lay.ops[2][3], FtlData.blueprint_title("MISSILES_2_PLAYER", "weapon"))
	var d := WeaponIcon.weapon_dims("MISSILES_2_PLAYER")
	check("  weapon icon after scrap (5 + 45) + 20, centred on its rotated width",
		lay.ops[1][3], Vector2(70 + int(d.x) / 2, 16))
	check("  row height max(32, art h + 9)", lay.size.y, maxf(32, d.y + 9))
	check("  item only (no resources): starts at row_x 5",
		ResourceBox.layout({"augment": "NANO_MEDBAY"}, false).ops[0][4], Vector2(5, 9))
	check("  augment label", ResourceBox.layout({"augment": "NANO_MEDBAY"}, false).ops[0][3], "Augment:")
	var dl := ResourceBox.layout({"drone": "REPAIR"}, false)
	check("  crew-like drone: portrait op", dl.ops[0][1], "drone")
	var al := ResourceBox.layout({"weapon": "BEAM_1", "alerts": [["3 damage to your hull", false]]}, false)
	var last: Array = al.ops[al.ops.size() - 1]
	check("  alert line centred under the items, 28 px lower", [last[1], last[4].y], ["ctext", 37.0])
	check("  alert red when only bad", last[5], "loss")
	check("  box height = first row + 24", al.size.y, ResourceBox.layout({"weapon": "BEAM_1"}, false).size.y + 24)
	var mixed := ResourceBox.layout({"alerts": [["a", true], ["b", false]]}, false)
	check("  alerts alone: left at 30, white when mixed, joined by 5 spaces",
		[mixed.ops[0][4].x, mixed.ops[0][5], mixed.ops[0][3]], [30.0, "white", "a     b"])
	check("  choice box hides the alert line", ResourceBox.is_empty({"alerts": [["a", true]]}, true), true)
	var cb := ResourceBox.layout({"scrap": 7, "weapon": "BEAM_1"}, true)
	check("  choice box: items on a second row", cb.ops[1][3].y > 32, true)
	var box := EventBox.new()
	var res := box._reward_resources([["cargo", "BEAM_1"], ["hull", -3], ["boarders", 2]], {"modify_pursuit": -1})
	check("  cargo weapon shown as the weapon", res.get("weapon", ""), "BEAM_1")
	check("  alerts: intruders, fleet delayed, damage", (res.alerts as Array).map(func(a): return a[0]),
		[FtlData.tr_id("intruder_alert"), FtlData.tr_id("fleet_delayed_1"), "3 damage to your hull"])
	box.free()


## ChoiceBox::SetChoices copies each choice event's ResourceEvent (its CrewBlueprint already made) and
## RenderResources(choice = true) shows a gained crew member: the choice names who joins (icon, long name, skills).
## TAVERN_HIRE (data): "Hire a crewmember." twice, each with its own mercenary.
func _crew_choice_preview() -> void:
	print("Choice preview: crew to hire (TAVERN_HIRE)")
	var r := RunState.new_run(11)
	for i in 10:
		if r.phase == RunState.Phase.DIALOG:
			r.choose(0)
		elif r.phase == RunState.Phase.MESSAGE:
			r.apply(RunIntent.make(RunIntent.CONTINUE))
	r.enemy = {}
	r.ship.scrap = 200
	var tev := r.engine.base_event("TAVERN_HIRE", 5)
	if tev.is_empty():  # a unique event the sector map already placed
		r.engine.used_unique.erase("TAVERN_HIRE")
		tev = r.engine.base_event("TAVERN_HIRE", 5)
	r.show_event(tev)
	check("tavern box open with 3 choices", [r.phase, r.dialog_choices.size()], [RunState.Phase.DIALOG, 3])
	var p0: Dictionary = r.dialog_choices[0].preview_res
	var p1: Dictionary = r.dialog_choices[1].preview_res
	check("hire choices preview the scrap cost and one crew member", [int(p0.get("scrap", 0)) < 0,
		(p0.get("crew", []) as Array).size(), (p1.get("crew", []) as Array).size()], [true, 1, 1])
	var c0: Dictionary = p0.crew[0]
	check("  the crew item has a name and a race", [String(c0.name) != "", String(c0.race) != "", c0.lost],
		[true, true, false])
	check("  drawn on the choice's resource box (second row)", ResourceBox.layout(p0, true).size.y > 32, true)
	check("don't-hire choice: no box", r.dialog_choices[2].preview_res.is_empty(), true)
	var n := r.ship.crew.size()
	r.choose(0)
	var joined: CrewMember = r.ship.crew[r.ship.crew.size() - 1] if r.ship.crew.size() > n else null
	check("the previewed crew member is the one who joins", [joined != null, joined.display_name() if joined else "",
		joined.race if joined else ""], [true, String(c0.name), String(c0.race)])
