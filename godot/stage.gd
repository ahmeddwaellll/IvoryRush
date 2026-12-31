extends Node2D

const NOTES = [64,71,68,73,71,66,69,68,61,68,76,75,71,68,66,63,
	64,68,71,78,76,73,69,71,68,64,66,73,71,63,66,64]
const LANES = [1,3,2,0,2,1,0,3,1,2,3,0,1,3,2,0]
const INK = Color("0b1125")
const SKY = Color("b3e9ff")
const BLUE = Color("2465ed")
const MINT = Color("69f5cc")
const HEAD = 2.32
const TITLE = ["Morning Glass","Blue Current","Midnight Rush"]
const TUNES = [NOTES,[57,64,69,72,71,64,67,62,59,66,74,71,67,62,64,60,57,60,64,71,76,72,67,69,65,62,59,67,64,62,60,55],[63,70,75,78,73,66,70,61,63,71,78,82,80,75,71,66,68,75,71,78,73,70,66,61,58,65,68,73,70,65,61,58]]
const PAIRS = [["ffbd86","964478"],["67ead3","17509b"],["eba8ff","5633b7"]]
var screen := "menu"
var config := ConfigFile.new()
var map_index:=ConfigFile.new()
var selected := 0
var tracks := []
var scroll := 0.0
var anchor := Vector2.ZERO
var pointer := -1
var origin := 0.0
var slider := -1
var fade := 0.0
var settings := [3.0,1.2,0.0]
var pending := []
var paused := false
var message := ""
var plugin
var busy := false
var loading := -1
var music := AudioStreamPlayer.new()
var interval := 0.5
var clock := 0.0
var completed := false
var size := Vector2(400,860)
var running := false
var ended := false
var score := 0
var pos := 0.0
var row := 0
var holds := {}
var hits := []
var finished_fingers := []
var sounds := {}
var voices := []
var styles := {}
var arcs:={}
var score_width:=96.0
var score_text := "0"
var wash := GradientTexture2D.new()
var safe_override := Vector4(-1,-1,-1,-1)

var analysis := Thread.new()
var track_index := {}
var cached_art := []
var latency := 0.0
var suspended_at := 0
var insets_at := -1
var insets_value := Vector4.ZERO
var density := 1.0
var search_query := ""
var search_focused := false
var sort_mode := 0
var confirm_remove := -1
var confirm_remove_at := 0

const SORT_LABELS = ["Order","Name","Rank","Best","Time"]
const GOLD = Color("ffda80")
const GOLD_DEEP = Color("f5b942")
const CORAL = Color("ff7b89")
const CARD_BG = Color("142038")
const CARD_SEL = Color("192744")
const BTN_SEC = Color("1d2c48")
const MUTED = Color("334366")
const STUDIO_VERSION = "v1.4.1"

const SPEED = [1.0,1.2,1.45]
var stage_index := 0
var rank_now := 0
var reward_time := 0.0
var break_left := 0.0
var max_combo := 0
var combo := 0
var precision := 0.0
var final_delay:=0.0
var animation_tick:=0.0
var scanning := false
var warm_cursor := -1
var autoplay := -1
var discarded := false
var failed_maps := 0

func import_action(action:String,i:int=-1):
	if plugin==null:
		message="Folder access requires Android."
		queue_redraw()
		return
	if action=="cancel":
		discarded=loading>=3
		warm_cursor=-1
		scanning=false
		autoplay=-1
		busy=false
		plugin.cancelScan()
		message="Import stopped."
	elif action=="remove":
		if i<3 or i>=tracks.size():return
		plugin.removeSong(tracks[i].uri)
		if i==loading:discarded=true
		elif i<loading:loading-=1
		if i<warm_cursor:warm_cursor-=1
		tracks.remove_at(i)
		track_index.clear()
		cached_art.clear()
		for j in range(3,tracks.size()):
			track_index[tracks[j].uri]=j
			if tracks[j].has("art"):cached_art.append(j)
		scroll=minf(scroll,max_scroll())
		message="Removed from library."
	else:
		warm_cursor=-1
		scanning=true
		message="Scanning MP3 files..."
		match action:
			"song":plugin.pickSongs()
			"folder":plugin.choose()
			"rescan":plugin.restore()
	queue_redraw()

func next_map():
	if plugin==null or screen!="menu" or loading>=3 or analysis.is_started():return
	if autoplay>=3:
		loading=autoplay
		busy=true
		message="Reading audio and cover..."
	elif warm_cursor>=3:
		var stop:=mini(warm_cursor+64,tracks.size())
		while warm_cursor<stop:
			var i:=warm_cursor
			warm_cursor+=1
			if tracks[i].level=="Local":
				loading=i
				message="Mapping %d / %d"%[i-2,tracks.size()-3]
				break
		if loading<3 and warm_cursor>=tracks.size():
			warm_cursor=-1
			scanning=false
			message=("1 MP3 track" if tracks.size()==4 else "%d MP3 tracks"%(tracks.size()-3)) if not failed_maps else "%d unreadable tracks"%failed_maps
	if loading>=3:
		discarded=false
		plugin.prepare(tracks[loading].uri)
	queue_redraw()

var note := 0
var chart := {}
var lead_row:=0.0
var resume_grace:=0.0
var resume_screen := "play"
var audio_done := false
var compensation := AudioEffectPitchShift.new()

func accuracy()->float:
	return 100.0*precision/maxi(1,score)

func progress(i:int)->int:
	return config.get_value("rank",tracks[i].id,0)

func count_notes()->int:
	return 32 if selected<3 else chart.lanes.size()

func lane_at(i:int)->int:
	return LANES[i%16] if selected<3 else chart.lanes[i]

func award(value:int):
	if value<=rank_now:return
	rank_now=value
	reward_time=1.2
	if value>progress(selected):
		config.set_value("rank",tracks[selected].id,value)
		config.set_value("best",tracks[selected].id,maxi(score,best(selected)))
		save()

func check_rank():
	if not running or paused or screen!="play" or not holds.is_empty():return
	var n:=count_notes()
	if note<n:
		var fraction:=float(note)/n
		if selected>=3 and n>3 and music.stream!=null and music.stream.get_length()>0:
			fraction=minf(0.999,chart.times[maxi(0,row-1)]/music.stream.get_length())
		if stage_index==0:award(int(3.0*fraction))
		elif stage_index==1 and fraction>=0.5:award(4)
		return
	if selected>=3 and (not audio_done or final_delay>0):return
	award([3,5,6][stage_index])
	if stage_index==2:
		completed=true
		finish()
	else:
		break_left=5.0
		hits.clear()
		change("break")

func new_pass():
	note=0
	row=0
	clock=0
	audio_done=false
	pos=0
	var speed:float=SPEED[stage_index]
	if selected>=3:
		music.pitch_scale=speed
		compensation.pitch_scale=1.0/speed
		AudioServer.set_bus_effect_enabled(AudioServer.get_bus_index(music.bus),0,stage_index>0)
		var latency_seconds:=latency+float(settings[2])/1000.0+(0.023 if stage_index>0 else 0.0)
		lead_row=-(chart.times[0]+latency_seconds*speed)/(chart.times[1]-chart.times[0])
		pos=lead_row-2.0
		clock=-0.75
	elif stage_index>0:
		pos=-2.0
	change("play")

func update_clock(delta:float):
	var speed:float=SPEED[stage_index]
	if selected<3:
		var pace:=minf(6.8,settings[0]+note*settings[1]/100.0)
		if stage_index>0 and pos<0:pace=minf(pace,2.0/(speed*.70))
		pos+=delta*speed*pace
		return
	if clock<0:
		clock=minf(0,clock+delta)
		pos=lerpf(lead_row-2.0,lead_row,1+clock/0.75)
		if clock==0:
			music.play()
			clock=1
		return
	if audio_done:
		final_delay=maxf(0,final_delay-delta)
		pos+=delta*speed/interval
		return
	if not music.playing:return
	var offset:float=latency+settings[2]/1000.0+(0.023 if stage_index>0 else 0.0)
	var t:=music.get_playback_position()+(AudioServer.get_time_since_last_mix()-offset)*speed
	var times:PackedFloat64Array=chart.times
	var j:=clampi(times.bsearch(t)-1,0,times.size()-2)
	pos=maxf(pos,j+(t-times[j])/(times[j+1]-times[j]))

func resize_canvas():
	var pixels:=get_window().size
	if pixels.x<=0 or pixels.y<=0:return
	var scale:=minf(density,minf(pixels.x,pixels.y)/360.0)
	var logical:=Vector2i((Vector2(pixels)/scale).round())
	if get_window().content_scale_size!=logical:
		get_window().content_scale_size=logical
	insets_at=-1
	queue_redraw()

func request_refresh():
	if plugin!=null:
		plugin.refresh()

func _exit_tree():
	var bus:=AudioServer.get_bus_index(music.bus)
	if bus>0:AudioServer.remove_bus(bus)
	if analysis.is_started():
		analysis.wait_to_finish()

func migrate_scores():
	if config.has_section_key("play","ranks_migrated"):return
	if config.has_section("best"):
		for id in config.get_section_keys("best"):
			if config.has_section_key("rank",id):continue
			var old:int=config.get_value("best",id,0)
			config.set_value("rank",id,int(old>=25)+int(old>=50)+int(old>=100))
	config.set_value("play","ranks_migrated",true)

func _ready():
	add_child(music)
	var bus:=AudioServer.bus_count
	AudioServer.add_bus()
	AudioServer.set_bus_name(bus,"Tempo")
	AudioServer.add_bus_effect(bus,compensation)
	AudioServer.set_bus_effect_enabled(bus,0,false)
	music.bus="Tempo"
	music.finished.connect(track_finished)
	if Engine.has_singleton("StudioMusic"):
		plugin=Engine.get_singleton("StudioMusic")
		density=maxf(0.75,plugin.density())
		resize_canvas()
		get_window().size_changed.connect(resize_canvas)
		plugin.restore()
	Engine.max_fps = 0
	request_refresh()
	Input.use_accumulated_input = false
	size = get_viewport_rect().size
	wash.gradient = Gradient.new()
	wash.gradient.colors = PackedColorArray([SKY,Color("d4c8fb")])
	wash.fill_to = Vector2(0.35,1)
	if config.load("user://studio.cfg")!=OK and FileAccess.file_exists("user://studio.cfg.tmp"):
		config.load("user://studio.cfg.tmp")
	migrate_scores()
	map_index.load("user://maps5.cfg")
	settings = config.get_value("play","settings",settings)
	for i in TITLE.size():
		tracks.append({"name":TITLE[i],"id":TITLE[i],"level":["Easy","Medium","Hard"][i],"colors":PAIRS[i]})
	for n in NOTES+TUNES[1]+TUNES[2]:
		if not sounds.has(n):
			sounds[n] = tone(n)
	for i in 8:
		var voice := AudioStreamPlayer.new()
		add_child(voice)
		voices.append(voice)

func tone(n:int) -> AudioStreamWAV:
	var sample := AudioStreamWAV.new()
	sample.mix_rate = 24000
	sample.format = AudioStreamWAV.FORMAT_16_BITS
	var pcm := PackedByteArray()
	pcm.resize(36000)
	var omega := TAU*440.0*pow(2.0,(n-69)/12.0)
	for i in 18000:
		var t := i/24000.0
		var a := omega*t
		var v := sin(a)+0.38*sin(a*2)*exp(-6*t)+0.17*sin(a*3.005)*exp(-13*t)
		pcm.encode_s16(i*2,int(12300*v*minf(1,t*400)*exp(-9*t)))
	sample.data = pcm
	return sample

func _process(delta):
	if analysis.is_started() and not analysis.is_alive():
		var result:Dictionary=analysis.wait_to_finish()
		var i:=loading
		loading=-1
		if not discarded and i>=3 and i<tracks.size():
			if result.is_empty():
				message="Cannot decode this MP3."
				failed_maps+=1
				tracks[i].level="Unreadable"
			else:
				var bpm:="%.0f BPM"%(60.0/result.interval)
				tracks[i].level=bpm
				map_index.set_value("maps",tracks[i].id,[tracks[i].get("modified",0),bpm])
				if screen=="menu" and (i%40==0 or i==tracks.size()-1) and not OS.get_cmdline_args().has("--script"):
					map_index.save("user://maps5.cfg")
				if i==autoplay and screen=="menu":
					music.stream=result.stream
					chart=result
					chart.erase("stream")
					interval=result.interval
					message=""
					begin(i)
		if i==autoplay:
			autoplay=-1
			busy=false
		discarded=false
		queue_redraw()
	if plugin!=null and screen=="menu" and not analysis.is_started():
		var reply:String=plugin.poll(loading>=3)
		if reply!="": receive(JSON.parse_string(reply))
		if loading<3 and (autoplay>=3 or warm_cursor>=3):next_map()
	var viewport_size := get_viewport_rect().size
	var redraw := fade > 0 or screen=="victory"
	if screen=="menu":
		if confirm_remove>=0 and Time.get_ticks_msec()>=confirm_remove_at:
			confirm_remove=-1
			redraw=true
		if busy or scanning or search_focused:
			animation_tick-=delta
			if animation_tick<=0:
				animation_tick=1.0/30.0
				redraw=true
	fade = maxf(0,fade-delta)
	if not running and size == viewport_size and not redraw:
		return
	size = viewport_size
	if paused:
		if redraw: queue_redraw()
		return
	if running:
		while not pending.is_empty() and pending[0].at <= Time.get_ticks_msec():
			var sound = pending.pop_front()
			sound.voice.play()
		reward_time=maxf(0,reward_time-delta)
		if screen=="break":
			break_left=maxf(0,break_left-delta)
			if break_left<=0.00001:
				stage_index+=1
				new_pass()
			queue_redraw()
			return
		if delta>0.25 and not OS.has_feature("headless") and not OS.get_cmdline_args().has("--script"):
			pause_game()
			return
		update_clock(delta)
		if not holds.is_empty():
			for id in holds:
				if pos>=holds[id].until+(0.0 if selected>=3 else 0.18):finished_fingers.append(id)
			for id in finished_fingers:lift(id)
			finished_fingers.clear()
		check_rank()
		resume_grace=maxf(0,resume_grace-delta)
		if resume_grace<=0 and note<count_notes() and HEAD+pos-row > 4:
			finish()
	for i in range(hits.size()-1,-1,-1):
		hits[i].age += delta
		if hits[i].age >= hits[i].duration:
			hits.remove_at(i)
	queue_redraw()

