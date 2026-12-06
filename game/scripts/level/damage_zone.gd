extends Area2D
## Area that hurts the player on contact (player checks group "damaging").

var damage := 3
## A heavy zone always throws the player (big beams, slams, eruptions). Otherwise the
## damage it deals decides (player.gd heavy_damage).
var heavy := false
## World x of what fires the zone (the mouth of a boss's beam), or NAN. Only read where
## the zone itself has no side for the player to be thrown away from, i.e. a beam along
## the ground (player.gd _zone_from_x()).
var from_x := NAN


func _ready() -> void:
	add_to_group("damaging")
	monitoring = false


## Hit strength for player.gd (Hit values): 1 = HEAVY, -1 = AUTO (by damage).
func hit_strength() -> int:
	return 1 if heavy else -1
