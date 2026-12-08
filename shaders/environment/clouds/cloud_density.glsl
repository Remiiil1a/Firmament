// Firmament: the cloud layer's density field, as one interface for every style.
//
// Copyright (C) 2026 Remiiil1a. Part of Firmament, an edit of coderbot's
// Steadfast; see NOTICE.md for the licence this is distributed under.

// WHY THIS FILE EXISTS (batch 853). Before it, the layer's field lived inside
// /environment/clouds/volumetric.glsl and the shadow carried a second copy of it
// (cloud_shadow.glsl, "the numbers are copied from the layer with a note saying
// so"). That copy was tolerable while there was one style: four numbers and one
// function. It is not tolerable with three, because the shadow would have to
// carry three fields and keep all of them in step with the layer.
//
// So the field moved here, and the rule is now: THE LAYER AND THE SHADOW ASK THE
// SAME FUNCTION. A cloud that looks opaque from above and casts a thin shadow is
// a cloud that does not agree with itself, and the only way to be sure it cannot
// happen is for there to be one function.
//
// WHAT IS IN HERE AND WHAT IS NOT. This file has the field - the clock, the
// drift, the dimension test, and one density function per style behind a
// dispatcher. It has NO uniforms of its own beyond the clock, and it draws
// nothing: the march, the lighting and the compositing stay in volumetric.glsl,
// which is the only program that pays for them.
//
// ⚠️ IT IS INCLUDED BY SURFACE PROGRAMS, through cloud_shadow.glsl, so anything
// added here is compiled into every lit program in the pack. That is why the
// density functions are the only thing here that costs anything, and why the
// shadow asks for the cheap one.
#ifndef CLOUD_DENSITY_INCLUDED
#define CLOUD_DENSITY_INCLUDED

// The layer's shape and coverage, and the accessors that say where the layer is
// for whichever style is selected.
#include "/environment/clouds/cloud_shape.glsl"

// 2D and 3D value noise, from the shader mod's own noise texture.
// The cloud's noise volume, which replaced the 2D value noise in batch 859.
#include "/lib/cloudTexture.glsl"

// 2D and 3D value noise, kept for the blocky style's cell field.
#include "/lib/valueNoise.glsl"

// EndDimension(), NetherDimension() and the uniforms behind them.
//
// NOTE: Included rather than assumed, because this file is reached from both the
// deferred pass and the surface programs and only one of them pulls the sky in,
// which is what otherwise brings this along. The include guard in that file makes
// a second inclusion a no-op.
#include "/environment/dimension.glsl"

// The wetness of the terrain, which the shader mod tracks from the weather with a
// half-life of its own. This is the same value the material wetness feature uses,
// and it is what makes a change of weather take a while to reach the clouds rather
// than changing them the moment the rain starts or stops.
//
// ⚠️ BOTH SIDES CARRY THE MARKER (batch 853). /environment/lighting/pbr.glsl
// declares the same uniform inside `PBR_POROSITY_WETNESS`, and until this batch
// only this side had the marker - so in a build with that feature on, both
// declarations were live and _check_uniform_dups.ps1 reported the pair (RISK
// 79 -> 96, one entry per lit program). A marker only helps when both sides have
// it.
//
// ⚠️ AND THE DECLARATION CANNOT SIMPLY BE DELETED, which was this batch's first
// attempt. Every program reaching this file does reach pbr.glsl - but pbr.glsl
// only declares the uniform when the feature is ON, and the front end compiles
// the shipped configuration with it OFF. Seven programs then failed with
// `'wetness' : undeclared identifier`. A name that is declared SOMETIMES and used
// ALWAYS is the same bug as one that is never declared.
//
// ⚠️ THE ONE EXCEPTION IS THE VOXY PROGRAMS, and they are handled by the same
// guard the rest of the pack uses: EXTERNALLY_DEFINED_UNIFORMS means the mod
// supplies the uniforms, and voxy.json does not list `wetness` - so the weather
// term is a constant there. That is correct rather than a compromise: Voxy's
// terrain does not draw the layer, and the shadow it reads is a coarse thing that
// does not need to know how wet the ground is.
#if defined(EXTERNALLY_DEFINED_UNIFORMS)
	#define CLOUD_WETNESS 0.0
#else
	#if !defined(WETNESS_DECLARED)
		#define WETNESS_DECLARED
		uniform float wetness;
	#endif
	#define CLOUD_WETNESS wetness
#endif

// The weather, as the fraction of full precipitation. Same shape and same guard as the
// wetness above, including the Voxy fallback - Voxy's terrain does not draw this layer, and
// its shadow does not need to know about the weather.
//
// ⚠️ IT READS `weatherStrength`, NOT `rainStrength` (2026-11-28), and the difference is
// snow. `weatherStrength` is smoothed `rainStrength` with no biome test, so a snowstorm
// still thickens the deck - which is right, a blizzard under a clear sky reads as a bug.
// The rain-only effects (wet surfaces, and the mist that will follow) read
// `rainOnlyStrength` instead; see its note in shaders.properties.
//
// ⚠️ THE MARKER IS SHARED WITH environment/sky/bodies.glsl, which declares `rainStrength`
// for the sky - a different uniform, so the two declarations do not collide. This one has
// its own name and its own marker.
#if defined(EXTERNALLY_DEFINED_UNIFORMS)
	#define CLOUD_RAIN 0.0
