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
var phase := 0.0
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

const SPEED = [1.0,1.2,1.45]
var stage_index := 0
var rank_now := 0
var reward_time := 0.0
var break_left := 0.0
var max_combo := 0
var combo := 0
var precision := 0.0
var scanning := false
var note := 0
var chart := {}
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
		if stage_index==0:award(int(3.0*note/n))
		elif stage_index==1 and note*2>=n:award(4)
		return
	if selected>=3 and not audio_done:return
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
		pos=minf(-2.0,-chart.times[0]/interval-2.0)
		clock=-0.75
	elif stage_index>0:
		pos=-2.0
	change("play")

func update_clock(delta:float):
	var speed:float=SPEED[stage_index]
	if selected<3:
		pos+=delta*speed*minf(6.8,settings[0]+note*settings[1]/100.0)
		return
	if clock<0:
		clock=minf(0,clock+delta)
		pos=lerpf(-chart.times[0]/interval-2.0,-chart.times[0]/interval,1+clock/0.75)
		if clock==0:
			music.play()
			clock=1
		return
	if audio_done:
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
	if analysis.is_started():
		analysis.wait_to_finish()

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
	config.load("user://studio.cfg")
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
		busy=false
		if result.is_empty():
			message="Cannot decode this MP3."
			queue_redraw()
		else:
			music.stream=result.stream
			chart=result
			chart.erase("stream")
			phase=result.phase
			interval=result.interval
			tracks[loading].level="%.0f BPM"%(60/interval)
			message=""
			begin(loading)
		loading=-1
	if plugin!=null and screen=="menu" and not analysis.is_started():
		var reply:String=plugin.poll(loading>=3)
		if reply!="": receive(JSON.parse_string(reply))
	var viewport_size := get_viewport_rect().size
	var redraw := fade > 0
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
				if pos>=holds[id].until+0.18:finished_fingers.append(id)
			for id in finished_fingers:lift(id)
			finished_fingers.clear()
		check_rank()
		if note<count_notes() and HEAD+pos-row > 4:
			finish()
	for i in range(hits.size()-1,-1,-1):
		hits[i].age += delta
		if hits[i].age >= hits[i].duration:
			hits.remove_at(i)
	queue_redraw()

func track_finished():
	if running and selected>=3:
		audio_done=true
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
					holds[event.index].point = event.position
				lift(event.index)
	elif event is InputEventScreenDrag and holds.has(event.index):
		holds[event.index].point = event.position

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
		return chrome_top() + 56.0
	var top := chrome_top()
	var msg_h := 22.0 if message != "" else 0.0
	return top + 178.0 + msg_h

func settings_btn_rect() -> Rect2:
	var cr := menu_content_rect()
	var bw := 100.0
	var bh := 40.0 if is_short_layout() else 44.0
	return Rect2(cr.end.x-bw,chrome_top(),bw,bh)

func folder_btn_rect() -> Rect2:
	var cr := menu_content_rect()
	if is_short_layout():
		var sb := settings_btn_rect()
		var bw := minf(200.0,cr.size.x*0.36)
		return Rect2(sb.position.x-bw-10.0,chrome_top(),bw,sb.size.y)
	return Rect2(cr.position.x,chrome_top()+118.0,cr.size.x,46.0)

func back_btn_rect() -> Rect2:
	var max_w := 560.0
	if is_short_layout():
		max_w = 640.0 if screen == "settings" else 680.0
	var cr := content_rect(max_w)
	var bh := 40.0 if is_short_layout() else 44.0
	return Rect2(cr.position.x,chrome_top(),92.0,bh)

func menu_row_step() -> float:
	return 100.0 if is_short_layout() else 118.0

func menu_card_h() -> float:
	return 88.0 if is_short_layout() else 106.0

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
	var bw := 66.0 if card.size.x < 340.0 else 72.0
	var bh := 38.0 if is_short_layout() else 42.0
	return Rect2(card.end.x-bw-12.0,card.position.y+(card.size.y-bh)*0.5,bw,bh)

