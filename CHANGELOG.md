# Changelog

What changed in each release of **Firmament (edit of coderbot's Steadfast)**, a
shaderpack for **Minecraft: Java Edition** built for **Iris + Sodium**. This is the
short version; the long-form notes for each release are the `RELEASE_NOTES-*.md`
files, which are kept with the project rather than shipped inside the pack.

> Steadfast is free and open-source software developed by coderbot, and can be
> downloaded from https://modrinth.com/shader/steadfast-shaders (Modrinth),
> https://www.curseforge.com/minecraft/shaders/steadfast (CurseForge), or
> https://github.com/coderbot16/Steadfast (GitHub). Anyone can modify and
> distribute it under the terms of the GNU General Public License, version 3.

**Not an official Steadfast release, and not supported by coderbot.** Please
report problems in this project, not in Steadfast's.

---

## v1.0.10 - 2026-12-07

The clouds are rebuilt: the two noise styles are a real field with a lit underside
rather than a gradient, the phase function is normalised, and the whole page is laid
out around a style selector. Rain becomes a system of its own - falling drops that
lean with the wind, ground mist, a wet share on every surface the sky can reach, and
lightning that throws light. The sun and the moon are drawn by the pack and are
photographs, in the sky and in the water. Nine presets put three looks against three
quality tiers, and every look now writes every style option, so switching between them
leaves nothing behind. Two long-standing reflection defects are fixed: the exposure no
longer steps at sunrise, and a nebula in water is the nebula above it.

### Added

* **A weather system.** `RAIN_DROP_AMOUNT` and `RAIN_DROP_SIZE` and
  `RAIN_DROP_DEFLECTION` control falling drops that travel along their lean and take
  the sky's colour; `RAIN_MIST` and its churn, brightness and extinction dials put a
  haze on the ground that lives above sea level and clears with the weather;
  `RAIN_FOG_DENSITY` closes the middle distance and is a fixed density rather than a
  distance fade; `RAIN_SKY_DIM` darkens a rainy sky while keeping its hue. Wet surfaces
  get `PBR_RAIN_WETTING`, `PBR_RAIN_WET_REFLECTION` and `PBR_RAIN_WET_DARKENING`, and
  rain takes the highlights away instead of only adding shine.
* **Lightning.** A program of its own (`gbuffers_lightning`), a strike that lights what
  is around it, and `LIGHTNING_FLASH`, `LIGHTNING_BOLT_GLOW` and `LIGHTNING_BOLT_LIGHT`
  to shape it. A charged creeper's energy layer becomes light.
* **The sun and the moon are drawn by the pack.** `CELESTIAL_REAL` switches between the
  game's own square textures and photographed bodies generated from public-domain
  source images; `SUN_SIZE` and `MOON_SIZE` size them, `CELESTIAL_SUN_TINT` warms the
  sun, and the water reflects the same bodies at their own brightness
  (`WATER_BODY_BRIGHTNESS`, `WATER_BODY_SIZE`). `STAR_SIZE_BY_MAGNITUDE` gives the
  brighter stars a larger disc, which is what makes the star field read as depth.
* **Nine presets: three looks by three tiers.** Semi-natural, Fantasy and Retro, each
  in High, Medium and Low, so a look and a cost can be chosen independently. They are
  ordinary profiles, so the loader applies a whole group at once.
* **A nebula.** `NEBULA` and its coverage, warp, octaves, scale, brightness, daylight,
  drift and nine colour dials draw a warped fractal field with a mask, a body and a
  detail layer, drifting on the world clock rather than a frame counter.
* **`COLOR_DITHER` and `COLOR_DITHER_STRENGTH`**, dithering the final 8-bit write so a
  smooth gradient is noise rather than bands.
* **A reflection readout.** `REFLECTION_DEBUG` paints why a reflection ray missed.
* **Language files rewritten.** Both are one convention now - one `key = value` per
  line, no continuation backslashes, LF endings - because the previous mixed line
  endings made the loader read 832 keys as 1356 entries.

### Changed

* **The cloud page is rebuilt around a style selector**, the way Sundial builds its own:
  `VOLUMETRIC_CLOUD_STYLE` chooses between the blocky style and the two noise styles,
  and each style's settings live on its own page. `VOLUMETRIC_CLOUD_STYLE` now really
  empties the sky at its OFF position.
* **The noise clouds are a body, not a gradient.** They are built from octaves again on
  a shipped Perlin-Worley volume, the detail erodes the shape before the profile rather
  than decorating it, the volume wraps rather than clamping, and the light march reaches
  the far side of the cloud - which is what lights the underside. The phase function is
  normalised to side-lit and fades to isotropic as the light crosses the horizon, so
  sunset stops stepping. The scale is derived from the visible distance rather than
  guessed, and the shape span is the fade distance, so the repeat is arithmetic.
* **The realistic layer is a shell rather than a slab**, and it fades per sample rather
  than being cut at a distance. The vertical profile shifts the threshold instead of
  scaling the density, and it peaks instead of plateauing.
* **Cloud shadows are gone in every form.** They never resolved at any resolution the
  map could afford, and the blocky style stays as the cheap look.
* **The default settings are the author's tuned values** - the star brightness and
  density, the cloud dials, the rain numbers, the metal response and the nine settings
  exported from his own configuration.
* **`WATER_SURFACE` moved to the surface-shape page**, the water page is now
  `Water & translucent rendering`, and the two reflection tracers each have their own
  ray-step slider (`WATER_RAYMARCH_STEPS`, `SOLID_RAYMARCH_STEPS`) because one counts
  metres and the other counts screen divisions.
* **Rain reflections are separate from the sky's.** A rain-wet surface reflects like the
  mirror it is - no cone, no mip blur - and the rain gate asks the eye as well as the
  surface, because LOD water reports no light.

### Fixed

* **A lighting step at sunrise, on every look but one.** The godray exposure chose
  between the night and morning values on the sign of the sun's height, so it changed
  between two frames - and because the volumetric fog weights its ambient term by a
  constant rather than by whether the sun is visible, the step landed on every ray in
  the frame. Only Semi-natural happened to be continuous, because its two values are
  both 0.16. It now hands over across the same band the sun-to-moon fade already uses.
* **Voxy water reflected a nebula that was not the one above it.** The Voxy program
  computed the nebula's drift from the day alone, dropping the tick within the day, so
  the reflected field sat up to about five mask cells away from the sky's. Voxy does
  supply the tick; the pack had not asked for it.
* **A standing water face reflected a sky with no nebula and no stars**, so every
  waterfall side and every vertical face of water showed a different sky from the one
  above it.
* **Reflections are no longer sampled from a buffer that predates the water**, which had
  moved every reflection by one frame of camera motion.
* **Glass and ice trace in the screen, water traces in the world.** Glass was using the
  water tracer, whose tolerance doubles with distance, so a pane could show a reflection
  of somewhere hundreds of blocks away - and it swung with the view because the samples
  were anchored to the screen.
* **A black screen on the first frame after a world load, black squares on distant
  water, and a run of full-screen defects** that turned out to be one NaN each: the
  reflection weight, the rain scattering medium, the wet share and the history guard.
* **The End's distant terrain was covered by the sky, and clouds always drew over it.**
  Distant Horizons writes its depth to its own textures, so every "is anything here"
  test that read the game's depth answered no.
* **The sun and moon in the water** now have light in them (they were divided by Fresnel
  twice), keep the same brightness at every viewing angle, and follow `sunPathRotation`.
* **The selection box options can tell the outline from every other line**, via
  `SELECTION_BOX_ONLY`, so the NONE style stops hiding collision boxes and fences.
* **A reflection of something the ray only went beside is drawn quiet**, the screen
  trace caps its bound instead of refusing the ray, and a shadowed side stops being
  flat.

## v1.0.9 - 2026-11-21

Coloured block light is rebuilt on Eclipse's model, so a light now carries its own
reach and its own colour instead of borrowing the lightmap's brightness. Reflections
are reworked end to end: they spread over the cone a rough surface actually opens,
they can be turned off, and they are no longer sampled from a buffer that predates
the water. And a run of first-frame and full-screen defects - black squares on
distant water, a black screen on the first frame after a world load, fog that swung
with the camera - are fixed.

### Added

* **`PBR_ROUGH_REFLECTION` - rough reflections, off by default.** The reflection
  draws its direction from the cone the surface's roughness opens instead of taking
  the one exact mirror direction, so a brushed metal reflects a range and its outline
  is smeared over it. Off is the plain mirror this pack shipped before. It governs
  every reflection that draws a direction: blocks, entities, held items and dropped
  items. It is off by default because the draw is a random sample and is visible
  noise by construction - the same trade Bliss makes with its own switch.
* **`PBR_SSR_SAMPLES` - how many directions the cone is drawn from, 1 to 4.** One
  draw per frame is one sample of a range, and the temporal resolve averages across
  frames, so a single draw stays a single draw however long the history is. Only
  applies while `PBR_ROUGH_REFLECTION` is on; with it off there is one exact
  direction and nothing to average.
* **A 256-block preset for the coloured-light grid**, and the medium and high tiers
  now default to 128 and 256.
* **Three shortcuts on the root menu** - `COLORED_LIGHTS`, `WATER_INTERACTION` and
  `PBR_FORMAT` - after the profile, with a gap before the page list. They are still
  on their own pages; this is a second place to reach them.

### Changed

* **Coloured block light is Eclipse's, not a colour-only overlay.** The field now
  carries brightness as well as hue, each light family has its own reach taken from
  the game's own light level, and the world image stores block IDs rather than a
  five-state tag. Two sources that meet blend by level instead of one winning per
  channel. `COLORED_LIGHT_SATURATION` now describes the colour a source gives out.
* **Distant water is no longer a mirror.** The old fade pulled the wave normal
  towards its average, and the variation *is* the normal - so far water went flat and
  read as glass. The fade is replaced by a wider sampling footprint, which keeps the
  waves and still stops them shimmering. `WATER_AA` is gone: it was a trade from
  before the pack had temporal anti-aliasing.
* **`TAA_STRENGTH` defaults to 0.5** and **`PBR_SSR_SAMPLES` to 3**.
* **`WATER_SURFACE` moved to the surface-shape page**, and the page it had to itself
  is gone. On the reflection page `PBR_SSR` is first and the new rough-reflection
  switch second.
* **The high tier trades full-resolution volumetric fog for rough reflections.**
  Full-resolution fog is still a menu option; it is no longer a tier default.
* **The game's own star field is gone.** The pack draws its own; the game's was
  drawn on top of it. Both halves are in place - the loader is told not to draw it,
  and the sky program drops the star stage by `renderStage` if it arrives anyway.

### Fixed

* **Black squares on distant water.** The water's parallax step divided by the
  vertical part of the view direction, which is zero when the camera is level with
  the surface - exactly where this pack draws water to the horizon. The step became
  an infinity, the height function was asked for the surface at an infinite
  coordinate, and the result was a NaN normal and a black pixel. The division is
  floored, and the march is skipped at that angle.
* **A full-screen black region on the first frame after a world load.** Three
  separate causes, all fixed: the light volume decoded an uninitialised alpha into a
  light level of 32767 or a NaN; the first-frame guards were keyed on a frame counter
  that Iris does not reset when a world is entered, so they never fired; and the fog
  upscale returned the fog buffer unchecked from two of its three exits.
* **Fog that swung with the camera.** A sky branch stored a world direction where a
  view-space position was expected, so the direction was rotated twice - by exactly
  the camera's yaw, which is why the fog slid across the world in the opposite
  direction to the camera.
* **Two more NaN routes into the water's colour.** The water's Fresnel took `pow()`
  of a base that rounding can push below zero, and the refraction position divided by
  a `w` that collapses at the far plane before the sky case was handled.
* **The rough-reflection switch did not appear in the menu at all.** Iris only
  registers a boolean option that is referenced by `#ifdef` or `#ifndef`; a toggle
  tested only with `#if defined` is declared, works when edited by hand, and is
  silently dropped from the settings screen.
* **The reflection could not see glass, water or particles.** It sampled a buffer
  written before the translucents were drawn, and the trace skipped any surface
  within two pixels of the one it left - which is where a water surface directly
  overhead sits. Both are fixed, and the trace now stops at the water instead of
  passing through it.
* **Held items reflected the texture atlas.** The hand sampled a buffer its own
  program writes, so it read the unwritten half of the pair.
* **The water's Fresnel, the refraction `w` divide, and the fog's history bound** -
  the last of these used `1e18`, which no finite `RGBA16F` value can reach, so it
  caught NaN and the infinities and nothing else.

## v1.0.8 - 2026-11-11

Two fixes: the pack loads again on older Iris and with SMAA on, and the water
interaction asks the right question about where the player is.

### Fixed

* **The pack loads on Iris 1.8.14 again, and with SMAA on.** `relativeEyePosition`
  was declared inside the version guard that holds the uniforms Iris 1.10.4 added,
  while the fallback path below it still used it, so an older loader preprocessed
  the declaration away and refused the pack. And a parameter in `lib/smaa.glsl` was
  called `sample`, a GLSL 4.00 keyword some drivers reject whatever `#version`
  says. Both fixed: the declaration is outside the guard now, the parameter is
  renamed, a check stage compiles the pack as Iris 1.8.14, and a gate that reads
  the source catches the keyword class.
* **The water interaction's source test is split by loader version.** Iris 1.10.4
  and later keep `vehicleInWater || feetInWater`. Older Iris - which has neither -
  now measures the player from the eye down against the coloured-light voxel grid:
  eye, waist, feet, the same test Eclipse uses on those versions. `isEyeInWater` is
  gone from both paths: it says whether the eye's block is water, not whether the
  player is in water, and one build that trusted it made waves wherever the camera
  went under. Older loaders need `COLORED_LIGHTS` for this, because that is what
  creates the image; with it off their water stays calm.

## v1.0.7 - 2026-11-02

Block light now arrives in the colour of the source it came from: a soul lantern
lights a wall blue where a torch lights it orange, two sources that meet blend
instead of one winning, and a light that is taken down takes its colour with it.
How bright the world is has not changed. The author played the first build of it,
and the six things that build got wrong are fixed in the same release.

### Added

* **Coloured block light, by flood fill.** The colour of block light is carried by
  a grid of voxels around the player - 64 blocks across by default, one voxel to a
  block - held in custom images and advanced one voxel per frame by one compute
  program (`prepare3`). The shape is Eclipse's LPV and Mellow's coloured lights,
  both already credited: a grid snapped to whole blocks, written by the shadow
  pass, propagated one step per frame, read back by the terrain. It runs in every
  dimension and costs one dispatch of that grid per frame, lit world or not.
  A voxel passes on 0.85 of the value it holds and a solid voxel keeps the light
  out, so the colour fades to nothing over the same fifteen blocks the game's own
  block light reaches; a source is full strength in the voxel it stands in, so a
  new light takes about fifteen frames to arrive and a removed one about
  twenty-five to fade away. Two sources that meet take the brighter of each
  channel, so red beside green reads as yellow in between rather than one light
  cutting the other off, and the palette that colours a light source's own surface
  also seeds the fill.
* **Two settings, both under the same switch.** `COLORED_LIGHT_RANGE` is how far
  the colour is carried - 48, 64, 96 or 128 blocks across, 64 by default - and it
  is also what the effect costs: the three volume images together are about
  2.5 MiB at 48, 6 MiB at 64, 20 MiB at 96 and 48 MiB at 128.
  `COLORED_LIGHT_SATURATION` (0.0-1.5, 1.0 by default) is how strong the colour
  is; at 0.0 the fill contributes no colour and block light is one colour for
  every source again. Neither touches brightness, and the Low tier turns the whole
  fill off with the water simulation, because it is the pack's other per-frame
  compute pass.
* **More light sources give their colour**: all three froglights, copper torches
  and every copper lantern in every oxidation state and waxed variant, soul
  campfires, amethyst clusters and large buds. The nether portal counts as a light
  source now, and so does the end gateway.
* **The block in the player's hand colours the light too.** The hand publishes the
  block's colour, the fill injects it at the player's own voxel, and it arrives one
  frame after the hand is drawn. If the loader does not say which block is held,
  the warm fallback colour is used and the light still exists.
* **Stained glass tints the block light that passes through it**, so a red pane
  puts red light on the floor behind it. A pane outside the shadow map's reach does
  not tint it, which is the known edge of the effect.

### Changed

* **The end portal is an emissive surface, not a light source.** It was made a
  coloured source in the first build, and the three reports that followed were one
  fault seen from three sides: the colour strobed while the camera moved, it
  spilled a block east and south, and it vanished whenever the portal left the
  view. The cause was the premise - a portal is a block entity, so its geometry
  reaches the grid only when the game chooses to draw it. It looks exactly as it
  did and no longer throws light on the ground; the room is still lit, by the
  portal's own block light in the ordinary warm tint.
* **The end gateway keeps its light.** It is an end rod, it really is a light
  source in the game, and it is drawn unconditionally enough to arrive every frame.
* **Reflections are stronger by default.** `PBR_REFLECTIONS_STRENGTH` moves from
  0.25 to 0.5 and `PBR_METAL_REFLECTION_STRENGTH` from 1.0 to 0.75. Both stay on
  the same ladder, so either can be put back; the Medium profile carries them.
* **The Low tier no longer dulls metals.** It used to halve `PBR_METAL_DIFFUSE`,
  a partial refund for switching the trace off - but with the trace off the
  diffuse response is the whole of what a metal gets, so halving it made the tier
  look worse without saving anything. It is 1.0 there now, the same as Medium.

### Fixed

* **Entities no longer turn orange.** The first build wrote every mob, dropped item
  and armour stand into the colour field as a solid block. An entity's own surfaces
  then read no light from the field and fell back to the lightmap's warm colour -
  the orange patch under the player - and it also cut a lightless hole in the
  colour around it. Entities write nothing now; only the world's blocks do, and the
  few glowing block entities.

### Removed

* **The indirect-bounce experiment**: `INDIRECT_BOUNCE`, its strength and floor
  options, and the second screen-space gather that shared the light-bleed pass. The
  light bleed itself is unchanged.

Brightness is entirely the game's own block light level, as before: the same
`pow(blockLight, 4.0)` falloff scaled by `BLOCKLIGHT_STRENGTH`, plus the held light
term. The fill supplies a hue and never a level, so this release cannot make a cave
darker or a torch-lit room brighter. The glowing block's own surface colour
(`COLORED_LIGHTS_STRENGTH`) and the screen-space light bleed (`composite2`,
`LIGHT_BLEED_*`, `LIGHT_TINT_STRENGTH`) are unchanged, and Voxy terrain keeps the
lightmap's colour because its shaders are given their uniforms from outside the
pack. With `COLORED_LIGHTS` off, block light is exactly what it was before this
release, and the propagation program is not run.

The author's first session on the first build is the only in-game evidence this
release has, and all six things it found are fixed above. The fixes themselves have
not been seen in a game - this machine cannot run Minecraft - so what is checked
here is that they compile, read the values they are meant to and keep the
baselines.

## v1.0.6 - 2026-11-01

The water, end to end, and the settings that go with it. Water now reacts to being
moved through - swimming or rowing leaves waves behind, and they fade as the
surface calms - and it is drawn from how light travels through it rather than from
a colour of its own. The user-facing settings were rebuilt around three tiers.

### Added

* **Waves from movement.** A two-step simulation in compute programs, its field
  carried in three custom images, tilts the water's normal - and reaches the
  reflection, the Fresnel term, the refraction and the absorption at once. Iris
  only.
* **`WATER_INTERACTION_STRENGTH` and `WATER_SIM_QUALITY`.** The quality option also
  changes the look: low reads as a close-knit texture of small swells, high as
  finer water - and low is the default, because the Low tier turns the effect off.
* **The End has its own physics.** `WATER_SIM_END` chooses off, the overworld's
  waves, or waves under low gravity, which travel and settle more slowly. Low
  gravity is the default - the End is not the overworld.
* **Rough refraction** for the water surface: `ROUGH_REFRACTION`, with a strength
  slider.

### Changed

* **The surface no longer carries a colour of its own.** What is seen is the
  reflection, the refraction behind it and the absorption over the distance
  travelled. Shallow water is clearer, and the blue film that used to sit on the
  sides of water in the dark is gone. Absorption is measured in metres along the
  path the light actually travelled, with `WATER_CHARACTER` choosing the
  coefficients and `WATER_F0` the reflectance.
* **The light that travels to a pixel is taken into account under water too.** The
  whole frame is attenuated by the water it looked through, and the sky seen from
  below the surface takes the water's colour instead of its own.
* **The profile list is this edit's own three tiers: High, Medium, Low.** The
  styles inherited from Steadfast are removed. Low turns the volumetric fog and the
  water simulation off and drops the PBR reflection trace.
* **Shipped defaults changed**, following the author's own settings: block light
  temperature 2700 K, day and night sky lighting and night atmosphere
  `SEMI_NATURAL`, and the morning/evening/night fog densities at 0.006 / 0.003 /
  0.004. **Existing pictures will look different.**

### Fixed

* **The sides of water no longer glow in caves and at night.** A face that stands
  up reflects the zenith rather than the horizon.
* **The material reflection is actually averaged by the temporal resolve now.** It
  had been in that pass since v1.0.5, but the clamp's workaround passed it through
  untouched, so its noise was never averaged. Reflections trail a little longer now
  and the grain is gone.

Known issue: the player's own model, held item and hand can still be seen through
under water when the camera is submerged. It is recorded, and its cause is not the
water simulation.

Credits: the water interaction's idea and code come from **Eclipse** by Merlin1809,
credited in the settings menu and in the README.

## v1.0.5 - 2026-10-30

The material reflections, rebuilt: they find the surface that is actually in front
of them rather than only the sky behind them, they stand in for the light they
reflect rather than adding to it, and they are resolved with the picture, so their
grain is averaged away. The screen-space shadows and the ambient occlusion are gone
by the author's decision - the pack's shadows are the shadow map's now, and the
Shadows page lists its options directly. Two shipped defaults changed with the
reflections, so an existing picture will change.

### Added

* **Dropped items** - an item on the ground was the one surface with no reflection
  at all: the pack draws it after the world, so its material arrived too late for
  the reflection to see. Dropped items - and the third-person player, its armour and
  the item in its hand - are traced by a path of their own now, with the same
  strength, the same Fresnel and the same smoothness gate the blocks get.
* **48 steps in the trace-step list** - for a frame-rate budget that can afford it.

### Changed

* **The trace samples the screen rather than the world** - its samples used to fall
  2, 6, 14, 30 and 62 metres from the eye, so a block four metres in front of a
  polished floor sat between two samples and the floor reflected the sky instead.
  The samples are spread evenly across the screen now, where the same 24 put the
  first twelve inside eight metres; a model of both traces found the true reflection
  in 37% of the rays it could judge, and finds it in 97% now.
* **A reflection stands in for the light it reflects** - at a grazing angle a
  full-strength reflection was laid on top of a complete diffuse surface, so a
  surface could be brighter than the light falling on it: glass read milky, emerald
  pale and gold flat. Under **Energy conservation** the reflected part is taken out
  of the surface's own light.
* **Highlights** - a highlight is the light's colour now, tinted by the surface only
  where the surface is metal. A saturated block used to tint its own sun highlight,
  which is why the blocks that most need to look glossy looked the dullest.
* **Two shipped defaults** - **Energy conservation** ships on, where it shipped off;
  **Sun and moon size** ships at 4.0, where it shipped at 1.0, so a glint on a
  smooth surface is a disc about two degrees across instead of half a degree. The
  two are a pair chosen by eye, and together they let a glint be brighter than the
  light that made it - that is the author's setting, not an oversight. For the old
  picture, turn Energy conservation off and set Sun and moon size back to 1.0.
* **The reflection is resolved with the picture** - it belongs to the frame the
  pack's temporal smoothing averages now, so the grain that sat on every reflection
  is averaged away and a camera that holds still sees a steady reflection. The trade
  is real and the author took it: the reflection of something that is moving can
  trail.
* **The reflection options** - "Sky reflection strength" is "Reflection strength"
  now, because there is no separate sky reflection any more, and the trace-step text
  says what the option covers: the material reflections, the hand's own trace and
  the trace for dropped items, with water keeping a budget of its own.

### Fixed

* **Metal** - it reflected more light than fell on it and overwrote its own colour
  with the environment, so iron, gold and copper went white in a reflection and
  near-black when the camera was in a cave, the scene was backlit, or the block was
  in the player's hand.
* **The bright line along block edges, inside reflections** - the outermost texel of
  a block sprite is bevelled, so its normal turns away from the eye and a reflection
  ray built from it hit the block's own bright rim; those texels reflect as the flat
  face they belong to now.
* **A ring of missing reflection on the ground** - the trace had been cut to 12
  steps, which reached nothing four to eight metres out, and on a floor that
  distance is a ring around the player.
* **A disc of missing reflection when looking steeply down** - both tracers refused
  any ray whose eye-to-surface angle was steeper than 45 degrees, which draws a
  circle on a floor and has nothing to do with what the ray could reach.
* **The player's hand and the held item** - a reflection ray that lands on the hand
  used to take the arm's colour; it falls back to the sky the pixel would have shown
  instead.
* **Reflections while the camera holds still** - standing still settled a reflection
  at about half strength and moving brought it back to full; it is the same
  brightness either way now.
* **The sky at grazing angles** - looking almost along a reflective block, its sky
  reflection disappeared and left a dark band along the horizon.
* **Mobs and the third-person player** - a fallback that made the entities drawn
  after the world smooth enough to reflect was also smoothing every mob and the
  player, which is where the patch of white on a cow's back came from.
* **Iron items on the ground** - the trace found nothing on open ground and a metal
  has almost no diffuse light of its own to fall back on; a miss takes the sky the
  ray pointed at now.
* **Turning Screen-space reflections off** - the pack failed to build with that
  option off, and only with it off; it builds now.
* **The reflection debug view** - it compiles again, and instead of a picture of the
  reflection blown up four times it reads out the three numbers a reflection depends
  on: how much the material reflects, how smooth the surface is, and how far the
  trace reached.

### Removed

* **Screen-space shadows and ambient occlusion** - with the options behind them: the
  screen-space shadow page (its switch and five sliders) and the ambient occlusion
  page (its switch and three sliders) are gone, and so is the occlusion debug view.
  Beyond the shadow map's reach there is no second attempt at a shadow now. This is
  the author's decision: the effect's bugs cost more than it added.
* **The Shadows page** - it lists its options directly now; it used to hold three
  sub-pages, and the eleven real-time shadow options sit on the page itself.
* **The separate sky-reflection options** - "Sky reflections", "Roughness spread"
  and "Reflection blur" are gone. What is left describes the one reflection the pack
  has: its strength, how much sky it needs, how smooth a surface has to be, the
  screen-space trace and its step count. A rough surface's reflection of the world
  is one sample per pixel now, and the dither it carries is averaged over time.

## v1.0.4 - 2026-10-21

The nether portal, the end portal and the end gateway are drawn by the pack now,
instead of by the game's scrolling textures. Each of the three has a switch of its
own, and the two end surfaces' stars are drawn by the same four settings that draw
the End sky's, so the gate cannot drift away from the sky above it.

### Added

* **Portal surfaces** - the nether portal is a body of violet plasma with real depth;
  the end portal and the end gateway are a void full of stars that fade on their own
  phases. The colour comes from the vanilla portal particles, so the door still
  belongs to the game's own palette. Three switches, one per surface: **the nether
  gate ships off**, the two end surfaces ship on.
* **A Portals page in the shader options** with those switches, the portal's own
  light spread and an identification view that paints the three surfaces flat.
* **The gate's stars answer to the End sky's settings** - `END_STAR_DENSITY`,
  `END_STAR_SIZE`, `END_STAR_BRIGHTNESS` and `END_STAR_TINT` draw the gate's stars as
  well as the sky's. A gain on the pack's side keeps them reading as light against a
  lit room rather than as dust against a black sky.
* **The portal's light can still spread onto the ground** - the coloured glow around a
  portal is a switch of its own, off by default.

### Changed

* The nether portal's surface is a **volume integrated along the view ray** rather
  than a stack of layers: the samples crowd towards the surface, the way the pack's
  own PBR parallax march does, and the far end is denser and dimmer.
* The three surfaces have **real parallax**: each layer is offset by the view's slope
  through the surface, in proportion to its depth. A surface that never moved with
  the view was tried and judged flat.

### Fixed

* Turning a portal surface off no longer makes the shader fail to compile: the
  include a surface needed was removed with the option while the code that used it
  stayed.
* The nether portal no longer shows the terrain and the volumetric fog through it: it
  marks itself as a boundary of the medium, the same mark water already writes.
* The end gate no longer goes black away from the world origin: its star field is
  sampled in the surface's own world position, so a distant gate no longer falls
  inside a single star cell.
* The surface no longer turns a little further with each step as the player moves;
  what moves now is the deliberate parallax.

## v1.0.3 - 2026-10-18

The volumetric fog and the volumetric light, rebuilt. What shipped in v1.0.2 was a
medium with one colour, one density and a shadow test; what ships now has a time of
day, a dimension, a scattering phase, an ambient term, a temporal denoise, an ending
that fades rather than stops, and different behaviour above, below and out of water.
The shipped defaults for the fog and for the shafts are new as well, and both are the
author's own settings.

### Changed

* **The fog's density is four settings, one per part of the day** - morning, noon,
  evening and night - walked as an arc around the sun's own clock rather than from its
  height. A height cannot work here: the sun is at the horizon twice a day, so dawn
  and dusk would have to be the same value. The End gets one density instead of four,
  because it has no sun for four to describe; the Nether's air gets its own, separate
  from its smoke columns; and water gets its own, following neither the clock nor the
  rain.
* **The shipped defaults are a curve now, where they used to be a constant.** Densities
  are 0.010 at dawn, 0.0 at noon, 0.004 at dusk and 0.008 at night; the layer reaches
  32 blocks where it reached 24; rain doubles the medium; the light shafts ship at 5.0
  where they shipped at 2.0, with the slider's range extended to 10.0 to match; and the
  minimum ambient brightness is 0.02, a floor for unlit places rather than a brightness
  of its own. **An existing picture will change.** Setting the four densities back to
  0.004 and the strength back to 2.0 restores what v1.0.2 drew.
* **The medium is lit rather than painted.** It has an ambient term, so fog the sun
  does not reach is no longer black; and a scattering phase, so its brightness depends
  on the angle between the ray and the sun. Until this it was exactly as bright seen
  from the sun's side as from the far side.
* **Glass, ice and Nether portals no longer swallow the fog behind them.** The march
  stops at the first *opaque* surface rather than at the first surface, so the medium
  runs on past a pane instead of ending at it.
* **Water.** Looking down into water from above, the medium now ends at the water's
  surface, identified by a mark the water's own program writes rather than by a guess
  about depth or height. Under water the medium is tinted by the water and attenuates
  its own light with the pack's own water absorption, so the far end sinks into deep
  blue instead of glowing. The sun and the moon are no longer drawn into a water
  surface that has no sky above it.
* **Caves.** The medium fades out where the sky cannot reach it, on the same curve the
  pack's own distance fog already used, so the two no longer disagree in a doorway.
* **The march itself**: 48 steps by default rather than 24, spread quadratically; a
  far-end fade so the medium reaches its end instead of being cut off; a temporal
  denoise; an upscale that rejects taps belonging to a different surface rather than
  only weighting them down; and a shadow filter that is an irregular sixteen-point
  kernel spanning a whole step, with no per-frame rotation.
* **The fog's menu is five pages** where it was two: the four densities, the layer's
  shape, the other two dimensions, and under water.

### Fixed

* **The shafts no longer sway as the player walks.** The march placed its ray from the
  camera's position, but the depth buffer's rays start from the eye the world was
  drawn from - and view bobbing moves that eye away from it. Every sample the march
  took, for the medium's own noise and for the shadow lookup alike, was displaced by
  that difference, whose horizontal part swings with the player's heading. The same
  omission was in the denoise's anchor and in the plume debug view.
* **The fog no longer swims when the camera is turned.** The denoise's "the camera has
  not moved" fast path tested only the camera's *position*, and a rotation does not
  move it - so a player spinning on the spot took that path and had the history read
  from the same screen texel, which after a rotation shows a different part of the
  world.
* **Noon's density setting now applies.** `sunAngle` is the day already split into
  quarters, not an angle in radians; it was being divided by 2π, so the whole day sat
  inside the first quarter and the evening and night values could never be reached.
  Setting noon to zero and still seeing fog is how this was found.
* **Looking down at water no longer accumulates fog inside it.**
* **Several builds did not compile**, each reported by the driver and none by this
  project's own checks, and all are fixed: a variable declared inside a branch and read
  outside it; an include living in a branch the build compiles away; a stray form feed
  in a comment; a four-component constructor given two components; and a float assigned
  from a function returning a vector. The check scripts now cover the two of those that
  can be stated as properties of the source.

## v1.0.2 - 2026-10-12

A small update: menu tidying, two long-standing warnings closed, and a pass over
every comment in the pack. **No behaviour changed** beyond the three items below.

### Changed

* The light-shafts page's master switch now uses the volumetric fog's own name
  (`VOLUMETRIC_FOG`), and everything on the Effects page except Glint brightness
  moved into that page; the page's layout is tidied - two switches on one row
  with the two strengths right after them.
* Comment audit: three user-visible wording corrections - volumetric cloud cells
  12 blocks -> 24 blocks, reflection blur 8 samples -> 5 sky samples, and
  `END_GIANT_SIZE`'s "real sun" 0.0045 -> 0.0046.

### Fixed

* The duplicated `skyAmbientLuminance` definition is gone, so Iris no longer logs
  `Ignoring duplicated custom uniform name`.
* The `deferred` pass's `==` clause that never took effect is not written at all
  now, which removes the warning it caused; the pass was always on, so nothing
  changed on screen.
## v1.0.1 - 2026-10-10

The Nether's smoke rebuilt: columns that churn, hide what is behind them and thin
out as they rise, lit from the core outwards over a bed of their own - and a
volumetric fog whose edges land on the geometry rather than beside it.

### Added

* **The plumes churn, each column at its own rate.** The churn rides the wind the
  leaves and the clouds move on, and where it is read is offset by the column's
  own density, so a thick column rolls out of step with the gap beside it.
  **Plume churn speed** and **Plume churn offset** set the two.
* **A bed of smoke at the foot of the columns**, carved by the same moving noise
  as the smoke above it: before it, the columns started part way up the floor's
  fade and read as standing in mid-air. **Plume bed height** and **Plume bed
  density** place it.
* **A thin haze fills the Nether's air**, the same everywhere in the dimension
  and tinted by the game's own fog colour, so each biome reads differently.
  **Haze density** sets it; it only ever adds light.
* **Plume core gradient**: a column's light is brightest in its middle and falls
  away towards its thin edge, the core taking a deeper, hotter colour. It cannot
  brighten anything, and `0.0` gives back the old flat colour.

### Changed

* **The plumes fade what is behind them, and their glow is shaded.** **Plume
  extinction** is charged for every block of column a sight line crosses, so the
  dimming builds up along the view; **Plume shading** weights a column's own
  light by the smoke already crossed, so the near face is lit and the far side
  goes dark. `0.0` on either is the old flat, add-only look.
* **The plumes thin out as they rise.** **Plume height falloff** is how far a
  column keeps its density: over that height the density falls to about a third
  of what it is at the lava. Lower is short plumes on the bed, higher tall ones
  that stay thick almost to the ceiling.
* **The smoke close to the player is no longer cleared away so widely.** **Plume
  clearing radius** was `24`, which includes the distance a player stands from
  the lava sea, so the nearest columns were faded towards nothing rather than
  drawn; it is `8` now, and walking into a column turns the screen orange faster.
* **The page went from three options to seventeen, and four of its labels now say
  what the option does.** Its defaults are the author's own tuning in game: plume
  density `2.0`, extinction `0.03`, height falloff `20`, churn speed `1.5`,
  brightness `0.32`, core gradient `0.6`. `Plume rise` is **Plume churn offset**
  and `Ceiling smoke` is **Ceiling smoke density**; `Plume churn` is **Plume
  churn speed** and `Plume clearing around the eye` is **Plume clearing radius**.
  The first two rename the setting itself, so a value saved under the old name
  goes back to its default once; the last two are label changes only.

### Fixed

* **The End's sky no longer shakes as the player moves.** The End body, the
  gravitational lensing behind it and the starfield it bends used to creep with
  every step of the camera: the direction they are placed at was taken from a
  quantity that still carried the camera's own position, and that part was never
  cancelled out, so it turned a little further with each step. It is computed
  whole now, and the sky holds still.
* **Voxy's distant terrain is lit by the dimension it stands in.** Terrain drawn
  by Voxy in the End and the Nether was shaded as if it stood in the Overworld,
  so the far terrain and the chunks beside it disagreed. Each of the two
  dimensions has a set of programs of its own now, and the two are lit alike.
* **The volumetric fog's edges are resolved against the geometry.** The fog is
  marched at a quarter of the frame and put back on the full frame with the depth
  taken into account, so an edge lands where the surface behind it is instead of
  being smeared across it.
* **Full resolution fog works again.** With it on, the fog was read from the
  quarter-resolution grid and drawn shrunken into a corner of the screen, because
  the size the buffer was given and the size the reader assumed had drifted
  apart; the reader asks the fog's own image for its size now, whichever of the
  two it is. The option had also dropped out of the menu and out of the High tier
  along the way, and both are back.
* **A cause of black speckles at silhouettes is gone.** A fog sample taken from
  outside the fog's own image, or a distance that came back as not-a-number,
  could leave a black dot on an edge. The reads are held inside the image, a
  non-finite distance is refused, and an empty sum falls back to the smoothed
  read rather than to a hole.

## v1.0.0 - 2026-10-04

The first official release: four ready-made performance tiers, and a first pass
over the pack's dead weight.

### Added

* **Four performance tiers - Low, Medium, High and Toaster - and one of them is
  the factory setting.** **Medium** is the pack's own look: the temporal resolve
  on, SMAA off, everything else as it was, and it is what a fresh install gets.
  **High** adds the volumetric fog drawn at full resolution and PBR parallax on
  top of Medium. **Low** gives up the screen-space shadows and the screen-space
  reflections and softens the metal diffuse. **Toaster** turns almost everything
  off - shadows, volumetric clouds, light shafts, bloom, SMAA, the temporal
  resolve, coloured light, the water's and glass's reflections, caustics, PBR
  materials and their reflections - for a machine that would otherwise not run
  the pack at all. The list reads `✎ Firmament - ↓ Low`, the other three in the
  same shape, and a tier is one click rather than thirty.
* **A gallery in both READMEs.** Four screenshots - the Overworld at sunset, PBR
  materials close up, the End, and under water - taken by the pack's author. The
  textures in them are **SPBR by ShulkerSakura**, built on Poudingue's *Vanilla
  Normals Renewed* and licensed GPLv3, and the captions say so: they are that
  resource pack's work and not this pack's. The pictures are kept in the
  repository and deliberately **not** shipped inside the download.

### Changed

* **The temporal resolve is on by default, and it was retuned**: strength
  `0.85`, jitter radius `1.0`, history clamp `1.0`. `SMAA` is off by default. It
  is on because Medium is the pack's own look rather than its cheapest setting,
  and the tiers below Medium are where a machine that cannot afford the look
  goes.
* **A tier now sets every option it should, and gives every one of them back.**
  Iris applies the options a profile names and leaves the others where they are,
  so a tier that did not name an option could not turn it back on once it had
  been switched off by hand. The default tier names sixteen more of them now -
  the screen-space shadows, bloom, coloured shadows, glass reflections, the sun
  and moon on water, the PBR sub-options, motion blur and full-resolution
  volumetric fog among them - so each tier is a complete configuration, and
  choosing Medium again puts everything Low changed back where it was.
* **The shipped profile is the Medium tier and is named as one.** The old
  `EDIT default` entry is gone. A profile chosen by an older version of the pack
  no longer matches a name, so the list reads Custom once; pick a tier and it is
  remembered again.
* **The shared tier tooltip was rewritten.** It says, tier by tier, what each one
  gives up; it says that these four cover this edit's default configuration only,
  with Steadfast's own style profiles below them kept as they were and not
  covered by them; and it gives Steadfast's unfinished **Physical** style the
  line upstream never wrote for it.
* **Dead options and dead code are gone**, with the text of features removed
  earlier: an unused `LABPBR_1_3` define, two debug switches no menu ever exposed
  and the empty branch they left behind, the orphan labels of the water
  scattering v0.5 removed and of `PBR_SSR_ROUGHNESS` and `ORANGER_BLOCKLIGHT`, a
  duplicated profile definition, and a line whose key contained a space and could
  therefore never match anything. Nothing a player can reach changed.
* **Nine options that had a Chinese label and no English one now have both** -
  among them the physical lighting model, underwater darkening, tonemapping, the
  two entity-shadow settings, the caustics distance and the sun and moon on
  water.

### Fixed

* **Water reflects again when you look along the surface.** A band just under
  the horizon lost its reflection where the water was seen level: the pack had
  added a guard to the reflection marcher's depth tolerance that upstream
  Steadfast does not have, and removing it restores upstream's behaviour. The
  guard was deliberate - it is what keeps a reflection from being stretched away
  from the point it actually came from - and the trade is now made upstream's
  way.
* **Resetting the shader options showed Custom instead of a tier.** The water
  reflection strength in the shipped profile read `1.0` while the pack's own
  default is `0.5`, so the current state could never match the default profile
  and the menu had nothing to name. They agree now, and a reset lands on Medium.
* **A profile in Steadfast's own family could refuse to apply.** One of its
  values is outside the option's allowed list - a letter missing from
  `SEMI_NATURAL` - and an invalid value makes the loader reject the whole
  profile, the family that inherits it included. Corrected.
* **The Chinese tooltip for the tiers was cut off in the middle of a
  sentence.** A continuation line had lost the backslash that continues it, so
  the value ended there and everything after it - the rest of the description and
  the whole performance ladder - became text nothing read. The line is back and
  the tooltip runs to the end.
* **The pack's own entry in the shader options had stopped working.** A
  checker's output had been written into the first line of both language files,
  on the same line as the entry's key, which left the key unmatchable. Both first
  lines are restored verbatim from Steadfast.
## v0.8 - 2026-10-02

### Added

* **Motion vectors, and a temporal filter rebuilt on them.** The reprojection of
  the previous frame now lives in one file rather than three, and the filter uses
  the nearest depth in a pixel's own neighbourhood as its anchor, which is what
  stops a silhouette from dragging the history of whatever stands behind it. The
  held item is left out of the camera's translation, because it does not move with
  the world. Three reference packs were read for this and all three had arrived at
  the same two ideas separately.
* **Parallax occlusion mapping, with the height taken from the material the pack
  already reads.** A surface whose normal map carries a height in its alpha
  channel is now displaced along the view ray: the albedo and the material maps
  are read where the surface appears to be rather than where the geometry is, so
  a brick's mortar line sits where the light says it does. How deep the surface
  is, how far it may be displaced on screen, the number of steps and how many of
  them are refined are all settings, and the effect has a switch and a distance of
  its own. It has a page of its own under **Materials (PBR)**.
* **Two ways to read the height.** The **smooth** path filters the height field
  the way the other material maps are filtered, which reads as a surface with a
  rounded profile; the per-texel path reads the height's own texel, which is what
  shows the field at the resolution it actually has. Which one a surface wants
  depends on what it is, so it is a setting rather than a decision made here.
* **Parallax self-shadowing.** The height field shadows itself, with a strength
  of its own: where the light arrives at a glancing angle, the parts of a
  displaced surface standing behind the parts in front of them are darkened.

### Fixed

* **A black blot the temporal filter used to grow, and drag across the terrain.**
  A history that could not be stored came back as an ordinary black pixel, and
  once a pixel's whole neighbourhood was black the filter held it there. What
  stopped it was not another threshold - those had all been tried - but changing
  the history's format and giving each pixel a flag for whether its history may be
  believed at all.
* **Parallax on surfaces seen nearly edge-on.** The displacement was measured in
  the wrong units at a glancing angle, and the sample spiral now starts from a
  jittered point and gathers towards the near end of the height range, which is
  where the detail is.
* **A faint band the beacon beam left across water**, drawn as it was into the
  buffer the water refracts, before the beam was finished.
* **The black band on level-of-detail water, at the edge of what the
  level-of-detail mod draws.** Water there took its refraction from the position
  the refracted ray left the water at - and on that terrain the depth the ray
  marches is the mod's own texture, which holds nothing past the edge of what the
  mod has drawn. The ray then ran its whole budget and the water was coloured by
  whatever happened to lie at the far end of it; because that position slides
  across the picture as the view turns, the colour was dragged along with the
  camera, and the temporal resolve accumulated the darker end of it into a flat
  black clump. A ray that left the water into the sky is now given the sky of the
  direction it left in, which depends on nothing on screen.
* **Rain drops no longer redraw snow.** The three weather settings change how a
  *rain* drop is drawn - how many are tiled across a column, how much of each
  drop's width is kept, and how much colour the drop carries. Snow is drawn by
  the same program, and all three were being applied to it as well. Which of the
  two a particle is is now read from the particle texture itself, the way Sundial
  reads it, and a flake is left as the resource pack draws it.
* **The haze no longer begins at a boundary around the player in rain.** Haze
  below a hundredth of a unit was being culled outright, and in light or moderate
  rain the whole rain term is under that out to about fifteen blocks - so the rain
  had a ring of clear air around the player, with the haze switching on at its
  edge. The cull is gone; the haze fades in from nothing instead.

## v0.7 - 2026-09-26

### Added

* **The End's own body.** The End has a body of its own: a dark core, an
  **Einstein ring** produced by **gravitational lensing**, and a faint halo.
  **It has no visible disc** - the photosphere, the chromosphere and the surface
  detail are gone. It is not a star with a surface but something that presses the
  sky behind it out into a ring.
* **Gravitational lensing.** The sky behind the body is **actually bent**, from
  the closed-form point-mass solution rather than by marching rays through a few
  hundred steps. What the ring holds is therefore **the sky, piled up**: the sky
  turns, and the contents of the ring stream with it. The ring's size is a
  setting.
* **A nebula band.** The End's sky has a band of nebula across it. It is both the
  scenery and **what makes the lensing visible** - against an even starfield there
  is nothing to see bend.
* **The End's sky moves.** The whole sky - stars and nebula together - turns
  slowly about the nebula band's own axis, and **far faster than in batch 337**:
  every step of the speed setting was raised, and the top of its range went from
  3.0 to 5.0.
* **A violet tint for the stars.** The End's field can be moved towards violet as
  a whole. Both ends of its range of colours move together rather than being
  replaced by one, so the field keeps its variety at every setting.
* **Nether plumes.** Columns of smoke now rise through the Nether's air, with a
  layer of it gathered under the ceiling. The amount and the ceiling layer have a
  setting each.
* **Four styles for the block selection outline.** Vanilla, None, Glow and RGB.
  **Glow** draws the outline in a colour you set - one value per channel, 0 to
  255 - and puts a halo of that colour around it; **RGB** walks the colour round
  the wheel on its own.

### Changed

* **The shipped defaults are this release's tuned set** (ten settings): End
  ambient light `1.0`, the End body's core brightness `0.0`, its tint `1.0` (fully
  violet), its rotation speed `0.25`, star size `2.0`, star violet tint `1.0`,
  Nether plume density `1.5`, and the outline's glow colour `255 / 255 / 255`.
  **A core brightness of `0.0` means the body's centre is dark** - what is left is
  the Einstein ring and the halo, which is this release's deliberate look.