#else
	#if !defined(WEATHER_STRENGTH_DECLARED)
		#define WEATHER_STRENGTH_DECLARED
		uniform float weatherStrength;
	#endif
	#define CLOUD_RAIN weatherStrength
#endif

// The time the layer is animated with, in GAME TICKS (batch 822).
//
// ⚠️ THE WORLD'S CLOCK, NOT THE SESSION'S. This used to be `frameTimeCounter`,
// which is seconds since the game was launched - so the layer's position depended
// on how long the session had been running rather than on anything in the world,
// and a reload put it back where it started. `worldTime` is the tick within the
// day and `worldDay` the day count, so the drift now advances with the world and
// survives a reload. The same change was made to the nebula in batch 821, for the
// same reason.
//
// ⚠️ `worldDay` is folded in so that the layer does not return to exactly the
// same place at every dawn, which is visible on a long session.
//
// ⚠️ NEITHER IS DECLARED HERE. /environment/sky/bodies.glsl declares `worldDay`
// (it picks the moon's phase) and /environment/sky/nebula.glsl declares
// `worldTime`; both carry markers, and a second declaration is a redefinition
// error at the driver. This file is reached from programs that include neither,
// so the two markers are what keeps it honest: whichever file arrives first
// declares them, and the other is skipped.
//
// ⚠️ AND THE VOXY PROGRAMS GET NEITHER. They are handed a fixed set of uniforms
// by the mod and `worldTime` is not in it - voxy.json lists `worldDay` but not
// `worldTime`. So the clock is a constant there, which is correct: Voxy's terrain
// does not draw the layer, and the shadow it reads is a coarse thing that does not
// need to move within a frame.
#if !defined(EXTERNALLY_DEFINED_UNIFORMS) && !defined(WORLD_TIME_DECLARED)
	#define WORLD_TIME_DECLARED
	uniform int worldTime;
#endif

#if !defined(EXTERNALLY_DEFINED_UNIFORMS) && !defined(WORLD_DAY_DECLARED)
	#define WORLD_DAY_DECLARED
	uniform int worldDay;
#endif

float CloudTime() {
	#ifdef FREEZE_ANIMATION_TIMER
		// Non-zero, as otherwise the drift term is cancelled out and the layer
		// would not move at all when the animation is frozen.
		return 500.0;
	#else
		#if defined(EXTERNALLY_DEFINED_UNIFORMS)
			// Voxy: worldDay is supplied, worldTime is not. See above.
			return float(worldDay) * 24000.0;
		#else
			return float(worldTime) + float(worldDay) * 24000.0;
		#endif
	#endif
}

// How far the layer has drifted from where it started, in blocks along X.
//
// NOTE: The speed is in blocks per GAME TICK, and the number was divided by twenty
// when the clock changed from seconds to ticks - see the note on CLOUD_DRIFT_SPEED
// in volumetric.glsl. The division lives there rather than in the option so that
// every value of the option still means what it meant before.
vec2 CloudDrift() {
	return vec2(CloudTime() * 0.384 * VOLUMETRIC_CLOUD_SPEED, 0.0);
}

// Whether clouds belong in the dimension the player is in.
//
// The End has its own sky and its own look, which a layer of clouds would ruin,
// and the Nether has no sky at all to put them in.
//
// The Nether is asked about through its biome category as well as through the
// dimension itself, for the reason /environment/dimension.glsl gives about the
// End: a shader mod that provides no dimension uniform leaves it at zero, which
// reads as the overworld - and that is exactly how a cloud deck ends up hanging
// over the Nether, drawn on the pixels past the end of the terrain, where the
// depth buffer says there is nothing in front of the camera.
//
// ⚠️ THIS IS THE LAYER'S TEST, AND IT IS NOT THE SHADOW'S (batch 853). It asks
// `dimension == 0`, which means "the Overworld and nothing else" - so a modded
// dimension gets no clouds, which is what this pack has always done and is the
// conservative answer for a dimension it knows nothing about.
//
// The shadow asks CloudShadowDimension below instead, and the two differ on
// purpose. The shadow's test cannot use the raw `dimension` uniform because the
// Voxy programs are handed a fixed set of uniforms and `dimension` is not one of
// them - /environment/dimension.glsl declares it as `const int dimension = 0`
// there, and carries the real answer in `voxyDimension`. Testing the raw uniform
// would therefore have said "Overworld" in every dimension for Voxy terrain, and
// the cloud shadow would have been cast in the Nether and the End (batch 848).
//
// ⚠️ The consequence is a known inconsistency: in a modded dimension the shadow
// is cast and the layer is not drawn. It is recorded rather than fixed, because
// fixing it means deciding what this pack should do in dimensions it has never
// been tested in, and that is the author's call rather than this batch's.
bool CloudDimension() {
	return dimension == 0
		&& biome_category != NETHER_BIOME_CATEGORY
		&& !EndDimension();
}


// A linear remap that clamps, which is the one operation the field below is built
// out of.
//
// NOTE: Named CloudRemap rather than Remap because this file is on the include
// chain of every lit program, and a short generic name is how two files end up
// declaring the same function.
// Vibroscat writes this as saturate, and it is in half of the code this
// construction was ported from. Named clamp01 here so that a reader coming
// from cloud_density.glsl does not go looking for a builtin that is not one.
float clamp01(float value) {
	return clamp(value, 0.0, 1.0);
}

