extends CharacterBody2D

signal health_changed(new_health: float)

const MAX_HEALTH := 3.0
const SPEED := 125.0
const RUN_SPEED := 190.0
const CROUCH_SPEED := 60.0
const JUMP_VELOCITY := -290.0
const COYOTE_TIME := 0.1   # seconds after leaving a ledge when a jump still works

@export var inventory: inv

const KNOCKBACK := Vector2(140.0, -130.0)
const KNOCKBACK_FRICTION := 450
const STUN_TIME := 0.15
const INVULN_TIME := 0.6
const FLICKER_RATE := 0.08
const SWING_TIME := 0.2
const DOWN_SWING_TIME := 0.2
const POGO_VELOCITY := -340
const SLASH_RECOIL := 60.0
const RECOIL_TIME := 0.12    
const START_ROOM := "res://Scenes/Rooms/dinoroom.tscn"

@onready var animloader: AnimatedSprite2D = $Player
@onready var sword: Sprite2D = $"Player/Sword-Basic"
@onready var slash: Sprite2D = $"Player/Sword-Basic/Slash"
@onready var slash_area: Area2D = $"Player/Sword-Basic/HitArea"
@onready var down_slash: Area2D = $Downslash
@onready var shield: CharacterBody2D = $ShieldPivot/Shield
@onready var stand_hitbox: CollisionShape2D = $PlayerHitbox
@onready var crouch_hitbox: CollisionShape2D = $CrouchHitbox
@onready var stand_check: ShapeCast2D = $CollisionCheck
@onready var animplayer: AnimationPlayer = $AnimationPlayer
@onready var jumpsfx: AudioStreamPlayer2D = $JumpSFX
@onready var hit: AudioStreamPlayer2D = $Hit

# Lives in SaveManager, because every room has its own player and a new one would start full
var health: float:
	get: return SaveManager.health
	set(value): SaveManager.health = value

# Off = the keys do nothing, but gravity and knockback still work.
# Set by dialogue with lock_player on, and by RoomManager during a room change.
var move := true

var is_crouching := false
var is_swinging := false
var dead := false

# Keyed by the "awake" animation in dinoroom.tscn
var asleep := false:
	set(value):
		if asleep == value:
			return
		asleep = value
		# The shield follows the mouse in its own script, so it has to be stopped separately
		$ShieldPivot.set_deferred("process_mode", PROCESS_MODE_DISABLED if asleep else PROCESS_MODE_INHERIT)
		if not asleep:
			velocity = Vector2.ZERO
			apply_floor_snap()   # on the floor right away, so waking up doesn't count as a landing

var stun_timer := 0.0
var invuln_timer := 0.0
var recoil_timer := 0.0
var coyote_timer := 0.0

var normal_fall := 0.0      # fall speed without the boost from crouch
var down_slashed := false   # a down slash turns that boost off until the player lands

# Turned on by the sword and shield pickups (Unlocks in moonstone.gd) and stored in the save
var has_sword: bool:
	get: return GameState.has_flag(&"has_sword")

var has_shield: bool:
	get: return GameState.has_flag(&"has_shield")

var hurt: bool:
	get: return stun_timer > 0.0

var invincible: bool:
	get: return invuln_timer > 0.0


func _ready() -> void:
	if health <= 0.0:   # new game, or back from dying
		health = MAX_HEALTH
	_set_crouch_hitboxes()
	slash_area.hit_landed.connect(_on_slash_hit)
	down_slash.hide()
	down_slash.hit_landed.connect(_on_down_slash_hit)
	GameState.flag_changed.connect(_on_flag_changed)
	sword.visible = has_sword
	shield.set_active(has_shield)


func _on_flag_changed(id: StringName) -> void:
	if id == &"has_sword":
		sword.visible = has_sword and not is_crouching
	elif id == &"has_shield":
		shield.set_active(has_shield)


func _physics_process(delta: float) -> void:
	# No input, gravity or sprite changes, so the room's animation is in full control
	if asleep:
		return

	var was_on_floor := is_on_floor()

	_update_timers(delta)
	_apply_gravity(delta)

	if hurt:
		velocity.x = move_toward(velocity.x, 0.0, KNOCKBACK_FRICTION * delta)
	else:
		var direction := Input.get_axis("left", "right") if move else 0.0
		_update_crouch()
		if move:
			_handle_jump()
		if recoil_timer <= 0.0:
			_handle_movement(direction)
		if move:
			_handle_attack()
		_update_animation(direction)

	move_and_slide()
	global_position = global_position.round()

	if not hurt and is_on_floor() and not was_on_floor:
		animplayer.play("recovery")


func _apply_gravity(delta: float) -> void:
	if is_on_floor():
		normal_fall = 0.0
		down_slashed = false
		return

	var g := get_gravity()
	velocity += g * delta

	# Holding crouch in the air doubles gravity, but not after a down slash
	if move and Input.is_action_pressed("crouch") and not is_swinging and not down_slashed:
		velocity += g * delta
		normal_fall += g.y * delta
	else:
		normal_fall = velocity.y


