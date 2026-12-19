extends Node2D
## マル格闘 - Godot試作
## 2D対戦格闘: 移動/ジャンプ/しゃがみ/ガード/弱・強攻撃/必殺技(ハート波動)
## 操作: バーチャルスティック+ボタン(マルチタッチ) / キーボード併用可

const W := 960.0
const H := 540.0
const GROUND := 452.0
const GRAV := 2100.0

var font: Font
var sounds := {}
var players: Array = []
var projectiles: Array = []
var particles: Array = []
var floaters: Array = []  # {pos, text, t, color}

var phase := "intro"  # intro / fight / ko / match_end
var phase_t := 0.0
var round_num := 1
var wins := [0, 0]
var timer_sec := 60.0
var hitstop := 0.0
var shake := 0.0
var banner := ""
var banner_t := 0.0
var autotest := false
var test_t := 0.0
var shots_taken := 0
var elapsed := 0.0

# --- touch controls ---
var stick_center := Vector2(128, 428)
var stick_radius := 72.0
var stick_touch_id := -1
var stick_vec := Vector2.ZERO
var buttons := [
	{"id": "weak", "label": "弱", "pos": Vector2(772, 458), "r": 44.0, "color": Color(0.35, 0.75, 1.0)},
	{"id": "strong", "label": "強", "pos": Vector2(872, 408), "r": 44.0, "color": Color(1.0, 0.55, 0.3)},
	{"id": "special", "label": "必殺", "pos": Vector2(872, 502), "r": 38.0, "color": Color(1.0, 0.4, 0.75)},
]
var button_touch := {}  # touch_id -> button id
var btn_held := {"weak": false, "strong": false, "special": false}
var btn_pressed := {"weak": false, "strong": false, "special": false}

class Fighter:
	var pos := Vector2.ZERO
	var vel := Vector2.ZERO
	var hp := 100.0
	var facing := 1
	var on_ground := true
	var crouch := false
	var guard := false
	var attack := ""        # "", "weak", "strong", "special"
	var attack_t := 0.0
	var hit_done := false
	var stun := 0.0
	var ko := false
	var walk_phase := 0.0
	var flash := 0.0
	var special_cd := 0.0
	var ai_t := 0.0
	var ai_move := 0
	var body_color := Color(1, 0.95, 0.85)
	var accent := Color(0.45, 0.85, 1.0)
	var name := "マル"

func _ready() -> void:
	font = load("res://assets/noto.ttf")
	for n in ["hit", "swing", "jump", "special", "ko", "guard"]:
		var p := AudioStreamPlayer.new()
		p.stream = load("res://assets/%s.wav" % n)
		add_child(p)
		sounds[n] = p
	autotest = OS.get_cmdline_user_args().has("--autotest") or OS.get_cmdline_args().has("--autotest")
	if autotest:
		Engine.time_scale = 3.0
	reset_match()

func play(n: String) -> void:
	if sounds.has(n):
		sounds[n].play()

func reset_match() -> void:
	wins = [0, 0]
	round_num = 1
	start_round()

func start_round() -> void:
	players.clear()
	projectiles.clear()
	particles.clear()
	floaters.clear()
	var p1 := Fighter.new()
	p1.pos = Vector2(300, GROUND)
	p1.facing = 1
	p1.name = "マル"
	p1.body_color = Color(1.0, 0.95, 0.84)
	p1.accent = Color(0.45, 0.85, 1.0)
	var p2 := Fighter.new()
	p2.pos = Vector2(660, GROUND)
	p2.facing = -1
	p2.name = "影マル"
	p2.body_color = Color(0.32, 0.26, 0.45)
	p2.accent = Color(1.0, 0.35, 0.45)
	players = [p1, p2]
	timer_sec = 60.0
	phase = "intro"
	phase_t = 0.0
	banner = "ROUND %d" % round_num
	banner_t = 1.1