func max_scroll() -> float:
	var cols := menu_columns()
	var rows := int(ceil(float(tracks.size())/float(cols)))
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
	if id>=0 and (int(p.x*4/size.x)!=lane or offset < (-1.08 if long_key else -0.08) or offset>1.08):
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
		holds[id] = {"lane":lane,"row":row,"point":p,"until":maxf(pos+0.45,row+1.0)}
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
	var curve := PackedVector2Array()
	var peak := clampf(p.x-inner_l,0.01,inner_w-0.01)
	var segs := 48
	for i in segs+1:
		var t := (i-segs*.5)/(segs*.5)
		var dx := t*(peak if t<0 else inner_w-peak)
		curve.append(Vector2(inner_l+peak+dx,p.y+arch_h*(1.0-sqrt(maxf(0.0,1.0-t*t)))))
	var fill := curve.duplicate()
	var colors := PackedColorArray()
	var base := maxf(bottom-1.0,p.y+arch_h+2.0)
	var span := maxf(1.0,base-p.y)
	for pt in curve:
		var u := clampf((pt.y-p.y)/span,0.0,1.0)
		colors.append(Color("28a5ff").lerp(Color("1258df"),u))
	fill.append(Vector2(inner_r,base))
	colors.append(Color("0b3696"))
	fill.append(Vector2(inner_l,base))
	colors.append(Color("0b3696"))
	draw_polygon(fill,colors)
	for j in 5:
		var line := curve.duplicate()
		var offset := (5-j)*maxf(2.4,arch_h*.075)
		for k in line.size():
			line[k].x = clampf(line[k].x,inner_l+2.0,inner_r-2.0)
			line[k].y = minf(base,line[k].y+offset)
		draw_polyline(line,Color(MINT,.07+j*.032),4.0,true)
	var glow := PackedVector2Array()
	var rim := PackedVector2Array()
	for i in curve.size():
		var pt := curve[i]
		if pt.x >= inner_l+3.5 and pt.x <= inner_r-3.5:
			glow.append(pt)
		rim.append(Vector2(clampf(pt.x,inner_l+1.4,inner_r-1.4),pt.y))
	if glow.size() >= 2:
		draw_polyline(glow,Color(MINT,.16),13.0,true)
		draw_polyline(glow,Color(SKY,.46),6.0,true)
	draw_polyline(rim,Color("e4fff9"),2.5,true)
	draw_circle(Vector2(inner_l+peak,p.y+1.5),clampf(arch_h*.26,8.0,20.0),Color(MINT,.24),true,-1,true)
	draw_circle(Vector2(inner_l+peak,p.y+1.5),clampf(arch_h*.11,3.5,8.0),Color("e8fffa",.75),true,-1,true)

func is_hold(index:int)->bool:
	if selected>=3:return chart.holds[index]!=0
	return index%[8,6,5][selected%3]==3

func best(i:int)->int:
	return config.get_value("best",tracks[i].id,0)

func save():
	config.set_value("play","settings",settings)
	if not OS.get_cmdline_args().has("--script"): config.save("user://studio.cfg")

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
		change(resume_screen)
	elif screen=="menu":
		get_tree().quit()
	else:
		home()

func home():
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
		loading=i
		busy=true
		message="Reading audio and cover..."
		queue_redraw()
		plugin.prepare(tracks[i].uri)
		return
	begin(i)

func begin(i:int):
	var keep=music.stream if i>=3 else null
	home()
	music.stream=keep
	latency=AudioServer.get_output_latency()
	selected=i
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
	running=true
	ended=false
	new_pass()
	if i<3:press(-1,play_area().get_center())

func put(s:String,x:float,y:float,fs:int,col:Color=Color.WHITE,limit:float=-1):
	var text := fit_text(s,limit,fs) if limit > 0 else s
	draw_string(ThemeDB.fallback_font,Vector2(x,y),text,HORIZONTAL_ALIGNMENT_LEFT,limit,fs,col)

func stars(cx:float,y:float,n:int,r:float):
	var gap := r*2.55
	for i in 3:
		var center := Vector2(cx+(i-1)*gap,y)
		var points := PackedVector2Array()
		for j in 10:
			points.append(center+Vector2.UP.rotated(j*PI/5)*r*(1 if j%2==0 else .48))
		draw_colored_polygon(points,Color("ffda80") if n>=[25,50,100][i] else Color("334366"))

func stars_left(x:float,y:float,n:int,r:float):
	stars(x+r*2.55+r,y,n,r)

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