func track_finished():
	if running and selected>=3:
		audio_done=true
		final_delay=latency+settings[2]/1000.0+(0.023 if stage_index>0 else 0.0)
		check_rank()

func finish():
	music.stop()
	pending.clear()
	var id:String = tracks[selected].id
	config.set_value("best",id,maxi(score,best(selected)))
	save()
	change("victory" if completed else "over")
	running = false
	ended = true
	queue_redraw()
	holds.clear()
	hits.clear()

func _notification(what):
	if what == NOTIFICATION_APPLICATION_RESUMED and is_node_ready():
		request_refresh()
	if what == NOTIFICATION_APPLICATION_PAUSED and running:
		pause_game()
	if what == NOTIFICATION_WM_GO_BACK_REQUEST and is_node_ready():
		back()

func _input(event):
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		back()
		return
	if screen!="play":
		menu_input(event)
		return
	if event is InputEventScreenTouch and event.pressed:
		if hud_back_rect().has_point(event.position):
			home()
			return
		if hud_pause_rect().has_point(event.position):
			pause_game()
			return
	if event is InputEventScreenTouch:
		if event.pressed:
			press(event.index,event.position)
		else:
			if event.canceled:
				pause_game()
			else:
				if holds.has(event.index):
					holds[event.index].point.y = event.position.y
				lift(event.index)
	elif event is InputEventScreenDrag and holds.has(event.index):
		holds[event.index].point.y = event.position.y

func lift(id:int):
	if holds.has(id):
		var early:bool = pos+0.08 < holds[id].until
		var key:Dictionary = holds[id]
		holds.erase(id)
		if early:
			finish()
		else:
			hits.append({"lane":key.lane,"row":key.row,"point":key.point,"age":0.0,"duration":0.32,"release":true})
		queue_redraw()

func set_safe_insets(left:float,top:float,right:float,bottom:float):
	safe_override = Vector4(maxf(0,left),maxf(0,top),maxf(0,right),maxf(0,bottom))
	queue_redraw()

func clear_safe_insets():
	safe_override = Vector4(-1,-1,-1,-1)
	queue_redraw()

func safe_insets() -> Vector4:
	if safe_override.x >= 0 and safe_override.y >= 0 and safe_override.z >= 0 and safe_override.w >= 0:
		return safe_override
	if not (OS.has_feature("android") or OS.has_feature("ios")):
		return Vector4.ZERO
	var frame:=Engine.get_process_frames()
	if frame!=insets_at:
		insets_at=frame
		insets_value=read_safe_area()
	return insets_value

func read_safe_area()->Vector4:
	var win := Vector2(DisplayServer.window_get_size())
	var area := Rect2(DisplayServer.get_display_safe_area())
	if win.x <= 0 or win.y <= 0 or area.size.x <= 0 or area.size.y <= 0:
		return Vector4.ZERO
	var win_rect := Rect2(Vector2(DisplayServer.window_get_position()),win)
	var clipped := win_rect.intersection(area)
	if clipped.size.x <= 0 or clipped.size.y <= 0:
		return Vector4.ZERO
	var sx := size.x/win.x
	var sy := size.y/win.y
	return Vector4(
		maxf(0.0,(clipped.position.x-win_rect.position.x)*sx),
		maxf(0.0,(clipped.position.y-win_rect.position.y)*sy),
		maxf(0.0,(win_rect.end.x-clipped.end.x)*sx),
		maxf(0.0,(win_rect.end.y-clipped.end.y)*sy)
	)

func top_inset() -> float:
	return safe_insets().y

func bottom_inset() -> float:
	return safe_insets().w

func safe_rect() -> Rect2:
	var s := safe_insets()
	return Rect2(s.x,s.y,maxf(1.0,size.x-s.x-s.z),maxf(1.0,size.y-s.y-s.w))

func is_short_layout() -> bool:
	return safe_rect().size.y < 520.0

func content_rect(max_w:float=560.0) -> Rect2:
	var sr := safe_rect()
	var side := 18.0 if sr.size.x < 560.0 else 32.0
	var cw := minf(maxf(200.0,sr.size.x-side*2.0),max_w)
	return Rect2(sr.position.x+(sr.size.x-cw)*0.5,sr.position.y,cw,sr.size.y)

func menu_content_rect() -> Rect2:
	var sr := safe_rect()
	return content_rect(760.0 if sr.size.x >= 700.0 else 560.0)

func menu_columns() -> int:
	return 2 if menu_content_rect().size.x >= 600.0 else 1

func chrome_top() -> float:
	var y := safe_rect().position.y
	if is_short_layout():
		return y + 10.0
	return y + (12.0 if y >= 16.0 else 28.0)

func chrome_bottom() -> float:
	var sr := safe_rect()
	var b := bottom_inset()
	if is_short_layout():
		return sr.end.y - (8.0 if b >= 8.0 else 12.0)
	return sr.end.y - (12.0 if b >= 12.0 else 24.0)

func menu_header_bottom() -> float:
	if is_short_layout():
		return chrome_top() + 84.0
	var top := chrome_top()
	var msg_h := 28.0 if (message != "" or (busy or scanning)) else 0.0
	return top + 192.0 + msg_h

func settings_btn_rect() -> Rect2:
	var cr := menu_content_rect()
	var bw := 82.0 if is_short_layout() else 100.0
	var bh := 38.0 if is_short_layout() else 42.0
	return Rect2(cr.end.x-bw,chrome_top(),bw,bh)

func song_btn_rect() -> Rect2:
	var cr := menu_content_rect()
	if is_short_layout():
		var fb := folder_btn_rect()
		var bw := 78.0
		return Rect2(fb.position.x-bw-6.0,chrome_top(),bw,fb.size.y)
	var y := chrome_top()+96.0
	var gap := 8.0
	var cw := cr.size.x
	var bw := clampf(cw*0.30,86.0,140.0)
	return Rect2(cr.position.x,y,bw,42.0)

func rescan_btn_rect() -> Rect2:
	var cr := menu_content_rect()
	if is_short_layout():
		var sb := settings_btn_rect()
		var bw := 78.0
		return Rect2(sb.position.x-bw-6.0,chrome_top(),bw,sb.size.y)
	var y := chrome_top()+96.0
	var gap := 8.0
	var cw := cr.size.x
	var bw := clampf(cw*0.26,76.0,126.0)
	return Rect2(cr.end.x-bw,y,bw,42.0)

func cancel_btn_rect() -> Rect2:
	return rescan_btn_rect()

func folder_btn_rect() -> Rect2:
	var cr := menu_content_rect()
	if is_short_layout():
		var rb := rescan_btn_rect()
		var bw := 88.0
		return Rect2(rb.position.x-bw-6.0,chrome_top(),bw,rb.size.y)
	var y := chrome_top()+96.0
	var gap := 8.0
	var sgb := song_btn_rect()
	var rb := rescan_btn_rect()
	return Rect2(sgb.end.x+gap,y,maxf(80.0,rb.position.x-sgb.end.x-gap*2.0),42.0)

func sort_btn_rect() -> Rect2:
	var cr := menu_content_rect()
	if is_short_layout():
		var y := chrome_top()+44.0
		var bw := 98.0
		var right_reserve := 0.0
		if message != "" or (busy or scanning):
			right_reserve = minf(220.0,cr.size.x*0.32)
		return Rect2(cr.end.x-right_reserve-bw,y,bw,32.0)
	var y := chrome_top()+146.0
	var bw := clampf(cr.size.x*0.28,88.0,126.0)
	return Rect2(cr.end.x-bw,y,bw,38.0)

func search_bar_rect() -> Rect2:
	var cr := menu_content_rect()
	var sb := sort_btn_rect()
	var gap := 8.0
	var y := sb.position.y
	var h := sb.size.y
	return Rect2(cr.position.x,y,maxf(120.0,sb.position.x-cr.position.x-gap),h)

func search_clear_rect() -> Rect2:
	var bar := search_bar_rect()
	var d := bar.size.y
	return Rect2(bar.end.x-d,bar.position.y,d,d)

func status_strip_rect() -> Rect2:
	var cr := menu_content_rect()
	if is_short_layout():
		var sb := sort_btn_rect()
		var x := sb.end.x+10.0
		return Rect2(x,sb.position.y,maxf(0.0,cr.end.x-x),sb.size.y)
	return Rect2(cr.position.x,chrome_top()+190.0,cr.size.x,22.0)

func empty_clear_rect() -> Rect2:
	var cr := menu_content_rect()
	var bw := minf(164.0,cr.size.x-32.0)
	var y := menu_header_bottom()+108.0
	return Rect2(cr.get_center().x-bw*0.5,y,bw,40.0)

func back_btn_rect() -> Rect2:
	var max_w := 560.0
	if is_short_layout():
		max_w = 640.0 if screen == "settings" else 680.0
	var cr := content_rect(max_w)
	var bh := 40.0 if is_short_layout() else 44.0
	return Rect2(cr.position.x,chrome_top(),92.0,bh)

func menu_row_step() -> float:
	return 98.0 if is_short_layout() else 116.0

func menu_card_h() -> float:
	return 86.0 if is_short_layout() else 104.0

func track_card_rect(i:int) -> Rect2:
	var cr := menu_content_rect()
	var cols := menu_columns()
	var gap := 14.0
	var cw := (cr.size.x-gap*(cols-1))/cols
	var col := i%cols
	var r := int(i/cols)
	var x := cr.position.x+col*(cw+gap)
	var y := menu_header_bottom()+10.0+r*menu_row_step()-scroll
	return Rect2(x,y,cw,menu_card_h())

func play_btn_rect(card:Rect2) -> Rect2:
	var bw := 62.0 if card.size.x < 340.0 else 70.0
	var bh := 36.0 if is_short_layout() else 40.0
	return Rect2(card.end.x-bw-12.0,card.position.y+(card.size.y-bh)*0.5,bw,bh)

func track_remove_rect(card:Rect2,orig:int=-1) -> Rect2:
	var pb := play_btn_rect(card)
	var armed := orig >= 0 and confirm_remove == orig and Time.get_ticks_msec() < confirm_remove_at
	var bw := 64.0 if armed else 28.0
	var bh := 26.0 if armed else 28.0
	return Rect2(pb.position.x-bw-6.0,card.position.y+(card.size.y-bh)*0.5,bw,bh)

func max_scroll() -> float:
	var cols := menu_columns()
	var count := visible_track_indices().size()
	var rows := int(ceil(float(count)/float(cols)))
	var list_h := rows*menu_row_step()+16.0
	var avail := chrome_bottom()-(menu_header_bottom()+10.0)
	return maxf(0.0,list_h-avail)

func settings_content_rect() -> Rect2:
	return content_rect(640.0 if is_short_layout() else 560.0)

func slider_card_rect(i:int) -> Rect2:
	var cr := settings_content_rect()
	var top := chrome_top()
	if is_short_layout():
		var gap := 12.0
		var y0 := top+56.0
		var avail_h := maxf(150.0,action_btn_rect(0,1).position.y-14.0-y0)
		var ch := clampf((avail_h-gap)*0.5,72.0,104.0)
		if i < 2:
			var cw := (cr.size.x-gap)*0.5
			return Rect2(cr.position.x+i*(cw+gap),y0,cw,ch)
		return Rect2(cr.position.x,y0+ch+gap,cr.size.x,ch)
	var y_start := top+140.0
	var btn_top := action_btn_rect(0,1).position.y
	var max_step := (btn_top-16.0-y_start)/3.0
	var step := clampf(max_step,92.0,124.0)
	var ch := clampf(step-14.0,78.0,108.0)
	return Rect2(cr.position.x,y_start+i*step,cr.size.x,ch)

func slider_track_rect(i:int) -> Rect2:
	var card := slider_card_rect(i)
	var pad := 14.0
	var ty := card.end.y-(28.0 if is_short_layout() else 32.0)
	return Rect2(card.position.x+pad,ty-3.0,maxf(60.0,card.size.x-pad*2.0),6.0)

func action_btn_rect(slot:int,total:int=1) -> Rect2:
	var max_w := 460.0 if not is_short_layout() else 560.0
	var cr := content_rect(max_w)
	var bh := 46.0 if is_short_layout() else 54.0
	var gap := 12.0
	if is_short_layout() and total == 2:
		var rc := content_rect(680.0)
		var right_x := rc.position.x+rc.size.x*0.42+18.0
		var rw := rc.end.x-right_x
		var bw := (rw-gap)*0.5
		return Rect2(right_x+slot*(bw+gap),chrome_bottom()-bh,bw,bh)
	var y := chrome_bottom()-bh-(total-1-slot)*(bh+gap)
	return Rect2(cr.position.x,y,cr.size.x,bh)