# ---------------- input ----------------
func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		var e := event as InputEventScreenTouch
		if e.pressed:
			if e.position.x < W * 0.45 and stick_touch_id == -1:
				stick_touch_id = e.index
				_update_stick(e.position)
			else:
				for b in buttons:
					if e.position.distance_to(b.pos) <= b.r + 14:
						button_touch[e.index] = b.id
						btn_held[b.id] = true
						btn_pressed[b.id] = true
		else:
			if e.index == stick_touch_id:
				stick_touch_id = -1
				stick_vec = Vector2.ZERO
			if button_touch.has(e.index):
				btn_held[button_touch[e.index]] = false
				button_touch.erase(e.index)
	elif event is InputEventScreenDrag:
		var e := event as InputEventScreenDrag
		if e.index == stick_touch_id:
			_update_stick(e.position)
	elif event is InputEventMouseButton:
		# PCでの確認用: マウスでもスティック/ボタンを操作可能
		var e := event as InputEventMouseButton
		if e.button_index == MOUSE_BUTTON_LEFT:
			if e.pressed:
				if e.position.x < W * 0.45 and stick_touch_id == -1:
					stick_touch_id = 999
					_update_stick(e.position)
				else:
					for b in buttons:
						if e.position.distance_to(b.pos) <= b.r + 14:
							button_touch[999] = b.id
							btn_held[b.id] = true
							btn_pressed[b.id] = true
			else:
				if stick_touch_id == 999:
					stick_touch_id = -1
					stick_vec = Vector2.ZERO
				if button_touch.has(999):
					btn_held[button_touch[999]] = false
					button_touch.erase(999)
	elif event is InputEventMouseMotion:
		if stick_touch_id == 999:
			_update_stick((event as InputEventMouseMotion).position)

func _update_stick(p: Vector2) -> void:
	var d := p - stick_center
	if d.length() > stick_radius:
		d = d.normalized() * stick_radius
	stick_vec = d / stick_radius

func key(code: Key) -> bool:
	return Input.is_physical_key_pressed(code)

func player_input() -> Dictionary:
	var move := 0
	var jump := false
	var crouch := false
	var guard := false
	if key(KEY_A) or key(KEY_LEFT): move -= 1
	if key(KEY_D) or key(KEY_RIGHT): move += 1
	if key(KEY_W) or key(KEY_UP): jump = true
	if key(KEY_S) or key(KEY_DOWN): crouch = true
	if key(KEY_L) or key(KEY_C): guard = true
	# virtual stick
	if stick_vec.x < -0.32: move = -1
	elif stick_vec.x > 0.32: move = 1
	if stick_vec.y < -0.55: jump = true
	if stick_vec.y > 0.55: crouch = true
	# スティックを相手と反対へ倒す = ガード(格ゲーの後ろガード)
	var me: Fighter = players[0]
	if move != 0 and move != me.facing and me.on_ground and not crouch:
		guard = true
	return {
		"move": move, "jump": jump, "crouch": crouch, "guard": guard,
		"weak": btn_pressed.weak or Input.is_physical_key_pressed(KEY_J) or Input.is_physical_key_pressed(KEY_Z),
		"strong": btn_pressed.strong or Input.is_physical_key_pressed(KEY_K) or Input.is_physical_key_pressed(KEY_X),
		"special": btn_pressed.special or Input.is_physical_key_pressed(KEY_U) or Input.is_physical_key_pressed(KEY_V),
	}

func ai_input(idx: int, delta: float) -> Dictionary:
	var me: Fighter = players[idx]
	var foe: Fighter = players[1 - idx]
	var dist: float = foe.pos.x - me.pos.x
	var adist := absf(dist)
	me.ai_t -= delta
	var inp := {"move": 0, "jump": false, "crouch": false, "guard": false,
		"weak": false, "strong": false, "special": false}
	if me.ai_t <= 0.0:
		# CPU(影マル)は人間が勝ちやすいよう少しだけ反応を鈍くする
		me.ai_t = randf_range(0.26, 0.52) if idx == 1 else randf_range(0.18, 0.42)
		var r := randf()
		if adist > 260:
			me.ai_move = int(signf(dist))
			if r < 0.22 and me.special_cd <= 0.0: inp.special = true
			elif r < 0.32: inp.jump = true
		elif adist > 105:
			me.ai_move = int(signf(dist))
			if r < 0.15: inp.jump = true
		else:
			me.ai_move = 0
			if r < 0.42: inp.weak = true
			elif r < 0.66: inp.strong = true
			elif r < 0.78: inp.guard = true
			elif r < 0.86: me.ai_move = -int(signf(dist))
			elif r < 0.92: inp.crouch = true
		# 相手の攻撃中はガードしやすい
		if foe.attack != "" and adist < 150 and randf() < 0.55:
			inp.guard = true
			inp.weak = false; inp.strong = false
	inp.move = me.ai_move
	if inp.guard:
		inp.move = -me.facing
	return inp