func draw_menu():
	var sr := safe_rect()
	draw_rect(Rect2(Vector2.ZERO,size),INK)
	if screen=="menu":
		var cr := menu_content_rect()
		var header_b := menu_header_bottom()
		var cols := menu_columns()
		var step := menu_row_step()
		var first_row := maxi(0,int((scroll-16.0)/step))
		var last_row := int(ceil((scroll+sr.size.y)/step))+1
		var first_i := first_row*cols
		var last_i := mini(tracks.size(),(last_row+1)*cols)
		for i in range(first_i,last_i):
			var card := track_card_rect(i)
			if card.end.y < header_b or card.position.y > size.y: continue
			var is_sel:bool = i == selected
			var pair = tracks[i].colors
			pill(card,Color("192744") if is_sel else Color("142038"),18,Color(pair[0],.38) if is_sel else Color(1,1,1,.07),1)
			var cov_d := card.size.y-(22.0 if is_short_layout() else 28.0)
			var cov_pos := card.position+Vector2(13.0,(card.size.y-cov_d)*0.5)
			cover(i,cov_pos,cov_d)
			var pb := play_btn_rect(card)
			var tx := cov_pos.x+cov_d+13.0
			var tw := maxf(40.0,pb.position.x-tx-10.0)
			var b := best(i)
			if is_short_layout():
				put(tracks[i].name,tx,card.position.y+27,16,Color.WHITE,tw)
				put(tracks[i].level+"  /  Best "+str(b),tx,card.position.y+47,12,SKY,tw)
				stars_left(tx,card.position.y+67,b,6.5)
			else:
				put(tracks[i].name,tx,card.position.y+31,17,Color.WHITE,tw)
				put(tracks[i].level+"  /  Best "+str(b),tx,card.position.y+53,12,SKY,tw)
				stars_left(tx,card.position.y+78,b,7.5)
			pill(pb,MINT,int(pb.size.y*0.5))
			text_in("Play",pb,pb.position.y+pb.size.y*0.5+5,14 if pb.size.x < 70 else 15,INK)
		# Sticky header backdrop + subtle bottom separator
		draw_rect(Rect2(0,0,size.x,header_b),INK)
		draw_line(Vector2(cr.position.x,header_b-0.5),Vector2(cr.end.x,header_b-0.5),Color(1,1,1,.08),1)
		var sb := settings_btn_rect()
		var fb := folder_btn_rect()
		var top := chrome_top()
		if is_short_layout():
			put("IVORY RUSH  /  STUDIO",cr.position.x,top+16,12,MINT)
			put("Your music   ·   v1.4.0",cr.position.x,top+41,22,Color.WHITE,fb.position.x-cr.position.x-12)
			pill(fb,Color("1c3354"),int(fb.size.y*0.42),Color(MINT,.28),1)
			text_in("+  Open MP3 folder",fb,fb.position.y+fb.size.y*0.5+5,14,MINT)
		else:
			put("IVORY RUSH  /  STUDIO",cr.position.x,top+18,12,MINT)
			put("v1.4.0",cr.position.x,top+38,12,SKY)
			put("Your music",cr.position.x,top+96,34,Color.WHITE,cr.size.x-96)
			var count_str := "%d tracks"%tracks.size()
			var count_w := ThemeDB.fallback_font.get_string_size(count_str,HORIZONTAL_ALIGNMENT_LEFT,-1,12).x
			put(count_str,cr.end.x-count_w,top+92,12,SKY)
			pill(fb,Color("1c3354"),16,Color(MINT,.28),1)
			text_in("+   Open MP3 folder",fb,fb.position.y+fb.size.y*0.5+5.5,15,MINT)
			if message!="":
				put(message,cr.position.x+2,fb.end.y+19,12,SKY,cr.size.x-4)
		pill(sb,Color("1d2c48"),int(sb.size.y*0.42),Color(1,1,1,.12),1)
		text_in("Settings",sb,sb.position.y+sb.size.y*0.5+5,14 if is_short_layout() else 15,Color.WHITE)
		# Subtle bottom fade over scrolling list behind bottom safe area
		var bi := bottom_inset()
		if bi > 0:
			draw_rect(Rect2(0,size.y-bi,size.x,bi),Color(INK,.92))
		return
	var back_r := back_btn_rect()
	pill(back_r,Color("18253f"),int(back_r.size.y*0.45),Color(1,1,1,.1),1)
	text_in("<  Back",back_r,back_r.position.y+back_r.size.y*0.5+5,15,MINT)
	if screen=="settings":
		var cr := settings_content_rect()
		var ver_w := ThemeDB.fallback_font.get_string_size("v1.4.0",HORIZONTAL_ALIGNMENT_LEFT,-1,12).x
		put("v1.4.0",cr.end.x-ver_w,back_r.position.y+back_r.size.y*0.5+4,12,SKY)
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
			pill(card,Color("162440") if active else Color("142038"),18,Color(MINT,.42) if active else Color(1,1,1,.08),1)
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
	# Pause / Game over / Complete screen
	var status_text := "Paused" if paused else ("Complete" if completed else "Game over")
	var pair = tracks[selected].colors
	var is_new_best:bool = (not paused) and score > 0 and score >= best(selected)
	if is_short_layout():
		var rc := content_rect(680.0)
		var left_w := rc.size.x*0.42
		var panel := Rect2(rc.position.x,back_r.end.y+12,left_w,chrome_bottom()-back_r.end.y-12)
		pill(panel,Color("142038"),22,Color(pair[0],.26),1)
		var cov_d := clampf(minf(panel.size.x-44,panel.size.y-64),76.0,152.0)
		var cov_at := Vector2(panel.get_center().x-cov_d*0.5,panel.position.y+maxf(14.0,(panel.size.y-cov_d-34)*0.5))
		cover(selected,cov_at,cov_d)
		text_in(tracks[selected].name,Rect2(panel.position.x+12,0,panel.size.x-24,0),cov_at.y+cov_d+24,15,SKY)
		var right_x := rc.position.x+left_w+18.0
		var right_w := rc.end.x-right_x
		var right_rect := Rect2(right_x,0,right_w,0)
		var btn_top := action_btn_rect(0,2).position.y
		var center_y := (back_r.end.y+btn_top)*0.5
		text_in(status_text,right_rect,center_y-68,28,MINT if completed else Color.WHITE)
		text_in(str(score),right_rect,center_y-10,54,MINT)
		stars(right_rect.get_center().x,center_y+18,score,14)
		var best_str := ("New best  " if is_new_best else "Best  ")+str(best(selected))
		text_in(best_str,right_rect,center_y+48,14,Color("ffda80") if is_new_best else SKY)
		action(action_btn_rect(0,2),"Resume" if paused else "Play again")
		action(action_btn_rect(1,2),"Song list",false)
		return
	var btn_top := action_btn_rect(0,2).position.y
	var area_top := back_r.end.y+12.0
	var area_h := maxf(260.0,btn_top-area_top-16.0)
	var center_x := sr.get_center().x
	var cov_d := clampf(minf(sr.size.x*0.36,area_h*0.30),92.0,156.0)
	var stack_h := cov_d+224.0
	var y0 := area_top+maxf(8.0,(area_h-stack_h)*0.45)
	var halo_c := Vector2(center_x,y0+cov_d*0.5)
	for g in 6:
		var gr := cov_d*(0.52+g*0.065)
		draw_circle(halo_c,gr,Color(pair[0],0.038-g*0.0055),true,-1,true)
	cover(selected,Vector2(center_x-cov_d*0.5,y0),cov_d)
	var name_rect := content_rect(420.0)
	text_in(tracks[selected].name,name_rect,y0+cov_d+36,19,SKY)
	text_in(status_text,name_rect,y0+cov_d+78,34,MINT if completed else Color.WHITE)
	var score_fs := int(clampf(area_h*0.13,48.0,68.0))
	text_in(str(score),name_rect,y0+cov_d+88+score_fs*0.92,score_fs,MINT)
	var stars_y := y0+cov_d+116+score_fs*0.92
	stars(center_x,stars_y,score,clampf(area_h*0.032,13.0,18.0))
	var best_str := ("New best  " if is_new_best else "Best  ")+str(best(selected))
	var best_w := ThemeDB.fallback_font.get_string_size(best_str,HORIZONTAL_ALIGNMENT_LEFT,-1,15).x+30.0
	var best_r := Rect2(center_x-best_w*0.5,stars_y+26,best_w,32)
	pill(best_r,Color("1a2947"),16,Color("ffda80",.38) if is_new_best else Color(1,1,1,.08),1)
	text_in(best_str,best_r,best_r.position.y+21,15,Color("ffda80") if is_new_best else SKY)
	action(action_btn_rect(0,2),"Resume" if paused else "Play again")
	action(action_btn_rect(1,2),"Song list",false)