func hud_top() -> float:
	var y := safe_rect().position.y
	return y + (10.0 if y >= 16.0 else 34.0)

func hud_back_rect() -> Rect2:
	var x := safe_rect().position.x + 14.0
	return Rect2(x,hud_top(),46.0,46.0)

func hud_pause_rect() -> Rect2:
	var x := safe_rect().end.x - 60.0
	return Rect2(x,hud_top(),46.0,46.0)

func play_area() -> Rect2:
	var sr := safe_rect()
	var h := clampf(66.0,48.0,sr.size.y*0.14)
	var y := minf(size.y*0.76,chrome_bottom()-h)
	return Rect2(size.x*.09,y,size.x*.82,h)

func press(id:int,p:Vector2):
	if not running or paused or screen!="play" or note>=count_notes() or holds.has(id):return
	var lane:=lane_at(note)
	var long_key:=is_hold(note)
	var offset := p.y*4/size.y-(HEAD+pos-row)
	if note==0 and pos < -0.75:return
	if resume_grace>0 and int(p.x*4/size.x)!=lane:return
	if id>=0 and (int(p.x*4/size.x)!=lane or offset < (-1.08 if long_key else -0.08) or (offset>1.08 and resume_grace<=0)):
		finish()
		return
	if selected<3:
		var voice:AudioStreamPlayer = voices[note%8]
		voice.stream = sounds[TUNES[selected%3][note%32]]
		if settings[2] == 0:
			voice.play()
		else:
			pending.append({"voice":voice,"at":Time.get_ticks_msec()+settings[2]})
	if long_key:
		holds[id] = {"lane":lane,"row":row,"point":Vector2((lane+0.5)*size.x/4,p.y),"until":row+1.0 if selected>=3 else maxf(pos+0.45,row+1.0)}
	else:
		hits.append({"lane":lane,"row":row,"point":p,"age":0.0,"duration":0.16,"release":false})
	row += 2 if long_key else 1
	precision+=clampf(1.0-absf(pos-row+(2 if long_key else 1))*0.5,0,1)
	note+=1
	score += 1
	combo+=1
	max_combo=maxi(max_combo,combo)
	check_rank()
	score_text = str(score)
	score_width=maxf(96.0,ThemeDB.fallback_font.get_string_size(score_text,HORIZONTAL_ALIGNMENT_LEFT,-1,30).x+44.0)

func fit_text(value:String,max_width:float,font_size:int) -> String:
	if max_width <= 0:
		return value
	var font := ThemeDB.fallback_font
	if font.get_string_size(value,HORIZONTAL_ALIGNMENT_LEFT,-1,font_size).x <= max_width:
		return value
	var dots := "..."
	var dots_w := font.get_string_size(dots,HORIZONTAL_ALIGNMENT_LEFT,-1,font_size).x
	if max_width <= dots_w:
		return dots
	var out := value
	while out.length() > 1:
		out = out.left(out.length()-1)
		if font.get_string_size(out,HORIZONTAL_ALIGNMENT_LEFT,-1,font_size).x + dots_w <= max_width:
			return out.strip_edges()+dots
	return out+dots

func text_at(value:String,y:float,font_size:int,color:Color):
	draw_string(ThemeDB.fallback_font,Vector2(0,y),value,HORIZONTAL_ALIGNMENT_CENTER,size.x,font_size,color)

func text_in(value:String,rect:Rect2,y:float,font_size:int,color:Color):
	draw_string(ThemeDB.fallback_font,Vector2(rect.position.x,y),fit_text(value,rect.size.x,font_size),HORIZONTAL_ALIGNMENT_CENTER,rect.size.x,font_size,color)

func pill(area:Rect2,color:Color,r:int,border:Color=Color(0,0,0,0),border_w:int=0):
	var id := "%x_%d_%d_%x" % [color.to_rgba32(),r,border_w,border.to_rgba32()]
	if not styles.has(id):
		var style := StyleBoxFlat.new()
		style.bg_color = color
		style.set_corner_radius_all(r)
		style.corner_detail = 6
		style.anti_aliasing = true
		style.anti_aliasing_size = 0.6
		if border_w > 0:
			style.set_border_width_all(border_w)
			style.border_color = border
		styles[id] = style
	draw_style_box(styles[id],area)

func marker(p:Vector2,r:float):
	draw_circle(p,r+7,Color(BLUE,.30),true,-1,true)
	draw_circle(p,r+3.5,BLUE,true,-1,true)
	draw_circle(p,r,INK,true,-1,true)
	draw_arc(p,r,0,TAU,72,Color.WHITE,2.5,true)
	draw_circle(p,r*.30,MINT,true,-1,true)

func feedback(hit:Dictionary,w:float,h:float):
	var u:float = hit.age/hit.duration
	var fade := (1.0-u)*(1.0-u)
	var ease := 1.0-fade
	var p:Vector2 = hit.point
	var span := minf(w,h*0.72)
	if not hit.release:
		draw_rect(Rect2(hit.lane*w,(HEAD+pos-hit.row)*h,w,h),Color(BLUE,.56*fade))
		draw_circle(p,maxf(8.0,span*.12)*(1-u),Color(Color.WHITE,1-u),true,-1,true)
	var radius := span*(.09+.28*ease)
	if hit.release:
		radius = span*(.18+.52*ease)
		draw_circle(p,span*.38*ease,Color(MINT,.42*fade),true,-1,true)
		for i in 14:
			var v := Vector2.RIGHT.rotated(i*TAU/14)
			var q := p+v*ease*(span*.52+i%3*(span*.13))
			draw_circle(q,maxf(2.0,span*.03)*(1-u),Color(SKY if i%2 else MINT,1-u),true,-1,true)
		draw_arc(p,radius*.75,0,TAU,64,Color(Color.WHITE,fade),2,true)
	draw_arc(p,radius,0,TAU,64,Color(MINT if hit.release else Color.WHITE,1-u),3-1.5*u,true)
	for j in range(8 if hit.release else 5):
		var v := Vector2.RIGHT.rotated(TAU*j/(8 if hit.release else 5)+.3)
		var tip := p+v*(radius+span*.12*ease)
		draw_line(tip-v*span*.08*fade,tip,Color(Color.WHITE,1-u),2,true)

func _draw():
	var w := size.x/4
	var h := size.y/4
	if screen!="play":
		draw_menu()
		if fade>0:
			draw_rect(Rect2(Vector2.ZERO,size),Color(INK,fade*3))
		return
	var unit_r := clampf(minf(w,h*0.82)*.22,15.0,34.0)
	draw_texture_rect(wash,Rect2(Vector2.ZERO,size),false)
	for i in range(1,4):
		draw_line(Vector2(i*w,0),Vector2(i*w,size.y),Color(1,1,1,.52),1)
	var line_y := HEAD*h
	draw_line(Vector2(0,line_y),Vector2(size.x,line_y),Color(INK,.08),1.5)
	var next := row
	for i in range(note,mini(note+7,count_notes())):
		var x:float = lane_at(i)*w
		var y := (HEAD+pos-next)*h
		var long_key := is_hold(i)
		if y+h < 0:
			break
		if not long_key:
			pill(Rect2(x+1,y+1,w-2,h-2),Color("050914"),6,Color(1,1,1,.08),1)
			draw_line(Vector2(x+8,y+5),Vector2(x+w-8,y+5),Color(1,1,1,.12),1.5,true)
		if long_key:
			pill(Rect2(x+1,y-h+1,w-2,2*h-2),INK,6,Color(SKY,.22),1)
			var cx := x+w/2
			var rail_top := y-h*.86
			var rail_bot := y+h*.5
			draw_line(Vector2(cx,rail_top),Vector2(cx,rail_bot),Color(SKY,.26),8,true)
			draw_line(Vector2(cx,rail_top),Vector2(cx,rail_bot),SKY,3.5,true)
			draw_circle(Vector2(cx,rail_top),maxf(4.0,unit_r*.24),MINT,true,-1,true)
			marker(Vector2(cx,rail_bot),unit_r*.94)
		next += 2 if long_key else 1
	for hit in hits:
		feedback(hit,w,h)
	for id in holds:
		var key:Dictionary = holds[id]
		var p:Vector2 = key.point
		var top:float = (HEAD+pos-key.row-1)*h
		var left:float = key.lane*w
		pill(Rect2(left+1,top+1,w-2,2*h-2),INK,6,Color(MINT,.32),1)
		if p.y > top+12:
			var cx := left+w/2
			var rail_top := top+h*.14
			var rail_end := minf(p.y,top+2*h-10)
			if rail_end > rail_top:
				draw_line(Vector2(cx,rail_top),Vector2(cx,rail_end),Color(SKY,.32),3.5,true)
				draw_circle(Vector2(cx,rail_top),maxf(4.0,unit_r*.22),Color(MINT,.85),true,-1,true)
		dome(left,w,p,top+2*h,h)
	var back_r := hud_back_rect()
	var pause_r := hud_pause_rect()
	pill(back_r,Color(INK,.86),23,Color(1,1,1,.14),1)
	pill(pause_r,Color(INK,.86),23,Color(1,1,1,.14),1)
	var bc := back_r.get_center()
	draw_polyline(PackedVector2Array([bc+Vector2(4,-8),bc+Vector2(-4,0),bc+Vector2(4,8)]),Color.WHITE,3,true)
	var pc := pause_r.get_center()
	for dx in [-4.5,4.5]:
		draw_line(pc+Vector2(dx,-8),pc+Vector2(dx,8),Color.WHITE,4,true)
	var score_w := score_width
	var score_r := Rect2(safe_rect().get_center().x-score_w*0.5,hud_top()-3.0,score_w,52.0)
	pill(score_r,Color(INK,.88),26,Color(1,1,1,.14),1)
	draw_string(ThemeDB.fallback_font,Vector2(score_r.position.x,score_r.position.y+36.0),score_text,HORIZONTAL_ALIGNMENT_CENTER,score_r.size.x,30,Color.WHITE)
	draw_progress()
	for id in holds:
		var touch:Vector2 = holds[id].point
		var pulse := fmod(Time.get_ticks_msec()/1000.0,0.76)/0.76
		draw_arc(touch,unit_r*(.62+1.05*pulse),0,TAU,60,Color(MINT,(1-pulse)*.9),2.2,true)
		marker(touch,unit_r*.56)

func dome(left:float,w:float,p:Vector2,bottom:float,tile_h:float=-1.0):
	var ref_h := tile_h if tile_h > 0.0 else size.y/4.0
	var inner_l := left+1.0
	var inner_w := maxf(4.0,w-2.0)
	var inner_r := inner_l+inner_w
	var arch_h := clampf(minf(inner_w*.46,ref_h*.34),26.0,88.0)
	var peak := clampf(p.x-inner_l,0.01,inner_w-0.01)
	var base := maxf(bottom-1.0,p.y+arch_h+2.0)
	var span := maxf(1.0,base-p.y)
	var key:=Vector4(inner_l,inner_w,peak,arch_h)
	var lane:=roundi(left/w)
	# Reuse the local arc while the tile slides past a stationary touch.
	if not arcs.has(lane) or arcs[lane].key!=key:
		var curve:=PackedVector2Array()
		var glow:=PackedVector2Array()
		var rim:=PackedVector2Array()
		var layers:=[]
		for j in 5:layers.append(PackedVector2Array())
		for i in 49:
			var t:=(i-24.0)/24.0
			var x:=inner_l+peak+t*(peak if t<0 else inner_w-peak)
			var y:=arch_h*(1.0-sqrt(maxf(0.0,1.0-t*t)))
			curve.append(Vector2(x,y))
			if x>=inner_l+3.5 and x<=inner_r-3.5:glow.append(Vector2(x,y))
			rim.append(Vector2(clampf(x,inner_l+1.4,inner_r-1.4),y))
			for j in 5:
				layers[j].append(Vector2(clampf(x,inner_l+2,inner_r-2),minf(arch_h+2,y+(5-j)*maxf(2.4,arch_h*.075))))
		arcs[lane]={"key":key,"curve":curve,"rim":rim,"glow":glow,"layers":layers}
	var arc:Dictionary=arcs[lane]
	var fill:PackedVector2Array=arc.curve.duplicate()
	var colors:=PackedColorArray()
	for pt in fill:colors.append(Color("28a5ff").lerp(Color("1258df"),pt.y/span))
	fill.append(Vector2(inner_r,span))
	fill.append(Vector2(inner_l,span))
	colors.append(Color("0b3696"))
	colors.append(Color("0b3696"))
	draw_set_transform(Vector2(0,p.y))
	draw_polygon(fill,colors)
	for j in 5:draw_polyline(arc.layers[j],Color(MINT,.07+j*.032),4.0,true)
	if arc.glow.size()>=2:
		draw_polyline(arc.glow,Color(MINT,.16),13.0,true)
		draw_polyline(arc.glow,Color(SKY,.46),6.0,true)
	draw_polyline(arc.rim,Color("e4fff9"),2.5,true)
	draw_set_transform(Vector2.ZERO)
	draw_circle(Vector2(inner_l+peak,p.y+1.5),clampf(arch_h*.26,8.0,20.0),Color(MINT,.24),true,-1,true)
	draw_circle(Vector2(inner_l+peak,p.y+1.5),clampf(arch_h*.11,3.5,8.0),Color("e8fffa",.75),true,-1,true)

