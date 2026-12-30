extends SceneTree

func _initialize():
	call_deferred("run_check")

func run_check():
	var stage = load("res://Stage.tscn").instantiate()
	root.add_child(stage)
	stage.set_process(false)
	stage.press(0,stage.play_area().get_center())
	assert(stage.score==1)
	for i in range(1,4):
		stage.pos=i
		stage.press(i,Vector2((stage.LANES[i]+0.5)*stage.size.x/4,stage.size.y*0.7))
	var fixed:Vector2 = stage.holds[3].point
	stage._process(0.18)
	assert(stage.holds[3].point==fixed)
	var drag := InputEventScreenDrag.new()
	drag.index=3
	drag.position=Vector2(213,430)
	stage._input(drag)
	stage._process(0.2)
	assert(stage.holds[3].point==drag.position)
	stage.lift(3)
	assert(stage.holds.is_empty() and stage.running)
	stage.press(5,Vector2.ZERO)
	assert(stage.ended)
	print("Contact and release passed")
	quit()