* **The End's own light is on by default, and it is now properly saturated
  violet.** The violet end used to be so pale that mixing it into a warm white
  gave a slightly warm white - **the option could not reach the colour it was
  named after**. Now that it can, the colour was compensated for brightness, so
  turning it up does not darken the dimension with it.
* **The End's volumetric fog follows the body's own colour** - the same palette -
  **except underwater**, which stays with the water's own fog.
* **The old three-tier body is gone** (Off / Star / Black hole). The End's body is
  none of them.
* **Three End options that never did anything are gone**: the void glow, the End
  fog, and the switch for suppressing the flash. The flash suppression is now
  unconditional.
* **The End's body has no "photosphere / chromosphere / surface" settings any
  more**, removed along with the disc.

### Fixed

* **The End's stars were sliced off with a straight edge.** The field only ever
  looked at the one cell the view direction fell into, so a star that crossed a
  cell wall came out with a straight edge cut off it. A star is now placed inset
  from the walls by its own radius, which removes the edge and **removes the
  ceiling on the size setting with it**.
* **The Overworld's sun and moon no longer appear in the End's water**, the End's
  own body is reflected there instead, and **`WATER_BODY_BRIGHTNESS` now applies
  in the End as well**.

## v0.6 - 2026-09-26

### Added

* **Bloom.** Anything brighter than the display can hold now spills a glow around
  itself, with its strength, the brightness it starts at and the radius of the
  spill as settings. The specular highlight of a surface is left out of it by
  default: a highlight is a picture of a light rather than a light, and blooming
  it puts a second sun on every wet stone.