func is_hold(index:int)->bool:
	if selected>=3:return chart.holds[index]!=0
	return index%[8,6,5][selected%3]==3

func best(i:int)->int:
	return config.get_value("best",tracks[i].id,0)

func save():
	config.set_value("play","settings",settings)
	if OS.get_cmdline_args().has("--script"):return
	if config.save("user://studio.cfg.tmp")==OK:
		DirAccess.rename_absolute("user://studio.cfg.tmp","user://studio.cfg")

func change(next:String):
	screen=next
	pointer=-1
	fade=.15
	queue_redraw()

func pause_game():
	if paused: return
	if running:
		resume_screen=screen
		suspended_at=Time.get_ticks_msec()
		music.stream_paused=true
		paused=true
		holds.clear()
		change("pause")

func back():
	if screen in ["play","break"]:
		pause_game()
	elif screen=="pause":
		for sound in pending: sound.at+=Time.get_ticks_msec()-suspended_at
		paused=false
		music.stream_paused=false
		resume_grace=.3
		change(resume_screen)
	elif screen=="menu":
		if search_focused:
			search_focused=false
			hide_kbd()
			queue_redraw()
		elif busy or scanning:import_action("cancel")
		else:get_tree().quit()
	else:
		home()

func home():
	visible_count=-1
	music.stop()
	music.stream=null
	music.stream_paused=false
	clock=0.0
	completed=false
	running=false
	paused=false
	pending.clear()
	hits.clear()
	holds.clear()
	change("menu")

func start(i:int):
	if busy:return
	if i>=3 and not (music.stream!=null and screen in ["over","victory"] and selected==i):
		autoplay=i
		busy=true
		message="Preparing song..."
		queue_redraw()
		next_map()
		return
	begin(i)

func begin(i:int):
	var keep=music.stream if i>=3 else null
	home()
	music.stream=keep
	latency=AudioServer.get_output_latency()
	selected=i
	previous_best=best(i)
	var colors = tracks[i].colors
	wash.gradient.colors=PackedColorArray([Color(colors[0]).lightened(.55),Color(colors[1]).lightened(.62)])
	score=0
	score_text="0"
	precision=0
	stage_index=0
	rank_now=0
	combo=0
	max_combo=0
	reward_time=0
	break_left=0
	resume_grace=0
	running=true
	ended=false
	new_pass()
	if i<3:press(-1,play_area().get_center())

func put(s:String,x:float,y:float,fs:int,col:Color=Color.WHITE,limit:float=-1):
	var text := fit_text(s,limit,fs) if limit > 0 else s
	draw_string(ThemeDB.fallback_font,Vector2(x,y),text,HORIZONTAL_ALIGNMENT_LEFT,limit,fs,col)

func cover(i:int,at:Vector2,d:float):
	var rad := int(clampf(d*.17,10.0,22.0))
	if tracks[i].has("art"):
		draw_texture_rect(tracks[i].art,Rect2(at,Vector2(d,d)),false)
		pill(Rect2(at,Vector2(d,d)),Color(0,0,0,0),4,Color(1,1,1,.14),1)
		return
	if i>=3 and plugin!=null and not tracks[i].has("requested"):
		if plugin.thumbnail(tracks[i].uri): tracks[i].requested=true
	var pair = tracks[i].colors
	pill(Rect2(at,Vector2(d,d)),Color(pair[1]),rad,Color(1,1,1,.12),1)
	var center := at+Vector2.ONE*d*.5
	var accent := Color(pair[0])
	match i%3:
		0:
			var sun_r := d*.33
			draw_circle(center,sun_r,accent,true,-1,true)
			for j in 5:
				var dy := j*d*.062
				if dy >= sun_r: continue
				var chord := sqrt(maxf(0.0,sun_r*sun_r-dy*dy))
				draw_line(Vector2(center.x-chord-1,center.y+dy),Vector2(center.x+chord+1,center.y+dy),Color(pair[1]),maxf(1.5,d*.028+j*.45),true)
		1:
			for j in 6:
				draw_arc(at+Vector2(.5,.78)*d,d*(.11+j*.068),PI,TAU,40,accent,maxf(1.5,d*.028),true)
		2:
			for j in 8:
				var v := Vector2.UP.rotated(j*PI/4)
				draw_line(center+v*d*.1,center+v*d*.36,accent,maxf(2.0,d*.052),true)
	draw_circle(center-Vector2(.12,.18)*d,maxf(2.0,d*.046),Color(1,1,1,.92),true,-1,true)

func action(rect:Rect2,caption:String,primary:=true):
	var rad := int(minf(18.0,rect.size.y*0.36))
	pill(rect,MINT if primary else Color("1d2c48"),rad,Color(0,0,0,0) if primary else Color(1,1,1,.12),0 if primary else 1)
	var fs := 16 if is_short_layout() else 18
	text_in(caption,rect,rect.position.y+rect.size.y*0.5+fs*0.35,fs,INK if primary else Color.WHITE)

func ui_import(action_name:String,i:int=-1):
	confirm_remove=-1
	import_action(action_name,i)

func track_artist(t:Dictionary) -> String:
	var raw = t.get("artist","")
	return "" if raw == null else str(raw).strip_edges()

func track_duration(t:Dictionary) -> float:
	var raw = t.get("duration",0.0)
	return 0.0 if raw == null else maxf(0.0,float(raw))

func format_duration(secs:float) -> String:
	var total := int(round(secs))
	if total <= 0:
		return ""
	var hrs := total / 3600
	var mins := (total % 3600) / 60
	var rem := total % 60
	if hrs > 0:
		return "%d:%02d:%02d" % [hrs,mins,rem]
	return "%d:%02d" % [mins,rem]

func format_acc(acc:float) -> String:
	if absf(acc - round(acc)) < 0.05:
		return "%d%%" % int(round(acc))
	return "%.1f%%" % acc

var visible_ids:Array[int]=[]
var visible_count:=-1
var visible_sort:=-1
var visible_query:=""
var previous_best:=0

func visible_track_indices() -> Array[int]:
	if tracks.size()==visible_count and sort_mode==visible_sort and search_query==visible_query:
		return visible_ids
	visible_count=tracks.size()
	visible_query=search_query
	visible_sort=sort_mode
	var out:Array[int] = []
	var q := search_query.strip_edges().to_lower()
	for i in tracks.size():
		if q != "":
			var t:Dictionary = tracks[i]
			var hay := (str(t.get("name",""))+" "+track_artist(t)+" "+str(t.get("level",""))).to_lower()
			if not hay.contains(q):
				continue
		out.append(i)
	# Compute expensive metadata keys once, then sort native tuples.
	if sort_mode!=0:
		var keyed:=[]
		for i in out:
			match sort_mode:
				1:keyed.append([tracks[i].name.to_lower(),i])
				2:keyed.append([-progress(i),-best(i),i])
				3:keyed.append([-best(i),i])
				4:keyed.append([-track_duration(tracks[i]),i])
		keyed.sort()
		for j in keyed.size():out[j]=keyed[j][-1]
	visible_ids=out
	return out

func hide_kbd():
	if DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD):
		DisplayServer.virtual_keyboard_hide()

func show_kbd():
	if DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD):
		DisplayServer.virtual_keyboard_show(search_query)

func draw_star_shape(center:Vector2,r:float,col:Color,rot:float=0.0):
	var pts := PackedVector2Array()
	for j in 10:
		var rad := r if j%2==0 else r*.47
		pts.append(center+Vector2.UP.rotated(rot+j*PI/5.0)*rad)
	draw_colored_polygon(pts,col)

func draw_crown_shape(center:Vector2,r:float,col:Color,lit:bool=true):
	var w := r*0.98
	var h := r*0.80
	var pts := PackedVector2Array([
		center+Vector2(-w*0.82,h*0.72),
		center+Vector2(-w*0.94,-h*0.30),
		center+Vector2(-w*0.38,h*0.10),
		center+Vector2(0.0,-h*0.90),
		center+Vector2(w*0.38,h*0.10),
		center+Vector2(w*0.94,-h*0.30),
		center+Vector2(w*0.82,h*0.72)
	])
	draw_colored_polygon(pts,col)
	if lit:
		var band_y := center.y+h*0.50
		draw_line(Vector2(center.x-w*0.62,band_y),Vector2(center.x+w*0.62,band_y),Color(1,1,1,.44),maxf(1.2,r*.15),true)
		for p in [Vector2(-w*0.91,-h*0.36),Vector2(0.0,-h*0.96),Vector2(w*0.91,-h*0.36)]:
			draw_circle(center+p,maxf(1.0,r*.15),Color(1,1,1,.84),true,-1,true)

func draw_sparkle(center:Vector2,r:float,col:Color,rot:float=0.0):
	var pts := PackedVector2Array()
	for j in 8:
		var rad := r if j%2==0 else r*.28
		pts.append(center+Vector2.UP.rotated(rot+j*PI/4.0)*rad)
	draw_colored_polygon(pts,col)

func draw_search_icon(center:Vector2,r:float,col:Color):
	var c := center+Vector2(-r*.18,-r*.18)
	draw_arc(c,r*.66,0,TAU,24,col,1.8,true)
	draw_line(c+Vector2(r*.48,r*.48),center+Vector2(r*.88,r*.88),col,1.9,true)

func draw_sort_icon(center:Vector2,r:float,col:Color):
	for i in 3:
		var y := center.y+(i-1)*r*.52
		var len_x := r*(1.05-i*.26)
		draw_line(Vector2(center.x-r*.95,y),Vector2(center.x-r*.95+len_x*1.6,y),col,1.8,true)

func draw_close_icon(center:Vector2,r:float,col:Color,lw:float=1.8):
	draw_line(center+Vector2(-r,-r),center+Vector2(r,r),col,lw,true)
	draw_line(center+Vector2(-r,r),center+Vector2(r,-r),col,lw,true)

func draw_refresh_icon(center:Vector2,r:float,col:Color,angle:float=0.0):
	draw_arc(center,r*.78,angle+0.45,angle+TAU-0.55,24,col,1.7,true)
	var tip := center+Vector2.RIGHT.rotated(angle+TAU-0.55)*r*.78
	var back_v := Vector2.RIGHT.rotated(angle+TAU-0.55+PI*0.65)
	var side_v := Vector2.RIGHT.rotated(angle+TAU-0.55-PI*0.20)
	draw_polyline(PackedVector2Array([tip+back_v*r*.42,tip,tip+side_v*r*.38]),col,1.7,true)

func draw_spinner_bar(rect:Rect2,col:Color,bg:Color=Color(1,1,1,.08)):
	var rad := int(maxf(1.0,rect.size.y*0.5))
	pill(rect,bg,rad)
	var t := fmod(Time.get_ticks_msec()/1000.0,1.2)/1.2
	var seg_w := rect.size.x*0.32
	var pos_x := lerpf(rect.position.x-seg_w,rect.end.x,t)
	var x0 := maxf(rect.position.x,pos_x)
	var x1 := minf(rect.end.x,pos_x+seg_w)
	if x1 > x0+1.0:
		pill(Rect2(x0,rect.position.y,x1-x0,rect.size.y),col,rad)

func rank_strip_width(r:float) -> float:
	var gap := r*2.62
	var div := r*1.55
	return gap*5.0+div+r*2.4

func draw_rank_strip(cx:float,y:float,rank:int,r:float,pop_slot:int=-1,pop_u:float=0.0):
	var gap := r*2.62
	var div := r*1.55
	var total_w := gap*5.0+div
	var x0 := cx-total_w*0.5
	var pulse := 0.0
	if pop_slot >= 0 and pop_u < 1.0:
		pulse = sin(clampf(pop_u/0.30,0.0,1.0)*PI)*(1.0-pop_u*0.45)
	for i in 3:
		var sx := x0+i*gap
		var lit := rank > i
		var sr := r*(1.0+0.42*pulse if pop_slot == i else 1.0)
		if pop_slot == i and pop_u < 1.0:
			draw_circle(Vector2(sx,y),sr*(1.55+0.45*pop_u),Color(GOLD,0.34*(1.0-pop_u)),true,-1,true)
		draw_star_shape(Vector2(sx,y),sr,GOLD if lit else MUTED)
	var div_x := x0+gap*2.5+div*0.5
	draw_line(Vector2(div_x,y-r*0.62),Vector2(div_x,y+r*0.62),Color(1,1,1,.20),1.2,true)
	for i in 3:
		var slot := 3+i
		var kx := x0+gap*3.0+div+i*gap
		var lit := rank > slot
		var kr := r*(1.0+0.45*pulse if pop_slot == slot else 1.0)
		var ky := y-r*0.05
		if pop_slot == slot and pop_u < 1.0:
			draw_circle(Vector2(kx,ky),kr*(1.65+0.5*pop_u),Color(MINT if lit else GOLD,0.34*(1.0-pop_u)),true,-1,true)
		draw_crown_shape(Vector2(kx,ky),kr*0.95,GOLD if lit else Color("2c3c5c"),lit)

