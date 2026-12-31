extends SceneTree

# Supply a short local MP3 via TRACK. Only the platform picker is simulated.
class Picker:
	var ready:=""
	func prepare(id):
		ready=JSON.stringify({"id":id,"path":OS.get_environment("TRACK")})
	func poll(_waiting):
		var reply=ready
		ready=""
		return reply
	func thumbnail(_id):return true

func _initialize():
	call_deferred("run")

func run():
	var g=load("res://Stage.tscn").instantiate()
	root.add_child(g)
	g.config=ConfigFile.new()
	g.map_index=ConfigFile.new()
	g.settings=[3.0,1.2,0.0]
	g.plugin=Picker.new()
	g.receive({"items":[{"id":"test","name":"test.mp3"}],"first":true,"done":true})
	while g.scanning:await process_frame
	assert(g.tracks[3].level.ends_with("BPM"))
	g.start(3)
	while g.busy:await process_frame
	assert(g.running and g.selected==3 and g.count_notes()>=3)
	var n=g.count_notes()
	var breaks=0
	var elapsed=0.0
	var last=-1
	while g.running:
		if g.break_left>0:
			assert(g.screen=="play")
			if elapsed==0:breaks+=1
			elapsed+=g.get_process_delta_time()
		elif g.screen=="play":
			if last!=g.stage_index:
				if last>=0:assert(abs(elapsed-0.85)<0.15)
				elapsed=0.0
				last=g.stage_index
				assert(is_equal_approx(g.music.pitch_scale,g.SPEED[last]))
				print("Stage ",last+1," rate ",g.music.pitch_scale," tiles ",n)
			if g.note<n and g.pos>=g.row:
				g.press(g.note,Vector2((g.lane_at(g.note)+.5)*g.size.x/4,(g.HEAD+0.5)*g.size.y/4))
		await process_frame
	print([breaks,g.screen,g.rank_now,g.score,g.row,g.pos])
	assert(breaks==2 and g.screen=="victory" and g.rank_now==6 and g.score==3*n)
	print("Imported run passed ",g.score," hits")
	g.queue_free()
	await process_frame
	quit()
