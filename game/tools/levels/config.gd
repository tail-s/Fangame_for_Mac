extends RefCounted
## An adversary / key-holder configuration (BIBLE 4.3): a party, the IX armors it has
## unlocked, Core Drill, the cross-stage flags that are set and the persist groups.
## `profile()` turns it into the planner's movement and breaker parameters, built on
## BASIC_MIN (required routes, conservative) or BASIC_MAX (adversaries, generous).

const PARTIES := [["ix", "sable"], ["ix", "echo"], ["sable", "echo"], ["ix"]]
const ARMORS := ["brave", "boost", "defense", "ranger", "ultimate"]
## Capsule half -> the armor it completes (removed from check-3 adversaries).
const HALF_ARMOR := {"brave_1": "brave", "brave_2": "brave", "defense_1": "defense", "defense_2": "defense",
		"boost_1": "boost", "boost_2": "boost", "ranger_1": "ranger", "ranger_2": "ranger"}

var party: Array = ["ix"]
var armors: Array = []
var drill := false
## requirement -> true (set flags)
var flags := {}
var persist_open := false
## "min": BASIC_MIN base (+ `atoms` only); "max": BASIC_MAX + PARTY + everything above.
var base := "max"
## For "min" configurations: the abilities of one key term.
var atoms: Array = []
## "max" without any ability (no hover, crush, crawl, armor, Drill or tag strike): the
## plain movement of the party (hiddenness and exits).
var plain := false


## The party's plain movement: BASIC_MAX speeds, no ability at all.
static func plain_of(p: Array, fl: Dictionary, persist: bool):
	var c = make(p, [], false, fl, persist)
	c.plain = true
	return c


static func make(p: Array, arm: Array, dr: bool, fl: Dictionary, persist: bool):
	var c = new()
	c.party = p.duplicate()
	c.armors = arm.duplicate()
	c.armors.sort()
	c.drill = dr
	c.flags = fl.duplicate()
	c.persist_open = persist
	return c


## BASIC_MIN plus the abilities of `term` (check 2).
static func min_with(term: Array):
	var c = new()
	c.base = "min"
	c.atoms = term.duplicate()
	c.party = ["ix"]
	for a in term:
		if a == "SABLE":
			c.party = ["sable"]
		elif a.begins_with("ECHO"):
			c.party = ["echo"]
		elif a.begins_with("FLAG:"):
			c.flags[a.substr(5)] = true
	return c


func has(ch: String) -> bool:
	return party.has(ch)


func ix_armor(a: String) -> bool:
	return party.has("ix") and armors.has(a)


func satisfies_atom(atom: String) -> bool:
	match atom:
		"ANY":
			return true
		"SABLE":
			return has("sable")
		"ECHO_HOVER", "ECHO_CRAWL":
			return has("echo")
		"IX_BRAVE":
			return ix_armor("brave")
		"IX_DEFENSE":
			return ix_armor("defense")
		"IX_BOOST":
			return ix_armor("boost")
		"IX_ULT":
			return ix_armor("ultimate")
		"IX_DRILL":
			return has("ix") and drill
	if atom.begins_with("FLAG:"):
		return flags.get(atom.substr(5), false)
	return false


func satisfies_term(term: Array) -> bool:
	for a in term:
		if not satisfies_atom(a):
			return false
	return true


func satisfies_any(terms: Array) -> bool:
	for t in terms:
		if satisfies_term(t):
			return true
	return false


## a >= b in every ability (reachability is monotone in abilities).
func covers(b) -> bool:
	for ch in b.party:
		if not party.has(ch):
			return false
	for a in b.armors:
		if not armors.has(a):
			return false
	if b.drill and not drill:
		return false
	for f in b.flags:
		if b.flags[f] and not flags.get(f, false):
			return false
	if b.persist_open and not persist_open:
		return false
	return true


func label() -> String:
	if plain:
		return "+".join(party).to_upper() + " (plain movement, no ability)"
	if base == "min":
		return "BASIC_MIN" + ("" if atoms.is_empty() else " + " + " + ".join(atoms))
	var bits := ["+".join(party).to_upper()]
	if party.has("ix"):
		bits.append("armors[%s]" % ",".join(armors))
		if drill:
			bits.append("drill")
	var fl := []
	for f in flags:
		if flags[f]:
			fl.append(f)
	if not fl.is_empty():
		fl.sort()
		bits.append("flags[%s]" % ",".join(fl))
	if persist_open:
		bits.append("persist open")
	return " ".join(bits)


