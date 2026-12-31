extends SceneTree

const Stage = preload("res://stage.gd")

func _initialize():
	call_deferred("run")

func fail(message: String):
	push_error(message)
	quit(1)

func run():
	var track := OS.get_environment("TRACK").strip_edges()
	if track == "":
		fail("Set TRACK to a local MP3 path.")
		return
	var chart: Dictionary = Stage.analyze_file(track, AudioServer.get_mix_rate())
	if chart.is_empty():
		fail("Could not analyze TRACK: " + track)
		return
	var holds: PackedByteArray = chart.holds
	var tiles: int = chart.lanes.size()
	var long_tiles: int = holds.count(1)
	var long_pct: float = 100.0 * float(long_tiles) / float(tiles)
	var consecutive := 0
	for i in range(1, tiles):
		if holds[i - 1] != 0 and holds[i] != 0:
			consecutive += 1
	var seconds: float = chart.stream.get_length()
	var tiles_per_sec: float = float(tiles) / seconds
	var game=Stage.new()
	root.add_child(game)
	game.set_process(false)
	game.selected=3
	game.settings=[3.0,1.2,0.0]
	game.chart=chart
	game.new_pass()
	var rows_per_sec:float=game.distances[-1]/(chart.times[-1]-chart.times[0])
	for k in range(1,chart.times.size()):
		var speed:float=(game.distances[k]-game.distances[k-1])/(chart.times[k]-chart.times[k-1])
		assert(speed+0.0001>=3.0,"Below starting speed")
	game.queue_free()
	print("tiles/s: %.2f" % tiles_per_sec)
	print("long %%: %.2f%% (%d/%d)" % [long_pct, long_tiles, tiles])
	print("rows/sec: %.2f" % rows_per_sec)

	var failed := false
	if long_pct >= 15.0:
		push_error("Long tile share %.2f%% is not below 15%%." % long_pct)
		quit(1)
		failed = true
	if consecutive > 0:
		push_error("%d consecutive hold pair(s)." % consecutive)
		quit(1)
		failed = true
	assert(long_pct < 15.0, "Long tile share must be below 15%")
	assert(consecutive == 0, "Holds must not be consecutive")
	quit(1 if failed else 0)
