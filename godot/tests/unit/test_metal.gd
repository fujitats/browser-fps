extends GutTest
## 画面の部品が無彩色で、文字が読める明るさの差を保つことを確かめる。


func _ratio(a: Color, b: Color) -> float:
	var light: float = a.srgb_to_linear().get_luminance() + 0.05
	var dark: float = b.srgb_to_linear().get_luminance() + 0.05
	return maxf(light / dark, dark / light)


func test_ホームと設定の部品に_色が付いていない() -> void:
	var theme: Theme = MenuLook.theme(1.0)
	for type: String in theme.get_color_type_list():
		for name: String in theme.get_color_list(type):
			assert_eq(theme.get_color(name, type).s, 0.0, "%s の %s" % [type, name])
	for type: String in theme.get_stylebox_type_list():
		for name: String in theme.get_stylebox_list(type):
			var box: StyleBoxTexture = theme.get_stylebox(name, type) as StyleBoxTexture
			if box != null:
				var image: Image = box.texture.get_image()
				for y: int in image.get_height():
					assert_almost_eq(image.get_pixel(image.get_width() >> 1, y).s, 0.0, 0.001, "%s の %s" % [type, name])


func test_押すものの平らな面で_文字が読める() -> void:
	for row: Array in [[MenuLook.BLOCK, MenuLook.TEXT], [MenuLook.LIT, MenuLook.DARK_TEXT], [MenuLook.BLOCK, MenuLook.SOFT], [MenuLook.LIT, RoundVote.DARK_SOFT]]:
		assert_gt(_ratio(Shapes.color(row[0]), Shapes.color(row[1])), 4.5, "面 %x の上の文字 %x" % row)


func test_土台のどこに光が映っても_薄い文字まで読める() -> void:
	for face: int in [MenuLook.BACK, MenuLook.PANE]:
		for i: int in 441:
			var at: Vector2 = Vector2(i % 21, floori(i / 21.0)) / 20.0
			assert_gt(_ratio(Metal.sheet(face, at.x, at.y), Shapes.color(MenuLook.SOFT)), 4.5, "土台 %x の %s" % [face, at])


func test_押すものは_面が1色で平ら() -> void:
	var theme: Theme = MenuLook.theme(1.0)
	for kind: String in ["Button", "Primary", "Ready"]:
		for state: String in ["normal", "pressed", "disabled"]:
			assert_is(theme.get_stylebox(state, kind), StyleBoxFlat, "%s の %s" % [kind, state])


func test_選んでいるものは_面の明るさによらず縁で分かる() -> void:
	var image: Image = Metal.ring(1.0).texture.get_image()
	var middle: int = image.get_height() >> 1
	assert_gt(_ratio(image.get_pixel(0, middle), image.get_pixel(2, middle)), 7.0)
	assert_eq(image.get_pixel(image.get_width() >> 1, middle).a, 0.0, "中は隠さない")


## フォントの指定は、初回のインポートで読もうとしないように、ゲームを動かすときだけ効く(project.godot)。
func test_ゲームを動かすと_指定したフォントで文字を出す() -> void:
	assert_eq(ThemeDB.get_default_theme().default_font, load("res://assets/ui_font.tres"))
	for key: String in ["editor_runtime", "template"]:
		assert_eq(ProjectSettings.get_setting("gui/theme/custom_font." + key), "res://assets/ui_font.tres", key)
