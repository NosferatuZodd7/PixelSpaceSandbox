extends TestCase
## The gravity kernels (GDScript and, when loaded, native): orbits keep
## their energy, changes travel at the speed of light, a merger keeps the
## far field, sleeping particles follow the same orbits as integrated ones,
## collisions are found, and the same state has the same future however
## the frames fall.

const EARTH_MASS: float = 5.9722e24 / 1.98847e30
const NO_LIMIT: int = 1 << 30


## Every kernel available here, by name.
func _kernels() -> Dictionary[String, Object]:
	var kernels: Dictionary[String, Object] = {}
	for kernel_name: String in ["script", "native"]:
		var kernel: Object = Gravity.kernel_named(kernel_name)
		if kernel != null:
			kernels[kernel_name] = kernel
	return kernels


func _advance(kernel: Object, s: NBodyState, t: float) -> Dictionary:
	return kernel.call(&"advance", s, t, NO_LIMIT, NO_LIMIT)


static func _sun_and_earth() -> NBodyState:
	var s: NBodyState = NBodyState.new()
	var v: float = sqrt(Units.G * (1.0 + EARTH_MASS))
	s.add_body(0.0, 0.0, 0.0, 0.0, -v * EARTH_MASS, 0.0, 1.0, Units.au_from_km(695700.0), Gravity.Mode.FREE, -1)
	s.add_body(1.0, 0.0, 0.0, 0.0, v, 0.0, EARTH_MASS, Units.au_from_km(6371.0), Gravity.Mode.FREE, -1)
	return s


static func _energy(s: NBodyState) -> float:
	var total: float = 0.0
	var n: int = s.body_count()
	for i: int in n:
		if s.mode[i] != Gravity.Mode.FREE:
			continue
		var b: int = i * 3
		total += 0.5 * s.mass[i] * (s.vel[b] * s.vel[b] + s.vel[b + 1] * s.vel[b + 1] + s.vel[b + 2] * s.vel[b + 2])
		for j: int in range(i + 1, n):
			if s.mode[j] != Gravity.Mode.FREE:
				continue
			var c: int = j * 3
			var d: float = Vector3(s.pos[b] - s.pos[c], s.pos[b + 1] - s.pos[c + 1], s.pos[b + 2] - s.pos[c + 2]).length()
			total -= Units.G * s.mass[i] * s.mass[j] / d
	return total


static func _distance(s: NBodyState, i: int, j: int) -> float:
	var b: int = i * 3
	var c: int = j * 3
	var dx: float = s.pos[b] - s.pos[c]
	var dy: float = s.pos[b + 1] - s.pos[c + 1]
	var dz: float = s.pos[b + 2] - s.pos[c + 2]
	return sqrt(dx * dx + dy * dy + dz * dz)


## Adds a front at a point, now, travelling at c, and returns its index.
static func _front(s: NBodyState, x: float, y: float, z: float) -> int:
	s.front_origin.append_array([x, y, z])
	s.front_time.append(s.time)
	s.front_speed.append(Units.C)
	return s.front_time.size() - 1


static func _delta(s: NBodyState, body: int, front: int, change: float) -> void:
	s.delta_body.append(body)
	s.delta_front.append(front)
	s.delta_mass.append(change)
	s.acc_valid = false


func test_two_body_orbit_keeps_its_energy_for_a_century() -> void:
	for kernel_name: String in _kernels():
		var kernel: Object = _kernels()[kernel_name]
		var s: NBodyState = _sun_and_earth()
		var start: float = _energy(s)
		var lowest: float = INF
		var highest: float = 0.0
		for year: int in 100:
			_advance(kernel, s, year + 1.0)
			var r: float = _distance(s, 0, 1)
			lowest = minf(lowest, r)
			highest = maxf(highest, r)
		assert_almost_eq((_energy(s) - start) / absf(start), 0.0, 1e-5, "%s: energy" % kernel_name)
		assert_true(lowest > 0.999 and highest < 1.001, "%s: the orbit stays at 1 AU (%s–%s)" % [kernel_name, lowest, highest])
		assert_true(s.time > 99.99 and s.time <= 100.0, "%s: reached the target in whole steps" % kernel_name)