func draw_card_rank_badges(x:float,y:float,prog:int,r:float,best_score:int=0,limit_w:float=-1.0):
	var gap := r*2.56
	var next_x := x+r*2.0+gap*2.0+r*1.2
	if prog >= 4:
		var crowns := clampi(prog-3,1,3)
		for i in 3:
			var cx := x+r+i*gap
			var lit := i < crowns
			if lit:
				draw_circle(Vector2(cx,y),r*1.28,Color(GOLD,.14),true,-1,true)
			draw_crown_shape(Vector2(cx,y-r*0.05),r,GOLD if lit else Color("2c3c5c"),lit)
		var chip_w := 34.0 if prog == 6 else 36.0
		if limit_w <= 0.0 or next_x+chip_w <= x+limit_w:
			var label := "3/3★" if prog < 6 else "MAX"
			var chip_col := Color(GOLD,.20) if prog == 6 else Color(MINT,.14)
			var txt_col := GOLD if prog == 6 else MINT
			var cr := Rect2(next_x,y-8.5,chip_w,17.0)
			pill(cr,chip_col,8,Color(txt_col,.35),1)
			text_in(label,cr,cr.position.y+12.2,9,txt_col)
			next_x += chip_w+8.0
	else:
		for i in 3:
			var cx := x+r+i*gap
			draw_star_shape(Vector2(cx,y),r,GOLD if i < prog else MUTED)
		next_x += 4.0
	if best_score >= 0:
		var b_str := "Best "+str(best_score)
		var bw := ThemeDB.fallback_font.get_string_size(b_str,HORIZONTAL_ALIGNMENT_LEFT,-1,10).x
		if limit_w <= 0.0 or next_x+bw <= x+limit_w:
			put(b_str,next_x,y+3.5,10,GOLD if prog == 6 else Color("8ba0c9"))

func draw_reward_particles(origin:Vector2,u:float,is_crown:bool,span:float):
	var ease := 1.0-pow(1.0-u,2.4)
	var fade := pow(maxf(0.0,1.0-u),1.5)
	var ring_col := GOLD if not is_crown else MINT
	draw_arc(origin,span*(0.16+0.88*ease),0,TAU,48,Color(ring_col,0.48*fade),maxf(1.2,3.4*(1.0-u)),true)
	draw_arc(origin,span*(0.08+0.56*ease),0,TAU,40,Color(1,1,1,0.42*fade),maxf(1.0,2.2*(1.0-u)),true)
	var palette := [GOLD,MINT,SKY,Color.WHITE] if is_crown else [GOLD,Color("ffeaa8"),SKY,Color.WHITE]
	var count := 18
	for i in count:
		var angle := -PI*0.5 + (float(i)/float(count))*TAU + sin(float(i)*2.7)*0.16
		var speed := 0.58 + fmod(float(i)*0.37,0.62)
		var dist := span*speed*ease
		var drift := Vector2(cos(angle)*dist,sin(angle)*dist+span*0.26*u*u)
		var pt := origin+drift
		var sz := maxf(1.6,span*(0.022+fmod(float(i)*0.13,0.024))*(1.0-u*0.6))
		var col := Color(palette[i%palette.size()],fade)
		if i%3 == 0:
			draw_sparkle(pt,sz*1.65,col,u*2.8+float(i))
		elif i%3 == 1:
			draw_circle(pt,sz,col,true,-1,true)
		else:
			var v := Vector2.RIGHT.rotated(angle+u*4.2)
			draw_line(pt-v*sz*1.4,pt+v*sz*1.4,col,maxf(1.3,sz*0.85),true)

func draw_progress():
	var sr := safe_rect()
	var top := hud_top()
	var rank := rank_now
	var stg := stage_index
	var rt := reward_time
	var cmb := combo
	var acc := accuracy()
	var pop_u := clampf(1.0-rt/1.2,0.0,1.0) if rt > 0.0 else 1.0
	var pop_slot := rank-1 if (rt > 0.0 and rank > 0) else -1
	var is_crown := rank >= 4
	var strip_r := 5.6 if is_short_layout() else 6.2
	var stage_w := 36.0
	var icons_w := rank_strip_width(strip_r)
	var strip_w := stage_w + icons_w + 18.0
	var strip_h := 24.0 if is_short_layout() else 28.0
	var strip_y := top + (52.0 if is_short_layout() else 58.0)
	var strip_rect := Rect2(sr.get_center().x-strip_w*0.5,strip_y,strip_w,strip_h)
	var border_col := Color(GOLD if is_crown else MINT,0.52*(1.0-pop_u*0.5)) if rt > 0.0 else Color(1,1,1,.14)
	pill(strip_rect,Color(INK,.82),int(strip_h*0.5),border_col,1)
	var s_dots_x := strip_rect.position.x+14.0
	var s_dots_y := strip_rect.get_center().y
	for i in 3:
		var dc := Color(MINT if i < stg else (GOLD if i == stg else Color("3b4d70")))
		draw_circle(Vector2(s_dots_x+i*8.5,s_dots_y),2.7 if i == stg else 2.2,dc,true,-1,true)
	var sep_x := strip_rect.position.x+stage_w+4.0
	draw_line(Vector2(sep_x,strip_rect.position.y+6.0),Vector2(sep_x,strip_rect.end.y-6.0),Color(1,1,1,.16),1.0,true)
	var icons_cx := sep_x+(strip_rect.end.x-sep_x)*0.5-1.0
	draw_rank_strip(icons_cx,s_dots_y,rank,strip_r,pop_slot,pop_u)
	if cmb >= 2:
		var c_str := "x%d" % cmb
		var cw := maxf(54.0,ThemeDB.fallback_font.get_string_size(c_str,HORIZONTAL_ALIGNMENT_LEFT,-1,13).x+22.0)
		var cr := Rect2(minf(sr.end.x-cw-14.0,strip_rect.end.x+8.0),strip_y,cw,strip_h)
		if cr.position.x >= strip_rect.end.x+4.0:
			var hot := cmb >= 25
			pill(cr,Color(INK,.80),int(strip_h*0.5),Color(GOLD if hot else MINT,.38),1)
			text_in(c_str,cr,cr.position.y+strip_h*0.5+4.5,13,GOLD if hot else MINT)
	if acc >= 0.0:
		var a_str := format_acc(acc)
		var aw := maxf(52.0,ThemeDB.fallback_font.get_string_size(a_str,HORIZONTAL_ALIGNMENT_LEFT,-1,12).x+18.0)
		var ar := Rect2(maxf(sr.position.x+14.0,strip_rect.position.x-aw-8.0),strip_y,aw,strip_h)
		if ar.end.x <= strip_rect.position.x-4.0:
			pill(ar,Color(INK,.80),int(strip_h*0.5),Color(SKY,.22),1)
			text_in(a_str,ar,ar.position.y+strip_h*0.5+4.2,12,SKY)
	if rt > 0.0 and rank > 0:
		var u := pop_u
		var fade := clampf(minf(u/0.14,(1.0-u)/0.34),0.0,1.0)
		var bounce := 1.0+0.42*sin(clampf(u/0.28,0.0,1.0)*PI)
		var span := clampf(minf(sr.size.x,sr.size.y)*0.26,78.0,136.0)
		var origin_y := minf(strip_rect.end.y+span*0.62,size.y*0.36)
		if is_short_layout():
			origin_y = strip_rect.end.y+minf(span*0.54,64.0)
		var origin := Vector2(sr.get_center().x,origin_y-u*12.0)
		draw_reward_particles(origin,u,is_crown,span)
		var emb_r := clampf(span*0.24,18.0,30.0)*bounce
		draw_circle(origin,emb_r*1.55,Color(INK,0.52*fade),true,-1,true)
		draw_circle(origin,emb_r*1.18,Color(GOLD if not is_crown else MINT,0.22*fade),true,-1,true)
		if is_crown:
			draw_crown_shape(origin,emb_r*0.92,Color(GOLD,fade),fade > 0.25)
		else:
			draw_star_shape(origin,emb_r,Color(GOLD,fade),u*0.24*(1.0-u))
		var lbl := ("CROWN %d!" % (rank-3)) if is_crown else ("STAR %d!" % rank)
		if rank == 6:
			lbl = "ALL CROWNS!"
		var lw := maxf(108.0,ThemeDB.fallback_font.get_string_size(lbl,HORIZONTAL_ALIGNMENT_LEFT,-1,13).x+28.0)
		var lr := Rect2(origin.x-lw*0.5,origin.y+emb_r+10.0,lw,26.0)
		pill(lr,Color(INK,0.82*fade),13,Color(GOLD if not is_crown else MINT,0.48*fade),1)
		text_in(lbl,lr,lr.position.y+17.5,13,Color(GOLD if is_crown else Color.WHITE,fade))

func draw_stat_pills(cx:float,y:float,max_w:float,include_best:bool,is_new_best:bool):
	var items := []
	if include_best:
		items.append([("New best " if is_new_best else "Best ")+str(best(selected)),GOLD if is_new_best else SKY,Color(GOLD,.42) if is_new_best else Color(1,1,1,.10)])
	var mc := max_combo
	if mc <= 0:
		mc = combo
	if mc > 0:
		items.append(["Combo %d"%mc,MINT,Color(MINT,.28)])
	var acc := accuracy()
	if acc >= 0.0:
		items.append(["Acc "+format_acc(acc),SKY,Color(SKY,.24)])
	if items.is_empty():
		return
	var gap := 8.0
	var fs := 12 if max_w < 320.0 else 13
	var ph := 28.0 if fs == 12 else 30.0
	var widths := []
	var total_w := 0.0
	for it in items:
		var w := ThemeDB.fallback_font.get_string_size(it[0],HORIZONTAL_ALIGNMENT_LEFT,-1,fs).x+24.0
		widths.append(w)
		total_w += w
	total_w += gap*(items.size()-1)
	if total_w > max_w and items.size() > 1:
		var scale := (max_w-gap*(items.size()-1))/maxf(1.0,total_w-gap*(items.size()-1))
		total_w = max_w
		for k in widths.size():
			widths[k] = maxf(54.0,widths[k]*scale)
	var x := cx-total_w*0.5
	for k in items.size():
		var it = items[k]
		var r := Rect2(x,y,widths[k],ph)
		pill(r,Color("1a2947"),int(ph*0.5),it[2],1)
		text_in(it[0],r,r.position.y+ph*0.5+fs*0.35,fs,it[1])
		x += widths[k]+gap

func draw_crown_trio(cx:float,y:float,rank:int,base_r:float,glow:bool=true):
	var t := Time.get_ticks_msec()/1000.0
	var offsets:Array[Vector2] = [Vector2(-base_r*2.45,base_r*0.34),Vector2(0.0,-base_r*0.26),Vector2(base_r*2.45,base_r*0.34)]
	var scales:Array[float] = [0.84,1.16,0.84]
	for i in 3:
		var lit := rank >= (4+i)
		var pos_c:Vector2 = Vector2(cx,y)+offsets[i]
		var cr:float = base_r*scales[i]
		if lit and glow:
			var pulse := 1.0+0.07*sin(t*3.2+float(i)*1.3)
			draw_circle(pos_c,cr*1.55*pulse,Color(GOLD,0.16),true,-1,true)
			draw_circle(pos_c,cr*1.12*pulse,Color(GOLD,0.12),true,-1,true)
		draw_crown_shape(pos_c,cr,GOLD if lit else Color("2b3959"),lit)

func draw_ambient_sparkles(cx:float,cy:float,spread_x:float,spread_y:float,count:int,col_a:Color,col_b:Color):
	var t := Time.get_ticks_msec()/1000.0
	for i in count:
		var fi := float(i)
		var angle := fi*2.39996+0.35
		var ring := 0.62+0.38*fmod(fi*0.37,1.0)
		var px := cx + cos(angle)*spread_x*ring
		var py := cy + sin(angle)*spread_y*ring + sin(t*1.6+fi)*3.5
		var tw := 0.42+0.58*pow(0.5+0.5*sin(t*2.4+fi*1.7),2.0)
		var sz := 2.2+fmod(fi*1.1,3.0)
		var col := Color(col_a if i%2==0 else col_b,0.62*tw)
		if i%3 == 0:
			draw_sparkle(Vector2(px,py),sz*1.85,col,fi+t*0.25)
		else:
			draw_circle(Vector2(px,py),sz,col,true,-1,true)

func draw_countdown_ring(center:Vector2,radius:float,left:float,total:float,pair):
	var frac := clampf(left/maxf(0.01,total),0.0,1.0)
	var arc_col := MINT.lerp(GOLD,1.0-frac)
	for g in 4:
		draw_circle(center,radius*(1.08+g*0.14),Color(pair[0],0.045-g*0.009),true,-1,true)
	draw_circle(center,radius*0.92,Color("131f37"),true,-1,true)
	draw_arc(center,radius,0,TAU,72,Color("26385a"),7.0,true)
	var start_a := -PI*0.5
	var end_a := start_a+TAU*frac
	if frac > 0.01:
		draw_arc(center,radius,start_a,end_a,72,Color(arc_col,.24),13.0,true)
		draw_arc(center,radius,start_a,end_a,72,arc_col,6.5,true)
		var knob := center+Vector2(cos(end_a),sin(end_a))*radius
		draw_circle(knob,6.0,Color.WHITE,true,-1,true)
	var disp := str(int(ceil(clampf(left,0.0,total)))) if left > 0.05 else "GO"
	var fs := int(clampf(radius*0.92,32.0,62.0))
	draw_string(ThemeDB.fallback_font,Vector2(center.x-radius,center.y+fs*0.35),disp,HORIZONTAL_ALIGNMENT_CENTER,radius*2.0,fs,Color.WHITE)

