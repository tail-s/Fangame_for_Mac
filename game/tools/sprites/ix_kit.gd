extends RefCounted
## Hand-drawn pixel parts for IX (32-bit sprite style, original design).
## Grids are palette-indexed, facing right, "." = empty:
##   1-5  armor ramp (dark -> highlight)      p q s  accent (dark, base, light)
##   k l m  undersuit (dark -> light)         v w x  visor (dark, base, glint)
##   f g h  face (shadow, base, light)        y z    core gem (base, glint)
##   e i o  eye (lash line, iris, glint)     a b c  silver (claw arm)
##   r t    energy glow (base, bright, also the brow gem)
## Each armor family has its own grid for every part (helm, chest, pauldron, boot,
## buster), so the silhouette changes with the armor, not just the palette; see
## ix_model.gd for how they are placed.

## Per armor family: 1-5 armor ramp, 6-9 secondary plate ramp (dark -> light),
## p q s trim, r t energy glow, E G eye glow.
const PAL := {
	"neutral": {"1": "34466a", "2": "62799e", "3": "9fb4cf", "4": "d3e2f0", "5": "ffffff",
			"6": "141c44", "7": "22357a", "8": "3a5cb4", "9": "7aa2ec",
			"p": "0f6f7a", "q": "22b3be", "s": "93f0f2", "r": "13b9c2", "t": "b8ffff", "E": "0f6f7a", "G": "7ff6ff"},
	# Crimson brawler: red plate, gold trim, magenta energy, green eyes.
	"vanguard": {"1": "4a0a16", "2": "86142a", "3": "c2283c", "4": "ec5a5a", "5": "ffb4a8",
			"6": "16121e", "7": "2c2436", "8": "4a3e5a", "9": "7a6c8e",
			"p": "8a5a10", "q": "e8b040", "s": "fff0b0", "r": "ff3d8a", "t": "ffc8e4", "E": "1f8a3a", "G": "8dff7a"},
	# White knight: white plate, gold trim, blue energy, green eyes.
	"aero": {"1": "56628a", "2": "95a3c4", "3": "cfd9ea", "4": "eef3fa", "5": "ffffff",
			"6": "112a66", "7": "1d4aa4", "8": "3a78dc", "9": "8cbcff",
			"p": "8a5a10", "q": "e8b040", "s": "fff0b0", "r": "2f8cff", "t": "c8ecff", "E": "1f8a3a", "G": "8dff7a"},
	# Both at once: black-violet plate, gold trim, gold energy and eyes.
	"ultimate": {"1": "1e1430", "2": "3a2860", "3": "5c4296", "4": "8a6cc8", "5": "c8b4f0",
			"6": "0a0612", "7": "181026", "8": "2a1e44", "9": "4c3c74",
			"p": "8a5a10", "q": "f0b84a", "s": "ffe7a8", "r": "f0b84a", "t": "fff3c4", "E": "a3681a", "G": "ffe070"},
}
const COMMON := {"k": "1a2242", "l": "2e3b64", "m": "4a5a8a", "v": "a3681a", "w": "f0b84a", "x": "fff3c4",
		"f": "c98a6a", "g": "f0bd94", "h": "ffdcc0", "y": "13b9c2", "z": "e6ffff",
		"e": "142040", "i": "27b6d6", "o": "ffffff", "a": "4c5468", "b": "9aa4b8", "c": "e6ecf4"}

# --- head (anchor = head centre) --------------------------------------------------------

const HEAD_ANCHOR := Vector2i(8, 10)
## X6-era head (3/4 view, facing right), Gundam-style: the brow rim drops in a V
## from both temples to a teal energy gem over the nose, so the eyes sit under
## a scowl; round ear sensor on the side, cheek guard, stern mouth.
const HEAD := [
	".....11233445...",
	"...11233344445..",
	"..1122333444455.",
	".112233344444445",
	"1122333q444r44q5",
	"1677782fqq4r4qg4",
	"167pq87feeqtqeg4",
	"17qsq87fioegeig3",
	"167pq87fiigggih3",
	"1677782fgggghfg2",
	"1166672fggggggf.",
	".111122fggffgf..",
	"........fgggf...",
]
## Gundam-style V-fin rising from the brow gem above the helmet: the near blade
## longer, the far one foreshortened (anchor = its root on the gem).
const HEAD_VFIN := [
	"ss..........s",
	"qqs........sq",
	".pqqs.....sqp",
	"..ppqs...sqp.",
	"....pqs.sqp..",
	".....pqrqp...",
	"......prp....",
]
## Knight fins: two long gold blades swept back from the temple (drawn behind).
const HEAD_KNIGHT_FINS := [
	"qs..........",
	"pqqs........",
	".ppqqqs.....",
	"...pppqqqs..",
	"qs....ppqqq.",
	"pqqs....pqq.",
	".ppqqqs.....",
	"...ppqqq....",
]
## Big gold horn: root on the brow, blade sweeping up and back over the helm.
const HEAD_HORN_SWEEP := [
	"ss...........",
	".sqq.........",
	"..sqqq.......",
	"...psqqqq....",
	".....ppqqqqs.",
	".......ppqqqq",
]

# --- torso (anchor = pelvis) ------------------------------------------------------------
# Heroic build (see rig.gd HERO): the chest faces the viewer and bulges forward
# over a narrow waist; the near shoulder block sits over its back half.

