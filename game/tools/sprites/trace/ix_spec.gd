extends RefCounted
## IX's six armor figures on the user's design sheet (1746 x 1084, 3 x 2 panels, the
## big standing figure at the left of each panel; the sheet stays outside the repo).
## Everything the tracer needs to turn a panel into part-by-part art:
##   panel     [x, y, w, h] on the sheet = the art canvas; every other coordinate
##             below is in canvas pixels (sheet pixel - panel corner)
##   extract   options of extract.gd (ground shadow row, glow polygons, ...)
##   from_2x   registration against the phase 15 2x drawing (register.gd):
##             native = 2x canvas point * scale + offset; residual = mean absolute
##             difference per channel (0..255) below the head. Joints, outlines,
##             hinges, fills and the muzzle were carried over with it and then
##             corrected by eye on the native figure where the 2x numbers were too
##             coarse. Neutral's 2x drawing was traced from another picture: its
##             registration only gave the size, joints and outlines are by eye.
##   density   native texels per world unit (2 * scale: the figure keeps its world size)
##   ground    sole row
##   joints    rig joints (rig.gd names)
##   head_at   point under the chin where IX's own head is drawn
##   head_box  [x, y, w, h] of the sheet's own head without its fins (size of the new head)
##   outlines  ordered [[part, polygon, colour filter?], ...] as in cutout.gd: a pixel
##             goes to the first outline holding it (and passing the filter), "_bone"
##             and every other pixel to the nearest bone. "head" = the sheet's head,
##             which is removed.
##   accessories  as in the art JSON, plus "fill": the hidden area (behind the body) that
##             is painted with the part's own colours
##   rigid, muzzle  as in the art JSON
##   extend    px a part is extended under the parts in front of it (default 9;
##             {part: px} overrides)

const ARMORS := ["neutral", "brave", "boost", "defense", "ranger", "ultimate"]