func draw_menu():
	var sr := safe_rect()
	draw_rect(Rect2(Vector2.ZERO,size),INK)
	if screen == "menu":
		if confirm_remove >= 0 and (Time.get_ticks_msec() >= confirm_remove_at or confirm_remove >= tracks.size()):
			confirm_remove = -1
		var visible := visible_track_indices()
		var max_s := max_scroll()
		if scroll > max_s:
			scroll = max_s
		var cr := menu_content_rect()
		var header_b := menu_header_bottom()
		var cols := menu_columns()
		var step := menu_row_step()
		if visible.is_empty():
			var box_w := minf(380.0,cr.size.x)
			var box := Rect2(cr.get_center().x-box_w*0.5,header_b+26.0,box_w,136.0)
			pill(box,CARD_BG,20,Color(1,1,1,.08),1)
			text_in("No matching tracks",box,box.position.y+46,18,Color.WHITE)
			text_in("Try another title, artist, or level.",box,box.position.y+70,12,SKY)
			var clr := empty_clear_rect()
			pill(clr,BTN_SEC,int(clr.size.y*0.45),Color(MINT,.32),1)
			text_in("Clear search",clr,clr.position.y+clr.size.y*0.5+5,14,MINT)
		else:
			var first_row := maxi(0,int((scroll-16.0)/step))
			var last_row := int(ceil((scroll+sr.size.y)/step))+1
			var first_slot := first_row*cols
			var last_slot := mini(visible.size(),(last_row+1)*cols)
			for slot in range(first_slot,last_slot):
				var orig := visible[slot]
				var card := track_card_rect(slot)
				if card.end.y < header_b or card.position.y > size.y: continue
				var is_sel:bool = orig == selected
				var prog := progress(orig)
				var is_mastered := prog == 6
				var pair = tracks[orig].colors
				var border_col := Color(GOLD,.48) if is_mastered else (Color(pair[0],.42) if is_sel else Color(1,1,1,.08))
				pill(card,CARD_SEL if is_sel else CARD_BG,18,border_col,1)
				var cov_d := card.size.y-(20.0 if is_short_layout() else 26.0)
				var cov_pos := card.position+Vector2(12.0,(card.size.y-cov_d)*0.5)
				cover(orig,cov_pos,cov_d)
				if prog >= 4:
					var badge_c := Vector2(cov_pos.x+cov_d-4.0,cov_pos.y+4.0)
					draw_circle(badge_c,10.5,INK,true,-1,true)
					draw_circle(badge_c,9.0,Color(GOLD,.22),true,-1,true)
					draw_crown_shape(badge_c,5.2,GOLD,true)
				var pb := play_btn_rect(card)
				var has_remove := orig >= 3
				var rem_r := track_remove_rect(card,orig)
				var right_edge := rem_r.position.x if has_remove else pb.position.x
				var tx := cov_pos.x+cov_d+12.0
				var tw := maxf(40.0,right_edge-tx-8.0)
				var b := best(orig)
				var artist := track_artist(tracks[orig])
				var dur := format_duration(track_duration(tracks[orig]))
				var parts := []
				if artist != "":
					parts.append(artist)
				parts.append(str(tracks[orig].get("level","Local")))
				if dur != "":
					parts.append(dur)
				var sub := " · ".join(parts)
				if is_short_layout():
					put(str(tracks[orig].name),tx,card.position.y+26,15,Color.WHITE,tw)
					put(sub,tx,card.position.y+45,11,SKY,tw)
					draw_card_rank_badges(tx,card.position.y+66,prog,5.8,b,tw)
				else:
					put(str(tracks[orig].name),tx,card.position.y+30,17,Color.WHITE,tw)
					put(sub,tx,card.position.y+52,12,SKY,tw)
					draw_card_rank_badges(tx,card.position.y+77,prog,6.6,b,tw)
				if has_remove:
					var armed := confirm_remove == orig and Time.get_ticks_msec() < confirm_remove_at
					if armed:
						pill(rem_r,Color(CORAL,.22),int(rem_r.size.y*0.5),Color(CORAL,.72),1)
						text_in("Remove",rem_r,rem_r.position.y+rem_r.size.y*0.5+4,11,CORAL)
					else:
						pill(rem_r,Color(1,1,1,.05),int(rem_r.size.y*0.5),Color(1,1,1,.10),1)
						draw_close_icon(rem_r.get_center(),4.6,Color("9aa9c9"),1.6)
				pill(pb,MINT,int(pb.size.y*0.5))
				text_in("Play",pb,pb.position.y+pb.size.y*0.5+5,14 if pb.size.x < 70 else 15,INK)
		# Sticky header backdrop + separator
		draw_rect(Rect2(0,0,size.x,header_b),INK)
		draw_line(Vector2(cr.position.x,header_b-0.5),Vector2(cr.end.x,header_b-0.5),Color(1,1,1,.08),1)
		var top := chrome_top()
		var sb := settings_btn_rect()
		var sgb := song_btn_rect()
		var fb := folder_btn_rect()
		var rb := rescan_btn_rect()
		var is_scan := scanning or busy
		var is_proc := (busy or scanning)
		var q_active := search_query.strip_edges() != ""
		var count_str := ("%d/%d" % [visible.size(),tracks.size()]) if q_active else ("%d tracks" % tracks.size())
		if is_short_layout():
			put("IVORY RUSH  ·  "+STUDIO_VERSION,cr.position.x,top+14,10,MINT)
			put("Your music",cr.position.x,top+34,20,Color.WHITE,sgb.position.x-cr.position.x-12)
		else:
			put("IVORY RUSH  /  STUDIO",cr.position.x,top+17,12,MINT)
			put(STUDIO_VERSION,cr.position.x,top+36,11,SKY)
			put("Your music",cr.position.x,top+82,32,Color.WHITE,cr.size.x-98)
			var count_w := ThemeDB.fallback_font.get_string_size(count_str,HORIZONTAL_ALIGNMENT_LEFT,-1,12).x
			put(count_str,cr.end.x-count_w,top+78,12,SKY)
		# Import toolbar
		var btn_rad := int(minf(15.0,fb.size.y*0.40))
		var dim := 0.52 if busy else 1.0
		pill(sgb,Color("162642"),btn_rad,Color(SKY,.24*dim),1)
		text_in("+ Import Song",sgb,sgb.get_center().y+4.5,10 if is_short_layout() else 12,Color(Color.WHITE,dim))
		pill(fb,Color("1c3354"),btn_rad,Color(MINT,.32*dim),1)
		text_in("+ Import Folder",fb,fb.get_center().y+4.5,10 if is_short_layout() else 12,Color(MINT,dim))
		if is_scan:
			pill(rb,Color(CORAL,.18),btn_rad,Color(CORAL,.64),1)
			text_in("Cancel",rb,rb.get_center().y+4.5,12 if is_short_layout() else 13,CORAL)
		else:
			pill(rb,BTN_SEC,btn_rad,Color(1,1,1,.12),1)
			var spin_a := Time.get_ticks_msec()/240.0 if busy else 0.0
			draw_refresh_icon(Vector2(rb.position.x+(13.0 if is_short_layout() else 16.0),rb.get_center().y),5.6,Color(SKY,dim),spin_a)
			text_in("Rescan",Rect2(rb.position.x+18.0,rb.position.y,rb.size.x-22.0,rb.size.y),rb.get_center().y+4.5,11 if is_short_layout() else 12,Color(Color.WHITE,dim))
		pill(sb,BTN_SEC,int(sb.size.y*0.42),Color(1,1,1,.12),1)
		text_in("Settings",sb,sb.get_center().y+4.5,13 if is_short_layout() else 14,Color.WHITE)
		# Search bar & sort pill
		var bar := search_bar_rect()
		var sort_r := sort_btn_rect()
		var bar_rad := int(bar.size.y*0.45)
		pill(bar,Color("101a30"),bar_rad,Color(MINT,.58) if search_focused else Color(1,1,1,.10),1)
		draw_search_icon(Vector2(bar.position.x+16.0,bar.get_center().y),5.4,MINT if search_focused else Color("7b8eb3"))
		var text_x := bar.position.x+30.0
		var clr_r := search_clear_rect()
		var text_w := maxf(40.0,(clr_r.position.x if search_query != "" else bar.end.x-10.0)-text_x)
		var q_fs := 12 if is_short_layout() else 13
		if search_query == "":
			put("Search songs or artist...",text_x,bar.get_center().y+4.2,q_fs,Color("6f82a8"),text_w)
			if search_focused and (Time.get_ticks_msec()/500)%2 == 0:
				draw_line(Vector2(text_x,bar.get_center().y-7.0),Vector2(text_x,bar.get_center().y+7.0),MINT,1.6,true)
		else:
			put(search_query,text_x,bar.get_center().y+4.2,q_fs,Color.WHITE,text_w)
			if search_focused and (Time.get_ticks_msec()/500)%2 == 0:
				var qw := minf(text_w,ThemeDB.fallback_font.get_string_size(search_query,HORIZONTAL_ALIGNMENT_LEFT,-1,q_fs).x)
				draw_line(Vector2(text_x+qw+2.0,bar.get_center().y-7.0),Vector2(text_x+qw+2.0,bar.get_center().y+7.0),MINT,1.6,true)
			draw_close_icon(clr_r.get_center(),4.2,Color("9aa9c9"),1.6)
		pill(sort_r,Color("18253f"),bar_rad,Color(SKY,.28) if sort_mode > 0 else Color(1,1,1,.10),1)
		draw_sort_icon(Vector2(sort_r.position.x+16.0,sort_r.get_center().y),5.0,MINT if sort_mode > 0 else SKY)
		text_in(SORT_LABELS[sort_mode],Rect2(sort_r.position.x+22.0,sort_r.position.y,sort_r.size.x-26.0,sort_r.size.y),sort_r.get_center().y+4.2,11 if is_short_layout() else 12,MINT if sort_mode > 0 else Color.WHITE)
		# Processing / status feedback strip
		if message != "" or is_proc:
			var st := status_strip_rect()
			if st.size.x > 16.0:
				var status_msg := message if message != "" else ("Scanning MP3 files..." if is_scan else "Processing audio...")
				var msg_col := GOLD if is_proc else SKY
				put(status_msg,st.position.x+2.0,st.position.y+(13.0 if not is_short_layout() else 14.0),11 if is_short_layout() else 12,msg_col,st.size.x-4.0)
				if is_proc:
					var bar_y := st.end.y-3.5 if not is_short_layout() else st.end.y-4.0
					draw_spinner_bar(Rect2(st.position.x,bar_y,st.size.x,3.5),MINT if is_scan else GOLD,Color(1,1,1,.09))
		var bi := bottom_inset()
		if bi > 0:
			draw_rect(Rect2(0,size.y-bi,size.x,bi),Color(INK,.92))
		return
	var back_r := back_btn_rect()
	pill(back_r,Color("18253f"),int(back_r.size.y*0.45),Color(1,1,1,.1),1)
	text_in("<  Back",back_r,back_r.position.y+back_r.size.y*0.5+5,15,MINT)
	if screen == "settings":
		var cr := settings_content_rect()
		var ver_w := ThemeDB.fallback_font.get_string_size(STUDIO_VERSION,HORIZONTAL_ALIGNMENT_LEFT,-1,12).x
		put(STUDIO_VERSION,cr.end.x-ver_w,back_r.position.y+back_r.size.y*0.5+4,12,SKY)
		if is_short_layout():
			put("Settings",back_r.end.x+16,back_r.position.y+back_r.size.y*0.5+9,24,Color.WHITE)
		else:
			put("Settings",cr.position.x,chrome_top()+90,34,Color.WHITE)
			put("Speed controls apply to piano tracks.",cr.position.x,chrome_top()+118,13,SKY,cr.size.x)
		var labels := ["Starting speed","Acceleration","Audio delay"]
		var hints := [
			"Initial scroll pace for piano tracks",
			"Added pace per 100 notes",
			"Bluetooth headphones & speaker sync"
		]
		var ranges := [[1.0,6.0],[0.0,4.0],[0.0,500.0]]
		var range_labels := [["1.0","6.0"],["0.0","4.0"],["0 ms","500 ms"]]
		for i in 3:
			var card := slider_card_rect(i)
			var track := slider_track_rect(i)
			var active := slider == i
			pill(card,Color("162440") if active else CARD_BG,18,Color(MINT,.42) if active else Color(1,1,1,.08),1)
			var val_str:String = ("%d ms"%int(round(settings[i]))) if i==2 else ("%.1f"%settings[i])+str([" rows/s"," / 100"][i])
			var val_fs := 14 if card.size.x < 280 else 15
			var val_w := ThemeDB.fallback_font.get_string_size(val_str,HORIZONTAL_ALIGNMENT_LEFT,-1,val_fs).x
			put(labels[i],card.position.x+14,card.position.y+(25 if is_short_layout() else 30),16 if card.size.x < 280 else 17,Color.WHITE,card.size.x-val_w-38)
			put(val_str,card.end.x-14-val_w,card.position.y+(25 if is_short_layout() else 30),val_fs,MINT)
			put(hints[i],card.position.x+14,card.position.y+(43 if is_short_layout() else 50),11 if card.size.x < 280 else 12,SKY,card.size.x-28)
			var lo:float = ranges[i][0]
			var hi:float = ranges[i][1]
			var u := clampf((settings[i]-lo)/(hi-lo),0.0,1.0)
			var kx := track.position.x+u*track.size.x
			var ky := track.get_center().y
			pill(track,Color("344365"),3)
			pill(Rect2(track.position.x,track.position.y,maxf(6.0,kx-track.position.x),track.size.y),MINT,3)
			draw_circle(Vector2(kx,ky),16 if active else 13,Color(MINT,.24),true,-1,true)
			draw_circle(Vector2(kx,ky),12 if active else 10.5,Color.WHITE,true,-1,true)
			draw_circle(Vector2(kx,ky),4.0,INK,true,-1,true)
			if not is_short_layout():
				var rl0:String = range_labels[i][0]
				var rl1:String = range_labels[i][1]
				var rl1_w := ThemeDB.fallback_font.get_string_size(rl1,HORIZONTAL_ALIGNMENT_LEFT,-1,10).x
				put(rl0,track.position.x,card.end.y-8,10,Color("7b8eb3"))
				put(rl1,track.end.x-rl1_w,card.end.y-8,10,Color("7b8eb3"))
		action(action_btn_rect(0,1),"Done")
		return
	var pair = tracks[selected].colors
	var rank := rank_now
	var stg := stage_index
	var artist_sel := track_artist(tracks[selected])
	if screen == "break":
		var b_left := break_left
		var stage_tag := "STAGE %d / 3" % (stg+1)
		var tag_w := 98.0
		var tag_cr := content_rect(680.0 if is_short_layout() else 560.0)
		var tag_r := Rect2(tag_cr.end.x-tag_w,back_r.position.y+6.0,tag_w,30.0)
		pill(tag_r,Color("162642"),15,Color(MINT,.38),1)
		text_in(stage_tag,tag_r,tag_r.get_center().y+4.2,11,MINT)
		if is_short_layout():
			var rc := content_rect(680.0)
			var left_w := rc.size.x*0.42
			var panel := Rect2(rc.position.x,back_r.end.y+12,left_w,chrome_bottom()-back_r.end.y-12)
			pill(panel,CARD_BG,22,Color(MINT,.28),1)
			var ring_r := clampf(minf(panel.size.x,panel.size.y)*0.29,44.0,70.0)
			var ring_c := Vector2(panel.get_center().x,panel.get_center().y-10.0)
			draw_ambient_sparkles(ring_c.x,ring_c.y,panel.size.x*0.38,panel.size.y*0.36,10,MINT,GOLD)
			draw_countdown_ring(ring_c,ring_r,b_left,5.0,pair)
			text_in(str(tracks[selected].name),Rect2(panel.position.x+12,0,panel.size.x-24,0),panel.end.y-18.0,13,SKY)
			var right_x := rc.position.x+left_w+18.0
			var right_w := rc.end.x-right_x
			var right_rect := Rect2(right_x,0,right_w,0)
			var btn_top := action_btn_rect(0,2).position.y
			var center_y := (back_r.end.y+btn_top)*0.5
			text_in("Final challenge" if stg==1 else "Crown round",right_rect,center_y-66,26,MINT)
			text_in("Next stage starting soon",right_rect,center_y-40,12,SKY)
			text_in(str(score),right_rect,center_y+6,48,Color.WHITE)
			draw_rank_strip(right_rect.get_center().x,center_y+32,rank,10.5)
			draw_stat_pills(right_rect.get_center().x,center_y+56,right_w,false,false)
			action(action_btn_rect(0,2),"Pause")
			action(action_btn_rect(1,2),"Song list",false)
			return
		var btn_top := action_btn_rect(0,2).position.y
		var area_top := back_r.end.y+12.0
		var area_h := maxf(260.0,btn_top-area_top-16.0)
		var center_x := sr.get_center().x
		var ring_r := clampf(minf(sr.size.x*0.21,area_h*0.18),56.0,84.0)
		var stack_h := ring_r*2.0+204.0
		var y0 := area_top+maxf(8.0,(area_h-stack_h)*0.42)
		var ring_c := Vector2(center_x,y0+ring_r)
		draw_ambient_sparkles(center_x,ring_c.y,minf(170.0,sr.size.x*0.38),ring_r*1.45,14,MINT,GOLD)
		draw_countdown_ring(ring_c,ring_r,b_left,5.0,pair)
		var name_rect := content_rect(420.0)
		text_in("Final challenge" if stg==1 else "Crown round",name_rect,ring_c.y+ring_r+42,30,MINT)
		text_in("Take a breath · Next stage in %ds" % maxi(0,int(ceil(b_left))),name_rect,ring_c.y+ring_r+68,14,SKY)
		text_in(str(tracks[selected].name),name_rect,ring_c.y+ring_r+94,16,Color.WHITE)
		var sc_y := ring_c.y+ring_r+142
		text_in(str(score),name_rect,sc_y,48,Color.WHITE)
		draw_rank_strip(center_x,sc_y+30,rank,12.5)
		draw_stat_pills(center_x,sc_y+58,name_rect.size.x,false,false)
		action(action_btn_rect(0,2),"Pause")
		action(action_btn_rect(1,2),"Song list",false)
		return
	if screen == "victory":
		var is_new_best_v:bool = score > 0 and score > previous_best
		var badge_cr := content_rect(680.0 if is_short_layout() else 560.0)
		var vbadge := Rect2(badge_cr.end.x-96.0,back_r.position.y+6.0,96.0,30.0)
		pill(vbadge,Color(GOLD,.16),15,Color(GOLD,.58),1)
		text_in("VICTORY",vbadge,vbadge.get_center().y+4.2,11,GOLD)
		if is_short_layout():
			var rc := content_rect(680.0)
			var left_w := rc.size.x*0.42
			var panel := Rect2(rc.position.x,back_r.end.y+12,left_w,chrome_bottom()-back_r.end.y-12)
			pill(panel,CARD_BG,22,Color(GOLD,.42),1)
			draw_ambient_sparkles(panel.get_center().x,panel.get_center().y,panel.size.x*0.42,panel.size.y*0.40,12,GOLD,MINT)
			var cov_d := clampf(minf(panel.size.x-48,panel.size.y-92),68.0,126.0)
			var cov_at := Vector2(panel.get_center().x-cov_d*0.5,panel.position.y+maxf(38.0,(panel.size.y-cov_d-42)*0.5+14.0))
			draw_crown_trio(panel.get_center().x,cov_at.y-24.0,maxi(rank,6),11.0)
			cover(selected,cov_at,cov_d)
			text_in(str(tracks[selected].name),Rect2(panel.position.x+12,0,panel.size.x-24,0),cov_at.y+cov_d+22,14,SKY)
			var right_x := rc.position.x+left_w+18.0
			var right_w := rc.end.x-right_x
			var right_rect := Rect2(right_x,0,right_w,0)
			var btn_top := action_btn_rect(0,2).position.y
			var center_y := (back_r.end.y+btn_top)*0.5
			text_in("Victory!",right_rect,center_y-66,28,GOLD)
			text_in(str(score),right_rect,center_y-8,54,MINT)
			draw_rank_strip(right_rect.get_center().x,center_y+20,maxi(rank,6),11.0)
			draw_stat_pills(right_rect.get_center().x,center_y+46,right_w,true,is_new_best_v)
			action(action_btn_rect(0,2),"Play again")
			action(action_btn_rect(1,2),"Song list",false)
			return
		var btn_top := action_btn_rect(0,2).position.y
		var area_top := back_r.end.y+12.0
		var area_h := maxf(260.0,btn_top-area_top-16.0)
		var center_x := sr.get_center().x
		var cov_d := clampf(minf(sr.size.x*0.34,area_h*0.26),88.0,148.0)
		var stack_h := cov_d+274.0
		var y0 := area_top+maxf(38.0,(area_h-stack_h)*0.42+32.0)
		var halo_c := Vector2(center_x,y0+cov_d*0.5)
		draw_ambient_sparkles(center_x,y0+cov_d*0.35,minf(180.0,sr.size.x*0.42),cov_d*1.05,20,GOLD,MINT)
		for g in 6:
			var gr := cov_d*(0.52+g*0.075)
			draw_circle(halo_c,gr,Color(GOLD,0.045-g*0.006),true,-1,true)
		draw_crown_trio(center_x,y0-32.0,maxi(rank,6),clampf(cov_d*0.125,12.5,17.5))
		cover(selected,Vector2(center_x-cov_d*0.5,y0),cov_d)
		var name_rect := content_rect(420.0)
		text_in(str(tracks[selected].name),name_rect,y0+cov_d+32,19,SKY)
		if artist_sel != "":
			text_in(artist_sel,name_rect,y0+cov_d+52,13,Color("8ba0c9"))
		var title_y := y0+cov_d+(96 if artist_sel != "" else 76)
		text_in("Victory!",name_rect,title_y,36,GOLD)
		var score_fs := int(clampf(area_h*0.13,48.0,68.0))
		text_in(str(score),name_rect,title_y+10+score_fs*0.92,score_fs,MINT)
		var strip_y := title_y+38+score_fs*0.92
		draw_rank_strip(center_x,strip_y,maxi(rank,6),clampf(area_h*0.025,11.0,15.0))
		draw_stat_pills(center_x,strip_y+28,name_rect.size.x,true,is_new_best_v)
		action(action_btn_rect(0,2),"Play again")
		action(action_btn_rect(1,2),"Song list",false)
		return
	# Pause / Game over / Complete screen
	var status_text := "Paused" if paused else ("Complete" if completed else "Game over")
	var is_new_best:bool = (not paused) and score > 0 and score > previous_best
	var show_rank := rank
	if is_short_layout():
		var rc := content_rect(680.0)
		var left_w := rc.size.x*0.42
		var panel := Rect2(rc.position.x,back_r.end.y+12,left_w,chrome_bottom()-back_r.end.y-12)
		pill(panel,CARD_BG,22,Color(pair[0],.26),1)
		var cov_d := clampf(minf(panel.size.x-44,panel.size.y-64),76.0,152.0)
		var cov_at := Vector2(panel.get_center().x-cov_d*0.5,panel.position.y+maxf(14.0,(panel.size.y-cov_d-34)*0.5))
		cover(selected,cov_at,cov_d)
		text_in(str(tracks[selected].name),Rect2(panel.position.x+12,0,panel.size.x-24,0),cov_at.y+cov_d+24,15,SKY)
		var right_x := rc.position.x+left_w+18.0
		var right_w := rc.end.x-right_x
		var right_rect := Rect2(right_x,0,right_w,0)
		var btn_top := action_btn_rect(0,2).position.y
		var center_y := (back_r.end.y+btn_top)*0.5
		text_in(status_text,right_rect,center_y-68,28,MINT if completed else Color.WHITE)
		text_in(str(score),right_rect,center_y-10,54,MINT)
		draw_rank_strip(right_rect.get_center().x,center_y+18,show_rank,10.5)
		draw_stat_pills(right_rect.get_center().x,center_y+40,right_w,true,is_new_best)
		action(action_btn_rect(0,2),"Resume" if paused else "Play again")
		action(action_btn_rect(1,2),"Song list",false)
		return
	var btn_top := action_btn_rect(0,2).position.y
	var area_top := back_r.end.y+12.0
	var area_h := maxf(260.0,btn_top-area_top-16.0)
	var center_x := sr.get_center().x
	var cov_d := clampf(minf(sr.size.x*0.36,area_h*0.30),92.0,156.0)
	var stack_h := cov_d+232.0
	var y0 := area_top+maxf(8.0,(area_h-stack_h)*0.45)
	var halo_c := Vector2(center_x,y0+cov_d*0.5)
	for g in 6:
		var gr := cov_d*(0.52+g*0.065)
		draw_circle(halo_c,gr,Color(pair[0],0.038-g*0.0055),true,-1,true)
	cover(selected,Vector2(center_x-cov_d*0.5,y0),cov_d)
	var name_rect := content_rect(420.0)
	text_in(str(tracks[selected].name),name_rect,y0+cov_d+36,19,SKY)
	text_in(status_text,name_rect,y0+cov_d+78,34,MINT if completed else Color.WHITE)
	var score_fs := int(clampf(area_h*0.13,48.0,68.0))
	text_in(str(score),name_rect,y0+cov_d+88+score_fs*0.92,score_fs,MINT)
	var stars_y := y0+cov_d+116+score_fs*0.92
	draw_rank_strip(center_x,stars_y,show_rank,clampf(area_h*0.025,11.0,14.5))
	draw_stat_pills(center_x,stars_y+26,name_rect.size.x,true,is_new_best)
	action(action_btn_rect(0,2),"Resume" if paused else "Play again")
	action(action_btn_rect(1,2),"Song list",false)