func menu_input(e):
	if e is InputEventScreenTouch:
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
	if busy:return
	if screen=="menu":
		if settings_btn_rect().has_point(p): change("settings")
		elif folder_btn_rect().has_point(p): choose_folder()
		elif p.y>=menu_header_bottom() and p.y<=chrome_bottom():
			var cols := menu_columns()
			var step := menu_row_step()
			var first_row := maxi(0,int((scroll-16.0)/step))
			var last_row := int(ceil((scroll+safe_rect().size.y)/step))+1
			for i in range(first_row*cols,mini(tracks.size(),(last_row+1)*cols)):
				if track_card_rect(i).has_point(p):
					start(i)
					return
	elif back_btn_rect().has_point(p): back()
	elif screen=="settings":
		if action_btn_rect(0,1).has_point(p): home()
	elif action_btn_rect(1,2).has_point(p): home()
	elif action_btn_rect(0,2).has_point(p):
		if paused: back()
		else: start(selected)

func choose_folder():
	if plugin==null:
		message="Folder access requires Android."
	else:
		busy=true
		message="Scanning MP3 files..."
		plugin.choose()
	queue_redraw()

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
	busy=false
	message=""
	queue_redraw()
	if data.has("items"):
		if data.get("first",true):
			tracks.resize(3)
			track_index.clear()
			cached_art.clear()
			scroll=0
		for item in data.items:
			var filename := str(item.name)
			if filename.get_basename()=="" or filename.get_extension().to_lower()!="mp3":continue
			track_index[item.id]=tracks.size()
			tracks.append({"name":filename.get_basename(),"id":str(item.id).sha256_text(),"uri":item.id,"level":"Local","colors":PAIRS[filename.hash()%3]})
		var count:=tracks.size()-3
		message=("Scanning: %d MP3 tracks" if data.get("more",false) else "%d MP3 tracks")%count
		if count==0: message="No MP3 files found. Choose another folder."
	elif data.has("path") and loading>=3:
		set_cover(loading,data)
		message="Finding the beat..."
		busy=analysis.start(analyze_file.bind(data.path,AudioServer.get_mix_rate()),Thread.PRIORITY_LOW)==OK
		if not busy:
			loading=-1
			message="Could not analyze track. Try again."
	elif data.has("cancelled"):
		message="Folder not shared. Tap Open to retry."
	elif data.has("oversize"):
		message="Choose an MP3 under 96 MiB."
		loading=-1
	elif data.has("denied"):
		message="No access. Open folder and allow reading."
		loading=-1
	elif data.has("error"):
		message="Cannot read music. Pick a local folder."
		loading=-1