func test_a_body_placed_far_away_is_felt_only_once_its_front_arrives() -> void:
	for kernel_name: String in _kernels():
		var kernel: Object = _kernels()[kernel_name]
		var s: NBodyState = _sun_and_earth()
		var reference: NBodyState = s.copy()
		# A second sun 1,000 AU away: it pulls only where its news has arrived.
		var star: int = s.add_body(1000.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, Units.au_from_km(695700.0), Gravity.Mode.FREE, -1)
		_delta(s, star, _front(s, 1000.0, 0.0, 0.0), 1.0)
		var arrival: float = 999.0 / Units.C
		_advance(kernel, s, arrival * 0.95)
		_advance(kernel, reference, arrival * 0.95)
		assert_true(s.time > arrival * 0.5, "%s: several steps before it arrives" % kernel_name)
		assert_eq(s.time, reference.time, "%s: same steps" % kernel_name)
		assert_true(s.pos.slice(0, 6) == reference.pos.slice(0, 6), "%s: no effect on positions before the front arrives" % kernel_name)
		assert_true(s.vel.slice(0, 6) == reference.vel.slice(0, 6), "%s: nor on velocities" % kernel_name)
		_advance(kernel, s, arrival * 3.0)
		_advance(kernel, reference, arrival * 3.0)
		assert_true(s.pos.slice(3, 6) != reference.pos.slice(3, 6), "%s: felt after it arrives" % kernel_name)


func test_the_pull_changes_exactly_when_the_front_arrives() -> void:
	for kernel_name: String in _kernels():
		var kernel: Object = _kernels()[kernel_name]
		var s: NBodyState = _sun_and_earth()
		var star: int = s.add_body(0.0, 50.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, Gravity.Mode.FREE, -1)
		_delta(s, star, _front(s, 0.0, 50.0, 0.0), 2.0)
		var probe: PackedFloat64Array = PackedFloat64Array([0.0, -10.0, 0.0])
		var arrival: float = 60.0 / Units.C
		var step: float = 10.0 / Units.YEAR_SECONDS
		var before: PackedFloat64Array = kernel.call(&"field_at", s, probe, arrival - step)
		var after: PackedFloat64Array = kernel.call(&"field_at", s, probe, arrival + step)
		var change: float = after[1] - before[1]
		assert_almost_eq(change, Units.G * 2.0 / 3600.0, 1e-9, "%s: the new star's pull, within one 10 s step" % kernel_name)


func test_a_merger_without_mass_loss_leaves_the_far_field_unchanged() -> void:
	for kernel_name: String in _kernels():
		var kernel: Object = _kernels()[kernel_name]
		var s: NBodyState = NBodyState.new()
		var m: float = 1e-3
		s.add_body(0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 1.0, 0.00465, Gravity.Mode.FREE, -1)
		var v: float = sqrt(Units.G / 5.0)
		var a: int = s.add_body(5.0, 0.002, 0.0, 0.0, v, 0.0, m, 0.0005, Gravity.Mode.FREE, -1)
		var b: int = s.add_body(5.0, -0.002, 0.0, 0.0, v, 0.0, m, 0.0005, Gravity.Mode.FREE, -1)
		var probe: PackedFloat64Array = PackedFloat64Array([-40.0, 0.0, 0.0])
		var before: PackedFloat64Array = kernel.call(&"field_at", s, probe, s.time)
		# Merge: the two become ghosts that still pull where the news has not
		# arrived; the merged body pulls only where it has.
		var front: int = _front(s, 5.0, 0.0, 0.0)
		s.mode[a] = Gravity.Mode.GHOST
		s.mode[b] = Gravity.Mode.GHOST
		_delta(s, a, front, -m)
		_delta(s, b, front, -m)
		var merged: int = s.add_body(5.0, 0.0, 0.0, 0.0, v, 0.0, 0.0, 0.0007, Gravity.Mode.FREE, -1)
		_delta(s, merged, front, 2.0 * m)
		var just_after: PackedFloat64Array = kernel.call(&"field_at", s, probe, s.time)
		_advance(kernel, s, 46.0 / Units.C)
		var later: PackedFloat64Array = kernel.call(&"field_at", s, probe, s.time)
		assert_almost_eq(just_after[0], before[0], absf(before[0]) * 1e-12, "%s: unchanged before the news arrives" % kernel_name)
		assert_almost_eq(later[0], before[0], absf(before[0]) * 1e-4, "%s: the far field barely changes" % kernel_name)


func test_a_sleeping_particle_follows_the_integrated_orbit() -> void:
	for kernel_name: String in _kernels():
		var kernel: Object = _kernels()[kernel_name]
		var s: NBodyState = NBodyState.new()
		s.add_body(0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 1.0, 0.00465, Gravity.Mode.FREE, -1)
		var mu: float = Units.G
		var state: PackedFloat64Array = Kepler.state_from_elements(2.5, 0.15, 0.1, 0.4, 1.2, 0.3, Kepler.mean_motion(2.5, 1.0))
		var elements: PackedFloat64Array = Kepler.elements_from_state(
			state[0], state[1], state[2], state[3], state[4], state[5], mu, s.time
		)
		var asleep: int = s.add_sleeping_particle(0, elements, 1e-9, 0)
		var awake: int = s.add_particle(state[0], state[1], state[2], state[3], state[4], state[5], 1e-9, 0)
		_advance(kernel, s, 20.0)
		kernel.call(&"preview", s, s.time)
		var d: Vector3 = Vector3(
			s.p_view[asleep * 3] - s.p_view[awake * 3], s.p_view[asleep * 3 + 1] - s.p_view[awake * 3 + 1],
			s.p_view[asleep * 3 + 2] - s.p_view[awake * 3 + 2]
		)
		assert_true(d.length() < 2e-3, "%s: within 0.002 AU after 5 orbits (%s)" % [kernel_name, d.length()])
		assert_eq(s.p_mode[asleep], Gravity.ParticleMode.ASLEEP, "%s: nothing woke it" % kernel_name)


