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
var sounds := {}
var voices := []
var styles := {}
var score_text := "0"
var wash := GradientTexture2D.new()

var analysis := Thread.new()
var track_index := {}
var cached_art := []
var latency := 0.0
var suspended_at := 0

func request_refresh():
	if plugin!=null:
		plugin.refresh()

func _exit_tree():
	if analysis.is_started():
		analysis.wait_to_finish()

func _ready():
	add_child(music)
	music.finished.connect(track_finished)
	if Engine.has_singleton("StudioMusic"):
		plugin=Engine.get_singleton("StudioMusic")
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
		if selected>=3:
			if not music.playing and clock==0:
				clock=1
				music.play()
			if music.playing:
				var elapsed:float=music.get_playback_position()+AudioServer.get_time_since_last_mix()-latency-settings[2]/1000.0
				pos=maxf(pos,(elapsed-phase)/interval)
		else:
			pos += delta*minf(6.8,settings[0]+score*settings[1]/100.0)
		if HEAD+pos-row > 4:
			finish()
	for i in range(hits.size()-1,-1,-1):
		hits[i].age += delta
		if hits[i].age >= hits[i].duration:
			hits.remove_at(i)
	queue_redraw()

func track_finished():
	if running and selected>=3:
		completed=true
		finish()

func finish():
	music.stop()
	pending.clear()
	var id:String = tracks[selected].id
	config.set_value("best",id,maxi(score,best(selected)))
	save()
	change("over")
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
	if event is InputEventScreenTouch and event.pressed and event.position.y < 96:
		if event.position.x < 70 or event.position.x > size.x-70:
			if event.position.x < 70: home()
			else: pause_game()
			return
	if event is InputEventScreenTouch:
		if event.pressed:
			press(event.index,event.position)
		else:
			if event.canceled and holds.has(event.index):
				finish()
			else:
				if holds.has(event.index):
					holds[event.index].point = event.position
				lift(event.index)
	elif event is InputEventScreenDrag and holds.has(event.index):
		holds[event.index].point = event.position

func lift(id:int):
	if holds.has(id):
		var early:bool = pos+0.000001 < holds[id].until
		var key:Dictionary = holds[id]
		holds.erase(id)
		if early:
			finish()
		else:
			hits.append({"lane":key.lane,"row":key.row,"point":key.point,"age":0.0,"duration":0.32,"release":true})
		queue_redraw()

func play_area() -> Rect2:
	return Rect2(size.x*.09,size.y*.76,size.x*.82,66)

func press(id:int,p:Vector2):
	if not running:
		if not play_area().has_point(p):
			return
		pos = 0
		row = 0
		score = 0
		screen = "play"
		running = true
		ended = false
	var lane:int = LANES[score%16]
	var long_key := is_hold(score)
	var offset := p.y*4/size.y-(HEAD+pos-row)
	if score > 0 and (int(p.x*4/size.x)!=lane or offset < (-1.08 if long_key else -0.08) or offset>1.08):
		finish()
		return
	if selected<3:
		var voice:AudioStreamPlayer = voices[score%8]
		voice.stream = sounds[TUNES[selected%3][score%32]]
		if settings[2] == 0:
			voice.play()
		else:
			pending.append({"voice":voice,"at":Time.get_ticks_msec()+settings[2]})
	if long_key:
		holds[id] = {"lane":lane,"row":row,"point":p,"until":pos+1}
	else:
		hits.append({"lane":lane,"row":row,"point":p,"age":0.0,"duration":0.16,"release":false})
	row += 2 if long_key else 1
	score += 1
	score_text = str(score)

func text_at(value:String,y:float,font_size:int,color:Color):
	draw_string(ThemeDB.fallback_font,Vector2(0,y),value,HORIZONTAL_ALIGNMENT_CENTER,size.x,font_size,color)

func pill(area:Rect2,color:Color,r:int):
	var id := color.to_rgba32()*64+r
	if not styles.has(id):
		var style := StyleBoxFlat.new()
		style.bg_color = color
		style.set_corner_radius_all(r)
		style.corner_detail = 6
		style.anti_aliasing = true
		style.anti_aliasing_size = 0.6
		styles[id] = style
	draw_style_box(styles[id],area)

func marker(p:Vector2,r:float):
	draw_circle(p,r+7,Color(BLUE,.32),true,-1,true)
	draw_circle(p,r+4,BLUE,true,-1,true)
	draw_circle(p,r,INK,true,-1,true)
	draw_arc(p,r,0,TAU,72,Color.WHITE,2.6,true)
	draw_circle(p,r*.30,MINT,true,-1,true)

