extends SceneTree

class FakePlugin:
	extends RefCounted
	var calls := []
	var replies := []

	func poll(_active: bool) -> String:
		if replies.is_empty():
			return ""
		return str(replies.pop_front())

	func restore() -> void:
		calls.append(["restore"])

	func pickSongs():
		calls.append(["songs"])

	func cancelScan():
		calls.append(["cancel"])

	func removeSong(id):
		calls.append(["remove",id])

	func refresh() -> void:
		pass

	func choose() -> void:
		calls.append(["choose"])

	func prepare(uri: String) -> void:
		calls.append(["prepare", uri])

	func thumbnail(uri: String) -> bool:
		calls.append(["thumbnail", uri])
		return true

func test_library(g):
	var cfg=g.config
	g.config=ConfigFile.new()
	for i in 3:g.config.set_value("best",g.tracks[i].id,[25,50,100][i])
	g.migrate_scores()
	for i in 3:assert(g.progress(i)==i+1)
	g.config=cfg
	var fake:=FakePlugin.new()
	g.plugin=fake
	g.home()
	set_viewport(g,400,860)
	g.scanning=false
	g.warm_cursor=-1
	g.busy=false
	touch_at(g,g.song_btn_rect().get_center())
	assert(fake.calls.back()==["songs"])
	g.receive({"denied":true})
	assert(not g.scanning and not g.busy and "access" in g.message)
	touch_at(g,g.rescan_btn_rect().get_center())
	assert(fake.calls.back()==["restore"])
	touch_at(g,g.cancel_btn_rect().get_center())
	assert(fake.calls.back()==["cancel"])
	var page:=[]
	for n in 5000:
		page.append({"id":str(n),"name":"Track %d.mp3"%n,"artist":"String quartet" if n==1 else "Test"})
	g.receive({"items":page})
	g.receive({"items":[page[0],page[1]],"first":false})
	assert(g.tracks.size()==5003)
	g.search_query="quartet"
	assert(g.visible_track_indices()==[4])
	touch_at(g,g.sort_btn_rect().get_center())
	assert(g.sort_mode==1)
	var remove:Vector2=g.track_remove_rect(g.track_card_rect(0),4).get_center()
	touch_at(g,remove)
	touch_at(g,remove)
	assert(fake.calls.back()==["remove","1"] and g.tracks.size()==5002)
	assert(g.visible_track_indices().is_empty())
	g.plugin=null
	g.search_query=""
	g.sort_mode=0
	g.warm_cursor=-1
	g.receive({"items":[]})
	return true

func test_mapping(stage):
	for length in [35,1600,30000]:
		var energy:=PackedFloat32Array()
		var flux:=PackedFloat32Array()
		for i in length:
			var period:=25 if i<length/2 else 18
			var accent:bool=i%period==0
			energy.append(1.0 if accent else .35)
			flux.append(.65 if accent else 0.0)
		var mapped=stage.map_beats(energy,flux,1.0,.02)
		assert(mapped.lanes.size()>=3)
		assert(mapped.lanes==stage.map_beats(energy,flux,1.0,.02).lanes)
		assert(mapped.times.size()==1+mapped.lanes.size()+mapped.holds.count(1))
		for j in range(1,mapped.times.size()):
			assert(mapped.times[j]-mapped.times[j-1]>.25)
		for j in range(1,mapped.lanes.size()):
			assert(mapped.lanes[j]!=mapped.lanes[j-1])
		if length>1000:
			assert(mapped.times[10]-mapped.times[9]>.42)
			assert(mapped.times[-5]-mapped.times[-6]<.42)
	return true

func _initialize():
	call_deferred("run_check")

func touch_at(stage, p: Vector2, id: int = 0):
	var down := InputEventScreenTouch.new()
	down.index = id
	down.position = p
	down.pressed = true
	stage._input(down)
	var up := InputEventScreenTouch.new()
	up.index = id
	up.position = p
	up.pressed = false
	stage._input(up)

