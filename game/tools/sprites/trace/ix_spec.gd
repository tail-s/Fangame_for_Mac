extends RefCounted
## IX's six armor figures on the user's design sheet (1746 x 1084, 3 x 2 panels, the
## big standing figure at the left of each panel; the sheet stays outside the repo).
## Everything the tracer needs to turn a panel into part-by-part art:
##   panel     [x, y, w, h] on the sheet = the art canvas; every other coordinate
##             below is in canvas pixels (sheet pixel - panel corner)
##   extract   options of extract.gd (ground shadow row, glow polygons, ...)
##   from_2x   registration against the phase 15 2x drawing (register.gd):
##             native = 2x canvas point * scale + offset; residual = mean absolute
##             difference per channel (0..255) over the 2x canvas below the head.
##             Joints, ground, head_at, hinges, fills and the muzzle were carried over
##             with it and then checked by eye on the native figure; where the 2x
##             numbers were off (Brave's and Ranger's knees and ankles, Defense's near arm)
##             they were moved, and every outline was redrawn on the native figure.
##             Neutral's 2x drawing was traced from another picture (residual 19.5):
##             its registration gives the size; its joints were checked one by one on
##             the panel-01 figure and its outlines are drawn on it.
##   density   native texels per world unit (2 * scale: the figure keeps its world size)
##   ground    feet line: the 2x ground row carried over (the soles' bottom row sits
##             about half a world unit below it, as at 2x)
##   joints    rig joints (rig.gd names)
##   head_at   point under the chin where IX's own head is drawn
##   head_box  [x, y, w, h] of the sheet's own head without its fins (size of the new head)
##   outlines  ordered [[part, polygon, colour filter?], ...] as in cutout.gd: a pixel
##             goes to the first outline holding it (and passing the filter), "_bone"
##             and every other pixel to the nearest bone. "head" = the sheet's head,
##             which is removed.
##   accessories  as in the art JSON, plus "fill": the hidden area (behind the body) that
##             is painted with the part's own colours, or "regrow": the hidden area is
##             regrown along the rays from the fan centres (cut.gd _regrow): all of it for
##             wings that fan out from behind the body and are scaled about their hinge
##             by the rig; for capes and coats (which the game shows in true colours,
##             where a painted fill read as a flat slab) only the root inside `within` /
##             `near`, as solid cloth from the hinge
##   rigid, muzzle  as in the art JSON
##   extend    px a part is extended under the parts in front of it (default 9;
##             {part: px} overrides; under a part it shares no joint with, a body part
##             only fills its own closed silhouette, `close` px); see cut.gd for
##             head_reach, smooth, thin, speck
## Torso-attached pieces must not hang lower than about 10 world units below the
## waist: the rig's crouch lowers the pelvis 11 units and kneels on the far knee.

const ARMORS := ["neutral", "brave", "boost", "defense", "ranger", "ultimate"]

## Ultimate's body silhouette (canvas px), just outside its drawn outline where the
## crystal fan touches it, loose where only the background does: inside it the
## extraction treats the paint as solid (`hard`), outside it as glow; the cut gives
## everything outside it to the wings.
const ULTIMATE_BODY := [[79.0, 116.0], [92.0, 114.0], [106.0, 116.0], [120.0, 120.0], [150.0, 122.0], [164.0, 120.0],
	[172.0, 122.0], [181.0, 125.0], [183.0, 135.0], [180.0, 145.0], [177.0, 151.0], [180.0, 157.0], [185.0, 167.0],
	[191.0, 179.0], [197.0, 191.0], [201.0, 201.0], [203.0, 212.0], [202.0, 223.0], [198.0, 231.0], [196.0, 236.0],
	[196.0, 285.0], [188.0, 287.0], [181.0, 289.0], [181.0, 300.0], [186.0, 315.0], [190.0, 330.0], [197.0, 341.0],
	[205.0, 352.0], [218.0, 367.0], [227.0, 381.0], [229.0, 402.0], [35.0, 402.0], [39.0, 380.0], [41.0, 355.0],
	[43.0, 337.0], [47.0, 325.0], [52.0, 312.0], [58.0, 302.0], [65.0, 298.0], [65.0, 287.0], [67.0, 281.0],
	[70.0, 277.0], [73.0, 272.0], [77.0, 268.0], [78.0, 262.0], [79.0, 245.0], [85.0, 240.0], [86.0, 237.0],
	[77.0, 236.0], [68.0, 235.0], [63.0, 233.0], [61.0, 228.0], [59.0, 215.0], [60.0, 200.0], [62.0, 188.0],
	[64.0, 180.0], [65.0, 170.0], [63.0, 165.0], [67.0, 157.0], [78.0, 147.0], [72.0, 142.0], [70.0, 133.0],
	[72.0, 124.0]]

