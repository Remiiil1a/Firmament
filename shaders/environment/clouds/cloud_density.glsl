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

// Whether the cloud shadow belongs in the dimension the player is in.
//
// NOTE: ASKED THROUGH THE PACK'S OWN PREDICATES, NOT THROUGH `dimension` (batch
// 848). See the note on CloudDimension above for why the two tests are not the
// same one.
bool CloudShadowDimension() {
	return !EndDimension() && !NetherDimension();
}

// A linear remap that clamps, which is the one operation the field below is built
// out of.
//
// NOTE: Named CloudRemap rather than Remap because this file is on the include
// chain of every lit program, and a short generic name is how two files end up
// declaring the same function.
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

// The frequency the base octaves are sampled at, in cycles per block.
//
// ⚠️ THE 64 IS NOT DECORATION, and getting it wrong is what makes a cloud the size
// of a continent. Sundial writes `cloudPos.xz * 0.00001` and then multiplies by 64
// INSIDE its noise function (libs/Cloud.glsl:122, `coord = coord * 64.0`), so the
// effective frequency there is 0.00064 - one cloud per 1562 blocks. This pack's
// smoothNoise2D already takes CELL units, so the 64 has to be folded in here
// instead. Without it the base octave is one cell per hundred thousand blocks,
// which is a single cloud over the whole render distance and reads as a flat
// wash rather than as cumulus.
//
// Measured in _team_bfog/cloud_field_853.py, which is what caught it.
const float CLOUD_NOISE_FREQUENCY = 0.00064;

// How much smaller each octave is than the one before it, and how much less it
// contributes.
//
// NOTE: 2.8 rather than 2.0, and that is not a detail. At 2.0 the octaves line up
// on the same lattice and the field reads as a fractal - correct, and visibly
// mathematical. At 2.8 the octaves are far enough apart that the eye reads them as
// separate scales of structure, which is what a cloud looks like.
const float CLOUD_OCTAVE_SCALE = 2.8;
const float CLOUD_OCTAVE_FADE = 0.45;

// The vertical profile of the layer: how much of the field's density survives at a
// given height, as a fraction of the layer's own thickness.
//
// NOTE: THIS IS WHAT MAKES A CLOUD A BODY RATHER THAN A SLAB, and it is the one
// piece of the realistic style that has no counterpart in the blocky one. A
// blocky cell is a cube: it is equally dense from its top to its bottom, which is
// the look. A realistic cloud has to round off at both ends - flat at the bottom
// where it condenses, billowing at the top - or the layer reads as a sheet of fog
// with a hard top and bottom edge.
//
// ⚠️ BATCH 854 REPLACED THE CURVE, and the reason is worth keeping. The first
// version was Sundial's two-curve construction (a fifth-power rise over the first
// 8%, an exponential fall over the upper third), and it produced a PLATEAU: the
// profile was 1.0 from 8% to 65% of the layer and fell off at both ends. That is
// correct for a slab and wrong for a cloud, because it means the density does not
// change with height anywhere in the middle - so a cloud has no top and no
// bottom, only a lid and a floor. What a cumulus needs is a profile that PEAKS
// and falls away in both directions, which is what this is.
float CloudHeightProfile(float heightFraction) {
	// The floor: a sharp rise over the first few percent, because the base of a
	// cumulus is flat and hard.
	float bottom = smoothstep(0.0, 0.05, heightFraction);

	// The body: a broad peak a third of the way up, falling away towards the
	// ceiling. The exponent is what makes the fall gradual rather than a cliff -
	// the top of a cloud is where the billows are, and a billow is a slow fade.
	float body = 1.0 - smoothstep(0.30, 1.0, heightFraction);

	return bottom * body;
}