func drag_touch(stage, from: Vector2, to: Vector2, id: int = 0):
	var down := InputEventScreenTouch.new()
	down.index = id
	down.position = from
	down.pressed = true
	stage._input(down)
	var move := InputEventScreenDrag.new()
	move.index = id
	move.position = to
	stage._input(move)
	var up := InputEventScreenTouch.new()
	up.index = id
	up.position = to
	up.pressed = false
	stage._input(up)

func settings_button(stage) -> Vector2:
	return stage.settings_btn_rect().get_center()

func folder_button(stage) -> Vector2:
	return stage.folder_btn_rect().get_center()

func row_button(stage, index: int) -> Vector2:
	return stage.play_btn_rect(stage.track_card_rect(index)).get_center()

func back_button(stage) -> Vector2:
	return stage.back_btn_rect().get_center()

func home_button(stage) -> Vector2:
	return stage.hud_back_rect().get_center()

func pause_button(stage) -> Vector2:
	return stage.hud_pause_rect().get_center()

func action_button(stage, slot: int, total: int) -> Vector2:
	return stage.action_btn_rect(slot, total).get_center()

func slider_point(stage, index: int, ratio: float) -> Vector2:
	var track: Rect2 = stage.slider_track_rect(index)
	return Vector2(track.position.x + clampf(ratio, 0, 1) * track.size.x, track.get_center().y)

func slide_slider(stage, index: int, from_ratio: float, to_x: float):
	var y: float = stage.slider_track_rect(index).get_center().y
	var down := InputEventScreenTouch.new()
	down.index = index + 1
	down.position = slider_point(stage, index, from_ratio)
	down.pressed = true
	stage._input(down)
	var move := InputEventScreenDrag.new()
	move.index = index + 1
	move.position = Vector2(to_x, y)
	stage._input(move)
	var up := InputEventScreenTouch.new()
	up.index = index + 1
	up.position = Vector2(to_x, y)
	up.pressed = false
	stage._input(up)

func set_viewport(stage, width: int, height: int):
	root.size = Vector2i(width, height)
	stage.fade = 0.0
	stage._process(0.0)

func note_position(stage, lane: int) -> Vector2:
	return Vector2((lane + 0.5) * stage.size.x / 4, (stage.HEAD + stage.pos - stage.row) * stage.size.y / 4)

func hit_at_head(stage, id: int):
	stage.pos = float(stage.row)
	var lane: int = stage.LANES[stage.score % 16]
	stage.press(id, note_position(stage, lane))

func reach_first_hold(stage):
	stage.settings = [3.0, 1.2, 0.0]
	stage.home()
	stage.begin(0)
	assert(stage.screen == "play" and stage.score == 1 and stage.row == 1)
	for id in range(1, 4):
		hit_at_head(stage, id)
		assert(stage.score == id + 1)
	assert(stage.holds.size() == 1 and stage.holds.has(3))
	assert(stage.row == 5 and stage.score == 4)
	return stage.holds[3].point

func test_import(stage):
	set_viewport(stage, 400, 860)
	stage.plugin = null
	stage.home()
	stage.busy = false
	stage.loading = -1
	stage.message = ""
	stage.selected = 0
	assert(stage.screen == "menu")
	assert(stage.tracks.size() == 3)
	assert(stage.message == "")
	var items := [
		{"id": "uri-1", "name": "Morning Glow.MP3"},
		{"id": "uri-2", "name": "UPPER.Mp3"},
		{"id": "uri-3", "name": "lowercase.mp3"},
		{"id": "uri-4", "name": "lossless.FLAC"},
		{"id": "uri-5", "name": "mixed.Flac"},
		{"id": "uri-6", "name": "notes.txt"},
		{"id": "uri-7", "name": "fake.mp3.flac"},
		{"id": "uri-8", "name": "My.Song.MP3"},
		{"id": "uri-9", "name": ".mp3"},
	]
	stage.receive({"items": items})
	assert(stage.tracks.size() == 3 + 4)
	assert(stage.message == "4 MP3 tracks")
	assert(stage.scroll == 0)
	var expected_names := ["Morning Glow", "UPPER", "lowercase", "My.Song"]
	var expected_uris := ["uri-1", "uri-2", "uri-3", "uri-8"]
	var source_names := ["Morning Glow.MP3", "UPPER.Mp3", "lowercase.mp3", "My.Song.MP3"]
	for i in expected_names.size():
		var track: Dictionary = stage.tracks[3 + i]
		assert(track.name == expected_names[i])
		assert(track.uri == expected_uris[i])
		assert(track.id == str(expected_uris[i]).sha256_text())
		assert(track.level == "Local")
		assert(track.colors == stage.PAIRS[source_names[i].hash() % 3])
	stage.receive({"error": true})
	assert(stage.message == "Cannot read music. Pick a local folder.")
	assert(not stage.busy)
	stage.receive({"items": []})
	assert(stage.tracks.size() == 3)
	assert(stage.message == "No MP3 files found. Choose another folder.")
	stage.busy = false
	stage.message = ""
	return true