* **Volumetric fog.** The air is a medium that is marched through rather than a
  tint laid over the frame. It is drawn at a quarter of the frame's resolution
  and lit by the shadow map, so the shafts that come through a canopy are cast by
  it, and the medium is a world-locked noise that drifts with the same wind the
  clouds use, so it never slides with the camera. Density, height, base,
  distance, march steps, the amount and scale of the noise and its octaves are
  settings, the whole thing can be drawn at full resolution, and rain thickens
  it.
* **Rain and snow particles.** The two controls the texture allows without new
  art: how many times it is tiled across each rain column, and how much of each
  drop's width is kept, which makes the rain thicker or thinner. Its colour can
  be taken out or pushed as well. Snow is drawn by the same program and moves
  with it.
* **The sun and the moon in water are the game's own images.** The pack carries
  `sun.png` and the eight lunar phases and reflects those, so the disc on the
  water is the disc the sky shows and its phase is the sky's phase. Each body is
  trimmed against the sky's size separately, and the axis the two orbit about is
  a setting of its own, because that axis is neither the world's up nor the
  horizon: the two rise in the east, set in the west, and cross the sky at an
  angle.

### Changed

* **Temporal anti-aliasing is off by default** and has moved to the development
  page as an experimental effect. The black blot it can produce is still
  unexplained, and an effect that produces one does not belong in the defaults.