func test_a_particle_wakes_when_a_planet_comes_near() -> void:
	for kernel_name: String in _kernels():
		var kernel: Object = _kernels()[kernel_name]
		var s: NBodyState = _sun_and_earth()
		# On Earth's orbit, a little ahead of it: Earth catches up with it.
		var state: PackedFloat64Array = Kepler.state_from_elements(1.02, 0.0, 0.0, 0.0, 0.0, 0.3, Kepler.mean_motion(1.02, 1.0))
		var elements: PackedFloat64Array = Kepler.elements_from_state(
			state[0], state[1], state[2], state[3], state[4], state[5], Units.G, s.time
		)
		s.add_sleeping_particle(0, elements, 1e-9, 0)
		var result: Dictionary = _advance(kernel, s, 0.5)
		var woken: int = int(result["woken"])
		for k: int in 30:
			result = _advance(kernel, s, 0.5 + k)
			woken += int(result["woken"])
		assert_true(woken >= 1, "%s: woken when Earth came near" % kernel_name)


func test_a_far_particle_sleeps_on_until_its_star_s_removal_reaches_it() -> void:
	for kernel_name: String in _kernels():
		var kernel: Object = _kernels()[kernel_name]
		var s: NBodyState = _sun_and_earth()
		# 40,000 AU out: the news that the Sun is gone takes 231 days; the
		# particle has routine checks (every quarter of a year at most) before.
		var mu: float = Units.G
		var state: PackedFloat64Array = Kepler.state_from_elements(40000.0, 0.1, 0.3, 0.0, 0.0, 1.0, Kepler.mean_motion(40000.0, 1.0))
		var elements: PackedFloat64Array = Kepler.elements_from_state(
			state[0], state[1], state[2], state[3], state[4], state[5], mu, s.time
		)
		var far: int = s.add_sleeping_particle(0, elements, 1e-9, 0)
		_advance(kernel, s, 0.01)
		var front: int = _front(s, s.pos[0], s.pos[1], s.pos[2])
		s.mode[0] = Gravity.Mode.GHOST
		_delta(s, 0, front, -1.0)
		kernel.call(&"schedule_front", s, front)
		var distance: float = Vector3(state[0], state[1], state[2]).length()
		var arrival: float = s.time + distance / Units.C
		# Steps here last weeks (a sixteenth of a year or more); the particle
		# is checked between them.
		_advance(kernel, s, arrival - 0.15)
		assert_eq(s.p_mode[far], Gravity.ParticleMode.ASLEEP, "%s: still asleep two months before the news arrives" % kernel_name)
		_advance(kernel, s, arrival + 0.3)
		assert_eq(s.p_mode[far], Gravity.ParticleMode.AWAKE, "%s: awake once it has" % kernel_name)


func test_a_distant_companion_star_leaves_the_belt_asleep() -> void:
	for kernel_name: String in _kernels():
		var kernel: Object = _kernels()[kernel_name]
		var s: NBodyState = NBodyState.new()
		s.add_body(0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 1.0, 0.00465, Gravity.Mode.FREE, -1)
		s.add_body(80.0, 0.0, 0.0, 0.0, sqrt(Units.G * 1.6 / 80.0), 0.0, 0.6, 0.003, Gravity.Mode.FREE, -1)
		s.add_body(-5.2, 0.0, 0.0, 0.0, -sqrt(Units.G / 5.2), 0.0, 9.5e-4, 0.000477, Gravity.Mode.FREE, -1)
		for k: int in 200:
			var a: float = 2.1 + 0.006 * k
			var state: PackedFloat64Array = Kepler.state_from_elements(a, 0.1, 0.05, 0.4 * k, 0.9 * k, 0.37 * k, Kepler.mean_motion(a, 1.0))
			s.add_sleeping_particle(
				0, Kepler.elements_from_state(state[0], state[1], state[2], state[3], state[4], state[5], Units.G, 0.0), 1e-9, 0
			)
		var woken: int = 0
		for month: int in 12:
			woken += int(_advance(kernel, s, (month + 1) / 12.0)["woken"])
		assert_eq(woken, 0, "%s: no belt particle woken by a star 80 AU away or by Jupiter's usual pull" % kernel_name)