func test_menus(stage):
	set_viewport(stage, 400, 860)
	stage.plugin = null
	stage.home()
	stage.busy = false
	stage.loading = -1
	stage.message = ""
	stage.selected = 0
	stage.settings = [3.0, 1.2, 0.0]
	touch_at(stage, folder_button(stage))
	assert(stage.message == "Folder access requires Android.")
	assert(not stage.busy)
	touch_at(stage, settings_button(stage))
	assert(stage.screen == "settings")
	slide_slider(stage, 0, 0.4, stage.size.x + 120.0)
	assert(is_equal_approx(stage.settings[0], 6.0))
	slide_slider(stage, 1, 0.3, -40.0)
	assert(is_equal_approx(stage.settings[1], 0.0))
	var delay_track: Rect2 = stage.slider_track_rect(2)
	slide_slider(stage, 2, 0.0, delay_track.position.x + delay_track.size.x * 0.35)
	assert(is_equal_approx(stage.settings[2], 175.0))
	slide_slider(stage, 2, 0.35, stage.size.x + 40.0)
	assert(is_equal_approx(stage.settings[2], 500.0))
	slide_slider(stage, 2, 1.0, -40.0)
	assert(is_equal_approx(stage.settings[2], 0.0))
	slide_slider(stage, 2, 0.0, delay_track.position.x + delay_track.size.x * 0.35)
	assert(is_equal_approx(stage.settings[2], 175.0))
	assert(stage.screen == "settings")
	touch_at(stage, back_button(stage))
	assert(stage.screen == "menu")
	touch_at(stage, settings_button(stage))
	assert(stage.screen == "settings")
	assert(is_equal_approx(stage.settings[0], 6.0))
	assert(is_equal_approx(stage.settings[1], 0.0))
	assert(is_equal_approx(stage.settings[2], 175.0))
	touch_at(stage, action_button(stage, 0, 1))
	assert(stage.screen == "menu")
	touch_at(stage, row_button(stage, 0))
	assert(stage.screen == "play" and stage.running and not stage.ended)
	assert(stage.selected == 0 and stage.score == 1 and stage.row == 1)
	touch_at(stage, pause_button(stage))
	assert(stage.screen == "pause" and stage.paused and stage.running)
	assert(stage.holds.is_empty())
	touch_at(stage, action_button(stage, 0, 2))
	assert(stage.screen == "play" and not stage.paused and stage.running)
	assert(not stage.music.stream_paused)
	var escape := InputEventKey.new()
	escape.keycode = KEY_ESCAPE
	escape.pressed = true
	stage._input(escape)
	assert(stage.screen == "pause" and stage.paused)
	stage._input(escape)
	assert(stage.screen == "play" and not stage.paused)
	touch_at(stage, pause_button(stage))
	touch_at(stage, action_button(stage, 1, 2))
	assert(stage.screen == "menu" and not stage.running and not stage.paused)
	touch_at(stage, row_button(stage, 1))
	assert(stage.selected == 1 and stage.screen == "play" and stage.score == 1)
	stage.finish()
	assert(stage.screen == "over" and stage.ended and not stage.running)
	assert(stage.best(1) >= 1)
	touch_at(stage, action_button(stage, 0, 2))
	assert(stage.screen == "play" and stage.running and stage.selected == 1)
	assert(stage.score == 1 and not stage.ended)
	stage.finish()
	touch_at(stage, action_button(stage, 1, 2))
	assert(stage.screen == "menu" and not stage.running)
	var fake := FakePlugin.new()
	stage.plugin = fake
	var local_items := []
	for i in 10:
		local_items.append({"id": "local-%d" % i, "name": "Track %02d.MP3" % i})
	stage.receive({"items": local_items})
	assert(stage.tracks.size() == 13)
	assert(stage.message == "10 MP3 tracks")
	var limit: float = stage.max_scroll()
	assert(limit > 600)
	drag_touch(stage, Vector2(stage.size.x * 0.5, 620), Vector2(stage.size.x * 0.5, 200))
	assert(is_equal_approx(stage.scroll, 420))
	drag_touch(stage, Vector2(stage.size.x * 0.5, 600), Vector2(stage.size.x * 0.5, -100))
	assert(is_equal_approx(stage.scroll, limit))
	drag_touch(stage, Vector2(stage.size.x * 0.5, 100), Vector2(stage.size.x * 0.5, 700))
	assert(is_equal_approx(stage.scroll, limit - 600))
	touch_at(stage, row_button(stage, 4))
	assert(stage.screen == "menu")
	assert(stage.busy and stage.loading == 4)
	assert(stage.message == "Reading audio and cover...")
	assert(fake.calls.size() == 1)
	assert(fake.calls[0][0] == "prepare" and fake.calls[0][1] == "local-1")
	stage.receive({"error": true})
	assert(not stage.busy and stage.message == "Cannot read music. Pick a local folder.")
	stage.receive({"items": local_items})
	assert(not stage.busy and stage.scroll == 0 and stage.tracks.size() == 13)
	stage.message = ""
	touch_at(stage, folder_button(stage))
	assert(stage.scanning and stage.message == "Scanning MP3 files...")
	assert(fake.calls.back()[0] == "choose")
	stage.receive({"items": local_items})
	assert(not stage.busy and stage.tracks.size() == 13)
	var prepare_calls := 0
	for call in fake.calls:
		if call[0] == "prepare":
			prepare_calls += 1
	stage.screen = "over"
	stage.selected = 4
	stage.music.stream = AudioStreamWAV.new()
	stage.chart = {"times": PackedFloat64Array([0,0.5]),"lanes":[1],"holds":[0]}
	stage.start(4)
	assert(stage.screen == "play" and stage.running and stage.selected == 4)
	assert(stage.score == 0)
	var after_prepare := 0
	for call in fake.calls:
		if call[0] == "prepare":
			after_prepare += 1
	assert(after_prepare == prepare_calls)
	stage.plugin = null
	stage.home()
	stage.busy = false
	stage.message = ""
	stage.selected = 0
	stage.settings = [3.0, 1.2, 0.0]
	return true