* **The shipped defaults were retuned**: bloom has no threshold, PBR emission is
  brighter, the rain is thinner, the volumetric fog is thinner and answers rain
  less, the water reflects less of the sky, and the sun and the moon on the water
  are brighter.

## v0.5 - 2026-09-22

### Added

* **Colored shadows.** Sunlight that has come through stained glass lands on the
  ground in the colour of the pane instead of as a hole in the light, and a
  nether portal tints the light around it with its own glow. The colour comes from
  the pane's own texture, so a resource pack that recolours its glass recolours the
  light with it. How much of the colour the light takes on is a setting; the
  portal's glow is a separate switch, and is deliberately kept off translucent
  surfaces so that a portal does not light its own faces.
* **Volumetric light strength**, as a multiplier on what the pack used to draw, and
  the light shafts are now drawn **under water** as well. The underwater shafts run
  along the same light axis as the ones above the waterline, brighten where the
  ripples on the surface gather the light, and have a multiplier of their own on
  top of the general one.
* **Enchantment glint brightness.** The sparkle on an enchanted item or a piece of
  armour can be turned up. Minecraft adds the glint's colour to the frame, so the
  light it contributes grows with the square of the setting.
* **Scattering inside the cloud layer**, with the number of scattering passes and
  how much each one attenuates as settings.
