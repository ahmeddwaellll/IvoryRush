extends Node2D

const NOTES = [64,71,68,73,71,66,69,68,61,68,76,75,71,68,66,63,
	64,68,71,78,76,73,69,71,68,64,66,73,71,63,66,64]
const LANES = [1,3,2,0,2,1,0,3,1,2,3,0,1,3,2,0]
const INK = Color("0b1125")
const SKY = Color("b3e9ff")
const BLUE = Color("2465ed")
const MINT = Color("69f5cc")
const HEAD = 2.32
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
var wash := GradientTexture2D.new()

func _ready():
	Input.use_accumulated_input = false
	size = get_viewport_rect().size
	wash.gradient = Gradient.new()
	wash.gradient.colors = PackedColorArray([SKY,Color("d4c8fb")])
	wash.fill_to = Vector2(0.35,1)
	for n in NOTES:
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
	size = get_viewport_rect().size
	if running:
		pos += delta*minf(6.8,3.0+score*0.012)
		if HEAD+pos-row > 4:
			finish()
	for i in range(hits.size()-1,-1,-1):
		hits[i].age += delta
		if hits[i].age >= 0.20:
			hits.remove_at(i)
	queue_redraw()

func finish():
	running = false
	ended = true
	holds.clear()
	hits.clear()

func _notification(what):
	if what == NOTIFICATION_APPLICATION_PAUSED and running:
		finish()

func _input(event):
	if event is InputEventScreenTouch:
		if event.pressed:
			press(event.index,event.position)
		else:
			lift(event.index)
	elif event is InputEventScreenDrag and holds.has(event.index):
		holds[event.index].point = event.position

func lift(id:int):
	if holds.has(id):
		var early:bool = pos+0.000001 < holds[id].until
		holds.erase(id)
		if early:
			finish()

func play_area() -> Rect2:
	return Rect2(size.x*.09,size.y*.76,size.x*.82,66)

func press(id:int,p:Vector2):
	if not running:
		if not play_area().has_point(p):
			return
		pos = 0
		row = 0
		score = 0
		running = true
		ended = false
	var lane:int = LANES[score%16]
	var long_key := score%8 == 3
	var offset := p.y*4/size.y-(HEAD+pos-row)
	if score > 0 and (int(p.x*4/size.x)!=lane or offset < (-1.08 if long_key else -0.08) or offset>1.08):
		finish()
		return
	var voice:AudioStreamPlayer = voices[score%8]
	voice.stream = sounds[NOTES[score%32]]
	voice.play()
	if long_key:
		holds[id] = {"lane":lane,"row":row,"point":p,"until":pos+1}
	else:
		hits.append({"lane":lane,"row":row,"point":p,"age":0.0})
	row += 2 if long_key else 1
	score += 1

func text_at(value:String,y:float,font_size:int,color:Color):
	draw_string(ThemeDB.fallback_font,Vector2(0,y),value,HORIZONTAL_ALIGNMENT_CENTER,size.x,font_size,color)

func pill(area:Rect2,color:Color,r:int):
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.set_corner_radius_all(r)
	draw_style_box(style,area)

func marker(p:Vector2,r:float):
	draw_circle(p,r+5,Color(BLUE,.8))
	draw_circle(p,r,INK)
	draw_arc(p,r,0,TAU,48,Color.WHITE,3,true)
	draw_circle(p,r*.31,MINT)

func _draw():
	var w := size.x/4
	var h := size.y/4
	if not running:
		draw_rect(Rect2(Vector2.ZERO,size),INK)
		text_at("I V O R Y    /    S T U D I O",size.y*.11,14,MINT)
		for i in 9:
			var ht:float = [42,76,109,68,140,85,116,73,38][i]
			pill(Rect2(size.x/2+(i-4)*29-10,size.y*.32-ht/2,20,ht),MINT if i==4 else Color("728aff").lerp(SKY,i*.1),10)
		text_at(("Score  %d" % score) if ended else "Morning Glass",size.y*.54,37,Color.WHITE)
		text_at("Four lanes   /   Piano   /   01",size.y*.595,15,SKY)
		text_at("Tap the lowest key. Hold through the trail.",size.y*.69,14,Color.WHITE)
		pill(play_area(),MINT,33)
		text_at("Play again" if ended else "Play",size.y*.76+40,21,INK)
		return
	draw_texture_rect(wash,Rect2(Vector2.ZERO,size),false)
	for i in range(1,4):
		draw_line(Vector2(i*w,0),Vector2(i*w,size.y),Color.WHITE,1)
	var next := row
	for i in range(score,score+7):
		var x:float = LANES[i%16]*w
		var y := (HEAD+pos-next)*h
		var long_key := i%8==3
		draw_rect(Rect2(x,y,w,h),Color.BLACK)
		if long_key:
			draw_rect(Rect2(x,y-h,w,h+1),INK)
			draw_line(Vector2(x+w/2,y-h*.88),Vector2(x+w/2,y+h/2),SKY,4)
			marker(Vector2(x+w/2,y+h/2),w*.22)
		next += 2 if long_key else 1
	for hit in hits:
		var u:float = hit.age/.20
		draw_rect(Rect2(hit.lane*w,(HEAD+pos-hit.row)*h,w,h),Color(BLUE,.46*(1-u)))
		draw_circle(hit.point,11*(1-u),Color.WHITE)
		draw_arc(hit.point,10+26*u,0,TAU,40,Color(1,1,1,1-u),3,true)
		for j in 5:
			var v := Vector2.RIGHT.rotated(TAU*j/5)
			draw_circle(hit.point+v*(16+u*32),3*(1-u),Color.WHITE)
	for key in holds.values():
		var p:Vector2 = key.point
		var top:float = (HEAD+pos-key.row-1)*h
		var edge := clampf(p.y,top,top+2*h)
		draw_rect(Rect2(key.lane*w,top,w,edge-top),INK)
		draw_rect(Rect2(key.lane*w,edge,w,top+2*h-edge),BLUE)
		draw_line(p-Vector2(24,0),p+Vector2(24,0),MINT,4)
		marker(p,w*.22)
	pill(Rect2(size.x/2-49,size.y*.052,98,52),Color(INK,.87),26)
	text_at(str(score),size.y*.052+36,30,Color.WHITE)