float CloudRemap(float value, float low, float high) {
	return clamp((value - low) / max(high - low, 1.0e-5), 0.0, 1.0);
}

// ---------------------------------------------------------------------------
// The blocky field: a grid of cube-shaped cells.
// ---------------------------------------------------------------------------

// How many cells it takes to cross the noise texture's full width, which is also
// how far the cloud pattern travels before it repeats: 96 cells at 24 blocks
// each is a little over two thousand blocks. The texture is 64 texels across, so
// one cell advances it by a texel and a half - close enough for neighbouring
// cells to differ, far enough for the clouds to keep their shape across them.
const float CLOUD_CELLS_PER_TILE = 96.0;

// Where the edge between sky and cloud sits in clear weather and in rain, as
// values of the noise. A cell is cloud when its noise is above the edge, so a
// higher number means less of the sky covered.
//
// Both are high enough that a clear sky has real holes in it rather than a thin
// wash of cloud over everything, and far enough apart that weather is clearly
// visible as more cloud rather than as a slight thickening.
const float CLOUD_EDGE_CLEAR = 0.62;
const float CLOUD_EDGE_RAIN = 0.30;

// How wide the transition from empty sky to solid cloud is, in the same units.
// This is what gives a cloud an edge rather than a cliff.
const float CLOUD_EDGE_SOFTNESS = 0.22;

// How far the coverage option can move the edge, at either extreme.
const float CLOUD_COVERAGE_RANGE = 0.55;

// How much cloud there is in one cell of the grid, where the cell is given by
// its index rather than by a position - the quantisation has already happened by
// the time this is called.
//
// One fetch per cell, and two of the noise texture's channels per fetch: the
// first gives the cloud masses, the second breaks up their edges. Sampling the
// texture is what keeps it to one fetch, since the hardware does the
// interpolation value noise needs.
float CloudCellDensity(vec2 cell) {
	// One sample per cell, taken at the same point inside every cell, which is
	// what makes the density constant across a cell rather than varying through
	// it.
	vec2 texcoord = (cell + 0.5) / CLOUD_CELLS_PER_TILE;

	float value = noise(vec3(0.75, 0.25, 0.0), texcoord);

	// Where the edge between sky and cloud sits right now.
	//
	// wetness rather than rain strength on purpose: it lags behind the weather,
	// so the layer fills in and clears out over the course of a minute instead
	// of changing the moment it starts or stops raining.
	float edge = mix(CLOUD_EDGE_CLEAR, CLOUD_EDGE_RAIN, CLOUD_WETNESS);

	// The coverage option moves the edge, and the softness spreads the
	// transition out, so that one cell can be partly cloud and the layer has
	// edges rather than holes cut out of a wall.
	edge += (0.5 - VOLUMETRIC_CLOUD_BLOCKY_COVERAGE) * CLOUD_COVERAGE_RANGE;

	return smoothstep(edge, edge + CLOUD_EDGE_SOFTNESS, value);
}

// The blocky field at a world position, quantised to the cell grid.
float CloudBlockyDensity(vec3 worldPos) {
	vec2 drift = CloudDrift();
	vec2 cell = floor((worldPos.xz - drift) / CloudCellSize());

	return CloudCellDensity(cell);
}

// ---------------------------------------------------------------------------
// The noise-built fields: realistic and fantasy.
// ---------------------------------------------------------------------------

// ⚠️ THE CONSTRUCTION IS NEW IN BATCH 859, AND SO IS THE NOISE UNDER IT.
//
// What was here built the cloud out of the shader mod's 64x64 `noisetex` - four
// value-noise channels on a 64-cell lattice - and faked a third dimension by taking
// two of them as two "slices" and shifting the horizontal coordinate between them.
// Rendered on the CPU that field turned out to be a horizontal pattern extruded
// upwards: two planes forty blocks apart vertically correlated at 0.917, and a
// vertical section through the layer was plain columns. Three batches had tried to
// fix the shape by moving thresholds and profiles, and none of them could have
// worked, because the missing dimension was missing from the data.
//
// So the pack now ships its own 64-cubed volume (lib/cloudTexture.glsl) and builds
// the cloud the way a cloud is built: a Perlin-Worley body, cut back by coverage,
// shaped by a height gradient, eroded at the edges by a finer read of the same
// volume.
//
// Measured on the same renderer: the vertical correlation fell from 0.917 to 0.758
// and the transition between empty sky and solid cloud from 100% to 22%.

// The world size of the whole noise volume at the shape frequency, in blocks.
//
// NOTE: THIS IS THE CLOUD'S SIZE, not the layer's. At 1600 blocks one cell of the
// volume is 25 blocks and a Worley lobe is about 190, which is a cumulus. It was
// 1000 for the first render and that repeated visibly inside a 1400-block window.
const float CLOUD_SHAPE_SPAN = 32000.0;

// The same for the detail read, which is finer.
//
// NOTE: 2.5 TIMES FINER, NOT 8. At 8 the detail spanned 125 blocks - two blocks per
// cell - which is below a march step, and the top of the layer rendered as speckle.
// At 2.5 it spans 640 blocks, ten blocks per cell: fine enough to carve an edge,
// coarse enough to survive being sampled sixteen times across the layer.
const float CLOUD_DETAIL_SPAN = 12800.0;