* **Reflection settings**: a metal reflection strength, the smoothness a surface
  needs before it reflects at all, how far a rough surface's reflection is
  gathered, and a debug view that shows the reflection on its own.
* **Smooth parallax**, a setting for whether the height channel is interpolated
  across a texel rather than sampled at its centre.
* **The star field is reflected in water**, alongside the sun and the moon.

### Changed

* **Reflections were reworked.** The ray is no longer tilted towards the surface
  normal on its way out, the trace has twice the step budget it had, and a rough
  surface's reflection is gathered over the cone its own roughness opens - two
  rings of four directions - with the sky it reflects gathered over the same cone,
  rather than both being taken at a single direction.
* **Parallax marching was rewritten** and its direction is now taken from the
  texture's own axes rather than from the geometry's tangent frame, which is what
  had made it move the wrong way on some faces. The displacement is also held
  inside the sprite the fragment came from - faded out to the room it has left, and
  clamped behind that - where it used to wrap round to the far side of the texture.
* **The shipped defaults were retuned**: sky reflections are off, the volumetric
  light is twice the pack's own amount, the underwater shafts are at 1.5 times the
  ones above them, and the minimum ambient brightness was lowered.

### Fixed

* **Reflections on metal blocks could be incomplete or deformed.** A division by
  zero in the trace made its thickness limit ineffective, so hits were accepted
  through any amount of solid geometry.