# ---------------- game logic ----------------
func _process(delta: float) -> void:
	elapsed += delta
	if banner_t > 0: banner_t -= delta
	if hitstop > 0:
		hitstop -= delta
		queue_redraw()
		return
	phase_t += delta
	match phase:
		"intro":
			if phase_t > 1.15:
				phase = "fight"; phase_t = 0.0
				banner = "FIGHT!"; banner_t = 0.7
		"fight":
			timer_sec -= delta
			if timer_sec <= 0:
				timer_sec = 0
				end_round(0 if players[0].hp >= players[1].hp else 1, "TIME UP")
			else:
				var inp0 := ai_input(0, delta) if autotest else player_input()
				var inp1 := ai_input(1, delta)
				step_fighter(0, inp0, delta)
				step_fighter(1, inp1, delta)
				step_projectiles(delta)
		"ko":
			step_physics_only(delta)
			if phase_t > 2.2:
				if wins[0] >= 2 or wins[1] >= 2:
					phase = "match_end"; phase_t = 0.0
					banner = ("%s WIN!" % players[0 if wins[0] >= 2 else 1].name)
					banner_t = 999.0
					if autotest:
						print("AUTOTEST_MATCH_END wins=", wins, " hp=", players[0].hp, ",", players[1].hp)
						await get_tree().create_timer(0.4).timeout
						save_shot("shot_match_end.png")
						get_tree().quit()
				else:
					round_num += 1
					start_round()
		"match_end":
			step_physics_only(delta)
			if not autotest and (key(KEY_R) or btn_pressed.weak):
				reset_match()
	for f in floaters:
		f.t += delta
		f.pos.y -= 42 * delta
	floaters = floaters.filter(func(f): return f.t < 0.9)
	for p in particles:
		p.t += delta
		p.pos += p.vel * delta
		p.vel.y += 900 * delta
	particles = particles.filter(func(p): return p.t < p.life)
	shake = maxf(0.0, shake - delta * 26.0)
	btn_pressed = {"weak": false, "strong": false, "special": false}
	if autotest:
		test_t += delta
		if test_t > 2.0 and shots_taken == 0:
			save_shot("shot_fight.png"); shots_taken += 1
		if test_t > 7.0 and shots_taken == 1:
			save_shot("shot_action.png"); shots_taken += 1
		if test_t > 60.0:
			print("AUTOTEST_TIMEOUT wins=", wins, " hp=", players[0].hp, ",", players[1].hp, " phase=", phase)
			save_shot("shot_timeout.png")
			get_tree().quit()
	queue_redraw()

func save_shot(fname: String) -> void:
	if DisplayServer.get_name() == "headless":
		print("SHOT_SKIPPED_HEADLESS ", fname)
		return
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var path := "user://" + fname
	img.save_png(path)
	print("SHOT_SAVED ", ProjectSettings.globalize_path(path))

func step_physics_only(delta: float) -> void:
	for f in players:
		f.vel.y += GRAV * delta
		f.pos += f.vel * delta
		if f.pos.y >= GROUND:
			f.pos.y = GROUND; f.vel.y = 0; f.vel.x = move_toward(f.vel.x, 0, 1400 * delta)
			f.on_ground = true
	step_projectiles(delta)