// Where the coverage threshold sits, and how far the option moves it.
//
// ⚠️ 0.89 BECAME 0.835 ON 2026-11-27, BECAUSE THE FIELD UNDER IT MOVED - the same lesson
// as b861, for the fourth time: a threshold is only meaningful against a distribution.
// This batch changed the distribution three times over (the bake normalises by min/max
// instead of clipping at the 0.5/99.5 percentiles, so the octave sum's span narrows and
// its median rises; the erosion now acts on the SHAPE, lowering the sum by up to 0.35
// before the cut; and CLOUD_RAMP_WIDTH is fixed rather than a fraction of the headroom),
// and the same 0.89 that gave 43.6% of the sky cloudy at coverage 0.6 gave 13.7% at the
// pack's new default of 0.4 - and 8.7% after the other two changes.
//
// 0.835 is solved on the rebuilt field for the acceptance the author set, 30-60% of the
// sky cloudy at coverage 0.4: measured 45%, with the gain unchanged at 0.29 and the
// travel coverage 0.1 / 0.2 / 0.4 / 0.6 / 0.9 -> 1.8 / 7.5 / 45 / 78 / 96% of the sky.
//
// NOTE: THIS IS NOT TUNING THE COVERAGE TO SOFTEN THE EDGE, which would put the coupling
// straight back. The slider still only moves the threshold; what moved is the threshold's
// datum, because the field it is a threshold on was rebuilt. Solved by
// Firmament-Programs/coverage_sweep.py and measured by edge_report.py and
// profile_check.py.
const float CLOUD_EDGE_BASE = 0.835;
const float CLOUD_EDGE_COVERAGE_GAIN = 0.29;

// ⚠️ HOW FAR THE WEATHER PUSHES THAT THRESHOLD DOWN IS NOW A PER-STYLE OPTION, not a
// constant here (2026-11-27). The two noise styles read
// `VOLUMETRIC_CLOUD_REALISTIC_RAIN_SHIFT` and `VOLUMETRIC_CLOUD_FANTASY_RAIN_SHIFT` and
// hand the value to `CloudNoiseDensity`, because the amount a fantasy cloud should gain in
// rain is a different judgement from the realistic one's and the author tunes the two
// separately. The default of both is 0.10.
//
// ⚠️ THE DECK THICKENS WITH THE WEATHER, and this is the term that does it. Rain in
// Minecraft ramps `rainStrength` from 0 to 1 over a few seconds when the weather changes,
// so with this shift the cloud closes in as the rain starts and opens again as it stops,
// instead of the volume sitting at one amount through every weather.
//
// NOTE: WHERE THE IDEA COMES FROM. Sundial-Lite multiplies its cloud amount by
// `1 + weatherStrength * CLOUD_REALISTIC_RAIN_INCREAMENT` (default 0.5), with
// `weatherStrength = wetness * smooth(rainfall > 0.01)`. Bliss blends between a clear-day
// coverage profile and a rainy one, chosen per day and passed through its scene controller
// - a whole architecture, not a term. This pack's own planar clouds already shift a
// threshold the same way (`cloudDensityEdge0 = 0.3125 - rainStrength * 0.25` in
// shaders.properties), so the volumetric layer follows the pack's own idiom rather than
// Sundial's: a shift on the threshold, driven by `rainStrength` directly. The blocky style
// does the same thing with `CLOUD_WETNESS` and two edges, which is why its weather arrives
// a minute late on purpose.
//
// ⚠️ RAIN AND THUNDER ARE THE SAME SIGNAL **HERE**, AND THEY ARE NOT THE SAME SIGNAL TO THE
// LOADER. `rainStrength` saturates at 1 for a shower and for a thunderstorm alike, so this
// thickening cannot tell them apart and does not try: both close the deck in by the same
// amount. That is a property of this term, not of the pack - Iris does expose a separate
// `thunderStrength` (non-zero only in a storm) and `lightningBoltPosition` (a bolt's position
// while it renders), and the difference between a shower and a storm is carried by the light:
// see LIGHTNING_FLASH in environment/sky.glsl and the ambient it adds. A batch that wanted a
// storm to thicken the deck further would read `thunderStrength` here instead of inventing a
// second rain ramp.
//
// ⚠️ THE DEFAULT IS MEASURED, NOT CHOSEN. Cloud share at coverage 0.4 on the shipped field,
// from _chain/_checks/_raincheck.py (the four criteria's own metric):
//
//     shift   0.05   0.08   0.10   0.12   0.15   0.20   0.25
//     half    55.9%  64.6%  69.7%  74.2%  80.1%  87.4%  92.2%
//     full    69.7%  81.8%  87.4%  91.4%  95.1%  98.4%  99.8%
//
// against 39.4% clear. 0.10 leaves a fifth of the sky open at full rain - overcast without
// being a lid - while 0.15 already reaches 95% and 0.25 is a solid slab, which is what the
// planar clouds' 0.25 shift is for and is too much for a layer that also has a thickness.