* **Reflections were traced from the wrong place** on pixels with water, ice or
  glass in front of them.
* **A block seen through water showed two images of itself** - one refracted by the
  surface and one left where the block is. Surfaces seen through water, ice or
  glass now get no environment reflection at all; a reflection in the wrong place
  reads worse than none.
* **A one-pixel ring of sky around the edges of bevelled blocks** (most metal
  blocks, whose sprites carry a bevel in their outermost texels) was removed. The
  reflection ray left those texels, turned back into the surface it had left, and
  the hit was thrown away as a self-hit, which fell back to the sky.
* **Held items and armour, in third person, showed the world through them.**
* **Held items were lit by a sky reflection** that pointed back behind the player
  and washed metal out. That term is gone, and the reflection is traced instead.
* **Parallax flickered, and the fine grain on ordinary block faces** turned out to
  be the height channel being read one texel at a time, which is what the
  interpolating option above is for. The march also had an extra division in its
  displacement, which is what made it overshoot on some faces.
* **Parallax moved the wrong way** across a face, because the displacement was
  being laid out along the geometry's tangent frame rather than along the
  texture's own axes.

### Removed

* **Water scattering**, which v0.4 added: the options and the code behind them are
  gone. The water's absorption, colour and reflection are unchanged.
* An **enchant glint colour** option was tried and removed. The vanilla glint
  already arrives in the enchantment's colour, multiplied in before the pack sees
  the layer, so a second colour could only take light away rather than change the
  hue - which is exactly how it looked.

