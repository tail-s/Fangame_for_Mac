## Physics layer bit values. Names match [layer_names] in project.godot.

const WORLD := 1
const PLAYER := 2
const ENEMY := 4
const PLAYER_SHOT := 8
const ENEMY_SHOT := 16
const HAZARD := 32
const TRIGGER := 64
## One-way catwalks ('-', level.gd): the player and enemies stand on them, shots, beams
## and the player's own probes ignore them (layer 8; not named in project.godot).
const PLATFORM := 128