static func analyze_file(path:String,rate:float)->Dictionary:
	var stream=AudioStreamMP3.load_from_file(path)
	if stream==null or stream.get_length()<0.1:return {}
	var cache:="user://map3-"+FileAccess.get_sha256(path)+".bin"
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
	var last:=0.0
	var peak:=0.0
	for i in int(stream.get_length()*rate/block):
		var frames:=audio.mix_audio(1.0,block)
		var power:=0.0
		for j in range(0,frames.size(),16):
			power+=frames[j].length_squared()
		power=sqrt(power)
		peak=maxf(peak,power)
		energy.append(power)
		flux.append(maxf(0,power-last))
		last=power
	audio.stop()
	if peak<0.001:return {}
	var result:=map_beats(energy,flux,peak,block/rate)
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
static func map_beats(energy:PackedFloat32Array,flux:PackedFloat32Array,peak:float,step:float)->Dictionary:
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
		var center:=tick
		var strength:=0.0
		for k in range(maxi(previous+13,tick-5) if previous>=0 else tick,mini(energy.size(),tick+7)):
			var onset:=flux[k]/(1.0+absf(tick-k)*0.15)
			if onset>strength:
				strength=onset
				center=k
		center=maxi(center,previous+13 if previous>=0 else 0)
		if center>=energy.size():break
		var sustained:=center+2*period<energy.size() and lanes.size()>0 and holds[-1]==0
		if sustained:
			for k in range(center+period/2,center+period+5):
				if energy[k]<energy[center]*0.42 or flux[k]>peak*.16:
					sustained=false
					break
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
			previous+=period
			times.append(previous*step)
		total+=period*step
		tick=previous+period
	if lanes.is_empty():return {}
	# Very short clips still need three separate targets.
	if lanes.size()<3 and energy.size()>=39:
		lanes=PackedByteArray([1,3,2])
		holds=PackedByteArray([0,0,0])
		period=energy.size()/3
		times=PackedFloat64Array([0,period*step,period*2*step])
		previous=period*2
		total=3*period*step
	times.append(previous*step+period*step)
	return {"times":times,"lanes":lanes,"holds":holds,"interval":total/lanes.size(),"phase":times[0]}