func step_fighter(idx: int, inp: Dictionary, delta: float) -> void:
	var me: Fighter = players[idx]
	var foe: Fighter = players[1 - idx]
	if me.flash > 0: me.flash -= delta
	if me.special_cd > 0: me.special_cd -= delta
	# 向き
	if me.on_ground and me.attack == "" and me.stun <= 0:
		me.facing = 1 if foe.pos.x >= me.pos.x else -1
	me.crouch = false
	me.guard = false
	if me.stun > 0:
		me.stun -= delta
	elif me.attack != "":
		me.attack_t += delta
		var spec := attack_spec(me.attack)
		if not me.hit_done and me.attack_t >= spec.startup and me.attack_t <= spec.startup + spec.active:
			if me.attack == "special":
				if me.attack_t >= spec.startup:
					me.hit_done = true
					spawn_projectile(idx)
			else:
				var fist := Vector2(me.pos.x + me.facing * spec.range, me.pos.y - (52 if me.crouch else 78))
				if fist.x >= foe.pos.x - 40 and fist.x <= foe.pos.x + 40 \
						and fist.y >= foe.pos.y - (78 if foe.crouch else 118) and fist.y <= foe.pos.y + 6:
					me.hit_done = true
					apply_hit(idx, spec.dmg, spec.kb, me.attack == "strong")
		if me.attack_t >= spec.total:
			me.attack = ""; me.attack_t = 0.0
	else:
		# 自由行動
		if inp.crouch and me.on_ground:
			me.crouch = true
			me.vel.x = move_toward(me.vel.x, 0, 2000 * delta)
		elif inp.guard and me.on_ground:
			me.guard = true
			me.vel.x = move_toward(me.vel.x, inp.move * 90.0, 2000 * delta)
		else:
			var speed := 265.0 if me.on_ground else 235.0
			me.vel.x = inp.move * speed
			if inp.move != 0 and me.on_ground:
				me.walk_phase += delta * 11.0
		if inp.jump and me.on_ground and not me.crouch:
			me.vel.y = -820.0
			me.on_ground = false
			if idx == 0: play("jump")
		if inp.weak: start_attack(me, "weak")
		elif inp.strong: start_attack(me, "strong")
		elif inp.special and me.special_cd <= 0.0: start_attack(me, "special")
	# 物理
	me.vel.y += GRAV * delta
	me.pos += me.vel * delta
	me.pos.x = clampf(me.pos.x, 56, W - 56)
	if me.pos.y >= GROUND:
		me.pos.y = GROUND
		if not me.on_ground:
			me.vel.x = 0
		me.vel.y = 0
		me.on_ground = true
	else:
		me.on_ground = false
	# 体の重なり防止
	var dx: float = players[1].pos.x - players[0].pos.x
	if absf(dx) < 62 and absf(players[0].pos.y - players[1].pos.y) < 90:
		var push := (62 - absf(dx)) * 0.5 * signf(dx if dx != 0 else 1.0)
		players[0].pos.x = clampf(players[0].pos.x - push, 56, W - 56)
		players[1].pos.x = clampf(players[1].pos.x + push, 56, W - 56)

func attack_spec(kind: String) -> Dictionary:
	match kind:
		"weak": return {"startup": 0.07, "active": 0.10, "total": 0.34, "range": 78.0, "dmg": 6.0, "kb": 150.0}
		"strong": return {"startup": 0.20, "active": 0.12, "total": 0.62, "range": 92.0, "dmg": 12.0, "kb": 340.0}
		_: return {"startup": 0.28, "active": 0.05, "total": 0.70, "range": 0.0, "dmg": 14.0, "kb": 260.0}

func start_attack(me: Fighter, kind: String) -> void:
	me.attack = kind
	me.attack_t = 0.0
	me.hit_done = false
	if kind == "special":
		me.special_cd = 2.6
		play("special")
	else:
		play("swing")
	if me.on_ground:
		me.vel.x = me.facing * (60.0 if kind == "weak" else 30.0)

func spawn_projectile(idx: int) -> void:
	var me: Fighter = players[idx]
	projectiles.append({
		"pos": Vector2(me.pos.x + me.facing * 52, me.pos.y - 82),
		"vel": Vector2(me.facing * 540.0, 0), "owner": idx, "t": 0.0,
	})

