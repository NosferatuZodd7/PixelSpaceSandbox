extends TestCase
## Stellar evolution (simplified tracks by mass, data/stellar_tracks.json):
## lifetimes follow the order of mass, the Sun matches what is known of its
## past and future, and each mass ends as the remnant it should.

const SUN_RADIUS_AU: float = Units.SOLAR_RADIUS_KM / Units.AU_KM
const GYR: float = 1e9


func _sun(age_gyr: float) -> Dictionary:
	return StellarEvolution.at(1.0, age_gyr * GYR)


func test_stellar_lifetimes_follow_the_expected_order_by_mass() -> void:
	var masses: Array[float] = [0.1, 0.3, 0.5, 1.0, 2.0, 5.0, 10.0, 20.0, 40.0]
	for k: int in masses.size() - 1:
		assert_true(
			StellarEvolution.lifetime(masses[k]) > StellarEvolution.lifetime(masses[k + 1]),
			"a %s M☉ star outlives a %s M☉ one" % [masses[k], masses[k + 1]]
		)
	assert_almost_eq(StellarEvolution.lifetime(1.0) / GYR, 10.0, 0.5, "the Sun: about ten billion years on the main sequence")
	assert_true(StellarEvolution.lifetime(0.1) > 13.8 * GYR * 50.0, "red dwarfs live almost forever")
	assert_true(StellarEvolution.lifetime(40.0) < 0.01 * GYR, "a 40 M☉ star lives a few million years")


func test_the_sun_today() -> void:
	var now: Dictionary = _sun(4.57)
	assert_eq(now["phase"], &"main_sequence")
	assert_almost_eq(now["luminosity"], 1.0, 0.03, "its light")
	assert_almost_eq(now["radius"] / SUN_RADIUS_AU, 1.0, 0.03, "its size")
	assert_almost_eq(now["temperature"], 5772.0, 60.0, "its temperature")
	assert_almost_eq(now["mass"], 1.0, 1e-6, "its mass")
	var young: Dictionary = _sun(0.0)
	assert_almost_eq(young["luminosity"], 0.7, 0.03, "the faint young Sun shone at 70%")


func test_the_sun_swells_into_a_red_giant_then_ends_as_a_white_dwarf() -> void:
	var tip: Dictionary = _sun(12.17)
	assert_eq(tip["phase"], &"red_giant", "at 12.2 billion years, a red giant")
	assert_almost_eq(tip["luminosity"], 2350.0, 250.0, "2,350 times its light today (Sackmann et al. 1993)")
	assert_almost_eq(tip["radius"] / SUN_RADIUS_AU, 166.0, 15.0, "166 times its size: past Mercury and Venus")
	assert_almost_eq(tip["mass"], 0.725, 0.02, "having blown away a quarter of its mass")
	var end: Dictionary = _sun(13.0)
	assert_eq(end["phase"], &"white_dwarf", "it ends as a white dwarf")
	assert_true(end["mass"] > 0.5 and end["mass"] < 0.6, "of about half a solar mass (%s)" % end["mass"])
	assert_almost_eq(float(end["radius"]) * Units.AU_KM, 8700.0, 2000.0, "the size of the Earth")
	assert_true(end["luminosity"] < 0.01, "and faint")
	assert_true(_sun(20.0)["luminosity"] < end["luminosity"], "cooling as it ages")
	var red_giant_at: float = StellarEvolution.phase_start(1.0, &"red_giant")
	assert_true(red_giant_at > 10.0 * GYR and red_giant_at < 12.0 * GYR, "becoming a red giant after the main sequence")


func test_massive_stars_explode_and_leave_a_neutron_star_or_a_black_hole() -> void:
	for case: Array in [[15.0, &"neutron_star"], [30.0, &"black_hole"]]:
		var mass: float = case[0]
		var death: float = StellarEvolution.death_age(mass)
		assert_true(death < 0.03 * GYR, "a %s M☉ star dies within millions of years (%s)" % [mass, death])
		assert_eq(StellarEvolution.at(mass, death * 0.99)["phase"], &"red_supergiant", "%s M☉: a red supergiant before it dies" % mass)
		var after: Dictionary = StellarEvolution.at(mass, death * 1.01)
		assert_eq(after["phase"], case[1], "%s M☉: what is left" % mass)
		assert_true(StellarEvolution.explodes(mass), "%s M☉: as a supernova" % mass)
	assert_almost_eq(StellarEvolution.at(15.0, 1.0 * GYR)["mass"], 1.4, 0.05, "a neutron star of 1.4 M☉")
	assert_false(StellarEvolution.explodes(1.0), "the Sun does not explode")


func test_a_red_dwarf_is_still_young_when_the_universe_is_old() -> void:
	var dwarf: Dictionary = StellarEvolution.at(0.15, 13.8 * GYR)
	assert_eq(dwarf["phase"], &"main_sequence")
	assert_true(dwarf["luminosity"] < 0.01, "and dim")


## Light, size and mass change smoothly, but at the moments the tracks mark
## as sudden (the helium flash, the planetary nebula, the supernova): two
## moments a millionth of a lifetime apart differ by less than 1%.
func test_tracks_change_smoothly_but_at_their_sudden_moments() -> void:
	var random: RandomNumberGenerator = RandomNumberGenerator.new()
	random.seed = 7
	for mass: float in [0.8, 1.0, 2.0, 5.0, 15.0]:
		var life: float = StellarEvolution.death_age(mass)
		for k: int in 3000:
			var age: float = random.randf_range(0.0, 1.05) * life
			var now: Dictionary = StellarEvolution.at(mass, age)
			var next: Dictionary = StellarEvolution.at(mass, age + 1e-6 * life)
			if next["phase"] != now["phase"] and StellarEvolution.is_sudden(next["phase"]):
				continue
			for key: String in ["luminosity", "radius", "mass"]:
				var change: float = absf(float(next[key]) / float(now[key]) - 1.0)
				if change > 0.01:
					fail("%s M☉ at %s yr (%s): %s jumps by %s" % [mass, age, now["phase"], key, change])
					return