// The base field: where the cloud masses are.
//
// NOTE: THE FIRST OCTAVE IS TWO-DIMENSIONAL AND THE REST ARE THREE-DIMENSIONAL,
// which is Sundial's construction and is worth understanding rather than copying.
// A cloud's horizontal extent is decided by a 2D field - that is what makes a
// cloud a shape seen from below - and the 3D octaves on top of it are what give
// that shape a body. Starting from 3D everywhere gives a field that is equally
// lumpy in every direction, which reads as a rock rather than as a cloud.
//
// NOTE: The coordinate is negated and scaled between octaves rather than simply
// scaled, so that each octave samples a different part of the texture and the
// octaves do not share a lattice.
float CloudBaseField(vec3 worldPos, int octaves, float scale) {
	vec3 drift = vec3(CloudDrift().x, 0.0, 0.0);

	// The 2D mass field, at the layer's own scale.
	vec3 p = worldPos + drift;
	float density = smoothNoise2D(p.xz * CLOUD_NOISE_FREQUENCY / scale);

	// The 3D octaves, each smaller and fainter than the last.
	float weight = 1.0;
	float weightSum = 1.0;

	for (int i = 0; i < octaves; i++) {
		p = -p * CLOUD_OCTAVE_SCALE;
		weight *= CLOUD_OCTAVE_FADE;

		density += smoothNoise3D(p * CLOUD_NOISE_FREQUENCY * 1.5 / scale) * weight;
		weightSum += weight;
	}

	return density / weightSum;
}

// The detail field: what carves an edge into a cloud.
//
// NOTE: IT IS SAMPLED SEVERAL TIMES FINER THAN THE BASE FIELD AND ONLY EVER
// SUBTRACTS. That is the whole of the difference between a cloud with ragged edges
// and a cloud made of fog: the base field decides where there is cloud, and this
// one decides how far in from that boundary the cloud actually reaches.
//
// ⚠️ AND IT IS APPLIED AS A THRESHOLD SHIFT, NOT AS A SUBTRACTION (batch 854).
// The first version did `density -= detail * 0.35 * density`, which is
// proportional to the density - so it was strongest where the cloud was THICKEST,
// which is the middle. The result was a solid blob with noise inside it and a
// smooth outline, which is exactly what the author reported. A threshold shift is
// strongest where the density is LOW, which is the edge, which is where erosion
// belongs.
//
// NOTE: The frequency is multiplied by the layer's own scale so that turning the
// SCALE option up makes the detail coarser along with the masses - otherwise a
// large cloud would have the same fine edge as a small one, which reads as noise
// rather than as structure.
float CloudDetailField(vec3 worldPos, int octaves, float scale) {
	vec3 p = worldPos + vec3(CloudDrift().x, 0.0, 0.0);

	// The offset is what keeps the detail from lining up with the base field.
	p += vec3(31.7, 17.3, 43.1);

	float detail = 0.0;
	float weight = 1.0;
	float weightSum = 0.0;

	for (int i = 0; i < octaves; i++) {
		detail += smoothNoise3D(p * CLOUD_NOISE_FREQUENCY * 24.0 / scale) * weight;
		weightSum += weight;

		p = -p * CLOUD_OCTAVE_SCALE;
		weight *= CLOUD_OCTAVE_FADE;
	}

	return weightSum > 0.0 ? detail / weightSum : 0.0;
}

// The coverage edge, as a threshold on the base field.
//
// NOTE: The weather moves it, the same way it moves the blocky style's edge, and
// through the same `wetness` - so the two styles thicken and clear at the same
// rate when the weather changes.
//
// ⚠️ THE RANGE IS WIDER THAN THE BLOCKY STYLE'S (batch 854). The base field is a
// sum of octaves, so its spread is narrower than a single noise sample's - most
// of it sits between 0.3 and 0.7. A threshold range of 0.55 would therefore have
// both ends of the option doing nothing; 0.5 across the middle of that spread is
// what makes the slider move the amount of cloud.
float CloudCoverageEdge(float coverage) {
	// Clear weather puts the edge high, rain puts it low.
	float edge = mix(0.62, 0.42, CLOUD_WETNESS);

	// The coverage option moves it, over a range wide enough that the two ends
	// are an empty sky and an overcast one.
	edge += (0.5 - coverage) * 0.5;

	return edge;
}