func test_an_awake_particle_falls_asleep_when_nothing_is_near() -> void:
	for kernel_name: String in _kernels():
		var kernel: Object = _kernels()[kernel_name]
		var s: NBodyState = NBodyState.new()
		s.add_body(0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 1.0, 0.00465, Gravity.Mode.FREE, -1)
		s.add_body(-5.2, 0.0, 0.0, 0.0, -sqrt(Units.G / 5.2), 0.0, 9.5e-4, 0.000477, Gravity.Mode.FREE, -1)
		var p: int = s.add_particle(2.7, 0.0, 0.0, 0.0, sqrt(Units.G / 2.7), 0.0, 1e-9, 0)
		var slept: int = 0
		for month: int in 12:
			slept += int(_advance(kernel, s, (month + 1) / 12.0)["slept"])
		assert_eq(s.p_mode[p], Gravity.ParticleMode.ASLEEP, "%s: asleep again on its conic" % kernel_name)
		assert_eq(slept, 1, "%s: fell asleep once" % kernel_name)
		assert_eq(s.p_primary[p], 0, "%s: circling the star" % kernel_name)


func test_a_particle_sleeps_around_a_planet_only_deep_in_its_hill_sphere() -> void:
	for kernel_name: String in _kernels():
		var kernel: Object = _kernels()[kernel_name]
		var s: NBodyState = NBodyState.new()
		s.add_body(0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 1.0, 0.00465, Gravity.Mode.FREE, -1)
		var jupiter_mass: float = 9.5e-4
		var v: float = sqrt(Units.G * (1.0 + jupiter_mass) / 5.2)
		s.add_body(5.2, 0.0, 0.0, 0.0, v, 0.0, jupiter_mass, 0.000477, Gravity.Mode.FREE, -1)
		# Hill radius about 0.355 AU: one moon deep inside it, one near its edge.
		var deep: float = 0.05
		var edge: float = 0.25
		var inner: int = s.add_particle(5.2 + deep, 0.0, 0.0, 0.0, v + sqrt(Units.G * jupiter_mass / deep), 0.0, 1e-9, 0)
		var outer: int = s.add_particle(5.2 + edge, 0.0, 0.0, 0.0, v + sqrt(Units.G * jupiter_mass / edge), 0.0, 1e-9, 0)
		var slept: int = 0
		var woken: int = 0
		for month: int in 12:
			var result: Dictionary = _advance(kernel, s, (month + 1) / 12.0)
			slept += int(result["slept"])
			woken += int(result["woken"])
		assert_eq(s.p_mode[inner], Gravity.ParticleMode.ASLEEP, "%s: the close moon sleeps" % kernel_name)
		assert_eq(s.p_primary[inner], 1, "%s: around Jupiter" % kernel_name)
		assert_eq(s.p_mode[outer], Gravity.ParticleMode.AWAKE, "%s: the moon near the Hill edge stays integrated" % kernel_name)
		assert_eq(slept, 1, "%s: only the close moon ever fell asleep (the Sun's tide matters near the edge)" % kernel_name)
		assert_eq(woken, 0, "%s: and nothing had to be woken again" % kernel_name)


func test_the_same_state_has_the_same_future_however_the_frames_fall() -> void:
	for kernel_name: String in _kernels():
		var kernel: Object = _kernels()[kernel_name]
		var s: NBodyState = _sun_and_earth()
		var moon_v: float = sqrt(Units.G * EARTH_MASS / 0.00257)
		s.add_body(1.00257, 0.0, 0.0, 0.0, s.vel[4] + moon_v, 0.0, EARTH_MASS / 81.3, 1.16e-5, Gravity.Mode.FREE, -1)
		s.add_body(-5.2, 0.0, 0.1, 0.0, -sqrt(Units.G / 5.2), 0.0, 9.5e-4, 0.000477, Gravity.Mode.FREE, -1)
		for k: int in 40:
			var state: PackedFloat64Array = Kepler.state_from_elements(
				2.2 + 0.03 * k, 0.1, 0.05, 0.3 * k, 0.7 * k, 0.11 * k, Kepler.mean_motion(2.2 + 0.03 * k, 1.0)
			)
			if k % 2 == 0:
				s.add_particle(state[0], state[1], state[2], state[3], state[4], state[5], 1e-9, 0)
			else:
				s.add_sleeping_particle(
					0, Kepler.elements_from_state(state[0], state[1], state[2], state[3], state[4], state[5], Units.G, 0.0), 1e-9, 0
				)
		var other: NBodyState = s.copy()
		_advance(kernel, s, 0.37)
		var t: float = 0.0
		var frame: int = 0
		while t < 0.37:
			t = minf(0.37, t + 0.001 + 0.004 * (frame % 7))
			_advance(kernel, other, t)
			frame += 1
		assert_eq(other.time, s.time, "%s: same committed time" % kernel_name)
		for field: StringName in [&"pos", &"vel", &"acc", &"p_pos", &"p_vel", &"p_mode", &"p_elem"]:
			assert_true(s.get(field) == other.get(field), "%s: %s identical" % [kernel_name, field])