func step_projectiles(delta: float) -> void:
	var keep := []
	for pr in projectiles:
		pr.t += delta
		pr.pos += pr.vel * delta
		var foe: Fighter = players[1 - pr.owner]
		var dead: bool = pr.pos.x < -40 or pr.pos.x > W + 40
		if phase == "fight" and not dead \
				and absf(pr.pos.x - foe.pos.x) < 42 \
				and pr.pos.y >= foe.pos.y - 118 and pr.pos.y <= foe.pos.y:
			apply_hit(pr.owner, 14.0, 260.0, true)
			dead = true
		if not dead:
			keep.append(pr)
	projectiles = keep

func apply_hit(attacker: int, dmg: float, kb: float, heavy: bool) -> void:
	var foe: Fighter = players[1 - attacker]
	var atk: Fighter = players[attacker]
	var guarded: bool = foe.guard and foe.on_ground
	var real := dmg
	if guarded:
		real = 1.0
		play("guard")
		foe.stun = maxf(foe.stun, 0.16)
		add_floater(foe.pos + Vector2(0, -140), "ガード!", Color(0.6, 0.9, 1))
	else:
		play("hit")
		foe.stun = 0.34 if heavy else 0.22
		foe.attack = ""
		hitstop = 0.055 if heavy else 0.035
		shake = 7.0 if heavy else 4.0
	foe.hp = maxf(0.0, foe.hp - real)
	foe.flash = 0.14
	foe.vel.x = atk.facing * kb
	if not foe.on_ground:
		foe.vel.y = -260.0
	add_floater(foe.pos + Vector2(0, -150), "-%d" % int(real), Color(1, 0.85, 0.4) if not guarded else Color(0.7, 0.9, 1))
	spawn_particles(Vector2(foe.pos.x - atk.facing * 30, foe.pos.y - 84), foe.accent, 14 if heavy else 8)
	print("HIT attacker=", attacker, " dmg=", real, " hp=", players[0].hp, ",", players[1].hp)
	if foe.hp <= 0.0:
		foe.ko = true
		end_round(attacker, "K.O.!")

func end_round(winner: int, text: String) -> void:
	if phase != "fight":
		return
	phase = "ko"
	phase_t = 0.0
	wins[winner] += 1
	banner = text
	banner_t = 2.0
	shake = 10.0
	play("ko")
	var loser: Fighter = players[1 - winner]
	loser.ko = true
	loser.vel = Vector2(players[winner].facing * 380.0, -420.0)
	loser.on_ground = false
	print("ROUND_END winner=", winner, " wins=", wins)

func add_floater(pos: Vector2, text: String, color: Color) -> void:
	floaters.append({"pos": pos, "text": text, "t": 0.0, "color": color})

func spawn_particles(pos: Vector2, color: Color, count: int) -> void:
	for i in count:
		var a := randf_range(0, TAU)
		var sp := randf_range(90, 330)
		particles.append({"pos": pos, "vel": Vector2(cos(a), sin(a)) * sp,
			"t": 0.0, "life": randf_range(0.25, 0.55), "color": color, "r": randf_range(2.5, 5.5)})

# ---------------- drawing ----------------
func _draw() -> void:
	var off := Vector2(randf_range(-shake, shake), randf_range(-shake, shake)) if shake > 0.2 else Vector2.ZERO
	draw_set_transform(off, 0, Vector2.ONE)
	draw_background()
	for pr in projectiles:
		draw_heart(pr.pos, 20.0 + sin(elapsed * 18.0) * 3.0, Color(1, 0.45, 0.8))
		draw_heart(pr.pos, 11.0, Color(1, 0.85, 0.95))
	for i in 2:
		draw_fighter(players[i], i)
	for p in particles:
		draw_circle(p.pos, p.r, p.color)
	for f in floaters:
		draw_text_center(f.text, f.pos, 24, f.color)
	draw_set_transform(Vector2.ZERO, 0, Vector2.ONE)
	draw_hud()
	draw_touch_controls()
	if banner_t > 0 and banner != "":
		var scale := 1.0 + maxf(0.0, banner_t - 0.85) * 1.6 if phase != "match_end" else 1.0
		draw_text_center(banner, Vector2(W / 2, 215), int(64 * scale), Color(1, 0.9, 0.35), true)
	if phase == "match_end":
		draw_text_center("弱ボタン / Rキーでリスタート", Vector2(W / 2, 285), 26, Color.WHITE, true)