---

## v0.4 - 2026-09-20

### Added

* **The water surface is laid out in the frame the face actually has**, taken from
  the geometry's own tangent, instead of one assumed from the world's axes. Nothing
  about the water's colour, absorption, scattering or reflection changed; on faces
  lined up with the world there is no visible difference, and the difference is on
  the ones that are not.
* **Water scattering**, as three options on the water page. All off by default.
* **A star field the pack generates for itself**, with its brightness, resolution,
  density and star size to set. It fades in with the night and is covered by rain.
  The game's own star field is still drawn and is unchanged.
* **The sun and the moon reflected in water**, sized to match the game's own, the
  moon worth a fiftieth of the sun, and water only - glass and ice keep the sky
  reflection and their own Fresnel term.
* **Screen-space shadow strength**, and a handover between the sun and the moon
  that fades over two degrees either side of the horizon rather than switching.
* **The cloud layer's phase, transmittance and height falloff** as options.
* **A settings menu reorganised into two levels**, with every option reachable and
  the shipped profile named the same in both languages.

### Fixed

* **A sky that turned solid white for a few seconds in a thunderstorm.** The test
  that recognizes the game's star quads also matched the game's own sky colour quad
  whenever all three of its channels came out equal, which is what rain drives the
  sky colour to.
* **Screen-space shadows counted a surface behind the ray as an occluder**, which
  is the opposite of a shadow; they also changed with the step count.