func test_a_tiny_moon_on_rails_does_not_shorten_its_planet_s_steps() -> void:
	for kernel_name: String in _kernels():
		var kernel: Object = _kernels()[kernel_name]
		var s: NBodyState = _sun_and_earth()
		# A Phobos-like moon (mass 2e-8 of its planet) on rails 0.0001 AU out.
		var moon_v: float = sqrt(Units.G * EARTH_MASS / 1e-4)
		var moon: int = s.add_body(1.0001, 0.0, 0.0, 0.0, s.vel[4] + moon_v, 0.0, EARTH_MASS * 2e-8, 1e-8, Gravity.Mode.FREE, -1)
		s.set_rails_from_state(moon, 1)
		# Fast orbits (under about four days) may ride rails, as when time runs fast.
		s.rails_tau = 0.01
		_advance(kernel, s, 0.01)
		assert_eq(s.mode[moon], Gravity.Mode.RAILS, "%s: the moon rides rails" % kernel_name)
		var step_days: float = Gravity.step_size(s.level) * Units.YEAR_DAYS
		assert_true(step_days > 0.5, "%s: steps set by the Earth's year, not the moon's 6-hour orbit (%s days)" % [kernel_name, step_days])


## The Sun, and an Earth with a Moon-like moon (1/81 of its mass) on rails
## 0.00257 AU out; their shared centre on a circle 1 AU from the Sun.
static func _earth_with_a_heavy_moon_on_rails() -> NBodyState:
	var moon_mass: float = EARTH_MASS / 81.3
	var pair: float = EARTH_MASS + moon_mass
	var v_pair: float = sqrt(Units.G * (1.0 + pair))
	var v_moon: float = sqrt(Units.G * pair / 0.00257)
	var s: NBodyState = NBodyState.new()
	s.add_body(0.0, 0.0, 0.0, 0.0, -v_pair * pair, 0.0, 1.0, Units.au_from_km(695700.0), Gravity.Mode.FREE, -1)
	var earth_share: float = moon_mass / pair
	s.add_body(1.0 - 0.00257 * earth_share, 0.0, 0.0, 0.0, v_pair - v_moon * earth_share, 0.0, EARTH_MASS, Units.au_from_km(6371.0), Gravity.Mode.FREE, -1)
	var moon_share: float = EARTH_MASS / pair
	var moon: int = s.add_body(1.0 + 0.00257 * moon_share, 0.0, 0.0, 0.0, v_pair + v_moon * moon_share, 0.0, moon_mass, 1.16e-5, Gravity.Mode.FREE, -1)
	s.set_rails_from_state(moon, 1)
	# The month (a dynamical time of 4.4 days) may ride rails, as when time runs fast.
	s.rails_tau = 0.03
	return s


## A heavy moon on rails and its planet move as a pair: their shared centre
## follows the planet's orbit, the planet circles that centre, and the
## planet steps at the pace of its year, not of the moon's month.
func test_a_heavy_moon_on_rails_and_its_planet_move_as_a_pair() -> void:
	for kernel_name: String in _kernels():
		var kernel: Object = _kernels()[kernel_name]
		var s: NBodyState = _earth_with_a_heavy_moon_on_rails()
		var other: NBodyState = s.copy()
		_advance(kernel, s, 1.0)
		assert_eq(s.mode[2], Gravity.Mode.RAILS, "%s: the moon rides rails" % kernel_name)
		var step_days: float = Gravity.step_size(s.level) * Units.YEAR_DAYS
		assert_true(step_days > 0.5, "%s: steps set by the year, not the month (%s days)" % [kernel_name, step_days])
		var pair: float = s.mass[1] + s.mass[2]
		var centre: Vector3 = Vector3(
			s.pos[3] * s.mass[1] + s.pos[6] * s.mass[2], s.pos[4] * s.mass[1] + s.pos[7] * s.mass[2], s.pos[5] * s.mass[1] + s.pos[8] * s.mass[2]
		) / pair
		var sun: Vector3 = Vector3(s.pos[0], s.pos[1], s.pos[2])
		assert_almost_eq((centre - sun).length(), 1.0, 1e-5, "%s: the pair's centre stays on its 1 AU circle" % kernel_name)
		assert_almost_eq(_distance(s, 1, 2), 0.00257, 1e-7, "%s: the moon stays 0.00257 AU from the planet" % kernel_name)
		var momentum: Vector3 = Vector3.ZERO
		for i: int in 3:
			momentum += Vector3(s.vel[i * 3], s.vel[i * 3 + 1], s.vel[i * 3 + 2]) * s.mass[i]
		assert_true(momentum.length() < 1e-12, "%s: momentum kept (%s)" % [kernel_name, momentum.length()])
		# However the frames fall, the same future.
		var t: float = 0.0
		var frame: int = 0
		while t < 1.0:
			t = minf(1.0, t + 0.003 + 0.011 * (frame % 5))
			_advance(kernel, other, t)
			frame += 1
		for field: StringName in [&"pos", &"vel", &"acc"]:
			assert_true(s.get(field) == other.get(field), "%s: %s identical however the frames fall" % [kernel_name, field])