## Every maximal configuration that satisfies no term of `terms` (check 3): flags not named
## by any term are set, named ones are tried both ways; `banned_armor` (the armor the
## target completes) never exists; persist groups open.
static func maximal_non_keys(terms: Array, all_flags: Array, banned_armor: String) -> Array:
	var named := []
	for t in terms:
		for a in t:
			if a.begins_with("FLAG:") and not named.has(a.substr(5)):
				named.append(a.substr(5))
	var armor_pool := ARMORS.filter(func(a): return a != banned_armor)
	var cands := []
	var nflag := named.size()
	for p in PARTIES:
		var subsets := 1 << armor_pool.size()
		if not p.has("ix"):
			subsets = 1
		for mask in subsets:
			var arm := []
			for k in armor_pool.size():
				if mask & (1 << k):
					arm.append(armor_pool[k])
			for dr in ([false, true] if p.has("ix") else [false]):
				for fm in (1 << nflag):
					var fl := {}
					for f in all_flags:
						fl[f] = true
					for k in nflag:
						fl[named[k]] = (fm & (1 << k)) != 0
					var c = make(p, arm, dr, fl, true)
					if not c.satisfies_any(terms):
						cands.append(c)
	var out := []
	for c in cands:
		var dominated := false
		for o in cands:
			if o != c and o.covers(c) and not c.covers(o):
				dominated = true
				break
		if not dominated:
			var dup := false
			for o in out:
				if o.covers(c) and c.covers(o):
					dup = true
					break
			if not dup:
				out.append(c)
	return out