func feedback(hit:Dictionary,w:float,h:float):
	var u:float = hit.age/hit.duration
	var fade := (1.0-u)*(1.0-u)
	var ease := 1.0-fade
	var p:Vector2 = hit.point
	if not hit.release:
		draw_rect(Rect2(hit.lane*w,(HEAD+pos-hit.row)*h,w,h),Color(BLUE,.58*fade))
		draw_circle(p,12*(1-u),Color(Color.WHITE,1-u),true,-1,true)
	var radius := w*(.09+.28*ease)
	if hit.release:
		radius = w*(.18+.52*ease)
		draw_circle(p,w*.38*ease,Color(MINT,.44*fade),true,-1,true)
		for i in 14:
			var v := Vector2.RIGHT.rotated(i*TAU/14)
			var q := p+v*ease*(55+i%3*14)
			draw_circle(q,3*(1-u),Color(SKY if i%2 else MINT,1-u),true,-1,true)
		draw_arc(p,radius*.75,0,TAU,64,Color(Color.WHITE,fade),2,true)
	draw_arc(p,radius,0,TAU,64,Color(MINT if hit.release else Color.WHITE,1-u),3-1.5*u,true)
	for j in range(8 if hit.release else 5):
		var v := Vector2.RIGHT.rotated(TAU*j/(8 if hit.release else 5)+.3)
		var tip := p+v*(radius+12*ease)
		draw_line(tip-v*8*fade,tip,Color(Color.WHITE,1-u),2,true)

func _draw():
	var w := size.x/4
	var h := size.y/4
	if screen!="play":
		draw_menu()
		if fade>0:
			draw_rect(Rect2(Vector2.ZERO,size),Color(INK,fade*3))
		return
	draw_texture_rect(wash,Rect2(Vector2.ZERO,size),false)
	for i in range(1,4):
		draw_line(Vector2(i*w,0),Vector2(i*w,size.y),Color.WHITE,1)
	var next := row
	for i in range(score,score+7):
		var x:float = LANES[i%16]*w
		var y := (HEAD+pos-next)*h
		var long_key := is_hold(i)
		if y+h < 0:
			break
		if not long_key:
			pill(Rect2(x,y,w,h),Color.BLACK,2)
		if long_key:
			pill(Rect2(x,y-h,w,2*h),INK,2)
			draw_line(Vector2(x+w/2,y-h*.88),Vector2(x+w/2,y+h/2),SKY,4,true)
			marker(Vector2(x+w/2,y+h/2),w*.22)
		next += 2 if long_key else 1
	for hit in hits:
		feedback(hit,w,h)
	for id in holds:
		var key:Dictionary = holds[id]
		var p:Vector2 = key.point
		var top:float = (HEAD+pos-key.row-1)*h
		var left:float = key.lane*w
		pill(Rect2(left,top,w,2*h),INK,2)
		dome(left,w,p,top+2*h)
	pill(Rect2(14,40,46,46),INK,23)
	pill(Rect2(size.x-60,40,46,46),INK,23)
	draw_polyline(PackedVector2Array([Vector2(41,54),Vector2(32,63),Vector2(41,72)]),Color.WHITE,3,true)
	for x in [size.x-43,size.x-34]:
		draw_line(Vector2(x,55),Vector2(x,71),Color.WHITE,4,true)
	pill(Rect2(size.x/2-49,size.y*.052,98,52),Color(INK,.87),26)
	text_at(score_text,size.y*.052+36,30,Color.WHITE)
	for id in holds:
		var touch:Vector2 = holds[id].point
		var pulse := fmod(Time.get_ticks_msec()/1000.0,0.76)/0.76
		draw_arc(touch,w*(.14+.25*pulse),0,TAU,60,Color(MINT,1-pulse),2,true)
		marker(touch,w*.125)