## A Saturn with Mimas-like moons (about a day round) on rails, stepping
## weeks at a time: between two steps a moon goes round dozens of times and
## a half, and the straight line between where it was and where it is
## crosses the planet. A moon on rails never meets its planet.
func test_a_planet_never_meets_its_own_moon_on_rails() -> void:
	for kernel_name: String in _kernels():
		var kernel: Object = _kernels()[kernel_name]
		var s: NBodyState = NBodyState.new()
		var planet_mass: float = 2.858e-4
		var v: float = sqrt(Units.G * (1.0 + planet_mass) / 9.5)
		s.add_body(0.0, 0.0, 0.0, 0.0, -v * planet_mass, 0.0, 1.0, Units.au_from_km(695700.0), Gravity.Mode.FREE, -1)
		s.add_body(9.5, 0.0, 0.0, 0.0, v, 0.0, planet_mass, Units.au_from_km(58232.0), Gravity.Mode.FREE, -1)
		# Steps of 1/16 year (set by Saturn's orbit); five moons go round a
		# whole number of times and a half in each.
		var step: float = 0.0625
		for k: int in 5:
			var period: float = step / (20.5 + k)
			var r: float = pow(Units.G * planet_mass * pow(period / TAU, 2.0), 1.0 / 3.0)
			var moon: int = s.add_body(
				9.5 + r, 0.0, 0.0, 0.0, v + sqrt(Units.G * planet_mass / r), 0.0, 2e-11, Units.au_from_km(198.0), Gravity.Mode.FREE, -1
			)
			s.set_rails_from_state(moon, 1)
		s.rails_tau = 1.0
		var collisions: int = 0
		while s.time < 5.0:
			var result: Dictionary = _advance(kernel, s, 5.0)
			collisions += (result["collisions"] as PackedInt32Array).size()
		assert_eq(Gravity.step_size(s.level), step, "%s: steps of 1/16 year" % kernel_name)
		assert_eq(collisions, 0, "%s: no collision with its own moons" % kernel_name)
		for moon: int in range(2, 7):
			assert_eq(s.mode[moon], Gravity.Mode.RAILS, "%s: moon %d still rides rails" % [kernel_name, moon])


## A moon whose orbit dips inside its planet (or inside its Roche limit)
## does not ride rails, so its fall is still found.
func test_a_moon_on_a_plunging_orbit_does_not_ride_rails() -> void:
	for kernel_name: String in _kernels():
		var kernel: Object = _kernels()[kernel_name]
		var s: NBodyState = _sun_and_earth()
		# Apoapsis 0.0005 AU out; periapsis 0.00003 AU (4,500 km), inside the Earth.
		var apo: float = 0.0005
		var peri: float = 0.00003
		var a: float = 0.5 * (apo + peri)
		var speed: float = sqrt(Units.G * EARTH_MASS * (2.0 / apo - 1.0 / a))
		var moon: int = s.add_body(1.0 + apo, 0.0, 0.0, 0.0, s.vel[4] + speed, 0.0, EARTH_MASS * 1e-6, 1e-7, Gravity.Mode.FREE, -1)
		s.rails_tau = 1.0
		var result: Dictionary = _advance(kernel, s, 0.05)
		assert_ne(s.mode[moon], Gravity.Mode.RAILS, "%s: it stays integrated" % kernel_name)
		assert_false((result["collisions"] as PackedInt32Array).is_empty(), "%s: and strikes the Earth" % kernel_name)