// How wide the ramp from empty sky to solid cloud is, in the units the octave sum is
// measured in - and therefore INDEPENDENT OF THE COVERAGE SLIDER.
//
// ⚠️ THIS WAS `max(CLOUD_SHAPE_CEILING - edge, 0.02) * CLOUD_RAMP_FRACTION`, a fraction of
// the headroom between the threshold and the top of the field, and that made one slider do
// two unrelated jobs: "how much of the sky has cloud" AND "how soft the edge is". The
// author reported hard edges after the coverage default came down from 0.6 to 0.4, and
// that is exactly what the coupling does - the ramp went 0.087 -> 0.058 as the slider came
// down, so the edge lost a third of its width at the same time as the sky got clearer. At
// the fantasy default of 0.2 it was 0.029, about seven of the 256 grey levels, which is a
// cut with dithering rather than a gradient.
//
// The value is solved against the field the bake actually produces (see build_volume in
// Firmament-Programs/volumetric_clouds/cloudfield/pw.py, which is what bakes the volume this reads) and
// against two constraints that pull opposite ways:
//
//   SOFT ENOUGH   an edge has to span about two view steps to be renderable as a slope at
//                 all - thickness / VOLUMETRIC_CLOUD_REALISTIC_STEPS = 62 blocks here - and
//                 the .bin/edge_report.py measurement of the field is the authority.
//   SOLID ENOUGH  a ramp wide enough to soften the edge must still leave the cloud a core
//                 that saturates. This is the opposite failure and it is the one that 0.16
//                 produced: the shape sum spans 0.57 to 0.88, so at coverage 0.4 nothing
//                 reached edge + 0.16, no sample saturated, and the layer came out as haze
//                 with a peak density of 0.5 rather than as cloud.
//
// Measured at coverage 0.4 with the final bake: edge 290 blocks median (p10 96), 13% of
// in-cloud samples above 0.99, cloud share 45%. See PLAN_cloud_edge_softness.md.
const float CLOUD_RAMP_WIDTH = 0.065;

// NOTE: DELETED WITH THE COUPLING (2026-11-27). `CLOUD_SHAPE_CEILING` was the top of the
// octave sum's own range (0.89, measured as its p99 when the ramp was a fraction of the
// headroom under it), and `CLOUD_RAMP_FRACTION` was how much of that headroom the ramp
// spanned. Both are the coupling restated: with the ramp fixed in field units there is no
// headroom to measure it against. The ceiling's job - the value a cloud's core reaches -
// is now done by CLOUD_RAMP_WIDTH and the saturation gate in edge_report.py, and the sum's
// p99 is printed by coverage_sweep.py whenever it needs to be known.

// Where the height gradient starts falling off towards the top of the layer.
//
// NOTE: THE GRADIENT IS A MULTIPLY HERE, NOT A THRESHOLD SHIFT, and that is a change
// of approach from batch 856 rather than a regression. 856 shifted the threshold so
// that the cloud converged at both ends; this multiplies, which is what the
// reference construction does, and the reason is that the shape already has its own
// vertical structure from the volume. The gradient's job is now only to make the
// deck flat at the bottom and rounded at the top.
const float CLOUD_BOTTOM_RAMP = 0.30;
const float CLOUD_TOP_START = 0.55;

// How hard the detail erodes the edge.
//
// NOTE: IT IS A LOWER BOUND ON A REMAP, so it can only ever remove cloud, and only
// where the density is lowest - the edge. Multiplying by the density instead, which
// batch 854 tried, is strongest where the cloud is thickest, which is the middle.
#define CLOUD_DETAIL_STRENGTH 0.35

// Where the layer drifts to, as a world offset.
vec3 CloudWorldOffset() {
	return vec3(CloudDrift().x, 0.0, 0.0);
}

// The shape and the detail, read from the volume.
//
// NOTE: BOTH WERE DELETED WITH THE READ PORT (2026-11-27), not because they were wrong
// but because they had no callers since the cloud shadow was removed in b877 and they
// read the volume in the OLD axis order. A dead function is harmless; a dead function
// that disagrees with the live read about which axis is up is how the next reader ends
// up copying the wrong one.