func exercise_shell(stage):
	stage.plugin = null
	stage.busy = false
	stage.message = ""
	stage.selected = 0
	stage.scroll = 0
	stage.settings = [3.0, 1.2, 0.0]
	stage.home()
	assert(stage.screen == "menu")
	var area = stage.play_area()
	assert(area.position.x >= 0 and area.position.y >= 0)
	assert(area.end.x <= stage.size.x and area.end.y <= stage.size.y)
	touch_at(stage, settings_button(stage))
	assert(stage.screen == "settings")
	slide_slider(stage, 0, 0.5, stage.size.x + 10)
	assert(is_equal_approx(stage.settings[0], 6.0))
	slide_slider(stage, 2, 0.5, -10)
	assert(is_equal_approx(stage.settings[2], 0.0))
	var done := action_button(stage, 0, 1)
	assert(done.x > 0 and done.x < stage.size.x and done.y > 0 and done.y < stage.size.y)
	touch_at(stage, done)
	assert(stage.screen == "menu")
	stage.settings[2] = 500.0
	touch_at(stage, row_button(stage, 0))
	assert(stage.screen == "play" and stage.running and stage.score == 1)
	assert(stage.selected == 0)
	touch_at(stage, pause_button(stage))
	assert(stage.screen == "pause" and stage.paused)
	assert(action_button(stage, 0, 2).y > 0 and action_button(stage, 0, 2).y < stage.size.y)
	touch_at(stage, action_button(stage, 0, 2))
	assert(stage.screen == "play" and not stage.paused)
	touch_at(stage,pause_button(stage))
	touch_at(stage,action_button(stage,1,2))
	assert(stage.screen == "menu" and not stage.running and not stage.paused)
	return true