func draw_background() -> void:
	# 夕焼け空
	for i in 12:
		var t := float(i) / 12.0
		draw_rect(Rect2(0, t * 360, W, 32), Color(0.16 + t * 0.55, 0.14 + t * 0.28, 0.38 - t * 0.12))
	draw_circle(Vector2(790, 105), 46, Color(1, 0.82, 0.45))
	draw_circle(Vector2(790, 105), 60, Color(1, 0.7, 0.4, 0.25))
	# 丘と畑
	draw_colored_polygon(PackedVector2Array([Vector2(0, 360), Vector2(240, 300), Vector2(520, 355), Vector2(760, 305), Vector2(960, 360), Vector2(960, 452), Vector2(0, 452)]), Color(0.24, 0.42, 0.26))
	draw_rect(Rect2(0, GROUND, W, H - GROUND), Color(0.36, 0.26, 0.17))
	draw_rect(Rect2(0, GROUND, W, 8), Color(0.5, 0.38, 0.24))
	# 柵
	for x in range(30, 960, 86):
		draw_rect(Rect2(x, 392, 10, 62), Color(0.45, 0.32, 0.2))
	draw_rect(Rect2(0, 408, W, 8), Color(0.5, 0.36, 0.22))
	draw_rect(Rect2(0, 434, W, 8), Color(0.5, 0.36, 0.22))
	# 作物
	for x in range(55, 960, 64):
		var sway := sin(elapsed * 2.0 + x * 0.05) * 3.0
		draw_line(Vector2(x, GROUND), Vector2(x + sway, GROUND - 30), Color(0.35, 0.7, 0.35), 4)
		draw_circle(Vector2(x + sway, GROUND - 34), 7, Color(0.55, 0.85, 0.4))

func draw_heart(c: Vector2, s: float, color: Color) -> void:
	var pts := PackedVector2Array()
	for i in 25:
		var t := TAU * float(i) / 24.0
		var x := 16 * pow(sin(t), 3)
		var y := 13 * cos(t) - 5 * cos(2 * t) - 2 * cos(3 * t) - cos(4 * t)
		pts.append(c + Vector2(x, -y) * s / 17.0)
	draw_colored_polygon(pts, color)