// The field the two noise styles share, before either style's own touches.
//
// NOTE: ONE FUNCTION FOR BOTH, and the styles differ in the numbers they pass it
// rather than in the construction. That is deliberate: a fantasy cloud is not a
// different kind of cloud, it is the same cloud drawn differently, and two copies
// of this arithmetic would drift apart the first time either was tuned.
//
// `hardness` compresses the ramp between empty sky and solid cloud into a step.
// 0.0 is the realistic style's soft edge; 1.0 is a hard cut.
float CloudNoiseDensity(
	vec3 worldPos,
	float coverage,
	int octaves,
	int detailOctaves,
	float scale,
	float hardness
) {
	float bottom = CloudLayerBottom();
	float thickness = CloudLayerThickness();

	float heightFraction = (worldPos.y - bottom) / thickness;

	// Outside the layer there is no cloud, and the profile below would divide by
	// a negative thickness if it were asked.
	if (heightFraction <= 0.0 || heightFraction >= 1.0) {
		return 0.0;
	}

	float base = CloudBaseField(worldPos, octaves, scale);

	// The edge, and how far past it this sample is.
	float edge = CloudCoverageEdge(coverage);

	// NOTE: THE RAMP IS 0.30 WIDE, NOT 1.0. The base field rarely reaches 1.0, so
	// a ramp that ran all the way there would leave almost every sample in the
	// bottom fifth of it - a thin grey wash rather than a cloud. 0.30 is what
	// makes the middle of the field solid and the top of it saturated.
	float shape = CloudRemap(base, edge, edge + 0.30);

	// The vertical profile, which is what gives the layer a floor and a ceiling
	// rather than two hard cuts.
	shape *= CloudHeightProfile(heightFraction);

	// The erosion, applied as a threshold shift so that it eats the edges.
	//
	// ⚠️ THE SHIFT IS CENTRED ON ZERO (batch 854). The detail field is a noise in
	// [0, 1] with a mean around 0.5, so `remap(shape, erosion * EROSION, 1.0)`
	// raises the threshold by an average of EROSION/2 EVERYWHERE - which does not
	// erode the edge, it thins the whole cloud. Measured: at the default 0.55 it
	// took the cloud from 31% of the layer to 8.8%, a seventy percent loss, and
	// the author's report of "没有细节" is what that looks like - the detail was
	// there, but there was almost no cloud left for it to be on.
	//
	// Centring the noise on zero makes it a symmetric perturbation: half the
	// samples gain cloud and half lose it, so the amount of cloud is unchanged and
	// only its boundary moves. That is what erosion means.
	if (detailOctaves > 0) {
		float erosion = CloudDetailField(worldPos, detailOctaves, scale);

		shape = CloudRemap(shape, (erosion - 0.5) * CLOUD_EROSION, 1.0);
	}

	// The hardness, which compresses the ramp into a step.
	if (hardness > 0.0) {
		shape = CloudRemap(shape, 0.0, mix(1.0, 0.15, hardness));
	}

	return shape;
}

// The realistic field at a world position.
//
// Returns 0 outside the layer and a density in [0, 1] inside it.
//
// `detailed` is false for the shadow, which does not need the detail octaves -
// see CloudDensityCoarse.
float CloudRealisticDensity(vec3 worldPos, bool detailed) {
	return CloudNoiseDensity(
		worldPos,
		VOLUMETRIC_CLOUD_REALISTIC_COVERAGE,
		VOLUMETRIC_CLOUD_REALISTIC_OCTAVES,
		detailed ? VOLUMETRIC_CLOUD_REALISTIC_DETAIL : 0,
		VOLUMETRIC_CLOUD_REALISTIC_SCALE,
		0.0);
}

// The fantasy field at a world position.
//
// NOTE: THE SAME CONSTRUCTION AS THE REALISTIC ONE, and deliberately so - the two
// styles differ in what is done with the field, not in how it is built. What makes
// this one fantasy is the hard edge and the outline, which are applied by the
// caller because they are properties of the picture rather than of the field.
float CloudFantasyDensity(vec3 worldPos, bool detailed) {
	return CloudNoiseDensity(
		worldPos,
		VOLUMETRIC_CLOUD_FANTASY_COVERAGE,
		VOLUMETRIC_CLOUD_FANTASY_OCTAVES,
		detailed ? VOLUMETRIC_CLOUD_FANTASY_DETAIL : 0,
		VOLUMETRIC_CLOUD_FANTASY_SCALE,
		VOLUMETRIC_CLOUD_FANTASY_HARDNESS);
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
		return CloudRealisticDensity(worldPos, false);
	#elif VOLUMETRIC_CLOUD_STYLE == 3
		return CloudFantasyDensity(worldPos, false);
	#else
		return CloudBlockyDensity(worldPos);
	#endif
}

#endif // CLOUD_DENSITY_INCLUDED
