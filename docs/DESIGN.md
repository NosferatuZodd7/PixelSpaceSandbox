# Design

The technical design of PixelSpaceSandbox: how the game is built and why.
The product brief, with the pillars, features and milestones, is in
[BRIEF.md](BRIEF.md); progress is in [STATUS.md](STATUS.md). This document
grows milestone by milestone.

## Pillars

1. Gravity, light and time that feel real.
2. Living worlds that react.
3. Cause and effect you can see and understand.
4. Runs well on weak PCs, and still feels polished and immersive.
5. Pixel-art charm in every screen.

When two options compete, the one that serves these better wins.

## Technology

| Decision | Why |
| --- | --- |
| Godot 4.7.2 (latest stable), typed GDScript | Free, light, exports to Windows and Linux; typed GDScript catches mistakes early and runs faster |
| Compatibility renderer (OpenGL 3.3), ANGLE fallback on Windows | Runs on Intel HD 4000-class GPUs; ANGLE (OpenGL over Direct3D) rescues machines with broken OpenGL drivers |
| No compute shaders; simulation on the CPU with `WorkerThreadPool` and `Packed*Array` | Compatibility has no compute; packed arrays are compact and fast to loop over |
| A C++ GDExtension only for the gravity/particle core, and only if the milestone 2 benchmark shows GDScript cannot meet the budget | Keeps the project simple until there is evidence |

### Typed code

`debug/gdscript/warnings/untyped_declaration` is set to **error**: every
variable, parameter, return value and loop variable has a type (or is
inferred with `:=`). The test `test_scripts_compile` loads every script, so a
missing type fails the test run even in code nothing uses yet.

## Pixel-perfect output

- Internal resolution **640×360**, stretch mode `viewport`, aspect `keep`,
  **integer** scaling: the game renders at 640×360 and is enlarged by a whole
  factor (2× in the default 1280×720 window, 3× at 1920×1080), with black
  bars when the screen is not an exact multiple.
- Nearest-neighbour texture filtering everywhere, and 2D transforms and
  vertices snapped to whole pixels, so sprites never jitter between pixels.
- The interface is drawn at the same 640×360 as the game. A UI scale setting
  comes with the settings screen (milestone 9).

### Fonts

Pixel fonts are only sharp at the size their design grid was drawn for:

| Font | Native size | Use |
| --- | --- | --- |
| Departure Mono | 11 px (line height 14, capitals 8 px, 7 px per letter) | Interface text and window headers |
| Press Start 2P | 8 px, or multiples (16, 24…) | The game's title, the big date counter |

Both import with antialiasing, hinting and subpixel positioning off.
Departure Mono replaced Micro 5 (capitals 5 px), which the owner found hard
to read; it was the clearest of the open pixel fonts tried (Pixelify Sans,
VT323, DotGothic16 and Jersey are not crisp at small sizes, Silkscreen is
smaller still) and leaves three rows above capitals for accents. Window
headers are capitals in Departure Mono, not in Press Start 2P, which
squeezes accented capitals (É, Õ) into small letters; Press Start 2P stays
for text without accents (the title and the dates). Tests check the
capitals are at least 8 px and that header accents sit above the letter.

### Interface layout

Everything fits the 640×360 frame in English and Portuguese, which
`test_layout` checks:

- The toolbar's tabs are compact buttons in one row (`TabButton`); tabs
  whose powers come in a later milestone are dimmed (`LockedTab`) and say
  when. Beside the power icons, one line gives the chosen power's name (in
  the accent colour) and how to use it; hints are kept short enough for
  that line, and each icon's tooltip repeats them. Right click or Esc puts
  a power away (said once, in the Cosmos hint).
- Inspect windows stay between the time controls and the timeline, and
  move to the other side of the screen when they would cover the body they
  describe; their rows scroll when they would not fit.
- Time buttons are boxed, 13 px square. The ruler's numbers sit on a small
  panel so they read over orbits and names.
- Panel and button borders contrast at least 3:1 with the panels (WCAG
  non-text contrast); text contrasts at least 4.5:1.

### Colours

All colours come from one palette, `data/palette.json` (55 colours plus
semantic aliases such as `ui_text`). Code asks for them by name with
`Palette.color(&"nebula_3")`. A test fails if any script under `src/` writes
a colour value directly, or names a colour the palette does not have.

