extends SceneTree
## HD-2D 性能探针（临时副本）：启动蛛巢深渊大房间并截一张图，打印耗时。

var game: Node

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var t0 := Time.get_ticks_msec()
	var args := OS.get_cmdline_user_args()
	var out_dir: String = args[0] if args.size() > 0 else "user://"
	DirAccess.make_dir_recursive_absolute(out_dir)
	preload("res://tests/test_saves.gd").isolate("qi_hd2d_probe_%d" % OS.get_process_id())
	game = preload("res://Main.tscn").instantiate()
	root.add_child(game)
	game.set_physics_process(false)
	game.set_process(false)
	game.transition = null
	game.pc_title_art.visible = false
	print("[probe] main ready ", Time.get_ticks_msec() - t0, "ms")
	game.run.start(4567, 1)
	game.run.meta.persist = false
	print("[probe] run started ", Time.get_ticks_msec() - t0, "ms")
	var run = game.run
	print("[probe] layout=", run.dungeon.layout != null, " theme=", run.dungeon.theme, " enemies=", run.enemies.size())
	for i in 40:
		await process_frame
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	print("[probe] frames done ", Time.get_ticks_msec() - t0, "ms cavern=", game.battlefield.cavern != null)
	root.get_texture().get_image().save_png("%s/probe.png" % out_dir)
	print("[probe] saved ", Time.get_ticks_msec() - t0, "ms")
	quit(0)
