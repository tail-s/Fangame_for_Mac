## IX's armors (phase 15): six complete armor sets worn as a whole (no part mixing).
##   neutral  기본 아머    balanced: buster, charge shot
##   brave    블레이브 아머 close combat, high mobility: beam saber combo, charged crescent
##                          slash (breaks cracked walls), air dash; special BRAVE DIVE
##   boost    부스트 아머   speed: fast double dash, air dash, glide, short flight, rapid green
##                          shots; takes 25% more damage; special BOOST DRIVE (rush)
##   defense  디펜스 아머   heavy: half damage, no knockback, front shield blocks shots,
##                          charge shot breaks cracked walls, slower walk; special HEX BARRIER
##   ranger   레인저 아머   long range: fast piercing rifle bolts, charged sniper beam across
##                          the screen, scope reveals cracked walls / fake floors, slower
##                          walk; special LOCK-ON SNIPE
##   ultimate 얼티밋 아머  everything raised: plasma charge, hover, air dash, crystal wings;
##                          special NOVA STRIKE (hidden boss reward)
## Armors are unlocked by stage capsules: each of the four field armors has two halves
## (capsule digits '1'..'8' in the stage maps); both halves unlock it.
##
## The rest of the game still reads a four-slot "loadout" ({head, body, arm, leg} ->
## armor id) for visuals; a set fills every slot with the same armor.

const SLOTS := ["head", "body", "arm", "leg"]
const ARMORS := ["neutral", "brave", "boost", "defense", "ranger", "ultimate"]
## Field armors unlocked by capsule halves.
const FIELD_ARMORS := ["brave", "boost", "defense", "ranger"]

const ARMOR_NAME := {"neutral": "BASIC", "brave": "BRAVE", "boost": "BOOST", "defense": "DEFENSE",
		"ranger": "RANGER", "ultimate": "ULTIMATE"}
const ARMOR_NAME_KO := {"neutral": "기본 아머", "brave": "블레이브 아머", "boost": "부스트 아머",
		"defense": "디펜스 아머", "ranger": "레인저 아머", "ultimate": "얼티밋 아머"}
const ARMOR_COLOR := {
	"neutral": Color("6fb8ff"),
	"brave": Color("a77bff"),
	"boost": Color("7cf06a"),
	"defense": Color("ffab3a"),
	"ranger": Color("46dcff"),
	"ultimate": Color("c79bff"),
}
## One-line role (shown under the name) and the ability list (armor lab, gallery).
const ARMOR_ROLE := {
	"neutral": "밸런스가 좋은 기본형 아머",
	"brave": "근접 전투에 특화된 고기동 아머",
	"boost": "기동성과 속도를 극대화한 경량 아머",
	"defense": "내구성과 방어 성능이 강화된 중장갑 아머",
	"ranger": "원거리 전투에 특화된 사격 아머",
	"ultimate": "모든 성능이 강화된 완성형 아머",
}
const ARMOR_DESC := {
	"neutral": "버스터 · 차지샷 2단계",
	"brave": "빔 세이버 3연격 · 차지 시 초승달 참격(균열벽 파괴) · 공중 대시 · 필살 BRAVE DIVE",
	"boost": "연사 샷 · 빠른 2단 대시 · 공중 대시 · 활공 · 비행 · 받는 피해 +25% · 필살 BOOST DRIVE",
	"defense": "받는 피해 절반 · 넉백 없음 · 정면 방패가 탄을 막음 · 차지샷이 균열벽 파괴 · 걷기 느림 · 필살 HEX BARRIER",
	"ranger": "관통 라이플 · 차지 시 화면 끝까지 저격 빔 · 스코프가 균열벽·가짜 발판 표시 · 걷기 느림 · 필살 LOCK-ON SNIPE",
	"ultimate": "플라즈마 차지샷 · 호버 · 공중 대시 · 결정 날개 · 필살 NOVA STRIKE",
}
const SPECIAL_NAME := {"dive": "BRAVE DIVE", "drive": "BOOST DRIVE", "barrier": "HEX BARRIER",
		"snipe": "LOCK-ON SNIPE", "nova": "NOVA STRIKE"}

