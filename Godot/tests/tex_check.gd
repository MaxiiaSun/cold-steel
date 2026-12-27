extends SceneTree
func _initialize() -> void:
	var t := load("res://assets/fx/qi3d/base_E.png") as Texture2D
	print("tex=", t, " size=", t.get_size() if t else null, " mips=", t.has_mipmaps() if t else null)
	if t:
		var im: Image = t.get_image()
		print("img fmt=", im.get_format(), " size=", im.get_size(), " mips=", im.has_mipmaps())
		print("px(480,160)=", im.get_pixel(480, 160), " px(0,0)=", im.get_pixel(0, 0), " px(320+96,160)=", im.get_pixel(416, 160))
	quit(0)