func _update_timers(delta: float) -> void:
	if stun_timer > 0.0:
		stun_timer -= delta

	if recoil_timer > 0.0:
		recoil_timer -= delta

	if is_on_floor():
		coyote_timer = COYOTE_TIME
	elif velocity.y < 0.0:
		coyote_timer = 0.0   # going up from a jump, jelly, pogo or knockback, so no extra jump
	else:
		coyote_timer -= delta

	if invuln_timer > 0.0:
		invuln_timer -= delta
		var blink_off := int(invuln_timer / FLICKER_RATE) % 2 == 0
		animloader.modulate.a = 0.3 if blink_off else 1.0
	else:
		animloader.modulate.a = 1.0


# Collision switching
func can_stand() -> bool:
	stand_check.force_shapecast_update()
	return not stand_check.is_colliding()


func _update_crouch() -> void:
	var was_crouching := is_crouching
	var wants_crouch := move and Input.is_action_pressed("crouch") and is_on_floor()

	if wants_crouch:
		is_crouching = true
	elif is_crouching and can_stand():
		is_crouching = false

	if is_crouching == was_crouching:
		return

	_set_crouch_hitboxes()
	sword.visible = has_sword and not is_crouching
	if is_crouching:
		animplayer.play("recovery")


func _set_crouch_hitboxes() -> void:
	stand_hitbox.set_deferred("disabled", is_crouching)
	crouch_hitbox.set_deferred("disabled", not is_crouching)


# Jumping
func _handle_jump() -> void:
	if Input.is_action_just_pressed("jump") and coyote_timer > 0.0 and not is_crouching:
		velocity.y = JUMP_VELOCITY
		coyote_timer = 0.0
		animplayer.play("jump")
		jumpsfx.play()


func _handle_movement(direction: float) -> void:
	var current_speed := SPEED
	if is_crouching:
		current_speed = CROUCH_SPEED
	elif Input.is_action_pressed("run"):
		current_speed = RUN_SPEED

	if direction == 0:
		velocity.x = move_toward(velocity.x, 0, SPEED)
	else:
		velocity.x = direction * current_speed
		_face(direction < 0)


func _face(left: bool) -> void:
	if animloader.flip_h == left:
		return

	animloader.flip_h = left
	sword.flip_h = left
	sword.position.x *= -1
	sword.rotation *= -1


# Attacks
func _handle_attack() -> void:
	if not has_sword or not Input.is_action_just_pressed("attack") or is_swinging:
		return

	if not is_on_floor() and Input.is_action_pressed("crouch"):
		down_swing()
	elif not is_crouching:
		swing()


func swing() -> void:
	is_swinging = true
	slash.show()
	slash_area.start_swing()
	sword.self_modulate.a = 0.0

	await get_tree().create_timer(SWING_TIME).timeout

	slash.hide()
	slash_area.end_swing()
	sword.self_modulate.a = 1.0
	is_swinging = false


func down_swing() -> void:
	is_swinging = true
	down_slashed = true
	velocity.y = minf(velocity.y, normal_fall)   # drop the speed crouch added before the slash
	down_slash.show()
	down_slash.start_swing()
	sword.self_modulate.a = 0.0

	await get_tree().create_timer(DOWN_SWING_TIME).timeout

	down_slash.hide()
	down_slash.end_swing()
	sword.self_modulate.a = 1.0
	is_swinging = false


# Pushes the player away from what the slash hit. _handle_movement sets velocity.x every
# frame, so it is skipped until recoil_timer runs out. Otherwise the push would be lost.
func _on_slash_hit(_target: Node) -> void:
	velocity.x = SLASH_RECOIL if animloader.flip_h else -SLASH_RECOIL
	recoil_timer = RECOIL_TIME


func _on_down_slash_hit(_target: Node) -> void:
	velocity.y = POGO_VELOCITY


# Animations
func _update_animation(direction: float) -> void:
	if not is_on_floor():
		animloader.play("jump" if velocity.y < 0 else "fall")
		if velocity.y > 0:
			animplayer.play("fall")

	elif is_crouching:
		animloader.play("crouchwalk" if direction != 0 else "crouch")

	elif direction != 0:
		animloader.play("run" if Input.is_action_pressed("run") else "walk")

	else:
		animloader.play("idle")


func take_damage(amount: float = 1.0, hitter_velocity: Vector2 = Vector2.ZERO, source_position: Vector2 = Vector2.INF) -> void:
	if invincible or dead or asleep:
		return

	health -= amount
	health_changed.emit(health)

	if health <= 0:
		die()
		return

	stun_timer = STUN_TIME
	invuln_timer = INVULN_TIME

	var dir := _get_knockback_dir(hitter_velocity, source_position)
	velocity = Vector2(dir * KNOCKBACK.x, KNOCKBACK.y)

	animloader.play("hit")
	hit.play()
	animplayer.play("recovery")


func heal(amount: float = 1.0) -> void:
	health = minf(health + amount, MAX_HEALTH)
	health_changed.emit(health)


func _get_knockback_dir(hitter_velocity: Vector2, source_position: Vector2) -> float:
	if absf(hitter_velocity.x) > 20.0:
		return signf(hitter_velocity.x)

	if source_position != Vector2.INF:
		var away := signf(global_position.x - source_position.x)
		if away != 0.0:
			return away

	return 1.0 if animloader.flip_h else -1.0


func die() -> void:
	dead = true
	set_physics_process(false)

	animloader.modulate.a = 1.0
	animloader.play("die")
	animplayer.play("recovery")
	hit.play()

	await get_tree().create_timer(1.0).timeout
	# Back to the last checkpoint. Without one, back to the first room.
	if not SaveManager.respawn():
		RoomManager.change_room(START_ROOM)