## Capsule digits in stage maps -> armor half id ("<armor>_<1|2>").
const CAPSULE_CODES := {
	"1": "brave_1", "2": "defense_1", "3": "brave_2", "4": "defense_2",
	"5": "boost_1", "6": "ranger_1", "7": "boost_2", "8": "ranger_2",
}
## Saves from the part system (phase 14 and earlier): old part id -> armor half.
const OLD_PART_TO_HALF := {
	"vanguard_head": "brave_1", "vanguard_body": "defense_1", "vanguard_arm": "brave_2", "vanguard_leg": "defense_2",
	"aero_head": "boost_1", "aero_body": "ranger_1", "aero_arm": "boost_2", "aero_leg": "ranger_2",
}

const BASE := {
	"walk_speed": 90.0,
	"dash_speed": 210.0,
	"dash_time": 0.36,
	"dash_chain": 1,
	"dash_commit": false,
	"dash_attack": 0,
	"dash_damage_mult": 1.0,
	"damage_taken": 1.0,
	"knockback": true,
	"reveal": false,
	"homing": false,
	"breaker": false,
	"pierce_all": false,
	"spread": false,
	"core_regen_ground": 20.0,
	"core_regen_air": 0.0,
	"glide": false,
	"air_damage_mult": 1.0,
	"air_dashes": 0,
	"flight": false,
	"dual_core": false,
	"special": "",
	"hover": 0.0,
	"plasma": false,
	## "buster" (charge shot), "saber" (beam saber + crescent), "rapid" (auto-fire),
	## "rifle" (fast piercing bolts + sniper beam)
	"weapon": "buster",
	"shield": false,
	"max_small_shots": 3,
}


static func half_armor(id: String) -> String:
	return id.split("_")[0]


static func half_name(id: String) -> String:
	var bits := id.split("_")
	return "%s %s/2" % [ARMOR_NAME_KO.get(bits[0], bits[0]), bits[1]]


static func is_armor(id) -> bool:
	return typeof(id) == TYPE_STRING and ARMORS.has(id)


## The four-slot loadout a set shows as (every slot the same armor).
static func set_loadout(armor: String) -> Dictionary:
	return {"head": armor, "body": armor, "arm": armor, "leg": armor}


static func neutral_loadout() -> Dictionary:
	return set_loadout("neutral")


static func compute(armor: String) -> Dictionary:
	var s := BASE.duplicate()
	match armor:
		"brave":
			s["weapon"] = "saber"
			s["breaker"] = true
			s["air_dashes"] = 1
			s["dash_time"] = 0.4
			s["special"] = "dive"
		"boost":
			s["weapon"] = "rapid"
			s["max_small_shots"] = 6
			s["dash_speed"] = 270.0
			s["dash_chain"] = 2
			s["air_dashes"] = 1
			s["glide"] = true
			s["flight"] = true
			s["damage_taken"] = 1.25
			s["special"] = "drive"
		"defense":
			s["walk_speed"] = 80.0
			s["damage_taken"] = 0.5
			s["knockback"] = false
			s["shield"] = true
			s["breaker"] = true
			s["dash_attack"] = 2
			s["special"] = "barrier"
		"ranger":
			s["weapon"] = "rifle"
			s["walk_speed"] = 80.0
			s["reveal"] = true
			s["pierce_all"] = true
			s["special"] = "snipe"
		"ultimate":
			s["dash_time"] = 0.4
			s["core_regen_ground"] = 30.0
			s["core_regen_air"] = 10.0
			s["air_dashes"] = 1
			s["hover"] = 0.5
			s["plasma"] = true
			s["pierce_all"] = true
			s["special"] = "nova"
	s["armor"] = armor
	return s