func draw_fighter(f: Fighter, idx: int) -> void:
	var p := f.pos
	var squash := 0.78 if f.crouch else 1.0
	var bob := sin(f.walk_phase) * 3.0 if f.on_ground and f.attack == "" and not f.ko else 0.0
	var body_c := p + Vector2(0, -58 * squash + bob)
	var body_col := f.body_color
	if f.flash > 0:
		body_col = Color(1, 0.45, 0.4)
	# 影
	draw_ellipse_shadow(Vector2(p.x, GROUND + 10), 46, 10)
	if f.ko and f.on_ground:
		# 倒れた姿
		draw_set_transform(p + Vector2(0, -22), f.facing * 0.25, Vector2(1.25, 0.72))
		draw_circle(Vector2.ZERO, 44, body_col)
		draw_set_transform(Vector2.ZERO, 0, Vector2.ONE)
		draw_text_center("× ×", p + Vector2(0, -58), 30, Color(0.2, 0.2, 0.25), true)
		return
	# 足
	var step := sin(f.walk_phase) * 12.0 if f.on_ground else 8.0
	draw_circle(p + Vector2(-16 + step, -8), 13, body_col.darkened(0.12))
	draw_circle(p + Vector2(16 - step, -8), 13, body_col.darkened(0.12))
	# 体(丸い)
	draw_set_transform(body_c, 0, Vector2(1.0, squash))
	draw_circle(Vector2.ZERO, 46, body_col)
	draw_circle(Vector2(-14, -16), 30, body_col.lightened(0.06))
	draw_set_transform(Vector2.ZERO, 0, Vector2.ONE)
	# 腕/パンチ
	var arm_base := body_c + Vector2(f.facing * 30, 6)
	var fist := arm_base + Vector2(f.facing * 16, 10)
	if f.attack == "weak" or f.attack == "strong":
		var spec := attack_spec(f.attack)
		var prog: float = clampf(f.attack_t / (spec.startup + spec.active), 0.0, 1.0)
		var ext: float = sin(prog * PI) * (spec.range - 34)
		fist = arm_base + Vector2(f.facing * (16 + ext), -6)
		if prog > 0.35 and prog < 0.95:
			draw_arc(fist, 20, 0, TAU, 20, Color(1, 1, 1, 0.55), 4)
	elif f.attack == "special":
		fist = arm_base + Vector2(f.facing * 34, -22)
		draw_heart(fist + Vector2(f.facing * 18, -8), 16 + sin(elapsed * 20) * 3, Color(1, 0.5, 0.85))
	elif f.guard:
		fist = body_c + Vector2(f.facing * 44, -2)
		draw_arc(body_c + Vector2(f.facing * 30, 0), 52, -1.25 if f.facing > 0 else PI - 1.25,
			1.25 if f.facing > 0 else PI + 1.25, 24, Color(0.55, 0.9, 1, 0.8), 6)
	draw_line(arm_base, fist, body_col.darkened(0.08), 17)
	draw_circle(fist, 15, body_col)
	# 反対の手にハート型ライトスティック
	var hand2 := body_c + Vector2(-f.facing * 38, 12)
	draw_line(body_c + Vector2(-f.facing * 28, 8), hand2, body_col.darkened(0.08), 15)
	draw_line(hand2, hand2 + Vector2(-f.facing * 6, -26), Color(0.75, 0.8, 0.9), 6)
	draw_heart(hand2 + Vector2(-f.facing * 8, -38), 13, f.accent)
	# 顔: 黒サングラス
	var face_y := body_c.y - 12 * squash
	draw_rect(Rect2(body_c.x - 34, face_y - 11, 68, 22), Color(0.08, 0.08, 0.12))
	draw_rect(Rect2(body_c.x - 30, face_y - 8, 24, 7), Color(0.35, 0.45, 0.6))
	draw_rect(Rect2(body_c.x + 8, face_y - 8, 24, 7), Color(0.35, 0.45, 0.6))
	# 口
	if f.stun > 0:
		draw_circle(body_c + Vector2(f.facing * 6, 20 * squash), 7, Color(0.45, 0.25, 0.25))
	else:
		draw_arc(body_c + Vector2(f.facing * 4, 14 * squash), 11, 0.15 * PI, 0.85 * PI, 16, Color(0.45, 0.3, 0.3), 3.5)
	# 頬
	draw_circle(body_c + Vector2(-30, 12 * squash), 8, Color(1, 0.65, 0.65, 0.55))
	draw_circle(body_c + Vector2(30, 12 * squash), 8, Color(1, 0.65, 0.65, 0.55))
	# ハートアンテナ
	var head_top := body_c + Vector2(0, -46 * squash)
	draw_arc(head_top + Vector2(0, 8), 30, PI * 1.08, PI * 1.92, 20, f.accent, 6)
	for s in [-1, 1]:
		var tip := head_top + Vector2(s * 26, -16)
		draw_line(head_top + Vector2(s * 20, -4), tip, f.accent, 4)
		draw_heart(tip + Vector2(0, -8), 11, f.accent)
	# 必殺クールダウン表示(プレイヤー)
	if idx == 0 and f.special_cd > 0:
		draw_arc(p + Vector2(0, -138), 13, -PI / 2, -PI / 2 + TAU * (1.0 - f.special_cd / 2.6), 24, Color(1, 0.5, 0.85), 5)

func draw_ellipse_shadow(c: Vector2, rx: float, ry: float) -> void:
	var pts := PackedVector2Array()
	for i in 25:
		var t := TAU * float(i) / 24.0
		pts.append(c + Vector2(cos(t) * rx, sin(t) * ry))
	draw_colored_polygon(pts, Color(0, 0, 0, 0.3))