Gradients and soft shapes are drawn with **ordered dithering** (4×4 Bayer
matrix) between neighbouring palette colours, never with blended in-between
colours. The exception is the sky backdrop: its nebulae are flat bands of
palette colour, because a regular grid of dots over the whole view broke up
what is in front of it (the owner's call). The other is light in effects
(stars' glows were already additive): glows and halos add up on screen, so
blended colours appear where light overlaps, and original effect sheets
keep their soft edges (see "Effects").

## Code layout and layers

```
src/core/   palette, input bindings, player settings, the App autoload
src/sim/    simulation: plain data + systems (bodies, orbits, clock, fronts)
src/view/   presentation: nodes that draw the simulation
src/ui/     screens, panels, theme
data/       content in data files (JSON or Godot resources)
```

Rules:

- **The simulation never depends on the presentation.** Code in `src/sim/`
  does not use nodes, scenes, the palette or the renderer, so it can be run
  and tested headless and stepped on worker threads.
- The presentation reads the simulation state and draws it; it changes the
  simulation only through explicit commands (god powers), which is also what
  undo and snapshots record.
- Content (presets, species, biomes, the tree of knowledge, god powers…)
  lives in `data/`, not in code. Parsers validate data and return a list of
  errors instead of crashing, so mods can be checked later.

## Determinism

The same seed and settings must give the same system, the same planet and
the same future. Rules from day one:

- Every random choice uses an explicitly seeded `RandomNumberGenerator`
  (seed derived from the system seed and the object's id), never the global
  `randi()`/`randf()`.
- Work split across threads is combined in a fixed order (floating-point
  sums depend on order).
- Saves store seeds, settings, the player's changes and the simulation
  state, not the generated details.

The sky backdrop already follows these rules (`SkyGenerator`, tested).

## Units and precision

- Astronomical units, solar masses and years; `G = 4π² AU³/(M☉·yr²)`;
  `c = 63,241.077 AU/yr` (`src/sim/units.gd`).
- Godot's `Vector2` is **32-bit**. GDScript `float` is 64-bit, so simulation
  positions and velocities are stored as 64-bit floats in
  `PackedFloat64Array`s, never in `Vector2`. Drawing converts them to
  camera-relative 32-bit positions (floating origin around the camera), so
  the view is exact from a star's surface to the edge of the system.

## The cosmic layer (milestone 1)

### State

A `StarSystem` holds its `CelestialBody`s (star, planet, dwarf planet, moon:
mass, radius, luminosity, albedo, rotation, pole, look, rings, orbit) and
two packed arrays: positions and velocities, three 64-bit numbers per body,
in the J2000 ecliptic frame centred on the star. Bodies are stored parents
first. The screen only reads this state.

### Motion "on rails"

In milestone 1 every body follows a fixed orbit (`OrbitModel`), so positions
are a pure function of time: exact at any speed and deterministic.

- **Planets, Pluto:** `KeplerOrbit` with JPL's "Approximate Positions of the
  Planets" elements and their drift per century (Table 1, fitted to
  1800–2050). Drifts are frozen beyond ±50 centuries so orbits stay valid
  for billions of years; the bodies keep moving.
- **Ceres, Eris:** classical elements from JPL's small-body database.
- **The Moon:** `LunarOrbit`, the Astronomical Almanac's low-precision lunar
  theory (about 0.3°), so its phase is real on any date.
- **Other moons:** real sizes, periods, eccentricities and inclinations,
  in their planet's equatorial plane (from the IAU pole), so Uranus's moons
  circle upright. Their place along the orbit is approximate (no ephemeris
  was reachable from the build environment); the inspect window says so.
- **Earth–Moon and Pluto–Charon:** the orbit is the pair's centre of mass;
  each body is placed around it by mass.

The game starts on the real current date. Tests check the result against
the sky: Mars, Jupiter and Saturn oppositions within 0.15°, the total lunar
eclipse of 2025-09-07 (Moon 179.6° from the Sun) and the total solar eclipse
of 2024-04-08 (0.4°).

Milestone 2 replaces rails with n-body gravity (next section) behind the
same `Simulation.advance()`; until the player changes something, the
untouched preset stays on these rails.

### Time

One `SimClock` in years since J2000.0. Its speeds come from
`data/time_speeds.json`: from ×0.01 through real time to a billion years per
second; + and − step, the number keys jump to presets, Space pauses, and the
buttons under the counter do the same. The game starts at one day per
second so planets visibly turn and move. Discs show their real rotation
until it would exceed one turn per real second; beyond that they turn at
that pace, the right way round, rather than flicker or freeze.

### Light and gravity fronts

`WaveFront` is in place (light or gravity, origin, emission time, speed c)
with the arrival rule — a body feels a change once the front's radius passes
its distance from the origin — and is tested: arrival after d/c within one
sub-step, and a front is dropped once it has passed every body. Milestone 2
creates fronts when the player changes the system:

- light: each body keeps the light of the latest front that reached it;
- gravity: in steady motion bodies pull towards where the others are now
  (never towards delayed positions); changes travel as fronts; a removed
  body leaves a gravity ghost on its last path until the news arrives.

### Drawing

- `SpaceCamera`: centre and pixels per AU, zoom towards the cursor with
  easing, from 0.5 to 2×10⁷ px/AU.
- Bodies are drawn larger than life (shrinking when zoomed out so they do
  not crowd, and growing up to twice when zoomed in, to show more of their
  surface); **T** shows true scale. A moon appears once it is clear of its
  planet's disc.
- `BodySprite`: one shader (`planet_disc.gdshader`) wraps a small surface map
  on a sphere, spins it, and lights it from the star with a dithered
  terminator. The sphere is seen as the camera sees it, from above the
  orbits, turning about the body's own pole (IAU directions in the presets):
  the Earth shows its north pole near the middle, leaning away from the Sun
  in December and towards it in June. (Until 2026-11 it was drawn as seen
  from the side, so a pole faced the Sun whenever the Sun was above or below
  a planet on screen: the owner's report.) Maps come from `data/body_looks.json` (styles and palette
  colours) until milestone 5 brings real planet maps. Stars get a dithered
  glow; rings are dithered ellipses in the planet's equator plane, the far
  half behind the disc.
- Orbits are dashed lines with fixed on-screen dashes; only the parts near
  the screen are cut into dashes. Past 2,500 px of radius an orbit is drawn as
  an exact arc around its body instead, so the line passes through it at any
  zoom.
- Names never cover bodies, each other, the counter or the toolbar.
- The habitable zone is drawn as its two green edges only (until milestone
  2 it also had a dithered fill, which hid what was inside it). Since milestone 2 a shader
  (`habitable_zone.gdshader`) draws it from the starlight of every star (up
  to 8) as seen from the middle of the screen: where a planet would get
  between 0.53 and 1.1 times the Earth's light. One star gives a ring; two
  bend it into one shape around the pair.
- Small bodies are single pixels by kind (rock grey asteroids, icy blue
  Kuiper belt, faint Oort cloud); comets are named and, within 5 AU of
  the star that lights them most, grow a tail pointing away from it,
  0.25 AU long at 1 AU and growing as 1/d² (up to 1 AU), dithered thinner
  towards its end.
- The star backdrop does not move when panning: real background stars are
  so far away that crossing a whole system does not shift them.

## The gravity simulation (milestone 2)

### State and kernels

`NBodyState` (`src/sim/nbody_state.gd`) holds the whole physical state in
packed 64-bit arrays: bodies (position, velocity, acceleration, mass,
radius, how they move, parent, Hill radius, rails orbit), the mass changes
still travelling, the fronts, and particles. A *kernel* moves it forward:
`GravityCoreScript` (GDScript, the reference) and `GravityCore` (C++
GDExtension in `native/`, the same algorithm line by line). Both give
bit-for-bit the same results (tested).

- **Bodies** are *free* (integrated: every other body pulls them), on
  *rails* (a fixed Kepler conic around a parent, exact and cheap), a
  *ghost* (removed, but still pulling the bodies its removal has not
  reached), or *gone*.
- **Particles** (asteroids, comets, debris) are pulled but pull nothing.
  Asleep they ride a conic around a parent; awake they are integrated.

### Steps that do not depend on frames

Velocity Verlet (kick–drift–kick, symplectic) with one global step of
2^k × 2^-40 years, about 1/250 of the shortest dynamical time among free
bodies and awake particles. The step shrinks at once when needed and grows
only after four calm steps. Awake particles step every 2^m global steps
(their own pace). Parents, Hill spheres and rails are reviewed every 64
steps; asleep particles are checked at times worked out from how soon
anything could come near them. Every decision comes from the state, never
from the frame clock, so the same state has the same future however the
frames fall (tested by splitting the same run into uneven frames). The
game draws between steps from a short extrapolation (`preview()`).

### Light and gravity at the speed of light

Each mass change is a *delta* on a body tied to a *front* (origin, time,
speed). A receiver feels the body's mass plus the deltas whose front has
reached it, so:

- a body placed far away is felt only once its front arrives (tested to the
  step);
- a removed body becomes a ghost that keeps pulling, along its last path,
  every body outside the front;
- a merger becomes two ghosts plus the merged body behind one front, so the
  far field does not jump (tested to 1 part in 10^4).

### Sleeping and waking particles

An asleep particle wakes when a body comes within its *wake zone*: three
Hill radii, but no farther than half that body's distance to its own
parent unless its Hill sphere itself reaches farther (a companion star's
three Hill radii would otherwise reach the main star and wake the whole
belt); for another star at the top of the system, where its tidal pull
reaches 1% of the particle's parent's pull. It also wakes when a mass
change that matters to it (more than 10^-6 of its parent's pull) reaches
it, when it nears its parent's surface, or, around a body that itself
circles another (a moon of a planet), when it is beyond half that body's
Hill sphere, where the outer star's tide is strong.

An awake particle falls asleep again, on the conic it is then on, when no
change is still travelling, its orbit is bound and stays clear of its
parent's surface, around a body that circles another its whole orbit stays
within 40% of that body's Hill sphere, and every other body is farther than
twice its wake zone (capped at three quarters of that body's distance to
the particle's parent, but never inside the wake zone itself).

### The game on the kernel

`Simulation` keeps the untouched preset on its real orbits (exact, as in
M1). The first change to the system calls `leave_pristine()`: every body
starts integrating from exactly where its orbit put it, with velocities
shifted so the system's centre of mass is at rest. Each frame asks the
kernel to reach the shown moment within a budget (4,000 steps, 6 ms); if
it cannot, the clock waits for it and the counter says how fast time
really goes ("the simulation only manages 20 days per second", smoothed
over the last tenths of a second). At high speeds moons whose orbits would need more than
about 60 steps per frame ride rails around their planet (Phobos at one
week per second; every moon but ours and the outermost at one year per
second), and come back to full integration when time slows down. A body
sets another's step only if it has at least a thousandth of its mass, so
a tiny moon on rails no longer forces its planet into minute-long steps.

A planet with moons on rails moves with them as one: the kernel integrates
their shared centre of mass (each member pulled by everything else,
weighted by its mass) and places the planet and its moons around it, the
planet keeping its offset in `NBodyState.offset`. The pair is then exactly
the two-body solution, momentum is kept, and the planet steps at the pace
of its own orbit, not its moon's month: before, one heavy fast moon (the
Moon, Charon, or a generated planet's big moon with a 17-hour month) held
every body in the system to steps of a few minutes. Measured on the cloud
machine with the game's budget: two random systems with 30 moons went from
0.51 and 0.25 to 1.0 simulated years per second at 1 year per second; at
100 years per second the Solar System went from 3.1 to 20.9 and one random
system from 0.64 to 98. A moon on rails is never checked for collisions
with its own planet (its conic keeps it clear, and with long steps the
straight line between two of its positions would cross the planet), so
rails are only given to orbits that stay clear of the parent's surface
and Roche limit; a plunging moon stays integrated and its fall is found.

**Deep time** (milestone 4: stars age over billions of years, and the
fastest speed is a billion years per second). The rails rule now applies
to stars too, so a companion star whose orbit is faster than the speed
allows circles its partner on rails (the pair's centre integrated as
above); steps may grow to 2^20 years (about a million) when nothing free
needs shorter ones; an awake particle whose orbit is faster than the speed
allows falls asleep on it, and an asleep one keeps its conic instead of
being checked or woken, being looked at again only every 8 rails
thresholds (a few hundredths of a second of play; when time slows down,
every check is brought back within the new interval). Measured on the
cloud machine, the Solar System: 10,000 years per second up to a billion
years per second all reached, with about 0.5 ms of simulation per frame
(before: about 170 years per second at any of these speeds); at 100 years
per second, 100 (was 20.9).

### Smart time

Light crosses the inner Solar System in minutes and the whole of it in
hours, while orbits take months to centuries. `Simulation.news_for(body)`
tells when each travelling front will reach a body (from its distance now;
inspect windows show it), `next_arrival()` which body hears next, and
`jump_to_next_arrival()` runs time to a second after it (checking again,
since bodies move while the news travels). Following the wave, the screen
steers the clock (`SimClock.steer`, any speed, released as soon as the
player picks one): the camera stays on the newest front's origin and zooms
out to keep it in view, time runs so it crosses half the view in 3 s
(`SmartTime.wave_speed`), at most so slowly that the next arrival at a star
or planet takes 1.5 s (`arrival_speed`), changing by at most ×8 per second
(`ease_towards`).

### Timeline

`Simulation.snapshot()` keeps everything needed to come back to a moment
exactly (the state, copies of the bodies, the travelling fronts, the world
laws, the time); `restore()` puts it back (views start afresh, the
would-be copy is dropped). `Timeline` takes one every 10 s of play while
time runs and one before every change the player makes (labelled with it),
keeps the newest 30, goes back to any of them (dropping the later ones)
and undoes the last change (Ctrl+Z: back to the snapshot taken before it).
Because steps never depend on frames, running again from a snapshot gives
the same future to the last bit.

### Overlays and tools

The Tools tab (entries in `data/powers.json` with tab "tools") switches
layers on and off and holds two tools. `SpaceView` draws the orbits, the
fronts and the habitable zone; `OverlayView`, after it in the scene, draws
the rest:

- gravity field and temperature: one shader (`field.gdshader`) adds up to
  16 sources over the screen — the heaviest bodies' M / d², one dithered
  band per tenfold change; or every star's L / d² as seen from the middle
  of the screen, as the temperature of a planet with albedo 0.3, in bands
  (below 150 K, 150–250, 250–320, 320–500, above 500);
- Hill spheres (dashed) and, around each body, the Roche limit for a
  typical moon of 3,000 kg/m³ (red);
- the Lagrange points of the selected body and what it circles
  (`Simulation.lagrange_points`: L1 and L2 at r·(μ/3)^(1/3), L3 opposite,
  L4 and L5 at 60°);
- ghost trajectories: with the overlay on, each change the player makes
  keeps a copy of the system as it was (`Simulation.alternative`, bodies
  only) that runs alongside; trails of the real and would-be positions are
  drawn, and a ring where the change's front reached each body.

The ruler measures between two points or bodies (AU, km, light-time); the
light pulse sends a light-only front from a body (`light_pulse`), labelled
with how long it has travelled.

### Changing the system: the Cosmos powers

Powers come from `data/powers.json` (`PowerCatalog` parses them and builds
the bodies of the "place" powers, numbered by name: "Star 1", "Planet 2").
`PowerTool`, after the view in the scene so it sees the mouse first, turns
clicks and drags into three simulation calls, each of which sends a front
from the body at the committed moment:

- `place_body`: a click puts the body on a circular orbit around what
  dominates the point (the smallest Hill sphere containing it, else the
  strongest pull), counting both masses, so two suns circle each other; a
  drag throws it instead, at the circular speed times the drag length over
  40 pixels, along the drag (as seen from the body the camera follows, if
  any). A flyby power (the rogue planet) gives it the speed that passes the
  point closest to its star and leaves at 20 km/s. The body starts where it
  is shown: the screen shows a moment up to a step after the kernel's last
  step, so it goes into the state moved back along its velocity.
- Aimed throws: a drag released on a body throws the new body (or the
  flung one) into it. `Simulation.intercept_velocity` predicts the flight
  with the kernel (the thrown body with its mass; other planets' moons left
  out, as they only make the steps tiny), corrects the aim from where it
  misses up to eight times (taking back a correction that misses by more),
  and arrives within a month at most. The prediction hits when the path,
  taken as straight lines between its samples, passes within half the
  target's radius plus the thrown body's of the target; the moment it first
  comes within both radii is when it hits. The simulation keeps that moment
  (`expect_impact`, kept in snapshots) and the view writes "Impact in 12
  days" in red under the thrown body's name (to its left at the right edge
  of the screen). It is forgotten once one of the two is gone, when either
  is flung again, or a quarter of the flight (at least a day) after the
  moment if they missed. In playtests the real impact came within half an
  hour of the moment shown. A click on a body drops the new body onto it,
  touching it on the side clicked, with its share of the speed they meet at
  (a black hole dropped on a planet barely moves). The camera following a
  body that is taken in or torn apart follows what is left.
- `fling`: the body keeps its index and gets the new velocity, from where
  it is at the last step (its ghost starts there too: a body would feel its
  own ghost hard at any distance); a ghost copy keeps the old path, mass and
  light, with any change of its own still on its way, until the news
  reaches each receiver.
- The first change also moves the system to a frame where its centre of
  mass is at rest; velocities given for that change (worked out in the old
  frame) lose the same drift.
- `remove_body`: the body becomes a ghost that loses all of its mass and
  light behind the front, including an arrival still spreading.

Placing and circling never wait for the light: the Hill spheres used to
choose what a point circles, and the orbits shown, use the masses every
body will have once all news has arrived. While aiming, the tool draws the
two-body conic the body would follow (`Kepler.conic_points`). Once the
system has changed, every body shows the osculating orbit it is on around
what it circles now (the kernel's parents), recomputed as it drifts.
Fronts are drawn as dashed rings, warm for light and violet for gravity,
only along the part that crosses the screen when huge, and labelled where
they are nearest the middle of the screen without covering anything. Every
dashed line is cut to the screen before it is cut into dashes, so an open
orbit reaching millions of pixels away costs no more than the screen.

A body lighter than a tenth of what it circles is a moon and hides inside
that body's disc while they overlap on screen; a heavier one (a second
Earth thrown at the Earth) always stays in sight. Rings follow a body
drawn larger than life, but reach at most four drawn radii out (or their
true size, if larger), so a ring torn around a black hole stays near it.

### Collisions

Swept tests (closest approach of straight-line motion over the step) find
body–body collisions and particle impacts even at high speed. A pair is
also reported when the lighter body passes inside its Roche limit of the
heavier one, r × (2 M / m)^(1/3) with the masses every body will have once
all news has arrived (the limit of a body held together by its own gravity
alone; real moons hold on a little closer by their strength, as Phobos
does). The kernel stops at the step where it finds one and reports the
pairs with how close they came (`collision_gaps`).

`Simulation` resolves them and runs on to the frame's moment:

- touching: `merge` — the heavier body (a black hole always) keeps its
  name and takes the other's mass and momentum at their centre of mass;
  volumes add up, a black hole's horizon grows with its mass, two stars
  make one brighter by L ∝ M^3.5. One front carries the news: until it
  arrives both pull on as ghosts on their old paths, so the far field does
  not jump.
- inside the Roche limit: the lighter body is torn into a ring around the
  heavier one, whose mass and momentum the material joins without making
  it bigger. A planet or moon leaves three bands laid out like Saturn's
  (`Simulation.RING_BANDS`: a faint inner band, a dense middle one, a gap
  like the Cassini division, then the outer band) in Saturn's dust, sand
  and desert colours, or ice and snow when it was light; a star leaves one
  band of glowing gas.

Each is reported in `Simulation.events` for notifications. A merger also
throws up 24 pieces of massless debris from just above the merged body's
surface, at 0.4 to 1.15 times its escape speed (most fall back, as impacts
that are not announced), and the view plays an effect there (see
"Effects") and shakes by a pixel for a moment.

### Effects

Effects are recipes in `data/effects.json`, drawn by `PixelEffects` (a
pure function: effect, size, age and seed give one frame) and put on
screen by `EffectLayer`, which follows a body or a point as the camera
moves. A recipe is a stack of layers, each alive for part of the effect's
time, with its own easing and colour ramp (hottest colour first, cooling as
it ages), stepped at 30 frames a second like hand-made pixel animation:
anticipation, impact, recovery. Layer kinds: discs, rings and tilted rings
(the dither_ring shader, fading by thinning out), glows, sparks, embers,
inward streaks, twinkles, lightning arcs, and sprites.

- **Light adds up.** A glow (`assets/shaders/glow.gdshader`, blend add) is
  brightest in the middle and gone at its radius; its falloff is stepped
  into six levels with ordered dithering between them, so it stays crisp
  pixels while reading as soft light. Pixel layers can shed a halo: light
  on the four pixels beside each pixel (half on the corners), also added.
  Where light piles up it burns towards white, the look of the VfxSmith
  originals the owner liked.
- **Originals, continued.** A sprite layer plays an original sheet from
  `assets/vfx/<name>/` (VfxSmith's free library, MIT, licence and notice
  kept beside each) from its first frame to its last over the layer's
  time, at its own pixel size (never scaled). `assets/shaders/ramp_map`
  recolours it by brightness along a palette ramp, keeping its shapes and
  soft edges. Our own layers then continue it: light that floods past it,
  sparks flung beyond it, a last shell, embers glowing long after.
- **Which effect.** A merger plays `merge`, `merge_star` when a star or a
  black hole is in it, `star_collision` when two are (the plasma explosion
  in starlight); a small body's impact `impact`; a body torn apart `torn`.
  The powers: placing `birth`, flinging `kick`, deleting `vanish`, or
  `vanish_star` for a star or a black hole (the implosion in the void's
  colours). `supernova` is ready for milestone 4.
- Sizes follow the drawn body (`size`: shares of its radius between a
  fewest and a most pixels); effects that play an original are sized to
  it. A frame costs at most 0.21 ms to work out (supernova, 850 pixels).
- `tools/effects_sheet.gd` draws every effect as a sheet of frames for
  review.

### Benchmark

The brief's low-profile target: 4 stars, 12 planets, 20 moons, 2,000
particles and 10 fronts still travelling, at ×1,000,000 (4.6 simulated
hours per frame), within 8 ms of simulation per frame. The scene is
`BenchmarkScenario` (seeded: a sun-like star with 8 planets and a belt, a
second star 80 AU away with 4 planets, a red-dwarf pair 600 AU out; 20
moons around five giants, the innermost on an Io-like 1.8-day orbit; 10% of
the particles awake; 10 mass changes travelling so every pull checks
them). `tools/benchmark.gd` times `advance()` + `preview()` per frame,
without drawing.

Measured on the cloud build machine (Intel Xeon @ 2.1 GHz, 4 cores; one
core used), Linux, 600 frames per run (10 s of play), simulation only (no
drawing):

| Kernel | Build | Runs | Mean | Median | 95th percentile | Worst frame |
| --- | --- | --- | --- | --- | --- | --- |
| GDScript | exported release | 3 | 69.3–74.2 ms | 66.1–69.6 ms | 82.2–101.0 ms | 274–285 ms |
| C++ (GDExtension) | exported release | 3 | 0.90–0.91 ms | 0.88–0.89 ms | 1.00–1.03 ms | 2.6–2.7 ms |
| GDScript | editor | 3 | 85.1–85.9 ms | 79.7–80.8 ms | 105–118 ms | 312–388 ms |
| C++ (GDExtension) | editor | 3 | 0.89–1.14 ms | 0.87–0.94 ms | 0.98–1.57 ms | 2.6–4.1 ms |

Both kernels take the same 34.6 steps per frame and end with the same 197
particles awake (none falls asleep while the ten changes are still
travelling); after 600 frames their positions are identical (difference 0). Total momentum drifts by 5×10^-8 of its size over 10 s of play, from the
ten mass changes in flight (felt by some bodies and not yet by others).
Peak memory of the whole Godot process is 121 MB with either kernel; the
scene's state is well under 1 MB.

The worst frame is the first one, which sets up parents, Hill spheres and
the first pulls. The minimum PC (dual-core, Intel HD 4000 era) has not
been measured; if its cores are 2–3 times slower than this one, the native
kernel would still take about 2–3 ms per frame, while the GDScript one
would need about 150–200 ms, 20 times over budget.

**Decision (approved by the owner, 2026-10-25):** the GDScript kernel
misses the 8 ms budget by about nine times on this machine, so, as the
brief foresaw, the gravity core runs in C++. The game uses the native
kernel whenever it is loaded (`Gravity.native_enabled`); the GDScript
kernel stays as the reference the tests compare it with, and as a fallback
if the library cannot be loaded.

Reproduce with `godot --headless --path . --script res://tools/benchmark.gd
-- --kernel=both`, or in an exported game with `-- --gravity-self-test
--gravity-self-test-frames=600`.

### The native kernel

`native/` holds the C++ source, built with godot-cpp (branch 4.5; an
extension built for 4.5 runs on later 4.x) into one optimised library per
platform: `native/bin/libpixelspace.linux.x86_64.so` and
`libpixelspace.windows.x86_64.dll`. Only the classes it needs are bound
(`native/build_profile.json`), so godot-cpp builds in a few minutes. CI
builds both before running the tests; locally:

```sh
cd native
scons platform=linux target=template_release godot_cpp=/path/to/godot-cpp
scons platform=windows target=template_release godot_cpp=/path/to/godot-cpp   # needs MinGW-w64
```

The Windows library is cross-compiled with MinGW-w64 and links its C++
runtime statically: it needs only `KERNEL32.dll` and `msvcrt.dll`.

Godot 4.7.2 crashes on exit after loading a GDExtension it only discovered
during that same run, which is what the first import of a fresh checkout
does (reproduced with an empty extension class and with godot-cpp master
too). `tools/run_tests.sh` and `.ps1` list the extensions in
`.godot/extension_list.cfg` before that first import, so Godot loads them
at startup as on every later run.

## Stars that live and die (milestone 4)

### Stellar evolution

`StellarEvolution` (`src/sim/stellar_evolution.gd`, data in
`data/stellar_tracks.json`) says where a star of a given starting mass is
in its life at a given age: its phase (main sequence, subgiant, red giant,
horizontal branch after the helium flash, asymptotic giant, white dwarf;
from 8 M☉, red supergiant, then a supernova leaving a neutron star or,
from 20 M☉, a black hole), light, radius, temperature and mass. The tracks
are the Sun's (Sackmann et al. 1993: 70% as bright when young, a red giant
of 2,350 L☉ and 166 R☉ at 12.2 billion years, 0.725 M☉ left), scaled for
other masses by the main-sequence mass–luminosity and mass–radius laws;
lifetimes go as 10 Gyr × M^-2.5; white dwarfs weigh about 0.109 M + 0.394
and cool as t^-1.4. Between two points light and radius change
geometrically and mass linearly; two points at the same moment are a sudden
change (the helium flash, a planetary nebula, a supernova).

### Stars ageing in the game

Each star knows its starting mass, when it was born and how its measured
light, size and mass compare with the model at its age
(`CelestialBody.evolution`, set by `StellarEvolution.fit`): the presets
give each star's age with a source, generated stars are partway through
their lives, and placed stars have an age in `data/powers.json`.
`Simulation` works out, from the moment a star's values are from (so the
answer never depends on when it is asked), when it will next have changed
by 5% in light or size, 1% in mass, or changed phase, and the kernel runs
exactly to that moment (`_run_to`), so ageing does not depend on how the
frames fall. Each change is news: light and mass changes leave in a front
at the speed of light (the habitable zone follows as it arrives), the size
changes at once, and a new phase is an event the screen announces. While
the system still runs on its original orbits the Sun only brightens (no
mass is lost on the main sequence); its first loss of mass hands the
system to gravity. What rides rails or sleeps on a conic around a star
losing mass widens its orbit with μ·a kept (adiabatic), the shared centre
staying where it was; a star that swells over a planet's orbit frees it
from rails so the two meet, and particles inside it are swallowed. The
world law "Stars age" (Tools → World laws) stops it.

Measured: the Solar System at a billion years per second goes from today
to the Sun's white dwarf (7.7 billion years later) in about 8 s of play:
the Sun brightens, becomes a subgiant, a red giant that swallows Mercury,
flashes, becomes an asymptotic giant and a white dwarf of 0.5 M☉; the
Earth drifts out to about 1.8 AU and Venus, drifting out as fast as the
Sun swells, survives (this model has no tidal pull to drag it in).

## New systems (milestone 3)

The title screen's New system opens `NewSystemDialog`: tabs with lists of
what is on offer (`data/new_system.json`), a few words about the one chosen,
and Start. A choice is a *spec* (`NewSystem`): `{"preset": id}` or
`{"scenario": id}`; only ids in the catalogue are accepted, as a spec may
come from a pasted code. The title screen builds the game screen with that
spec (`SpaceScreen.system_spec`) and changes to it.

- **Real presets** (`data/presets/<id>.json`, same format as the Solar
  System): values fetched from the NASA Exoplanet Archive and Wikipedia,
  each file citing its sources. All orbits lie in one plane, the main
  orbit's (catalogues give inclinations to the sky, not to each other);
  where a planet's place along its orbit is unknown, planets are spread at
  the golden angle. Two stars: the first has the second as
  `barycenter_partner`, so the pair's centre of mass stays at the origin; a
  body whose orbit says `around_pair` (Kepler-16 b, Proxima) circles that
  centre. `view_au` sets how far the view reaches at the start.
- **What if?** scenarios: a preset plus changes made at the start through
  the simulation, so each spreads at the speed of light like the player's:
  `place` (a body made by a place power, on a circular orbit or heading for
  a point at a speed), `remove`, and `become` (`Simulation.transform_body`:
  mass, size, light, kind and look change in place; the view redraws a body
  whose object was replaced). A scenario may set the starting time speed
  and view. Its changes are not timeline marks: they are where it starts.
- **Random** (`SystemGenerator`): a seed and the player's requirements
  (stars, planets, moons, comets, asteroid belt, Kuiper belt, Oort cloud, a
  planet in the habitable zone; anything unset at random) give preset data
  that `PresetLoader` reads, so the same seed and settings always give the
  same system. Star masses by class with real shares (seven in ten are red
  dwarfs), radius, light and temperature from the main-sequence relations;
  a second star either close (planets circle both) or far (planets stay
  within a fifth of its distance), a third star far from the pair (ten
  times as far at least), a fourth paired with the third. Planets grow
  outwards from an anchor (the habitable zone's middle when asked) at
  period ratios 1.35–2.2 and at least ten mutual Hill radii; rocky inside
  the snow line (2.7 √L AU), giants or ice giants outside, at most 0.3% of
  their star's mass; some giants get Saturn-like rings. Moons sit between
  three planet radii and a third of the Hill sphere. Whatever cannot be
  made is said (`NEW_WARN_*`), never left out silently.
- **Limits** (`data/new_system.json`): 4 stars, 12 planets, 30 moons, 10
  comets, 64 bodies, 4,000 small bodies. The generator holds requests to
  them, and a place power refuses to add a body past the limit, saying
  so. The load meter shows 0.7 (bodies / 64)² + 0.3 (small bodies /
  4,000): the work of the bodies grows as their square.
- **System codes** (`SystemCode`): the simulation keeps a change log of
  the player's changes (place, remove, fling, become, light pulse, world
  laws), each with the moment shown and the kernel's rails setting then;
  going back in time drops what came after. The pause menu's Copy code puts
  `PSS1-` and base64 of [size, checksum, deflated JSON of the spec, the
  starting moment and the log] on the clipboard. The dialog's Code tab reads
  a pasted code at once (what system, how many changes) and starts it: the
  system is built from the spec and each change is made again at its
  moment. The integration does not depend on how the frames fell, so the
  result is the same to the last digit (tested), as long as the time speed
  between two changes was the one at the second (the rails setting is
  recorded per change). A pasted code is checked before anything is
  unpacked (the engine's base64 and inflate print errors on garbage), and
  every change before it is made.

## Updates

As in OrbisLink: CI publishes every push to `beta` as a test build
(pre-release `vX.Y.Z-dev.N`, with N the run number, X.Y.Z from
`project.godot`, written into the exported game) and a pushed `vX.Y.Z` tag
as a final release, each with `PixelSpaceSandbox-<version>-windows.zip`,
`-linux.zip` and their `.sha256`. In the game:

- `GameVersion` compares versions as semver (a test build comes before the
  version it leads to; build numbers compare as numbers).
- `UpdateChecker` reads GitHub's release list (no credentials; the
  repository is the `pixel_space_sandbox/updates/repository` setting),
  keeps the releases with this system's zip, and picks the newest one newer
  than the running game on the player's channel (test builds, final only,
  off).