// The field the two noise styles share.
//
// NOTE: ONE FUNCTION FOR BOTH, and the styles differ in the numbers they pass it
// rather than in the construction - a fantasy cloud is not a different kind of
// cloud, it is the same cloud drawn differently.
//
// `hardness` compresses the ramp into a step afterwards. 0.0 is the realistic
// style's soft edge; 1.0 is a hard cut.
float CloudNoiseDensity(
	vec3 worldPos,
	float coverage,
	float scale,
	bool detailed,
	float hardness,
	int octaves,
	float octaveScale,
	float octaveFade,
	float octaveTwist,
	float rainShift
) {
	float bottom = CloudLayerBottom();
	float thickness = CloudLayerThickness();

	float heightFraction = (worldPos.y - bottom) / thickness;

	// Outside the layer there is no cloud. The gradient below converges to zero at
	// both ends by itself, so this is not what shapes the cloud - it is what keeps
	// the volume from being sampled at a height where the fraction is meaningless.
	if (heightFraction <= 0.0 || heightFraction >= 1.0) {
		return 0.0;
	}

	// NOTE: THE SCALE OPTION DIVIDES THE CELL, so turning it up makes bigger clouds
	// and fewer of them, which is what a player expects from a slider called "size".
	float cell = CLOUD_SHAPE_SPAN / CLOUD_VOLUME_CELLS * scale;

	vec3 drifted = worldPos + CloudWorldOffset();

	// The shape: the volume read `octaves` times, each read finer and turned, summed
	// with decreasing weight. See CloudShapeOctaves in lib/cloudTexture.glsl.
	float shape = CloudShapeOctaves(drifted, cell, octaves, octaveScale, octaveFade,
		octaveTwist);

	// The coverage, as a threshold on the shape, then a ramp of FIXED width: the slider
	// moves where the cut is, never how wide the transition is. See CLOUD_RAMP_WIDTH.
	//
	// NOTE: THE WEATHER IS A SECOND, INDEPENDENT TERM ON THE SAME THRESHOLD (2026-11-27).
	// The slider says how cloudy the climate is; the rain says how cloudy this hour is.
	// They are added rather than multiplied so that turning the coverage down still turns
	// the coverage down in a storm - what a player who slid it there is asking for.
	float edge = CLOUD_EDGE_BASE - coverage * CLOUD_EDGE_COVERAGE_GAIN
		- CLOUD_RAIN * rainShift;
	float ramp = CLOUD_RAMP_WIDTH;

	// The erosion, from a finer read of the same volume, and then the coverage.
	//
	// ⚠️ THE EROSION ERASES THE SHAPE, BEFORE THE THRESHOLD, NOT THE DENSITY AFTER IT
	// (2026-11-27), AND THAT IS THE FIX FOR "the edges are hard". Eroding the density
	// means `CloudRemap(density, detail * strength, 1.0)`, whose lower bound is an
	// absolute density: everything under it is deleted and everything over it is
	// stretched, so the sky-to-cloud transition comes out NARROWER than the ramp by
	// (1 - detail * strength) - measured on the CPU, 17% at the mean detail and 35% at
	// the top of it. The boundary the eye sees is then where the detail's own lattice
	// crosses that bound, which is a 200-block ragged step laid on top of the ramp.
	//
	// Applied to the SHAPE it can only MOVE THE LEVEL SET - the ramp behind it keeps the
	// width CLOUD_RAMP_WIDTH asks for, because the erosion carves the surface rather than
	// sharpening the gradient. Measured at coverage 0.4: median edge 144 -> 264 blocks,
	// in-cloud samples above 0.99 28% -> 3%.
	//
	// NOTE: ONLY FOR THE DETAILED READ. The shadow asks for the coarse one, and the fine
	// erosion costs a read it does not need - a cloud's shadow is a soft patch tens of
	// blocks across.
	float density;

	if (detailed) {
		// NOTE: THE SAME AXIS ORDER AS THE SHAPE READ, AND NO OFFSET (2026-11-27). The
		// instrument's detail read is (x, z, y) at 12,800 blocks with nothing added to
		// the position. The 31.7/17.3/43.1 that used to be here was this file's own way
		// of keeping the detail lattice off the shape's, and dropping it is the one thing
		// the port gives up: the instrument relies on the frequency ratio alone. If the
		// erosion ever reads as if it were laid out by the shape's own lattice, this is
		// the line that changed.
		float detail = CloudDetailPixel(
			vec3(drifted.x, drifted.z, drifted.y),
			CLOUD_DETAIL_SPAN / CLOUD_VOLUME_CELLS * scale);

		shape = CloudRemap(shape, detail * CLOUD_DETAIL_STRENGTH, 1.0);
	}

	density = CloudRemap(shape, edge, edge + ramp);

	// The height gradient: flat at the bottom, rounded at the top.
	float bottomRamp = CloudRemap(heightFraction, 0.0, CLOUD_BOTTOM_RAMP);
	float topRamp = CloudRemap(heightFraction, CLOUD_TOP_START, 1.0);

	density *= bottomRamp * (1.0 - topRamp);

	// The hardness, which compresses the ramp into a step.
	if (hardness > 0.0) {
		density = CloudRemap(density, 0.0, mix(1.0, 0.15, hardness));
	}

	return density;
}

// ---------------------------------------------------------------------------
// The single-body field: a baked distribution, and a distortion field on it (C1).
// ---------------------------------------------------------------------------
//
// ⚠️ THIS IS A DIFFERENT KIND OF FIELD, and the first two attempts at it were the old
// field wearing new clothes. The author's words for that: "the whole thing is trying to
// reach the old picture with the old parameters". What follows is not - it is
// Vibroscat's construction (lib/cloud/density.glsl:36-86) with this pack's uniforms,
// and the three things it does differently are the three things that were wrong.
//
// 1. COVERAGE IS A STRETCH, NOT A THRESHOLD. `(fetch - (1 - coverage)) / coverage`
//    maps the whole distribution into [0,1] and lets coverage decide how much of it
//    lands above zero. The old field's `remap(shape, edge, edge + ramp)` put a hard
//    cut and a fixed-width ramp on it: every cloud edge came out the same width, and
//    a threshold is a thing a distribution has to be re-solved against.
//
// 2. THE TOP FADE'S HEIGHT FOLLOWS THE LOCAL DENSITY. `1 - smoothstep(d*0.4,
//    d*0.5 + 0.5, h)` means a dense patch reaches higher up the column than a thin one.
//    THIS IS WHAT THE FIRST TWO ATTEMPTS MISSED AND WHY THE BANDS SURVIVED THEM: with
//    a fixed height ramp every column of the sky has the same vertical profile, so a
//    grazing ray integrates a constant for thousands of blocks and the deck smears
//    into parallel stripes. Rescaling the erosion's lower bound could not fix that,
//    because it only changed the value, not the fact that all columns agree.
//
// 3. THE EROSION IS SUBTRACTIVE AND READ IN ALTITUDE, not in height fraction:
//    `(base - noise*strength*exposure) / (1 - ...)`, with the noise coordinate's third
//    component the cloud's actual height in blocks, so the erosion cells do not stretch
//    with the layer.
const float CLOUD_FIELD_VORONOI_TILE = 666.7;  // blocks; one distortion cell is ~83
const float CLOUD_FIELD_EROSION_STRENGTH = 0.6;
const float CLOUD_FIELD_BOTTOM_RAMP = 0.20;

