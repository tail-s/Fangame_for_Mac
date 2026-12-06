extends Area2D
## Area that hurts the player on contact (player checks group "damaging").

var damage := 3
## A heavy zone always throws the player (big beams, slams, eruptions). Otherwise the
## damage it deals decides (player.gd heavy_damage).
var heavy := false


func _ready() -> void:
	add_to_group("damaging")
	monitoring = false


## Hit strength for player.gd (Hit values): 1 = HEAVY, -1 = AUTO (by damage).
func hit_strength() -> int:
	return 1 if heavy else -1