func menu_input(e):
	if e is InputEventKey and e.pressed and screen == "menu" and search_focused:
		if e.keycode == KEY_BACKSPACE:
			if search_query.length() > 0:
				search_query = search_query.left(search_query.length()-1)
				scroll = 0.0
				queue_redraw()
		elif e.keycode == KEY_ENTER or e.keycode == KEY_KP_ENTER:
			search_focused = false
			hide_kbd()
			queue_redraw()
		elif e.unicode >= 32 and search_query.length() < 48:
			search_query += String.chr(e.unicode)
			scroll = 0.0
			queue_redraw()
		return
	if e is InputEventScreenTouch:
		if e.canceled:
			pointer=-1
			return
		if e.pressed:
			pointer=e.index
			anchor=e.position
			origin=scroll
			slider=-1
			if screen=="settings":
				for i in 3:
					var card := slider_card_rect(i)
					var track := slider_track_rect(i)
					if e.position.x >= card.position.x and e.position.x <= card.end.x and absf(anchor.y-track.get_center().y)<32:
						slider=i
						break
				adjust(anchor.x)
		elif pointer==e.index:
			pointer=-1
			if slider>=0:
				save()
				slider=-1
				queue_redraw()
			elif anchor.distance_to(e.position)<15:
				activate(e.position)
	elif e is InputEventScreenDrag and pointer==e.index:
		if screen=="menu":
			if anchor.distance_to(e.position)>15 and search_focused:
				search_focused=false
				hide_kbd()
			scroll=clampf(origin+anchor.y-e.position.y,0,max_scroll())
		adjust(e.position.x)
		queue_redraw()