## Deep time (a million years per second and more, for stars to age):
## everything with an orbit shorter than the speed allows rides rails,
## awake particles fall asleep on their orbits, a pair of stars circles its
## shared centre, and the kernel crosses a million years in a few hundred
## steps.
func test_deep_time_crosses_a_million_years_in_few_steps() -> void:
	for kernel_name: String in _kernels():
		var kernel: Object = _kernels()[kernel_name]
		var s: NBodyState = _sun_and_earth()
		var jupiter_v: float = sqrt(Units.G / 5.2)
		s.add_body(-5.2, 0.0, 0.0, 0.0, -jupiter_v, 0.0, 9.5e-4, 0.000477, Gravity.Mode.FREE, -1)
		# A red dwarf companion 0.5 AU from the Sun (a 4-month orbit).
		var dwarf_v: float = sqrt(Units.G * 1.2 / 0.5)
		var dwarf: int = s.add_body(0.0, 0.5, 0.0, -dwarf_v, 0.0, 0.0, 0.2, 0.0007, Gravity.Mode.FREE, -1)
		for k: int in 30:
			var state: PackedFloat64Array = Kepler.state_from_elements(
				2.2 + 0.03 * k, 0.1, 0.05, 0.3 * k, 0.7 * k, 0.11 * k, Kepler.mean_motion(2.2 + 0.03 * k, 1.0)
			)
			s.add_sleeping_particle(
				0, Kepler.elements_from_state(state[0], state[1], state[2], state[3], state[4], state[5], Units.G, 0.0), 1e-9, 0
			)
		# An awake comet near Jupiter.
		var comet: int = s.add_particle(-5.1, 0.0, 0.0, 0.0, -jupiter_v - 0.5, 0.0, 1e-9, 0)
		# What a million years per second sets.
		s.rails_tau = 11111.0
		var steps: int = 0
		for attempt: int in 20:
			var result: Dictionary = kernel.call(&"advance", s, 1e6, 5000, NO_LIMIT)
			steps += int(result["steps"])
			if int(result["status"]) != Gravity.Status.EVENTS:
				break
		assert_true(s.time > 1e6 - Gravity.step_size(s.level), "%s: a million years crossed (%s)" % [kernel_name, s.time])
		assert_true(steps < 300, "%s: in few steps (%d)" % [kernel_name, steps])
		assert_eq(s.mode[dwarf], Gravity.Mode.RAILS, "%s: the companion star rides rails around the Sun" % kernel_name)
		assert_ne(s.p_mode[comet], Gravity.ParticleMode.AWAKE, "%s: the comet sleeps on its orbit" % kernel_name)
		# Back to a normal speed, asleep particles are checked as often as ever.
		s.rails_tau = 0.0
		_advance(kernel, s, s.time + 0.01)
		for p: int in s.p_mode.size():
			if s.p_mode[p] == Gravity.ParticleMode.ASLEEP:
				assert_true(s.p_next[p] <= s.time + 0.25, "%s: particle %d checked within a quarter year" % [kernel_name, p])
				break


func test_kernels_agree_on_a_moon_on_rails() -> void:
	var kernels: Dictionary[String, Object] = _kernels()
	if not kernels.has("native"):
		return
	var a: NBodyState = _earth_with_a_heavy_moon_on_rails()
	var b: NBodyState = a.copy()
	_advance(kernels["script"], a, 2.0)
	_advance(kernels["native"], b, 2.0)
	assert_eq(a.time, b.time, "same steps")
	for k: int in a.pos.size():
		assert_eq(a.pos[k], b.pos[k], "body coordinate %d" % k)
		assert_eq(a.vel[k], b.vel[k], "body velocity %d" % k)


func test_bodies_on_a_collision_course_are_reported() -> void:
	for kernel_name: String in _kernels():
		var kernel: Object = _kernels()[kernel_name]
		var s: NBodyState = NBodyState.new()
		s.add_body(0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 1.0, 0.00465, Gravity.Mode.FREE, -1)
		s.add_body(3.0, -0.5, 0.0, 0.0, 6.0, 0.0, 1e-4, 0.0003, Gravity.Mode.FREE, -1)
		s.add_body(3.0, 0.5, 0.0, 0.0, -6.0, 0.0, 1e-4, 0.0003, Gravity.Mode.FREE, -1)
		var result: Dictionary = _advance(kernel, s, 1.0)
		assert_eq(int(result["status"]), Gravity.Status.EVENTS, "%s: stopped at the collision" % kernel_name)
		var pair: PackedInt32Array = result["collisions"]
		assert_eq(pair.size(), 2, "%s: one pair" % kernel_name)
		if pair.size() == 2:
			assert_eq([mini(pair[0], pair[1]), maxi(pair[0], pair[1])], [1, 2], "%s: the two planets" % kernel_name)
		assert_true(s.time < 0.2, "%s: soon after they meet (%s)" % [kernel_name, s.time])