func test_viewport_sizes(stage):
	stage.plugin = null
	for dims in [Vector2i(360, 780), Vector2i(390, 844), Vector2i(412, 915), Vector2i(768, 1024), Vector2i(1024, 768), Vector2i(800, 1280)]:
		root.size = dims
		stage.fade = 0.0
		stage._process(0.0)
		assert(stage.size == stage.get_viewport_rect().size)
		assert(stage.size.x >= 400.0 and stage.size.y >= 860.0)
		if not exercise_shell(stage):
			return false
	var logical_sizes := [Vector2(360, 640), Vector2(400, 860), Vector2(768, 1024), Vector2(1024, 768), Vector2(800, 1280)]
	root.size = Vector2i(400, 860)
	stage.fade = 0.0
	stage._process(0.0)
	for i in logical_sizes.size():
		stage.size = logical_sizes[i]
		if not exercise_shell(stage):
			return false
		if i == 0 or i == 3:
			stage.queue_redraw()
			await process_frame
	root.size = Vector2i(400, 860)
	stage.size = Vector2(400, 860)
	stage.fade = 0.0
	stage._process(0.0)
	assert(stage.size == Vector2(400, 860))
	if not exercise_shell(stage):
		return false
	stage.plugin = null
	stage.busy = false
	stage.message = ""
	stage.selected = 0
	stage.settings = [3.0, 1.2, 0.0]
	return true

func test_holds(stage):
	set_viewport(stage, 400, 860)
	stage.plugin = null
	var fixed = reach_first_hold(stage)
	if fixed == null:
		return false
	assert(is_equal_approx(stage.holds[3].until, 4.0))
	for frame in 18:
		stage._process(1.0 / 120.0)
	assert(stage.holds[3].point == fixed)
	assert(stage.running and stage.screen == "play")
	assert(absf(stage.pos - 3.4572) < 0.01)
	var unrelated := InputEventScreenDrag.new()
	unrelated.index = 7
	unrelated.position = Vector2(stage.size.x * 0.8, stage.size.y * 0.3)
	stage._input(unrelated)
	assert(stage.holds[3].point == fixed)
	var dragged := Vector2(stage.size.x * 0.36, stage.size.y * 0.72)
	var move := InputEventScreenDrag.new()
	move.index = 3
	move.position = dragged
	stage._input(move)
	for frame in 24:
		stage._process(1.0 / 120.0)
	assert(stage.holds[3].point == Vector2(fixed.x,dragged.y))
	assert(stage.running)
	var released := Vector2(stage.size.x * 0.42, stage.size.y * 0.71)
	var up := InputEventScreenTouch.new()
	up.index = 3
	up.position = released
	up.pressed = false
	stage._input(up)
	assert(stage.holds.is_empty() and stage.running)
	assert(stage.hits.back().release and stage.hits.back().point == Vector2(fixed.x,released.y))
	await process_frame
	stage._process(0.34)
	assert(stage.hits.is_empty())
	fixed = reach_first_hold(stage)
	if fixed == null:
		return false
	var early_up := InputEventScreenTouch.new()
	early_up.index = 3
	early_up.position = fixed
	early_up.pressed = false
	stage._input(early_up)
	assert(stage.screen == "over" and stage.ended and not stage.running)
	assert(stage.holds.is_empty() and stage.hits.is_empty())
	fixed = reach_first_hold(stage)
	if fixed == null:
		return false
	var cancel := InputEventScreenTouch.new()
	cancel.index = 3
	cancel.position = fixed
	cancel.pressed = false
	cancel.canceled = true
	stage._input(cancel)
	assert(stage.screen == "pause" and stage.paused)
	assert(stage.holds.is_empty())
	if reach_first_hold(stage) == null:
		return false
	stage.pause_game()
	assert(stage.screen == "pause" and stage.paused and stage.running)
	assert(stage.holds.is_empty())
	stage.back()
	assert(stage.screen == "play" and not stage.paused and stage.running)
	assert(stage.holds.is_empty())
	var ignored := InputEventScreenDrag.new()
	ignored.index = 3
	ignored.position = Vector2(stage.size.x * 0.3, stage.size.y * 0.7)
	stage._input(ignored)
	assert(stage.holds.is_empty())
	stage.home()
	for track in 3:
		stage.selected = track
		for i in range(24):
			assert(stage.is_hold(i) == (i % [8, 6, 5][track] == 3))
	stage.selected = 0
	stage.settings = [3.0, 1.2, 0.0]
	return true