// How far apart the march's samples may be, in blocks, along the ray.
//
// ⚠️ THIS IS THE OTHER HALF OF THE BANDING FIX, and it lives here because it is a
// property of the field: a step longer than the field's own smallest feature cannot see
// it. A quarter of the layer (250 at the shipped 1,000) keeps three or four samples
// inside any cloud, which is where the difference between a cloud and a sheet is
// decided. The march grows its step with distance; with this it stops.
const float CLOUD_FIELD_TARGET_STEP = 250.0;

// The fewest samples a ray through the layer may take, however short it is.
const int CLOUD_FIELD_MIN_RAY_STEPS = 6;

float CloudFieldDensity(
	vec3 worldPos,
	float coverage,
	bool detailed,
	float hardness,
	float rainShift
) {
	float bottom = CloudLayerBottom();
	float thickness = CloudLayerThickness();

	float heightFraction = (worldPos.y - bottom) / thickness;
	if (heightFraction <= 0.0 || heightFraction >= 1.0) {
		return 0.0;
	}

	vec3 drifted = worldPos + CloudWorldOffset();

	// Rain pushes coverage towards full, rather than shifting a threshold: with a
	// stretch there is no threshold to shift.
	float rainCoverage = clamp01(CLOUD_RAIN * rainShift);
	float cov = mix(coverage, 1.0, rainCoverage);
	float floorValue = 1.0 - cov;

	float distribution = clamp01((CloudDistributionRead(drifted) - floorValue)
		/ max(cov, 1.0e-5));

	if (distribution < 0.001) {
		return 0.0;
	}

	float bottomRamp = smoothstep(0.0, CLOUD_FIELD_BOTTOM_RAMP, heightFraction);
	float topFade = 1.0 - smoothstep(distribution * 0.4,
		distribution * 0.5 + 0.5, heightFraction);
	float base = distribution * bottomRamp * topFade;

	float density = base;

	if (detailed) {
		float exposure = smoothstep(0.0, 0.5, heightFraction) * 0.6 + 0.4;
		float noise = CloudVoronoiRead(vec3(
			drifted.xz / CLOUD_FIELD_VORONOI_TILE,
			drifted.y / CLOUD_FIELD_VORONOI_TILE));
		float threshold = clamp01(noise * CLOUD_FIELD_EROSION_STRENGTH * exposure);
		density = clamp01((base - threshold) / max(1.0 - threshold, 1.0e-5));
	}

	if (hardness > 0.0) {
		density = CloudRemap(density, 0.0, mix(1.0, 0.15, hardness));
	}

	return density;
}

// The realistic field at a world position.
float CloudRealisticDensity(vec3 worldPos, bool detailed) {
#ifdef VOLUMETRIC_CLOUD_FIELD_OLD
	return CloudNoiseDensity(
		worldPos,
		VOLUMETRIC_CLOUD_REALISTIC_COVERAGE,
		VOLUMETRIC_CLOUD_REALISTIC_SCALE,
		detailed,
		0.0,
		VOLUMETRIC_CLOUD_REALISTIC_OCTAVES,
		VOLUMETRIC_CLOUD_REALISTIC_OCTAVE_SCALE,
		VOLUMETRIC_CLOUD_REALISTIC_OCTAVE_FADE,
		VOLUMETRIC_CLOUD_REALISTIC_OCTAVE_TWIST,
		VOLUMETRIC_CLOUD_REALISTIC_RAIN_SHIFT);
#else
	return CloudFieldDensity(
		worldPos,
		VOLUMETRIC_CLOUD_REALISTIC_COVERAGE,
		detailed,
		0.0,
		VOLUMETRIC_CLOUD_REALISTIC_RAIN_SHIFT);
#endif
}

// The same, for the shadow, at a fixed two octaves.
//
// NOTE: THE SHADOW DOES NOT FOLLOW THE OCTAVE OPTION, and that is deliberate. A
// cloud's shadow on the ground is a soft patch tens of blocks across; it does not
// resolve the finer octaves, and every surface program in the pack pays for this
// include. Two reads is where the shape stops changing and the cost keeps going.
float CloudRealisticDensityCoarse(vec3 worldPos) {
#ifdef VOLUMETRIC_CLOUD_FIELD_OLD
	return CloudNoiseDensity(
		worldPos,
		VOLUMETRIC_CLOUD_REALISTIC_COVERAGE,
		VOLUMETRIC_CLOUD_REALISTIC_SCALE,
		false,
		0.0,
		2,
		VOLUMETRIC_CLOUD_REALISTIC_OCTAVE_SCALE,
		VOLUMETRIC_CLOUD_REALISTIC_OCTAVE_FADE,
		VOLUMETRIC_CLOUD_REALISTIC_OCTAVE_TWIST,
		VOLUMETRIC_CLOUD_REALISTIC_RAIN_SHIFT);
#else
	// The shadow asks for the distribution alone: one read, no distortion, which is
	// the same trade the volume's coarse path makes (the octave count drops to two).
	return CloudFieldDensity(
		worldPos,
		VOLUMETRIC_CLOUD_REALISTIC_COVERAGE,
		false,
		0.0,
		VOLUMETRIC_CLOUD_REALISTIC_RAIN_SHIFT);
#endif
}