func dome(left:float,w:float,p:Vector2,bottom:float):
	var curve := PackedVector2Array()
	var peak := clampf(p.x-left,0.01,w-0.01)
	for i in 49:
		var t := (i-24)/24.0
		var dx := t*(peak if t<0 else w-peak)
		curve.append(Vector2(left+peak+dx,p.y+w*.48*(1-sqrt(maxf(0,1-t*t)))))
	var fill := curve.duplicate()
	var base := maxf(bottom,p.y+w*.49)
	fill.append(Vector2(left+w,base))
	fill.append(Vector2(left,base))
	draw_colored_polygon(fill,Color("1465ea"))
	for j in 6:
		var line := curve.duplicate()
		for k in line.size():
			line[k].y += (6-j)*3
		draw_polyline(line,Color(MINT,.08+j*.035),4,true)
	draw_polyline(curve,Color(MINT,.16),15,true)
	draw_polyline(curve,Color(MINT,.4),7,true)
	draw_polyline(curve,Color("cbfff6"),2.5,true)

func is_hold(index:int)->bool:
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
		suspended_at=Time.get_ticks_msec()
		music.stream_paused=true
		paused=true
		holds.clear()
		change("pause")

func back():
	if screen=="play":
		pause_game()
	elif screen=="pause":
		for sound in pending: sound.at+=Time.get_ticks_msec()-suspended_at
		paused=false
		music.stream_paused=false
		change("play")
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
	if i>=3 and not (screen=="over" and selected==i):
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
	press(-1,play_area().get_center())

func put(s:String,x:float,y:float,fs:int,col:Color=Color.WHITE,limit:float=-1):
	draw_string(ThemeDB.fallback_font,Vector2(x,y),s,HORIZONTAL_ALIGNMENT_LEFT,limit,fs,col)

func stars(x:float,y:float,n:int,r:float):
	for i in 3:
		var points := PackedVector2Array()
		for j in 10:
			points.append(Vector2(x+i*r*2.65,y)+Vector2.UP.rotated(j*PI/5)*r*(1 if j%2==0 else .48))
		draw_colored_polygon(points,Color("ffda80") if n>=[25,50,100][i] else Color("475576"))

func cover(i:int,at:Vector2,d:float):
	if tracks[i].has("art"):
		draw_texture_rect(tracks[i].art,Rect2(at,Vector2(d,d)),false)
		return
	if i>=3 and plugin!=null and not tracks[i].has("requested"):
		if plugin.thumbnail(tracks[i].uri): tracks[i].requested=true
	var pair = tracks[i].colors
	pill(Rect2(at,Vector2(d,d)),Color(pair[1]),13)
	var center:=at+Vector2.ONE*d*.5
	var accent:=Color(pair[0])
	match i%3:
		0:
			draw_circle(center,d*.34,accent,true,-1,true)
			for j in 5:
				var y:=center.y+j*d*.065
				draw_line(Vector2(at.x,y),Vector2(at.x+d,y),Color(pair[1]),2+j*.5,true)
		1:
			for j in 6:
				draw_arc(at+Vector2(.5,.8)*d,d*(.12+j*.07),PI,TAU,40,accent,2,true)
		2:
			for j in 8:
				var v:=Vector2.UP.rotated(j*PI/4)
				draw_line(center+v*d*.1,center+v*d*.38,accent,4,true)
	draw_circle(center-Vector2(.12,.19)*d,d*.047,Color.WHITE,true,-1,true)

func action(y:float,caption:String,primary:=true):
	pill(Rect2(24,y,size.x-48,56),MINT if primary else Color("202e4b"),18)
	text_at(caption,y+35,18,INK if primary else Color.WHITE)