const TORSO_ANCHOR := Vector2i(8, 11)
## Neutral: navy side plane, white front plate with a teal core diamond, accent
## collar and belt.
const TORSO := [
	".......kllk......",
	"......kllmmk.....",
	"....67pqqqqqs45..",
	"..667778883444...",
	".667778883444y555",
	".66777888344yzy55",
	".667778883344y445",
	"..667778883334445",
	"...66777888834...",
	"....667778889....",
	"...pqqqqqqqqqqs..",
	"...1122233k23344.",
	"....11222k2233...",
]
## Knight chest: gold V lines meeting under a blue energy core, high gold gorget.
const TORSO_KNIGHT := [
	"......pqqqs......",
	".....pqkllmqs....",
	"....67qqqqqqq45..",
	"..6677788q44444q.",
	".667778883q444q55",
	".6677788834qrtq55",
	".66777888334rr445",
	"..6677788833qq445",
	"...66777888834...",
	"....667778889....",
	"...pqqqqqqqqqqs..",
	"...1122233k23344.",
	"....11222k2233...",
]
## Brawler chest: broader, gold V edges round a magenta core, heavy belt.
const TORSO_BRAWLER := [
	".......kllk.......",
	"......kllmmk......",
	"....67qqqqqqq45...",
	"..6677788q444444q.",
	".667778883q44444q5",
	".6677788834qrtq455",
	".66777888334rr4455",
	"..6677788833qq445.",
	"...667778888344...",
	"....6677788889....",
	"..pqqqqqqqqqqqqs..",
	"..p1122233k233445.",
	"....11222k2233....",
]
const TORSO_PACK := [  # vanguard back thruster
	".lmm",
	"klmm",
	"klmm",
	"klml",
	".pq.",
	".qs.",
]

# --- boots (anchor = ankle) ---------------------------------------------------------------

const BOOT_ANCHOR := Vector2i(5, 1)
## Big foot: rounded toe catching the light, navy sole plate.
const BOOT := [
	"..123344.....",
	".1123344455..",
	".12233444455s",
	"1122233344455",
	"1112222333444",
	".667777888899",
	".kkkkkkkkkkkk",
]
## Toe pointed down (jumps, flight).
const BOOT_DOWN_ANCHOR := Vector2i(4, 1)
const BOOT_DOWN := [
	".1233445..",
	".12233445.",
	".112233445",
	"..11223344",
	"...1122334",
	"....667789",
	".....6678.",
	"......67..",
]
## Brawler boot: blocky, gold toe cap and heel spur, thick sole.
const BOOT_BRAWLER_ANCHOR := Vector2i(6, 1)
const BOOT_BRAWLER := [
	"...1233445....",
	"..112334444q..",
	"q.122333444qqs",
	"pq112233344qqs",
	".p1112223334qq",
	"..667777888899",
	"..kkkkkkkkkkkk",
]
## Knight boot: slim, pointed gold toe, raised gold heel spur.
const BOOT_KNIGHT_ANCHOR := Vector2i(5, 1)
const BOOT_KNIGHT := [
	"..123344......",
	".11233444.....",
	".122334444455.",
	"q1222333444qqs",
	"pq112223334qq.",
	"..6677788889..",
	"..kkkkkkkkkk..",
]

# --- arms (anchor = shoulder) -------------------------------------------------------------

## Neutral shoulder block: navy, angular top edge, accent rim.
const PAD_ANCHOR := Vector2i(5, 2)
const PAD := [
	"...678894.",
	".66778889s",
	"6677788899",
	"6677778889",
	".667778888",
	".pqqqqqqs.",
	"..ppppppp.",
]
## Brawler pauldron: big round armor-coloured dome with a double gold rim.
const PAD_BRAWLER_ANCHOR := Vector2i(6, 2)
const PAD_BRAWLER := [
	"....12344...",
	"..112334455.",
	".1122334445s",
	"112223334455",
	"112222333445",
	".1122223334.",
	".qqqqqqqqqs.",
	"..ppppppppp.",
]
## Knight pauldron: layered plates swept up at the back, gold edges, blue under-plate.
const PAD_KNIGHT_ANCHOR := Vector2i(5, 2)
const PAD_KNIGHT := [
	"qs.........",
	"pqq34455...",
	".pq234455s.",
	".1q2334455s",
	".1122334445",
	".pqqqqqqqs.",
	"..7777777..",
]

const BUSTER_ANCHOR := Vector2i(1, 3)
const BUSTER := [
	".23s44444445..",
	"123q444444455k",
	"123q44444444km",
	"122q3333344kqm",
	"112p222223344k",
	".11p111112222.",
]

## Knight buster: long slim lance barrel, gold rings, blue glow at the tip.
const BUSTER_LANCE := [
	".234q444q44445.....",
	"1234q444q4444455rt.",
	"1223q333q3333344ttt",
	"1122p222p2222233rt.",
	".111p111p11111.....",
]

static func palette(variant: String) -> Dictionary:
	var out := {}
	for k in COMMON:
		out[k] = Color(COMMON[k])
	var p: Dictionary = PAL.get(variant, PAL.neutral)
	for k in p:
		out[k] = Color(p[k])
	# "S" = a lighter armor glint used on boot toes.
	out["S"] = out["5"]
	return out