// The fantasy field at a world position.
//
// NOTE: THE SAME CONSTRUCTION AS THE REALISTIC ONE (batch 859), and deliberately so.
// The two styles differ in what is done with the field, not in how it is built. What
// makes this one fantasy is the hard edge and the outline, which are applied by the
// caller because they are properties of the picture rather than of the field.
float CloudFantasyDensity(vec3 worldPos, bool detailed) {
#ifdef VOLUMETRIC_CLOUD_FIELD_OLD
	return CloudNoiseDensity(
		worldPos,
		VOLUMETRIC_CLOUD_FANTASY_COVERAGE,
		VOLUMETRIC_CLOUD_FANTASY_SCALE,
		detailed,
		VOLUMETRIC_CLOUD_FANTASY_HARDNESS,
		VOLUMETRIC_CLOUD_FANTASY_OCTAVES,
		VOLUMETRIC_CLOUD_FANTASY_OCTAVE_SCALE,
		VOLUMETRIC_CLOUD_FANTASY_OCTAVE_FADE,
		VOLUMETRIC_CLOUD_FANTASY_OCTAVE_TWIST,
		VOLUMETRIC_CLOUD_FANTASY_RAIN_SHIFT);
#else
	return CloudFieldDensity(
		worldPos,
		VOLUMETRIC_CLOUD_FANTASY_COVERAGE,
		detailed,
		VOLUMETRIC_CLOUD_FANTASY_HARDNESS,
		VOLUMETRIC_CLOUD_FANTASY_RAIN_SHIFT);
#endif
}

// The fantasy field at two octaves, for the shadow. Same reasoning as the realistic
// one's: a shadow does not resolve the finer octaves.
float CloudFantasyDensityCoarse(vec3 worldPos) {
#ifdef VOLUMETRIC_CLOUD_FIELD_OLD
	return CloudNoiseDensity(
		worldPos,
		VOLUMETRIC_CLOUD_FANTASY_COVERAGE,
		VOLUMETRIC_CLOUD_FANTASY_SCALE,
		false,
		VOLUMETRIC_CLOUD_FANTASY_HARDNESS,
		2,
		VOLUMETRIC_CLOUD_FANTASY_OCTAVE_SCALE,
		VOLUMETRIC_CLOUD_FANTASY_OCTAVE_FADE,
		VOLUMETRIC_CLOUD_FANTASY_OCTAVE_TWIST,
		VOLUMETRIC_CLOUD_FANTASY_RAIN_SHIFT);
#else
	return CloudFieldDensity(
		worldPos,
		VOLUMETRIC_CLOUD_FANTASY_COVERAGE,
		false,
		VOLUMETRIC_CLOUD_FANTASY_HARDNESS,
		VOLUMETRIC_CLOUD_FANTASY_RAIN_SHIFT);
#endif
}

// ---------------------------------------------------------------------------
// The dispatcher.
// ---------------------------------------------------------------------------

// How much cloud there is at a world position, for whichever style is selected.
//
// This is the interface the march, the light march and the shadow all use. It is
// the only place that knows there is more than one style.
float CloudDensity(vec3 worldPos) {
	#if VOLUMETRIC_CLOUD_STYLE == 2
		return CloudRealisticDensity(worldPos, true);
	#elif VOLUMETRIC_CLOUD_STYLE == 3
		return CloudFantasyDensity(worldPos, true);
	#else
		return CloudBlockyDensity(worldPos);
	#endif
}

// The same field, sampled more cheaply, for the shadow.
//
// NOTE: WHY THE SHADOW GETS ITS OWN ENTRY POINT. The shadow is read once per lit
// pixel and it is a coarse thing - a cloud's shadow on the ground is a soft patch
// tens of blocks across - so it does not need the detail octaves, and paying for
// them in every surface program in the pack is exactly the cost batch 26 removed
// this include to avoid. The base field alone is what decides where the shadow
// falls; the detail only softens its edge, which the march already does.
//
// NOTE: The blocky style has no detail octaves at all, so its two entries are the
// same function. That is not an oversight: a cell is either cloud or not, and
// there is nothing in between to sample more cheaply.
float CloudDensityCoarse(vec3 worldPos) {
	#if VOLUMETRIC_CLOUD_STYLE == 2
		return CloudRealisticDensityCoarse(worldPos);
	#elif VOLUMETRIC_CLOUD_STYLE == 3
		return CloudFantasyDensityCoarse(worldPos);
	#else
		return CloudBlockyDensity(worldPos);
	#endif
}

#endif // CLOUD_DENSITY_INCLUDED