func test_a_close_pass_inside_the_roche_limit_is_reported() -> void:
	for kernel_name: String in _kernels():
		var kernel: Object = _kernels()[kernel_name]
		var s: NBodyState = _sun_and_earth()
		# A Moon-like moon passing the Earth 9,000 km out, inside its
		# 9,500 km Roche limit but well clear of the surface.
		var moon_mass: float = 0.0123 * s.mass[1]
		var gap: float = Units.au_from_km(9000.0)
		var speed: float = 10.0 * Units.YEAR_SECONDS / Units.AU_KM
		s.add_body(1.0 + gap, -0.003, 0.0, 0.0, s.vel[4] + speed, 0.0, moon_mass, Units.au_from_km(1737.0), Gravity.Mode.FREE, -1)
		var result: Dictionary = {}
		for k: int in 40:
			result = _advance(kernel, s, 0.0005 * (k + 1))
			if int(result["status"]) == Gravity.Status.EVENTS:
				break
		var pair: PackedInt32Array = result.get("collisions", PackedInt32Array())
		assert_eq(pair.size(), 2, "%s: the close pass is reported" % kernel_name)
		var gaps: PackedFloat64Array = result.get("collision_gaps", PackedFloat64Array())
		assert_eq(gaps.size(), 1, "%s: with how close they came" % kernel_name)
		if gaps.size() == 1:
			assert_true(Units.km_from_au(gaps[0]) > 8000.0 and Units.km_from_au(gaps[0]) < 9500.0, "%s: about 9,000 km (%s)" % [kernel_name, Units.km_from_au(gaps[0])])


func test_a_particle_striking_a_planet_is_an_impact() -> void:
	for kernel_name: String in _kernels():
		var kernel: Object = _kernels()[kernel_name]
		var s: NBodyState = _sun_and_earth()
		# Falling straight at the Earth from 0.01 AU at 20 km/s.
		var speed: float = 20.0 * Units.YEAR_SECONDS / Units.AU_KM
		s.add_particle(1.0, -0.01, 0.0, 0.0, s.vel[4] + speed, 0.0, 1e-9, 0)
		var result: Dictionary = {}
		for k: int in 20:
			result = _advance(kernel, s, 0.001 * (k + 1))
			if int(result["status"]) == Gravity.Status.EVENTS:
				break
		var impacts: PackedInt32Array = result.get("impacts", PackedInt32Array())
		assert_eq(impacts.size(), 2, "%s: one impact" % kernel_name)
		if impacts.size() == 2:
			assert_eq(impacts[1], 1, "%s: on the Earth" % kernel_name)
			var data: PackedFloat64Array = result["impact_data"]
			assert_true(data[1] * Units.AU_KM / Units.YEAR_SECONDS > 19.0, "%s: at about 20 km/s or more" % kernel_name)
		assert_eq(s.p_mode[0], Gravity.ParticleMode.GONE, "%s: the particle is gone" % kernel_name)


func test_kernels_agree() -> void:
	var kernels: Dictionary[String, Object] = _kernels()
	if not kernels.has("native"):
		return
	var a: NBodyState = _sun_and_earth()
	a.add_body(-5.2, 0.0, 0.1, 0.0, -sqrt(Units.G / 5.2), 0.0, 9.5e-4, 0.000477, Gravity.Mode.FREE, -1)
	a.add_particle(2.0, 0.0, 0.0, 0.0, sqrt(Units.G / 2.0), 0.3, 1e-9, 0)
	var b: NBodyState = a.copy()
	_advance(kernels["script"], a, 3.0)
	_advance(kernels["native"], b, 3.0)
	assert_eq(a.time, b.time, "same steps")
	for k: int in a.pos.size():
		assert_almost_eq(a.pos[k], b.pos[k], 1e-12, "body coordinate %d" % k)
	for k: int in a.p_pos.size():
		assert_almost_eq(a.p_pos[k], b.p_pos[k], 1e-12, "particle coordinate %d" % k)


func test_the_benchmark_scene_has_what_the_brief_asks_for() -> void:
	var s: NBodyState = BenchmarkScenario.build()
	var stars: int = 0
	for i: int in s.body_count():
		if s.mass[i] > 0.05:
			stars += 1
	assert_eq(stars, BenchmarkScenario.STARS, "stars")
	assert_eq(s.body_count() - stars, BenchmarkScenario.PLANETS + BenchmarkScenario.MOONS, "planets and moons")
	assert_eq(s.particle_count(), BenchmarkScenario.PARTICLES, "particles")
	assert_eq(s.front_time.size(), BenchmarkScenario.FRONTS, "fronts")
	assert_almost_eq(BenchmarkScenario.frame_years() * Units.YEAR_SECONDS, 1e6 / 60.0, 1e-6, "x1,000,000 at 60 frames per second")