func draw_menu():
	var w:=size.x
	var h:=size.y
	draw_rect(Rect2(Vector2.ZERO,size),INK)
	if screen=="menu":
		for i in range(maxi(0,int(scroll/120)-1),mini(tracks.size(),int((scroll+h)/120)+1)):
			var y:=236+i*120-scroll
			if y+112<228 or y>h: continue
			pill(Rect2(16,y,w-32,110),Color("18243e"),19)
			cover(i,Vector2(29,y+18),74)
			put(tracks[i].name,116,y+33,17,Color.WHITE,w-215)
			put(tracks[i].level+"   /   Best "+str(best(i)),116,y+57,12,SKY,w-203)
			stars(124,y+80,best(i),8)
			pill(Rect2(w-93,y+33,65,44),MINT,22)
			put("Play",w-77,y+61,15,INK)
		draw_rect(Rect2(0,0,w,228),INK)
		put("IVORY RUSH   /   STUDIO",22,60,13,MINT)
		put("v1.2.0",22,82,12,SKY)
		pill(Rect2(w-119,34,99,48),Color("202e4b"),18)
		put("Settings",w-100,64,15)
		put("Your music",20,142,35)
		pill(Rect2(20,162,w-40,48),Color("203759"),15)
		put("+   Open MP3 folder",38,193,16,MINT)
		if message!="": put(message,20,225,11,SKY,w-36)
		return
	put("<  Back",24,64,17,MINT)
	if screen=="settings":
		put("Settings",24,150,36)
		put("Speed controls apply to piano tracks.",25,181,13,SKY)
		for i in 3:
			var y:=220+i*115
			put(["Starting speed","Acceleration","Audio delay"][i],25,y,17)
			put(("%.1f"%settings[i])+[" rows/s"," / 100"," ms"][i],w-120,y,15,MINT)
			var value:float=(settings[i]-[1,0,0][i])/[5,4,200][i]
			var x:float=32+value*(w-64)
			draw_line(Vector2(32,y+37),Vector2(w-32,y+37),Color("394767"),6,true)
			draw_line(Vector2(32,y+37),Vector2(x,y+37),MINT,6,true)
			draw_circle(Vector2(x,y+37),12,Color.WHITE,true,-1,true)
		action(h-100,"Done")
		return
	cover(selected,Vector2(w*.5-58,h*.16),116)
	text_at(tracks[selected].name.left(24),h*.16+154,20,SKY)
	text_at("Paused" if paused else ("Complete" if completed else "Game over"),h*.49,34,Color.WHITE)
	text_at(str(score),h*.59,60,MINT)
	stars(w*.5-42,h*.64,score,16)
	text_at("Best  "+str(best(selected)),h*.7,16,SKY)
	action(h-170,"Resume" if paused else "Play again")
	action(h-100,"Song list",false)

func menu_input(e):
	if e is InputEventScreenTouch:
		if e.pressed:
			pointer=e.index
			anchor=e.position
			origin=scroll
			slider=-1
			if screen=="settings":
				for i in 3:
					if absf(anchor.y-257-i*115)<32: slider=i
				adjust(anchor.x)
		elif pointer==e.index:
			pointer=-1
			if slider>=0:
				save()
				slider=-1
			elif anchor.distance_to(e.position)<15:
				activate(e.position)
	elif e is InputEventScreenDrag and pointer==e.index:
		if screen=="menu":
			scroll=clampf(origin+anchor.y-e.position.y,0,maxf(0,256+tracks.size()*120-size.y))
		adjust(e.position.x)
		queue_redraw()

func adjust(x:float):
	if slider<0:return
	var amount:=clampf((x-32)/(size.x-64),0,1)
	settings[slider]=snappedf([1,0,0][slider]+amount*[5,4,200][slider],5 if slider==2 else .1)
	queue_redraw()

func activate(p:Vector2):
	if busy:return
	if screen=="menu":
		if p.y<95 and p.x>size.x-135: change("settings")
		elif p.y>=162 and p.y<=210: choose_folder()
		elif p.y>=236:
			var index:=int((p.y+scroll-236)/120)
			if index<tracks.size():start(index)
	elif p.y<94 and p.x<125: back()
	elif screen=="settings":
		if p.y>size.y-100:home()
	elif p.y>=size.y-100: home()
	elif p.y>=size.y-170:
		if paused:back()
		else:start(selected)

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
			if str(item.name).get_extension().to_lower()!="mp3":continue
			track_index[item.id]=tracks.size()
			tracks.append({"name":str(item.name).get_basename(),"id":str(item.id).sha256_text(),"uri":item.id,"level":"Local","colors":PAIRS[str(item.name).hash()%3]})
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
	if stream==null:return {}
	var audio:=stream.instantiate_playback()
	audio.start()
	var block:=int(rate/100)
	var flux:=PackedFloat32Array()
	var previous:=0.0
	for i in mini(2400,int(stream.get_length()*100)):
		var frames:=audio.mix_audio(1.0,block)
		var energy:=0.0
		for j in range(0,frames.size(),8):
			energy+=absf(frames[j].x)
		flux.append(maxf(0,energy-previous))
		previous=energy
	audio.stop()
	var period:=50
	var strength:=0.0
	for lag in range(32,86):
		var weight:=0.0
		for j in range(lag,flux.size()):
			weight+=flux[j]*flux[j-lag]
		if weight>strength:
			period=lag
			strength=weight
	strength=0
	var beat_phase:=0.0
	var step:=block/rate
	for i in period:
		var weight:=0.0
		for j in range(i,flux.size(),period): weight+=flux[j]
		if weight>strength:
			beat_phase=i*step
			strength=weight
	return {"stream":stream,"phase":beat_phase,"interval":period*step}