- `Updater` (a node on the title screen, only in an exported game) looks
  when the title screen opens; on request it downloads the zip next to the
  game, checks its SHA-256 against the published one (no checksum, no
  install), and hands it to `UpdateInstaller`, then starts the new version.
  It reads up to 1 MiB a frame (the engine's 64 KiB default capped a
  download at about 4 MB/s), and a check asked for while it downloads or
  installs (a new channel chosen in Settings) waits.
- `UpdateInstaller` unpacks into `.update/` first (a broken download changes
  nothing), then moves each running file aside as `<name>.old` (Windows can
  rename a running program and its loaded library, not overwrite them) and
  the new one in. A busy file is tried again for up to 15 s: on Windows an
  antivirus holds a freshly written program while it scans it (the game's
  program, with everything packed in, is big). If a file still cannot be
  swapped, the ones already swapped go back, so the game is never half old
  and half new. It runs on a worker thread, so the window stays responsive.
  The next start deletes the `.old` files.
- `UpdateSelfTest` (`-- --update-self-test=<zip>`) installs a zip over the
  running game; the Windows CI job uses it with the release zip players
  download, on a copy of the build, with the antivirus scanning (hosted
  runners turn it off), and then starts the result.

## Testing

- `tools/run_tests.sh` (or `tools/run_tests.ps1` on Windows) imports the
  project, runs every test headless, runs the game for 300 frames, and fails
  if a test fails **or Godot prints any error or warning**.