const FIGURES := {
	"neutral": {
		"panel": [4, 124, 228, 350],
		"extract": {"shadow_from": 290},
		"from_2x": {"scale": 3.383, "offset": [-2.9, -4.9], "residual": 19.52},
		"density": 6.766,
		"ground": 323.3,
		"joints": {"pelvis": [115.5, 167.7], "neck": [115.5, 106.9], "head": [115.5, 69.8], "n_shoulder": [75.0, 120.4],
			"n_elbow": [61.5, 147.5], "n_hand": [54.7, 188.0], "f_shoulder": [135.8, 120.4], "f_elbow": [149.3, 147.5],
			"f_hand": [159.4, 188.0], "n_hip": [98.6, 174.5], "n_knee": [78.3, 211.6], "n_ankle": [58.1, 289.3],
			"f_hip": [129.0, 174.5], "f_knee": [139.1, 211.6], "f_ankle": [135.8, 285.9]},
		"head_at": [117.0, 104.0],
		"head_box": [70.0, 38.0, 74.0, 66.0],
		"outlines": [
			["head", [[40.0, 0.0], [165.0, 0.0], [165.0, 96.0], [140.0, 100.0], [132.0, 107.0], [128.0, 108.0], [108.0, 108.0],
				[103.0, 104.0], [98.0, 100.0], [80.0, 98.0], [40.0, 80.0]]],
			# The near fist's dark knuckles, which touch the thigh's dark side.
			["n_fore", [[34.0, 168.0], [74.0, 168.0], [79.0, 185.0], [79.0, 204.0], [60.0, 207.0], [34.0, 207.0]]],
		],
		"accessories": {},
	},
	"brave": {
		"panel": [574, 124, 244, 350],
		# The cape's inner hem hangs from the waist to the shins between the legs. Moving
		# with the torso it would sink through the floor in a crouch (the pelvis drops 11
		# world units), so it ends in a point at the knees: the bit between the shins goes.
		"extract": {"shadow_from": 292, "drop": [[[114.0, 257.0], [127.0, 266.0], [137.0, 257.0], [138.0, 300.0],
			[113.0, 300.0], [113.0, 262.0]]]},
		"from_2x": {"scale": 3.48, "offset": [-8.27, -27.92], "residual": 10.49},
		"density": 6.96,
		"ground": 330.4,
		# Brave's thighs carry a long white plate: the knees sit below it (the 2x knees
		# were at its top).
		"joints": {"pelvis": [141.3, 170.5], "neck": [141.3, 87.0], "head": [141.3, 48.8], "n_shoulder": [113.5, 114.8],
			"n_elbow": [96.2, 153.1], "n_hand": [96.2, 184.4], "f_shoulder": [172.6, 118.3], "f_elbow": [179.6, 153.1],
			"f_hand": [190.0, 180.9], "n_hip": [130.9, 177.4], "n_knee": [97.0, 243.0], "n_ankle": [79.0, 292.0],
			"f_hip": [158.7, 177.4], "f_knee": [167.0, 240.0], "f_ankle": [178.0, 293.0]},
		"head_at": [148.3, 104.4],
		"head_box": [101.0, 42.0, 73.0, 62.0],
		"outlines": [
			# (Under the chin down to the collar: no skin or jaw shadow may stay on the scarf.)
			["head", [[60.0, 0.0], [200.0, 0.0], [200.0, 80.0], [172.0, 96.0], [163.0, 101.0], [159.0, 105.0], [154.0, 107.5],
				[148.0, 108.0], [143.0, 106.5], [139.0, 104.0], [130.0, 100.5], [122.0, 97.0], [112.0, 96.0], [104.0, 92.0],
				[97.0, 85.0], [70.0, 46.0], [60.0, 30.0]]],
			["cape", [[-1.2, 167.0], [54.4, 135.7], [82.3, 135.7], [78.8, 153.1], [75.3, 187.8], [64.9, 222.6], [51.0, 250.4],
				[33.6, 271.3], [-1.2, 271.3]]],
			["cape", [[-1.2, 173.9], [61.4, 132.2], [96.2, 132.2], [85.7, 153.1], [82.3, 194.8], [75.3, 236.5], [68.4, 264.3],
				[40.5, 285.2], [-1.2, 264.3]], {"hue": [0.655, 0.75], "sat": 0.4, "val": 0.5}],
			# The cape's hem behind the legs, in pieces that do not fly off with the cape and
			# stay above the floor in the rig's crouch (pelvis 11 world units down, far knee
			# on the ground): between the thighs (cape2, hanging from the waist down to the
			# knees; its fill joins the bits seen between the thighs into one tapered shard
			# behind them) and right of the far leg, split at the far knee: above it cape3,
			# carried by the far thigh, below it the far shin's.
			["cape2", [[100.0, 184.0], [152.0, 184.0], [152.0, 268.0], [100.0, 268.0]],
				{"hue": [0.655, 0.75], "sat": 0.5, "val": 0.25}],
			["cape3", [[174.0, 214.0], [206.0, 214.0], [206.0, 241.0], [174.0, 241.0]],
				{"hue": [0.655, 0.75], "sat": 0.5, "val": 0.25}],
			["f_boot", [[176.0, 241.0], [206.0, 241.0], [206.0, 268.0], [176.0, 268.0]],
				{"hue": [0.655, 0.75], "sat": 0.5, "val": 0.25}],
		],
		# The cape pieces' hidden roots are regrown from their hinges (cut.gd _regrow):
		# the cloth runs on behind the body to where it hangs from, darker the deeper it
		# lies, inside the old fill outlines (`within`) and round the visible cloth.
		"accessories": {
			"cape": {"layer": "wings", "attach": "torso", "hinge": [120.5, 156.6], "move": "flow", "amount": 1.0,
				"regrow": {"centers": [[120.5, 150.0]], "near": 9.0, "shade": 0.55, "depth": 30.0, "solid": true,
					"within": [[75.3, 135.7], [110.1, 128.7], [130.9, 146.1], [130.9, 173.9], [96.2, 201.7], [75.3, 194.8]]}},
			"cape2": {"layer": "wings", "attach": "torso", "hinge": [128.0, 188.0], "move": "flow", "amount": 0.2,
				"regrow": {"centers": [[128.0, 180.0]], "near": 9.0, "shade": 0.55, "depth": 30.0, "solid": true,
					"within": [[106.0, 184.0], [150.0, 184.0], [148.0, 212.0], [140.0, 245.0], [127.0, 266.0], [115.0, 250.0],
						[108.0, 215.0]]}},
			"cape3": {"layer": "wings", "attach": "f_thigh", "hinge": [182.0, 224.0], "move": "flow", "amount": 0.2,
				"regrow": {"centers": [[178.0, 206.0]], "near": 9.0, "shade": 0.55, "depth": 30.0, "solid": true,
					"within": [[166.0, 208.0], [190.0, 208.0], [190.0, 236.0], [166.0, 236.0]]}},
		},
	},
	"boost": {
		"panel": [1176, 124, 232, 350],
		# The wings glow; the near arm, its fist and the knee spike in front of them are
		# solid paint (`hard`), except the gap between the upper arm and the chest where
		# a blade shows. The glow between the blades is peeled all the way.
		"extract": {"shadow_from": 292, "soft_reach": 90, "soft": [[[0, 70], [100, 70], [100, 250], [0, 250]]],
			"gaps": [[114, 146]],
			"hard": [[[84.0, 100.0], [101.0, 100.0], [101.0, 146.0], [98.0, 160.0], [96.0, 172.0], [93.0, 182.0],
				[101.0, 186.0], [101.0, 262.0], [43.0, 262.0], [43.0, 248.0], [55.0, 236.0], [67.0, 222.0], [79.0, 208.0],
				[81.0, 203.0], [66.0, 202.0], [60.0, 194.0], [59.0, 180.0], [61.0, 171.0], [67.0, 165.0], [68.0, 150.0],
				[70.0, 140.0], [73.0, 131.0], [76.0, 123.0], [78.0, 112.0], [81.0, 104.0]]]},
		"from_2x": {"scale": 3.389, "offset": [-23.65, -19.9], "residual": 14.11},
		"density": 6.778,
		"ground": 329.2,
		"joints": {"pelvis": [132.2, 176.7], "neck": [128.9, 95.3], "head": [128.9, 58.0], "n_shoulder": [95.0, 119.0],
			"n_elbow": [88.2, 152.9], "n_hand": [84.8, 186.8], "f_shoulder": [159.4, 122.4], "f_elbow": [169.5, 156.3],
			"f_hand": [179.7, 183.4], "n_hip": [122.1, 183.4], "n_knee": [98.4, 227.5], "n_ankle": [71.2, 295.3],
			"f_hip": [149.2, 183.4], "f_knee": [162.7, 227.5], "f_ankle": [166.1, 295.3]},
		"head_at": [142.4, 108.9],
		"head_box": [95.0, 37.0, 68.0, 73.0],
		"outlines": [
			["head", [[50.9, 0.0], [193.2, 0.0], [193.2, 102.1], [162.7, 108.9], [139.0, 112.3], [118.7, 112.3],
				[98.4, 102.1], [78.0, 95.3], [50.9, 75.0]]],
			# Crystals left of the near arm (their teal roots included), and the blade seen
			# between the upper arm and the chest with its dark teal rim (green hues only:
			# the arm is navy).
			["wings", [[-16.9, 88.5], [77.0, 88.5], [77.0, 106.0], [79.0, 116.0], [84.0, 124.0], [83.0, 136.0], [70.0, 142.0], [64.0, 150.0], [61.1, 183.4],
				[40.7, 237.7], [-16.9, 237.7]]],
			["wings", [[92.0, 132.0], [114.0, 132.0], [114.0, 172.0], [92.0, 172.0]],
				{"hue": [0.15, 0.5], "sat": 0.12, "val": 0.15}],
		],
		"accessories": {
			# The blades converge behind the near shoulder; they are regrown along the rays
			# from there under the body (the rig scales them 1.45 about the hinge).
			"wings": {"layer": "wings", "attach": "torso", "hinge": [98.4, 132.6], "move": "wing", "amount": 0.4, "scale": 1.45,
				"regrow": {"centers": [[94.0, 117.0]], "absorb": 4.0}},
		},
	},
	"defense": {
		"panel": [2, 636, 238, 400],
		# (A dark speck of paint in the gap between the boots goes.)
		"extract": {"shadow_from": 344, "drop": [[[94.0, 309.0], [103.0, 309.0], [103.0, 322.0], [94.0, 322.0]]]},
		"from_2x": {"scale": 4.062, "offset": [-20.54, -27.48], "residual": 11.21},
		"density": 8.124,
		"ground": 378.7,
		# The near shoulder joint sits inside the pauldron, the elbow where the upper arm
		# meets the cuff.
		"joints": {"pelvis": [125.7, 220.3], "neck": [113.5, 94.4], "head": [113.5, 49.7], "n_shoulder": [62.0, 121.0],
			"n_elbow": [45.0, 164.0], "n_hand": [44.5, 220.3], "f_shoulder": [166.3, 147.2], "f_elbow": [186.6, 183.7],
			"f_hand": [194.7, 216.2], "n_hip": [109.4, 228.4], "n_knee": [81.0, 273.1], "n_ankle": [56.6, 338.1],
			"f_hip": [146.0, 228.4], "f_knee": [150.1, 277.2], "f_ankle": [158.2, 338.1]},
		"head_at": [125.7, 110.6],
		"head_box": [75.0, 30.0, 78.0, 83.0],
		"rigid": ["f_upper", "f_fore", "shield"],
		"outlines": [
			["head", [[36.3, 0.0], [198.8, 0.0], [198.8, 94.4], [166.3, 106.6], [146.0, 114.7], [101.3, 114.7],
				[89.1, 98.4], [36.3, 86.3]]],
			# The shield and the far pauldron above it; its lower left rim runs diagonally
			# past the far knee, which stays the leg's.
			["shield", [[158.2, 122.8], [190.7, 114.7], [227.2, 130.9], [227.2, 289.4], [190.7, 297.5], [188.0, 283.0],
				[176.0, 262.0], [166.0, 245.0], [165.0, 200.0], [158.2, 190.0]]],
			# The big near pauldron stays on the torso (as at 2x); the upper arm under it
			# is the arm's.
			["torso", [[20.0, 95.0], [96.0, 95.0], [102.0, 108.0], [100.0, 136.0], [93.0, 141.0], [78.0, 141.0], [70.0, 136.0],
				[57.0, 128.0], [37.0, 127.0], [28.0, 120.0], [25.0, 100.0]]],
		],
		"accessories": {
			"shield": {"layer": "far_arm", "attach": "torso", "hinge": [190.7, 200.0]},
		},
	},
	"ranger": {
		"panel": [576, 626, 262, 410],
		"extract": {"shadow_from": 354},
		"from_2x": {"scale": 4.192, "offset": [-15.0, -29.6], "residual": 9.78},
		"density": 8.384,
		"ground": 393.8,
		"joints": {"pelvis": [152.7, 221.9], "neck": [135.9, 104.5], "head": [135.9, 58.4], "n_shoulder": [94.0, 129.7],
			"n_elbow": [81.4, 171.6], "n_hand": [144.3, 167.4], "f_shoulder": [169.4, 138.1], "f_elbow": [177.8, 167.4],
			"f_hand": [198.8, 180.0], "n_hip": [135.9, 230.3], "n_knee": [102.0, 290.0], "n_ankle": [84.0, 352.0],
			"f_hip": [169.4, 230.3], "f_knee": [161.0, 290.0], "f_ankle": [170.0, 350.0]},
		"head_at": [144.3, 121.3],
		"head_box": [95.0, 42.0, 75.0, 83.0],
		"muzzle": [257.5, 159.0],
		"rigid": ["n_upper", "n_fore", "f_upper", "f_fore", "rifle"],
		"outlines": [
			# Round the near pauldron's spike, which stands in front of the helmet.
			["head", [[52.0, 0.0], [211.4, 0.0], [211.4, 112.9], [169.4, 125.5], [127.5, 125.5], [114.0, 123.0], [110.0, 116.0],
				[103.0, 108.0], [95.0, 100.0], [85.0, 93.0], [72.0, 89.0], [52.0, 89.0]]],
			["rifle", [[140.1, 133.9], [270.1, 129.7], [270.1, 188.4], [140.1, 188.4]]],
			["coat", [[1.8, 201.0], [102.4, 192.6], [106.6, 230.3], [89.8, 272.2], [68.8, 305.8], [35.3, 322.5], [1.8, 314.1]]],
			["coat2", [[194.6, 196.8], [236.5, 201.0], [244.9, 322.5], [215.6, 330.9], [198.8, 272.2]]],
		],
		"accessories": {
			"rifle": {"layer": "near_arm", "attach": "torso", "hinge": [144.3, 167.4]},
			# The coat's hidden root is regrown from the belt (cut.gd _regrow), not painted.
			"coat": {"layer": "wings", "attach": "torso", "hinge": [115.0, 205.2], "move": "flow", "amount": 0.6,
				"regrow": {"centers": [[124.0, 196.0]], "near": 9.0, "shade": 0.55, "depth": 30.0, "solid": true,
					"within": [[94.0, 188.4], [135.9, 188.4], [135.9, 230.3], [102.4, 247.1]]}},
			"coat2": {"layer": "wings", "attach": "torso", "hinge": [190.4, 209.3], "move": "flow", "amount": 0.35},
		},
	},
	"ultimate": {
		"panel": [1176, 626, 250, 410],
		# The whole panel glows except the body (a dark bodysuit would be peeled as glow).
		# The sheet helmet's crest blade is removed with the head: its glow above the
		# blade goes too (`drop`), so no ghost of it stays over the crystals.
		"extract": {"shadow_from": 354, "soft_reach": 90, "soft": [[[0, 0], [250, 0], [250, 410], [0, 410]]],
			"hard": [ULTIMATE_BODY], "hard_margin": 4, "edge_fade": 4,
			"drop": [[[56.0, 2.0], [88.0, 4.0], [112.0, 22.0], [128.0, 33.0], [120.0, 41.0], [102.0, 28.0], [84.0, 13.0],
				[68.0, 10.0], [68.0, 20.0], [58.0, 16.0]]]},
		"from_2x": {"scale": 4.158, "offset": [-33.29, -39.55], "residual": 20.56},
		"density": 8.316,
		"ground": 392.9,
		"joints": {"pelvis": [153.8, 201.7], "neck": [137.2, 101.9], "head": [137.2, 56.1], "n_shoulder": [116.4, 147.6],
			"n_elbow": [99.8, 176.7], "n_hand": [83.1, 210.0], "f_shoulder": [174.6, 147.6], "f_elbow": [187.1, 180.9],
			"f_hand": [195.4, 214.1], "n_hip": [137.2, 210.0], "n_knee": [95.6, 264.0], "n_ankle": [66.5, 347.2],
			"f_hip": [170.5, 210.0], "f_knee": [170.5, 276.5], "f_ankle": [187.1, 347.2]},
		"head_at": [145.5, 126.8],
		"head_box": [98.0, 40.0, 74.0, 84.0],
		"outlines": [
			# The helmet with its long crest blade and fin, tight: the crystals round it stay.
			["head", [[68.0, 10.0], [84.0, 13.0], [102.0, 28.0], [120.0, 41.0], [130.0, 35.0], [141.0, 20.0], [147.0, 19.0],
				[154.0, 30.0], [163.0, 45.0], [171.0, 56.0], [177.0, 72.0], [176.0, 96.0], [168.0, 110.0], [160.0, 120.0],
				[150.0, 124.5], [130.0, 124.5], [120.0, 118.0], [110.0, 108.0], [99.0, 104.0], [92.0, 95.0], [91.0, 76.0],
				[94.0, 62.0], [91.0, 48.0], [80.0, 35.0], [68.0, 20.0]]],
			# The body's silhouette (to the bones); every other pixel is a crystal of the wings.
			["_bone", ULTIMATE_BODY],
			["wings", [[-33.3, -39.5], [274.4, -39.5], [274.4, 397.1], [-33.3, 397.1]]],
		],
		"accessories": {
			# The crystals fan out from behind the near shoulder (left of x 136) and the far
			# shoulder; they are regrown along the rays from there under the body and the
			# removed head (the rig scales them 1.3 about the hinge in every frame).
			"wings": {"layer": "wings", "attach": "torso", "hinge": [145.5, 151.8], "move": "wing", "amount": 0.15, "scale": 1.3,
				"regrow": {"centers": [[112.0, 142.0, [[-1.0, -1.0], [136.0, -1.0], [136.0, 411.0], [-1.0, 411.0]]], [160.0, 145.0]], "absorb": 6.0}},
		},
	},
}