func draw_hud() -> void:
	# HPバー
	draw_hp_bar(Rect2(36, 28, 368, 26), players[0].hp, false)
	draw_hp_bar(Rect2(W - 404, 28, 368, 26), players[1].hp, true)
	draw_text(players[0].name, Vector2(38, 80), 24, Color.WHITE)
	draw_text_right(players[1].name, Vector2(W - 38, 80), 24, Color.WHITE)
	# ラウンド勝利マーク
	for i in 2:
		for j in 2:
			var c := Vector2(48 + j * 30, 102) if i == 0 else Vector2(W - 48 - j * 30, 102)
			draw_circle(c, 10, Color(1, 0.85, 0.3) if wins[i] > j else Color(1, 1, 1, 0.25))
	# タイマー
	draw_rect(Rect2(W / 2 - 44, 18, 88, 52), Color(0.08, 0.08, 0.16, 0.85))
	draw_text_center(str(int(ceil(timer_sec))), Vector2(W / 2, 58), 40, Color(1, 0.9, 0.4) if timer_sec > 10 else Color(1, 0.4, 0.35))
	# 操作説明
	draw_text_center("スティック: 移動/上=ジャンプ/下=しゃがみ/後ろ=ガード　ボタン: 弱・強・必殺　キー: A/D・W・S・J・K・U",
		Vector2(W / 2, 24), 17, Color(1, 1, 1, 0.85))

func draw_hp_bar(r: Rect2, hp: float, flip: bool) -> void:
	draw_rect(r.grow(3), Color(0.08, 0.08, 0.14, 0.9))
	draw_rect(r, Color(0.35, 0.12, 0.14))
	var w := r.size.x * clampf(hp / 100.0, 0, 1)
	var col := Color(0.45, 0.95, 0.45) if hp > 35 else Color(1, 0.45, 0.3)
	if flip:
		draw_rect(Rect2(r.position.x + r.size.x - w, r.position.y, w, r.size.y), col)
	else:
		draw_rect(Rect2(r.position.x, r.position.y, w, r.size.y), col)

func draw_touch_controls() -> void:
	# バーチャルスティック
	draw_circle(stick_center, stick_radius, Color(1, 1, 1, 0.13))
	draw_arc(stick_center, stick_radius, 0, TAU, 40, Color(1, 1, 1, 0.45), 3)
	for d in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
		draw_circle(stick_center + d * (stick_radius - 14), 5, Color(1, 1, 1, 0.5))
	var knob := stick_center + stick_vec * (stick_radius - 24)
	draw_circle(knob, 30, Color(1, 1, 1, 0.4) if stick_touch_id != -1 else Color(1, 1, 1, 0.28))
	draw_arc(knob, 30, 0, TAU, 32, Color(1, 1, 1, 0.65), 3)
	# ボタン
	for b in buttons:
		var held: bool = btn_held[b.id]
		var col: Color = b.color
		col.a = 0.75 if held else 0.42
		draw_circle(b.pos, b.r, col)
		draw_arc(b.pos, b.r, 0, TAU, 36, Color(1, 1, 1, 0.7), 3)
		draw_text_center(b.label, b.pos + Vector2(0, 10), 26 if b.label.length() < 2 else 21, Color.WHITE)

func draw_text(s: String, pos: Vector2, size: int, color: Color) -> void:
	draw_string(font, pos, s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, color)

func draw_text_right(s: String, pos: Vector2, size: int, color: Color) -> void:
	var w := font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	draw_string(font, pos - Vector2(w, 0), s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, color)

func draw_text_center(s: String, pos: Vector2, size: int, color: Color, outline := false) -> void:
	var w := font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var p := pos - Vector2(w / 2, 0)
	if outline:
		for d in [Vector2(-2, 0), Vector2(2, 0), Vector2(0, -2), Vector2(0, 2)]:
			draw_string(font, p + d, s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, Color(0.1, 0.08, 0.2))
	draw_string(font, p, s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, color)