func adjust(x:float):
	if slider<0:return
	var track := slider_track_rect(slider)
	var amount := clampf((x-track.position.x)/maxf(1.0,track.size.x),0.0,1.0)
	settings[slider]=snappedf([1,0,0][slider]+amount*[5,4,500][slider],5 if slider==2 else .1)
	queue_redraw()

func activate(p:Vector2):
	if screen == "menu":
		if (scanning or busy) and cancel_btn_rect().has_point(p):
			ui_import("cancel")
			return
		if search_query != "" and search_clear_rect().has_point(p):
			search_query = ""
			scroll = 0.0
			search_focused = true
			show_kbd()
			queue_redraw()
			return
		if search_bar_rect().has_point(p):
			search_focused = true
			show_kbd()
			queue_redraw()
			return
		if search_focused:
			search_focused = false
			hide_kbd()
			queue_redraw()
		if sort_btn_rect().has_point(p):
			sort_mode = (sort_mode + 1) % SORT_LABELS.size()
			scroll = 0.0
			queue_redraw()
			return
		var visible := visible_track_indices()
		if visible.is_empty() and search_query.strip_edges() != "" and empty_clear_rect().has_point(p):
			search_query = ""
			scroll = 0.0
			queue_redraw()
			return
		if busy: return
		if settings_btn_rect().has_point(p):
			confirm_remove = -1
			change("settings")
		elif song_btn_rect().has_point(p):
			ui_import("song")
		elif folder_btn_rect().has_point(p):
			ui_import("folder")
		elif not scanning and rescan_btn_rect().has_point(p):
			ui_import("rescan")
		elif p.y >= menu_header_bottom() and p.y <= chrome_bottom():
			var cols := menu_columns()
			var step := menu_row_step()
			var first_row := maxi(0,int((scroll-16.0)/step))
			var last_row := int(ceil((scroll+safe_rect().size.y)/step))+1
			for slot in range(first_row*cols,mini(visible.size(),(last_row+1)*cols)):
				var orig := visible[slot]
				var card := track_card_rect(slot)
				if orig >= 3 and track_remove_rect(card,orig).has_point(p):
					if confirm_remove == orig and Time.get_ticks_msec() < confirm_remove_at:
						ui_import("remove",orig)
					else:
						confirm_remove = orig
						confirm_remove_at = Time.get_ticks_msec() + 4000
						queue_redraw()
					return
				if card.has_point(p):
					confirm_remove = -1
					start(orig)
					return
			if confirm_remove >= 0:
				confirm_remove = -1
				queue_redraw()
		return
	if busy: return
	if back_btn_rect().has_point(p): back()
	elif screen == "settings":
		if action_btn_rect(0,1).has_point(p): home()
	elif screen == "break":
		if action_btn_rect(1,2).has_point(p): home()
		elif action_btn_rect(0,2).has_point(p): back()
	elif screen == "victory":
		if action_btn_rect(1,2).has_point(p): home()
		elif action_btn_rect(0,2).has_point(p): start(selected)
	elif action_btn_rect(1,2).has_point(p): home()
	elif action_btn_rect(0,2).has_point(p):
		if paused: back()
		else: start(selected)

func set_cover(i:int,data:Dictionary):
	if data.has("cover"):
		var image:=Image.new()
		if image.load_jpg_from_buffer(Marshalls.base64_to_raw(data.cover))==OK:
			cached_art.erase(i)
			cached_art.append(i)
			if cached_art.size()>40:
				var evicted:int=cached_art.pop_front()
				tracks[evicted].erase("art")
				tracks[evicted].erase("requested")
			tracks[i].art=ImageTexture.create_from_image(image)
			image.resize(2,1,Image.INTERPOLATE_LANCZOS)
			tracks[i].colors=[image.get_pixel(0,0).to_html(false),image.get_pixel(1,0).to_html(false)]

func receive(data:Dictionary):
	if data.has("thumbnail"):
		if track_index.has(data.thumbnail):
			set_cover(track_index[data.thumbnail],data)
			queue_redraw()
		return
	queue_redraw()
	if data.has("items"):
		busy=false
		if data.get("first",true):
			visible_count=-1
			confirm_remove=-1
			tracks.resize(3)
			track_index.clear()
			cached_art.clear()
			scroll=0
		for item in data.items:
			var filename := str(item.name)
			if filename.get_basename()=="" or filename.get_extension().to_lower()!="mp3":continue
			if track_index.has(item.id):continue
			track_index[item.id]=tracks.size()
			tracks.append({"name":filename.get_basename(),"id":str(item.id).sha256_text(),"uri":item.id,"level":"Local","colors":PAIRS[filename.hash()%3]})
			var track:Dictionary=tracks.back()
			var old_id:=str(item.get("source",item.id)).sha256_text()
			if old_id!=track.id:
				for section in ["rank","best"]:
					if config.has_section_key(section,old_id):
						config.set_value(section,track.id,maxi(config.get_value(section,old_id,0),config.get_value(section,track.id,0)))
			track.artist=item.get("artist","")
			track.duration=item.get("duration",0)
			track.modified=item.get("modified",0)
			if not str(item.get("title","")).strip_edges().is_empty():track.name=item.title
			var cached=map_index.get_value("maps",track.id,[])
			if cached.size()==2 and cached[0]==track.modified:track.level=cached[1]
		var count:=tracks.size()-3
		scanning=data.get("more",false)
		if not scanning and count>0 and plugin!=null:
			warm_cursor=3
			failed_maps=0
			scanning=true
		message=("Scanning: %d MP3 tracks" if data.get("more",false) else "%d MP3 tracks")%count
		if count==1:message="1 MP3 track"
		if count==0: message="No MP3 files found. Choose another folder."
		if data.has("revoked"):message="Access expired. Select your music again."
		elif data.has("missing"):message="Some files are missing. Rescan your library."
	elif data.has("path") and loading>=3:
		if discarded:
			loading=-1
			return
		set_cover(loading,data)
		message="Finding the beat..."
		if analysis.start(analyze_file.bind(data.path,AudioServer.get_mix_rate()),Thread.PRIORITY_LOW)!=OK:
			busy=false
			autoplay=-1
			loading=-1
			message="Could not analyze track. Try again."
	else:
		scanning=false
		busy=false
		if loading==autoplay:autoplay=-1
		if loading>=3:failed_maps+=1
		loading=-1
	if data.has("cancelled"):
		message="Selection cancelled. Try importing again."
	elif data.has("oversize"):
		message="Choose an MP3 under 96 MiB."
		loading=-1
	elif data.has("denied"):
		message="No access. Select files and allow reading."
		loading=-1
	elif data.has("error"):
		message="Cannot read music. Pick a local folder."
		loading=-1

static func analyze_file(path:String,rate:float)->Dictionary:
	var stream=AudioStreamMP3.load_from_file(path)
	if stream==null or stream.get_length()<0.1:return {}
	var cache:="user://map7-"+FileAccess.get_sha256(path)+".bin"
	if FileAccess.file_exists(cache):
		var file:=FileAccess.open(cache,FileAccess.READ)
		if file:
			var saved=file.get_var(false)
			if saved is Dictionary and saved.has("times") and saved.has("lanes") and saved.has("holds") and saved.times.size()>saved.lanes.size() and saved.lanes.size()==saved.holds.size():
				saved.stream=stream
				return saved
	var audio:=stream.instantiate_playback()
	audio.start()
	var block:=int(rate/50)
	var energy:=PackedFloat32Array()
	var flux:=PackedFloat32Array()
	# Twenty millisecond frames, low-pass decimated to 3.2 kHz.
	var pitch:=PackedInt32Array()
	var prev:=PackedFloat32Array()
	var coeff:=PackedFloat32Array()
	for k in range(2,27):
		coeff.append(2*cos(TAU*k/64.0))
		prev.append(0)
	var samples:=PackedFloat32Array()
	samples.resize(64)
	var peak:=0.0
	for i in int(stream.get_length()*rate/block):
		var frames:=audio.mix_audio(1.0,block)
		if frames.size()<block:break
		for j in 64:
			var sum:=0.0
			for r in range(j*block/64,(j+1)*block/64,3):
				sum+=frames[r].x+frames[r].y
			samples[j]=sum
		var power:=0.0
		var attack:=0.0
		var strongest:=0.0
		var bin:=0
		for k in coeff.size():
			var u:=0.0
			var v:=0.0
			var c:=coeff[k]
			for x in samples:
				var y:float=x+c*u-v
				v=u
				u=y
			var mag:=sqrt(maxf(0,u*u+v*v-c*u*v))
			power+=mag
			attack+=maxf(0,mag-prev[k])*(0.45 if k<2 else 1.0)
			prev[k]=mag
			if k>=2 and mag>strongest:
				strongest=mag
				bin=k+2
		pitch.append(bin if strongest>power*.155 else 0)
		peak=maxf(peak,power)
		energy.append(power)
		flux.append(attack)
	audio.stop()
	if peak<0.001:return {}
	var result:=map_beats(energy,flux,peak,block/rate,pitch)
	if result.is_empty():return {}
	var out:=FileAccess.open(cache+".part",FileAccess.WRITE)
	if out:
		out.store_var(result)
		out.close()
		DirAccess.rename_absolute(cache+".part",cache)
	result.stream=stream
	return result

# Track local pulse in eight-second windows. Each row boundary is
# an absolute source timestamp so tempo changes cannot accumulate drift.
static func map_beats(energy:PackedFloat32Array,flux:PackedFloat32Array,peak:float,step:float,pitch:=PackedInt32Array())->Dictionary:
	var times:=PackedFloat64Array()
	var lanes:=PackedByteArray()
	var holds:=PackedByteArray()
	var period:=25
	var tick:=0
	var window:=-1
	var total:=0.0
	var previous:=-1
	var seed:=17
	while tick<energy.size():
		if tick>=window:
			window=tick+400
			var best_weight:=0.0
			for lag in range(16,42):
				var weight:=0.0
				for k in range(maxi(lag,tick-75),mini(window,energy.size())):
					weight+=flux[k]*flux[k-lag]
				weight/=1.0+0.012*absf(lag-period)
				if weight>best_weight:
					best_weight=weight
					period=lag
		if energy[tick]<peak*0.025:
			tick+=1
			continue
		var center:=-1
		var strength:=0.0
		var floor_level:=0.0
		var start:=maxi(0,tick-12)
		var stop:=mini(energy.size(),tick+13)
		for k in range(start,stop):floor_level+=flux[k]
		floor_level/=stop-start
		for k in range(maxi(previous+13,tick-6) if previous>=0 else tick,mini(energy.size(),tick+8)):
			if flux[k]<maxf(peak*.012,floor_level*1.20):continue
			if k>0 and flux[k]<flux[k-1]:continue
			if k+1<flux.size() and flux[k]<flux[k+1]:continue
			var onset:=flux[k]/(1.0+absf(tick-k)*0.16)
			if onset>strength:
				strength=onset
				center=k
		if center<0:
			tick+=6
			continue
		var tail:=center
		var strongest_run:=0
		for first in range(center,mini(center+6,pitch.size())):
			var base:=pitch[first]
			if base==0:continue
			var misses:=0
			var stable:=0
			var end:=first
			for k in range(first,pitch.size()):
				if energy[k]<peak*.025:break
				if abs(pitch[k]-base)<=1:
					stable+=1
					misses=0
					end=k
				else:misses+=1
				if misses>=5:break
			if stable>strongest_run and stable>=(end-first+1)*.65:
				strongest_run=stable
				tail=end+1
		var sustained:=tail-center>=23
		seed=(seed*31+int(strength*500)+center)%65521
		var lane:=seed%4
		if lanes.size()>0:
			var prev:int=lanes[-1]
			if lane==prev or abs(lane-prev)==3 or (lanes.size()>2 and lane==lanes[-2]):
				lane=(prev+2)%4
				if lanes.size()>1 and lane==lanes[-2]:lane=prev+1 if prev<2 else prev-1
		lanes.append(lane)
		holds.append(int(sustained))
		times.append(center*step)
		previous=center
		if sustained:
			previous=tail
			times.append(previous*step)
		total+=period*step
		tick=previous+13 if sustained else previous+period
	if lanes.is_empty():return {}
	# Very short clips still need three separate targets.
	if lanes.size()<3 and energy.size()>=3:
		lanes=PackedByteArray([1,3,2])
		holds=PackedByteArray([0,0,0])
		period=maxi(13,energy.size()/3)
		times=PackedFloat64Array([0,period*step,period*2*step])
		previous=period*2
		total=3*period*step
	times.append(previous*step+period*step)
	return {"times":times,"lanes":lanes,"holds":holds,"interval":total/lanes.size(),"phase":times[0]}