## Movement and breaker parameters for the planner (see planner.gd for their use).
func profile(metrics: Dictionary) -> Dictionary:
	var sp: Dictionary = metrics.speeds
	var ab: Dictionary = metrics.abilities
	var br: Dictionary = metrics.breakers
	var lim: Dictionary = metrics.limits
	var pr := {
		"base": base, "v_air": 0.0, "v_walk": 0.0, "allowance": 28.0, "lip_max": int(lim.lip_max_passable_tiles),
		"hold": 0.0, "bonus": 0.0, "strike": 0.0, "glide": false, "flight_px": 0.0, "dive": false,
		"crawl": false, "crush": false, "crush_los": false, "shots": [], "drill": false,
		"t_margin": 0.0, "h_margin": 0.0, "v_scale": 1.0, "party2": party.size() > 1,
		"jump_shot_rows": int(br.jump_shot_rows), "plug": {}, "flight_s": 0.0, "special_px": 0.0,
	}
	if base == "min":
		# BASIC_MIN: Defense / Ranger walk table (80 px/s), the 210 px/s dash of every
		# body, no lips (BIBLE 4.3: "lips of 1-4 tiles NOT used"), small safety margins so
		# the replay reproduces every edge.
		pr.v_air = float(sp.armor.defense.dash)
		pr.v_walk = float(sp.armor.defense.walk)
		pr.allowance = float(lim.min_allowance_px)
		pr.lip_max = 0
		pr.t_margin = 2.0 / float(metrics.constants.fps)
		pr.h_margin = 2.0
		pr.v_scale = 0.95
		for a in atoms:
			match a:
				"SABLE":
					pr.crush = true
					pr.crush_los = true
				"ECHO_HOVER":
					pr.hold = float(ab.hover_s.echo)
				"ECHO_CRAWL":
					pr.crawl = true
				"IX_BRAVE":
					pr.bonus = float(ab.air_dash_px.brave)
					pr.shots = ["brave"]
					# Brave Dive descends lift columns (bible 4.3; measured: the special skips
					# the updraft and lands on the column's floor). The key holder gets it only
					# if the measurement says so; the adversary always keeps it as an option.
					pr.dive = bool(metrics.measured.get("brave_dive_descends_lift", false))
				"IX_DEFENSE":
					pr.shots = ["defense"]
				"IX_BOOST":
					# Flight and Drive need the core: the planner gives them only to floor
					# launches from a safe floor (core 100), flight time is spent rising (or
					# pressed under a ceiling), and Drive (core 100) never shares an arc with
					# flight (planner.gd flood, core_s).
					pr.v_air = float(sp.armor.boost.dash)
					pr.glide = true
					pr.flight_px = float(ab.flight_peak_px.core100) - float(metrics.measured.jump_full_px)
					pr.flight_s = float(ab.flight_hold_s)
					pr.special_px = maxf(float(pr.get("special_px", 0.0)), float(ab.drive_px))
					pr.bonus = maxf(pr.bonus, float(ab.air_dash_px.boost))
				"IX_ULT":
					# Nova needs the full core like Drive (planner.gd flood, core_s).
					pr.hold = maxf(pr.hold, float(ab.hover_s.ultimate))
					pr.special_px = maxf(float(pr.get("special_px", 0.0)), float(ab.nova_px))
					pr.bonus = maxf(pr.bonus, float(ab.air_dash_px.ultimate))
				"IX_DRILL":
					pr.drill = true
		pr.plug = br.ceiling_plug_min
		return pr
	# BASIC_MAX: pointwise maximum of the characters and armors present.
	for ch in party:
		pr.v_air = maxf(pr.v_air, float(sp[ch].dash))
		pr.v_walk = maxf(pr.v_walk, float(sp[ch].walk))
	if plain:
		pr.plug = br.ceiling_plug_max
		return pr
	var hover := 0.0
	if has("echo"):
		hover = float(ab.hover_s.echo)
		pr.crawl = true
	if has("sable"):
		pr.crush = true
	if has("ix"):
		for a in armors:
			pr.v_air = maxf(pr.v_air, float(sp.armor[a].dash))
		var air_dash := 0.0
		var special := 0.0
		if armors.has("brave"):
			air_dash = maxf(air_dash, float(ab.air_dash_px.brave))
			pr.shots.append("brave")
			pr.dive = true
		if armors.has("defense"):
			pr.shots.append("defense")
		if armors.has("boost"):
			air_dash = maxf(air_dash, float(ab.air_dash_px.boost))
			special = maxf(special, float(ab.drive_px))
			pr.glide = true
			pr.flight_px = float(ab.flight_peak_px.core100) - float(metrics.measured.jump_full_px)
			hover += float(ab.flight_hold_s)
		if armors.has("ultimate"):
			air_dash = maxf(air_dash, float(ab.air_dash_px.ultimate))
			special = maxf(special, float(ab.nova_px))
			hover += float(ab.hover_s.ultimate)
		pr.drill = drill
		pr.bonus = air_dash + special
	if party.size() > 1:
		# PARTY: mid-air tag keeps velocity; a tag into ECHO is a fresh hover; a tag out of
		# Ultimate IX hands the partner 0.5 s (until F7); the tag strike where armed.
		if has("echo"):
			hover += float(ab.hover_s.echo)
		elif ix_armor("ultimate"):
			hover += float(ab.hover_s.ultimate)
		pr.strike = float(ab.tag_strike_px)
		if base == "max":
			# The adversary's strike: at least what the real body gains with it over a pit
			# under a low ceiling (tables.gaps pit_ceilN_sable_tag_strike minus the plain dash
			# jump), plus one tile. The 101 px measured from a still apex in open air is short
			# under a ceiling, where the strike also holds the body up while the arc would fall
			# (review round 4: real SABLE + strike crosses 14 / 16 under 3 / 4 rows).
			var gt: Dictionary = metrics.get("tables", {}).get("gaps", {})
			for n in [3, 4, 5]:
				var tk := "pit_ceil%d_sable_tag_strike" % n
				var pk := "pit_ceil%d_sable_dash" % n
				if gt.has(tk) and gt.has(pk):
					pr.strike = maxf(pr.strike, float(int(gt[tk][1]) - int(gt[pk][1]) + 1) * 16.0)
	pr.hold = hover
	pr.plug = br.ceiling_plug_max
	return pr


## Stable text key of everything that changes reachability (cache key).
static func profile_sig(pr: Dictionary) -> String:
	return "%s|%.1f|%.1f|%d|%.3f|%.1f|%.1f|%s|%.1f|%s|%s|%s|%s|%s|%s|%.3f|%.1f" % [pr.base, pr.v_air, pr.allowance,
			pr.lip_max, pr.hold, pr.bonus, pr.strike, pr.glide, pr.flight_px, pr.dive, pr.crawl, pr.crush,
			pr.crush_los, ",".join(pr.shots), pr.drill, pr.flight_s, pr.special_px]