* **Parallax mapping on water stopped at the edge of the vanilla render distance**,
  so it no longer steps where this pack's water meets a distant terrain renderer's.
* **The cloud layer no longer jumps** when the sun and the moon change hands, which
  it used to do through the phase and the transmittance.
* **The shipped profile no longer shows Chinese in an English menu.**
* **Options that had several values but rendered as click-to-cycle are sliders
  again.**

---

## v0.3 - 2026-09-18

### Added

* **Screen-space shadows for terrain past the shadow map's reach**, handed over at
  the smaller of the shadow distance and the view distance. Distant Horizons and
  Voxy terrain - and anything else drawn past that distance - was lit by the sun
  and cast nothing; it now casts, without anything being shadowed twice.
* **Temporal antialiasing, on by default.** The history is weighted by how far each
  pixel moved, so a still image accumulates a long history and loses its noise
  while walking keeps a short one and does not smear. The pack's own noise moves
  every frame so that there is something for it to average.
* **Water that is not lying flat** - the side of a waterfall, water running
  downhill - is drawn as water rather than as flat texture: its own wave surface,
  the water's colour from the same absorption model as a lake, and a reflection
  filtered by roughness.

### Fixed

* **The Voxy shader patch.** `voxy.json` was written in an older format, which
  stopped the file from loading: none of the patch's uniforms were declared, and
  the distant terrain was not shaded by this pack at all.

---

## v0.2 - 2026-09-14

### Added

* **A cloud layer of cube-shaped cells**, drawn in place of Minecraft's flat cloud
  boxes, following the pack's weather slowly and drifting with the same wind the
  planar clouds use. Overworld only; it does not cast a shadow on the ground.
* **Motion blur** along the camera's own travel, with the walk bob left out of it on
  purpose, and a blur amount and sample count to tune. Off by default.
* **Sun and moon size**: their highlights carry the sun's real angular size rather
  than being a single pixel.
* **The settings menu's effects page split into sub-pages**, with the unfinished
  temporal anti-aliasing marked as experimental.

### Fixed

* **The cloud layer stays out of the Nether**, and a cloud's own shading is
  hard-edged again.
* **Reflections on glass and calm water no longer shiver** with the walk bob.
* **A held item no longer shows the world through itself**, because the hand is no
  longer given an environment reflection at all.
* **The sun's highlight** was widened in the wrong units and barely changed; it now
  spreads the way half a degree of sunlight should.

---

## v0.1 - 2026-09-14

The first release: the material work, and the first version published anywhere.

### Added

* **labPBR 1.3 material support**: normal maps, specular/metal maps, material
  ambient occlusion, subsurface scattering, porosity/wetness and emissive maps,
  with a debug view for each channel.
* **Reflections**: a sky term per material, plus optional screen-space reflections
  of the world, computed in the deferred pass. Stained glass and panes have
  specular reflections of their own.
* **The End**: its own light, void glow and haze, and a debug view for the checks
  that detect the dimension.
* **Tangent frames taken from the geometry's own tangents** (`at_tangent`) rather
  than reconstructed from depth, which fixes normal maps flipping at distance.

---

## Not an official Steadfast release

The name of a modified version must end with `(edit of coderbot's Steadfast)`
under Steadfast's additional terms, and it does - for the pack, for its file name
and for its title in the settings menu. coderbot does not support this pack, and
bug reports about it do not belong in Steadfast's issue tracker.