func test_pacing(stage):
	set_viewport(stage, 400, 860)
	stage.plugin = null
	if reach_first_hold(stage) == null:
		return false
	stage._process(0.18)
	stage.pos = 4.0
	var fixed: Vector2 = stage.holds[3].point
	var up := InputEventScreenTouch.new()
	up.index = 3
	up.position = fixed
	up.pressed = false
	stage._input(up)
	stage._process(0.34)
	assert(stage.hits.is_empty() and stage.holds.is_empty() and stage.running)
	for hz in [60, 90, 120, 144]:
		stage.pos = 4.0
		for frame in range(hz / 2):
			stage._process(1.0 / hz)
		assert(is_equal_approx(stage.pos, 5.524))
	stage.press(5, Vector2.ZERO)
	assert(stage.ended and stage.screen == "over")
	return true

func fail_check(name: String):
	push_error("Check failed: " + name)
	quit(1)

func test_stages(g):
	g.plugin=null
	g.config=ConfigFile.new()
	g.settings=[3.0,1.2,0.0]
	for i in 3:
		g.begin(i)
		for level in 3:
			for j in range(g.note,32):
				g.pos=g.row
				g.press(j,Vector2((g.lane_at(j)+.5)*g.size.x/4,g.HEAD*g.size.y/4))
				if g.holds.has(j):
					g.pos=g.holds[j].until
					g.lift(j)
				g.check_rank()
				if level==0 and j in [10,21]:assert(g.rank_now==int((j+1)/11))
				if level==1 and j==15:assert(g.rank_now==4)
			assert(g.rank_now==[3,5,6][level])
			if level<2:
				assert(g.screen=="play" and is_equal_approx(g.break_left,0.85))
				g.pause_game()
				assert(g.screen=="pause" and g.paused)
				g._process(1)
				assert(is_equal_approx(g.break_left,0.85))
				g.back()
				assert(g.screen=="play" and not g.paused and is_equal_approx(g.break_left,0.85))
				for f in 50:g._process(1.0/60)
				assert(g.screen=="play" and g.stage_index==level and g.break_left>0)
				g._process(1.0/60)
				assert(g.screen=="play" and g.stage_index==level+1 and g.break_left<=0.00001)
				var before:float=g.pos
				var step:=1.0/60.0
				g._process(step)
				assert(is_equal_approx(g.pos-before,step*g.settings[0]*g.SPEED[g.stage_index]))
		assert(g.score==96 and g.screen=="victory" and g.progress(i)==6)
		g.home()
	return true

func run_check():
	var stage = load("res://Stage.tscn").instantiate()
	root.add_child(stage)
	stage.set_process(false)
	stage.settings = [3.0, 1.2, 0.0]
	if not test_mapping(stage):
		fail_check("beat mapping")
		return
	if not test_import(stage):
		fail_check("import")
		return
	if not test_menus(stage):
		fail_check("menus")
		return
	if not await test_viewport_sizes(stage):
		fail_check("viewport sizes")
		return
	if not await test_holds(stage):
		fail_check("holds")
		return
	if not test_library(stage):
		fail_check("library")
		return
	if not test_pacing(stage):
		fail_check("pacing")
		return
	if not test_stages(stage):
		fail_check("stages")
		return
	stage.running = false
	stage.music.stop()
	for voice in stage.voices:
		voice.stop()
	OS.delay_msec(180)
	stage.queue_free()
	await process_frame
	print("Contact and release passed")
	quit()