- Tests live in `tests/unit/` and `tests/smoke/`, named `test_*.gd`, and
  extend `TestCase` (`tests/framework/base_test_case.gd`). A small runner of
  our own (`tests/run_tests.gd`) replaces a third-party test framework: it is
  about 100 lines and has no dependencies.
- `tools/screenshot.gd` renders a scene to a PNG for reviews and docs; for
  the game screen it can set the date, select, follow, zoom and open the menu.
- `tests/unit/test_architecture.gd` fails if anything under `src/sim/` uses
  nodes, the palette, input or the renderer.

## Performance budget

- Minimum PC: dual-core CPU, 4 GB RAM, Intel HD 4000-class GPU.
- 60 FPS at default settings on it; no frame may stall while a simulation
  step runs. Heavy work (the sky today; physics and planets later) runs on
  worker threads and is picked up when it is ready.
- Measured (editor build, 4-core cloud machine):
  - a 640×360 sky takes about 0.4 s on a worker thread;
  - the game screen costs 2–5 ms of CPU per frame at every zoom and speed
    (simulation and layout 0.4 ms; the rest is drawing);
  - opening the game screen takes about 0.2 s, mostly the 33 surface maps
    (a candidate for a worker thread later).

## Decisions log

| # | Decision | Date |
| --- | --- | --- |
| 1 | Godot 4.7.2 stable, Compatibility renderer, ANGLE fallback on Windows | 2026-10 |
| 2 | Micro 5 (11 px) for interface text, Press Start 2P (8 px multiples) for titles (replaced by 21) | 2026-10 |
| 3 | Own minimal headless test runner instead of a third-party framework | 2026-10 |
| 4 | Interface text in a CSV (`locale/ui.csv`), English and Portuguese (Portugal) | 2026-10 |
| 5 | Default key bindings in `data/input_bindings.json`; rebinding stores only overrides | 2026-10 |
| 6 | Simulation state in 64-bit packed arrays, not `Vector2` | 2026-10 |
| 7 | Settings through a menu, not on-screen key hints; saved in `user://settings.cfg`, applied at once, with safe defaults for missing or broken files | 2026-10 |
| 8 | Milestone 1 bodies move on rails (JPL elements and drifts, frozen beyond ±5,000 years); the game starts on the real date | 2026-10 |
| 9 | The Moon from the Astronomical Almanac's low-precision theory; other moons with real orbits but approximate positions along them | 2026-10 |
| 10 | Bodies drawn larger than life, shrinking when zoomed out; true scale on T | 2026-10 |
| 11 | Orbits as fixed-size dashes, cut only near the screen; exact arcs around the body past 2,500 px | 2026-10 |
| 12 | Gravity shown in g and masses as "× Earth": the pixel font has no superscripts | 2026-10 |
| 13 | Body appearance from data (`data/body_looks.json`) until real planet maps (milestone 5) | 2026-10 |
| 14 | One global velocity-Verlet step, a power of two of 2^-40 years chosen from the state alone, so results never depend on frame timing | 2026-10 |
| 15 | Mass changes travel as fronts; removed bodies stay as ghosts until the news has passed every receiver | 2026-10 |
| 16 | The gravity kernel exists in GDScript (reference) and C++ (GDExtension) with bit-identical results; the game runs on C++ (approved after the benchmark) | 2026-10 |
| 17 | A click places a body on a circular orbit, a drag throws it; previews and shown orbits are two-body conics around what the body circles | 2026-10 |
| 18 | The habitable zone is drawn from the summed light of every star, not as one ring per star | 2026-10 |
| 19 | Collisions merge bodies; a pass inside the Roche limit (rigid-body factor 2) tears the lighter body into a ring; both found by the kernels at every step | 2026-10 |
| 20 | The game updates itself from GitHub releases: every push to `beta` is a test build; channels test/final/off; SHA-256 checked; files swapped by renaming (owner's request, as in OrbisLink) | 2026-10 |
| 21 | Departure Mono (11 px) for interface text and window headers; Press Start 2P only for the title and the date (owner found Micro 5 hard to read) | 2026-10 |
| 22 | No dithering in the sky backdrop: nebulae in flat bands of colour; the habitable zone as its two edges, without a fill (owner's request) | 2026-10 |
| 23 | Builds only for code pushes to `main`/`beta`, tags and manual runs; documentation-only pushes and pull requests do not build (to save Actions minutes) | 2026-10 |
| 24 | A drag released on a body throws into it (aimed with the kernel's prediction, arriving within a month); a click on a body drops onto it; drags are seen from the followed body | 2026-10 |
| 25 | An aimed throw shows a countdown to its impact under the thrown body (owner's choice) | 2026-10 |
| 26 | Milestone 3: real presets from the NASA Exoplanet Archive and Wikipedia; scenarios as presets plus changes through the simulation; a seeded generator writing preset data; limits on bodies (64) also for the Cosmos powers; system codes as the spec plus the player's change log, made again at the same moments | 2026-11 |
| 27 | Effects: layered pixel recipes with light that adds up (stepped, dithered glows and halos); the big events play VfxSmith originals (MIT) recoloured along palette ramps and continued by our layers (owner's request after seeing the library) | 2026-11 |
| 28 | A planet and its moons on rails are integrated as their shared centre of mass (the owner approved "each body at its own pace"; measuring showed a heavy fast moon was what held every body to tiny steps); rails only for orbits clear of the parent | 2026-11 |
