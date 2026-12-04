extends Node2D

@onready var background = $Background

# Scale per file name. 1.0 = native pixels. Zach's head (~106 px in meet_friends.png)
# is the yardstick; see the notes above for how each group was chosen.
const ART_SCALE := {
	"meet_friends.png": 1.0,
	"kyle_with_wig.png": 1.0,
	"mc_ponder.png": 0.92,
	"zach_mad.png": 1.75,
	"zach_uncertain.png": 1.44,
	"scar_gone.png": 1.29,
	"zach_handing_item.png": 0.5,
	"you_died.png": 0.84,
	"narrator.png": 1.5,
	"statue.png": .75,
	"out_window.png": 1.2,
	"out_door.png": 1.2,
	"scar_removal.png": 1.2,
	"wig_browsing.png": 1.2,
	"face_off_with_dragon.png": .75,
	"dragon.png": 0.825,
	"dead_dragon.png": 0.5,
	"dragon_head_neutral.png": 0.5,
	"portal.png": 0.5,
	"bow.png": 2.5,
	"flame.png": 1.5,
	"quiver.png": 2.5,
	"scarf.png": 2.5,
	"shield.png": 2.5,
	"sword.png": 2.5,
}

func _ready():
	StoryManager.background_request.connect(update_background)
	StoryManager.character_request.connect(insert_character)

func update_background(bg):
	for child in get_children():
		if child is Sprite2D and child != background:
			child.queue_free()
	
	if bg == "":
		background.texture = null
	else:
		background.texture = load(bg)
		background.scale = Vector2.ONE * cover_scale(background.texture.get_size())

func insert_character(character, character_position):
	var texture = load(character) as Texture2D
	var used_rect = texture.get_image().get_used_rect()

	if used_rect.size == Vector2i.ZERO:
		return

	var cropped_texture = AtlasTexture.new()
	cropped_texture.atlas = texture
	cropped_texture.region = Rect2(used_rect)
	cropped_texture.filter_clip = true

	var sprite = Sprite2D.new()
	sprite.texture = cropped_texture
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	sprite.scale = Vector2.ONE * scale_for(character, Vector2(used_rect.size))
	sprite.position = character_position

	add_child(sprite)

static func screen_size() -> Vector2:
	return Vector2(
		ProjectSettings.get_setting("display/window/size/viewport_width"),
		ProjectSettings.get_setting("display/window/size/viewport_height"))

static func cover_scale(image_size: Vector2) -> float:
	var screen = screen_size()
	return maxf(screen.x / image_size.x, screen.y / image_size.y)

static func scale_for(path: String, art_size: Vector2) -> float:
	var file = path.get_file()
	if ART_SCALE.has(file):
		return ART_SCALE[file]
	push_warning("world.gd: no ART_SCALE entry for %s. Add one so it fits the scene." % file)
	var screen = screen_size()
	return minf(1.0, minf(screen.x / art_size.x, screen.y / art_size.y))