const FIGURES := {
	"neutral": {
		"panel": [4, 124, 228, 350],
		"extract": {"shadow_from": 290},
		"from_2x": {"scale": 3.377, "offset": [-2.7, -4.5], "residual": 20.36},
		"density": 6.754,
		"ground": 325.0,
		"joints": {"pelvis": [115.5, 167.7], "neck": [115.5, 106.9], "head": [115.5, 69.8], "n_shoulder": [75.0, 120.4],
			"n_elbow": [61.5, 147.5], "n_hand": [54.7, 188.0], "f_shoulder": [135.8, 120.4], "f_elbow": [149.3, 147.5],
			"f_hand": [159.4, 188.0], "n_hip": [98.6, 174.5], "n_knee": [78.3, 211.6], "n_ankle": [58.1, 289.3],
			"f_hip": [129.0, 174.5], "f_knee": [139.1, 211.6], "f_ankle": [135.8, 285.9]},
		"head_at": [117.0, 104.0],
		"head_box": [70.0, 38.0, 74.0, 66.0],
		"outlines": [
			["head", [[40.0, 10.0], [165.0, 10.0], [165.0, 96.0], [140.0, 100.0], [128.0, 106.0], [108.0, 106.0],
				[98.0, 100.0], [80.0, 98.0], [40.0, 80.0]]],
		],
		"accessories": {},
	},
	"brave": {
		"panel": [574, 124, 244, 350],
		"extract": {"shadow_from": 292},
		"from_2x": {"scale": 3.476, "offset": [-8.12, -27.67], "residual": 11.86},
		"density": 6.952,
		"ground": 330.4,
		"joints": {"pelvis": [141.3, 170.5], "neck": [141.3, 87.0], "head": [141.3, 48.8], "n_shoulder": [113.5, 114.8],
			"n_elbow": [96.2, 153.1], "n_hand": [96.2, 184.4], "f_shoulder": [172.6, 118.3], "f_elbow": [179.6, 153.1],
			"f_hand": [190.0, 180.9], "n_hip": [130.9, 177.4], "n_knee": [112.0, 210.0], "n_ankle": [79.0, 291.0],
			"f_hip": [158.7, 177.4], "f_knee": [172.6, 212.2], "f_ankle": [179.6, 295.6]},
		"head_at": [148.3, 104.4],
		"head_box": [101.0, 42.0, 73.0, 62.0],
		"outlines": [
			["head", [[60.0, 8.0], [200.0, 8.0], [200.0, 80.0], [172.0, 96.0], [163.0, 101.0], [152.0, 105.0], [140.0, 104.0],
				[130.0, 100.5], [122.0, 97.0], [112.0, 96.0], [104.0, 92.0], [97.0, 85.0], [70.0, 46.0], [60.0, 30.0]]],
			["cape", [[-1.2, 167.0], [54.4, 135.7], [82.3, 135.7], [78.8, 153.1], [75.3, 187.8], [64.9, 222.6], [51.0, 250.4],
				[33.6, 271.3], [-1.2, 271.3]]],
			["cape", [[-1.2, 173.9], [61.4, 132.2], [96.2, 132.2], [85.7, 153.1], [82.3, 194.8], [75.3, 236.5], [68.4, 264.3],
				[40.5, 285.2], [-1.2, 264.3]], {"hue": [0.655, 0.75], "sat": 0.4, "val": 0.5}],
		],
		# The cape tails seen between and behind the legs hang from the waist.
		"seeds": [["torso", [[128.0, 222.0], [132.0, 285.0]]], ["torso", [[188.0, 232.0], [192.0, 250.0]]]],
		"accessories": {
			"cape": {"layer": "wings", "attach": "torso", "hinge": [120.5, 156.6], "move": "flow", "amount": 1.0,
				"fill": [[75.3, 135.7], [110.1, 128.7], [130.9, 146.1], [130.9, 173.9], [96.2, 201.7], [75.3, 194.8]]},
		},
	},
	"boost": {
		"panel": [1176, 124, 232, 350],
		"extract": {"shadow_from": 292, "soft": [[[0, 70], [100, 70], [100, 250], [0, 250]]]},
		"from_2x": {"scale": 3.389, "offset": [-23.65, -19.9], "residual": 15.2},
		"density": 6.778,
		"ground": 329.2,
		"joints": {"pelvis": [132.2, 176.7], "neck": [128.9, 95.3], "head": [128.9, 58.0], "n_shoulder": [95.0, 119.0],
			"n_elbow": [88.2, 152.9], "n_hand": [84.8, 186.8], "f_shoulder": [159.4, 122.4], "f_elbow": [169.5, 156.3],
			"f_hand": [179.7, 183.4], "n_hip": [122.1, 183.4], "n_knee": [98.4, 227.5], "n_ankle": [71.2, 295.3],
			"f_hip": [149.2, 183.4], "f_knee": [162.7, 227.5], "f_ankle": [166.1, 295.3]},
		"head_at": [142.4, 108.9],
		"head_box": [67.9, 34.3, 94.9, 77.9],
		"outlines": [
			["head", [[50.9, 20.8], [193.2, 20.8], [193.2, 102.1], [162.7, 108.9], [139.0, 112.3], [118.7, 112.3],
				[98.4, 102.1], [78.0, 95.3], [50.9, 75.0]]],
			["wings", [[-16.9, 88.5], [74.6, 88.5], [67.9, 136.0], [61.1, 183.4], [40.7, 237.7], [-16.9, 237.7]]],
			["wings", [[61.1, 88.5], [111.9, 88.5], [111.9, 197.0], [57.7, 197.0]], {"hue": [0.18, 0.45], "sat": 0.25}],
		],
		"accessories": {
			"wings": {"layer": "wings", "attach": "torso", "hinge": [98.4, 132.6], "move": "wing", "amount": 0.4, "scale": 1.45,
				"fill": [[67.9, 108.9], [105.1, 115.7], [108.5, 149.6], [81.4, 169.9], [64.5, 149.6]]},
		},
	},
	"defense": {
		"panel": [2, 636, 238, 400],
		"extract": {"shadow_from": 344},
		"from_2x": {"scale": 4.062, "offset": [-20.54, -27.48], "residual": 12.11},
		"density": 8.124,
		"ground": 378.7,
		"joints": {"pelvis": [125.7, 220.3], "neck": [113.5, 94.4], "head": [113.5, 49.7], "n_shoulder": [72.9, 143.1],
			"n_elbow": [48.5, 179.7], "n_hand": [44.5, 220.3], "f_shoulder": [166.3, 147.2], "f_elbow": [186.6, 183.7],
			"f_hand": [194.7, 216.2], "n_hip": [109.4, 228.4], "n_knee": [81.0, 273.1], "n_ankle": [56.6, 338.1],
			"f_hip": [146.0, 228.4], "f_knee": [150.1, 277.2], "f_ankle": [158.2, 338.1]},
		"head_at": [125.7, 110.6],
		"head_box": [56.6, 33.5, 93.4, 81.2],
		"rigid": ["f_upper", "f_fore", "shield"],
		"outlines": [
			["head", [[36.3, 21.3], [198.8, 21.3], [198.8, 94.4], [166.3, 106.6], [146.0, 114.7], [101.3, 114.7],
				[89.1, 98.4], [36.3, 86.3]]],
			["shield", [[158.2, 122.8], [190.7, 114.7], [227.2, 130.9], [227.2, 289.4], [190.7, 297.5], [162.2, 273.1],
				[158.2, 200.0]]],
			["torso", [[20.1, 106.6], [93.2, 102.5], [105.4, 126.9], [93.2, 159.4], [60.7, 163.4], [20.1, 155.3]]],
		],
		"accessories": {
			"shield": {"layer": "far_arm", "attach": "torso", "hinge": [190.7, 200.0]},
		},
	},
	"ranger": {
		"panel": [576, 626, 262, 410],
		"extract": {"shadow_from": 354},
		"from_2x": {"scale": 4.192, "offset": [-15.0, -29.6], "residual": 10.9},
		"density": 8.384,
		"ground": 393.8,
		"joints": {"pelvis": [152.7, 221.9], "neck": [135.9, 104.5], "head": [135.9, 58.4], "n_shoulder": [94.0, 129.7],
			"n_elbow": [81.4, 171.6], "n_hand": [144.3, 167.4], "f_shoulder": [169.4, 138.1], "f_elbow": [177.8, 167.4],
			"f_hand": [198.8, 180.0], "n_hip": [135.9, 230.3], "n_knee": [110.8, 289.0], "n_ankle": [85.6, 351.9],
			"f_hip": [169.4, 230.3], "f_knee": [177.8, 289.0], "f_ankle": [182.0, 351.9]},
		"head_at": [144.3, 121.3],
		"head_box": [64.6, 20.7, 104.8, 104.8],
		"muzzle": [257.5, 159.0],
		"rigid": ["n_upper", "n_fore", "f_upper", "f_fore", "rifle"],
		"outlines": [
			["head", [[52.1, 20.7], [211.4, 20.7], [211.4, 112.9], [169.4, 125.5], [127.5, 125.5], [110.8, 112.9], [52.1, 96.2]]],
			["rifle", [[140.1, 133.9], [270.1, 129.7], [270.1, 188.4], [140.1, 188.4]]],
			["coat", [[1.8, 201.0], [102.4, 192.6], [106.6, 230.3], [89.8, 272.2], [68.8, 305.8], [35.3, 322.5], [1.8, 314.1]]],
			["coat2", [[194.6, 196.8], [236.5, 201.0], [244.9, 322.5], [215.6, 330.9], [198.8, 272.2]]],
		],
		"accessories": {
			"rifle": {"layer": "near_arm", "attach": "torso", "hinge": [144.3, 167.4]},
			"coat": {"layer": "wings", "attach": "torso", "hinge": [115.0, 205.2], "move": "flow", "amount": 0.6,
				"fill": [[94.0, 188.4], [135.9, 188.4], [135.9, 230.3], [102.4, 247.1]]},
			"coat2": {"layer": "wings", "attach": "torso", "hinge": [190.4, 209.3], "move": "flow", "amount": 0.35},
		},
	},
	"ultimate": {
		"panel": [1176, 626, 250, 410],
		"extract": {"shadow_from": 354, "soft_reach": 90, "soft": [[[0, 0], [250, 0], [250, 410], [0, 410]]]},
		"from_2x": {"scale": 4.158, "offset": [-33.29, -39.5], "residual": 12.27},
		"density": 8.316,
		"ground": 392.9,
		"joints": {"pelvis": [153.8, 201.7], "neck": [137.2, 101.9], "head": [137.2, 56.1], "n_shoulder": [116.4, 147.6],
			"n_elbow": [99.8, 176.7], "n_hand": [83.1, 210.0], "f_shoulder": [174.6, 147.6], "f_elbow": [187.1, 180.9],
			"f_hand": [195.4, 214.1], "n_hip": [137.2, 210.0], "n_knee": [95.6, 264.0], "n_ankle": [66.5, 347.2],
			"f_hip": [170.5, 210.0], "f_knee": [170.5, 276.5], "f_ankle": [187.1, 347.2]},
		"head_at": [145.5, 126.8],
		"head_box": [58.2, 22.9, 112.3, 104.0],
		"outlines": [
			["head", [[91.5, 18.7], [182.9, 18.7], [182.9, 101.9], [158.0, 122.7], [124.7, 122.7], [99.8, 110.2], [83.1, 60.3]]],
			["_bone", [[91.4, 118.5], [191.2, 118.5], [207.9, 151.8], [207.9, 218.3], [199.6, 259.9], [216.2, 326.4],
				[228.7, 397.1], [37.4, 397.1], [49.9, 326.4], [66.5, 276.5], [70.7, 226.6], [66.5, 193.3], [79.0, 151.8]]],
			["wings", [[-33.3, -39.5], [274.4, -39.5], [274.4, 397.1], [-33.3, 397.1]]],
		],
		"accessories": {
			"wings": {"layer": "wings", "attach": "torso", "hinge": [145.5, 151.8], "move": "wing", "amount": 0.15, "scale": 1.3,
				"fill": [[79.0, 126.8], [199.6, 126.8], [203.7, 218.3], [166.3, 234.9], [116.4, 234.9], [74.8, 210.0]]},
		},
	},
}
