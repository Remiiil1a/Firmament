// Steadfast is a fast and high-quality graphical overhaul for Minecraft (JE)
// Copyright (C) 2026 coderbot
//
// This program is free software: you can redistribute it and/or modify
// it under the terms of the GNU General Public License as published by
// the Free Software Foundation, either version 3 of the License, or
// (at your option) any later version.
//
// This program is distributed in the hope that it will be useful,
// but WITHOUT ANY WARRANTY; without even the implied warranty of
// MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
// GNU General Public License for more details.
//
// You should have received a copy of the GNU General Public License
// along with this program.  If not, see <https://www.gnu.org/licenses/>.

// Added 2026-09-13 by Remiiil1a for Firmament - v0.1 (edit of coderbot's Steadfast).

// The pack's own cloud layer, in three styles.
//
// Where this runs, and why there
// ------------------------------
// The march happens in the deferred pass (program/post/copy_and_fog.fsh), not
// where the sky is drawn. That is the first point at which the depth buffer is
// complete, which is what makes the layer possible at all: a sky pixel is a
// pixel with nothing in front of it, and "nothing in front of it" is exactly the
// condition the cloud layer needs, and it is also what lets the terrain occlude
// the layer rather than the other way round.
//
// The three styles
// ----------------
// BLOCKY (1) is a deck of cube-shaped cells, marched by grid traversal. It is the
// original and it is unchanged: the field is quantised to a grid before anything
// is sampled, the march walks cell boundaries rather than the ray's length, and
// once a cell is hit the rest of the layer is treated as a slab of that density.
// See the notes on BlockyClouds.
//
// REALISTIC (2) and FANTASY (3) are noise-built: a continuous field sampled at
// even steps along the ray, with a light march towards the sun at every step that
// has cloud in it. They share one march (NoiseClouds) because they differ in what
// the field looks like and what is done with the result, not in how the ray is
// walked. The field itself is in /environment/clouds/cloud_density.glsl, which the
// cloud shadow also reads - see the note there.
//
// Cost
// ----
// Per sky pixel: one noise fetch per cell crossed for BLOCKY, up to
// VOLUMETRIC_CLOUD_BLOCKY_STEPS of them, and none at all for rays that do not
// enter the layer. For the two noise styles it is one field evaluation per step,
// up to VOLUMETRIC_CLOUD_REALISTIC_STEPS, and each of those is several fetches -
// so the noise styles are several times the blocky one and their step count is
// the first thing to lower.
//
// The layer costs nothing on terrain: the shadow it casts is a separate, cheaper
// entry point in /environment/clouds/cloud_shadow.glsl.

#ifndef VOLUMETRIC_CLOUDS_INCLUDED
#define VOLUMETRIC_CLOUDS_INCLUDED

// The layer's shape and coverage, which the cloud shadow needs too.
//
// NOTE: They are in a file of their own because this one cannot be included by
// the shadow - see the note there. Batch 844 moved the three shape options out
// as well, after finding the shadow still reading a hard-coded 192 for the
// layer's height while the layer itself read the option.
//
// NOTE: AND IT COMES FIRST, BEFORE THE TEST BELOW (batch 851). The style selector
// lives in that file, and the test reads its value - so including it after the
// test would have the test see an undefined name and take the "not OFF" branch
// every time, which is an OFF position that does nothing.
#include "/environment/clouds/cloud_shape.glsl"

// Whether to draw this pack's cloud layer instead of Minecraft's.
//
// The vanilla cloud geometry is switched off in shaders.properties while this is
// on, so that the two do not end up drawn on top of each other.
//
// NOTE: AND IT IS OFF WHEN THE STYLE IS OFF (batch 851). The style selector has
// an OFF position, and choosing it has to mean "no clouds at all" rather than
// "this pack's clouds, drawn by the blocky path" - so this macro is what the
// selector turns off, and shaders.properties stops writing `clouds=off` with it.
// That is why the test is here rather than at every use: the two things that
// depend on it - the layer itself and the vanilla cloud removal - have to agree,
// and one definition is what makes them.
//
// NOTE: The comparison is on the macro's VALUE, which is why the option is a
// number list rather than a switch.
//
// NOTE: NUMBERS, NOT WORDS (batch 851). The first version used
// `[OFF BLOCKY REALISTIC FANTASY]` and the menu showed the raw word `BLOCKY`
// instead of a translated label - Iris's option list is a list of NUMBERS, and a
// word list is not one. Sundial does the same thing for the same reason:
// `#define CLOUD_TYPE 2 // [0 1 2]` with `value.CLOUD_TYPE.0=None`.
//
// NOTE: AN UNDEFINED STYLE MEANS OFF, NOT ON. The option is defined in
// cloud_shape.glsl, which is included immediately above, so an undefined name
// here means the option was turned off - Iris comments the `#define` out when the
// player picks a different value - and the layer must go with it.
#if defined(VOLUMETRIC_CLOUD_STYLE) && VOLUMETRIC_CLOUD_STYLE != 0
	#define VOLUMETRIC_CLOUDS
#endif
#ifdef VOLUMETRIC_CLOUDS
	// The actual removal of the vanilla clouds is in shaders.properties, as
	// `clouds=off`: that is a game setting rather than a shader one, and the
	// shader mod is the only thing that can change it.
#endif

// How many cells the blocky view-ray march may cross before giving up. This is
// the main cost control for that style: it is paid by every sky pixel, whether or
// not it finds a cloud, so lowering it is what to reach for first if the layer is
// expensive.
#define VOLUMETRIC_CLOUD_BLOCKY_STEPS 12 // [4 8 12 16 24 32]

// NOTE: VOLUMETRIC_CLOUD_SPEED is NOT defined here any more (batch 852). It moved
// to cloud_shape.glsl with the rest of the options the shadow also reads, because
// it is shared by all three styles and this file cannot be included by the shadow.

// Whether this program can run the march at all.
//
// The Voxy terrain programs are handed a fixed set of uniforms by the mod that
// calls them and no depth of this pack's, so the layer is not available there -
// see the same test in /environment/dimension.glsl.
#if !defined(EXTERNALLY_DEFINED_UNIFORMS)
	#define CLOUD_MARCH_AVAILABLE
#endif

// ⚠️ AND THE MARCH IS CUT WHEN ONLY THE SHADOW IS WANTED (batch 833).
//
// A surface program that multiplies the cloud shadow into its sunlight needs one
// number per pixel, not the picture - and compiling the whole march into every
// one of them costs a noise fetch none of them makes. That is exactly the reason
// batch 26 removed this file's include from diffuse.glsl, and the note there
// says so. So a program that defines CLOUD_SHADOW_ONLY gets the transmittance
// from /environment/clouds/cloud_shadow.glsl and this file compiles to nothing.
//
// The shape is Bliss's (dimensions/composite1.fsh:170 with
// lib/volumetricClouds.glsl:206), copied because it is the one piece of their
// architecture this pack's problem needs.
//
// ⚠️ The test is on CLOUD_MARCH_AVAILABLE alone, and the cut is made by
// cloud_shadow.glsl NOT defining it. Testing CLOUD_SHADOW_ONLY here instead
// would be a macro this file reads and never defines, which is what
// _check_shader_sources.ps1 reports as "tested in this program but defined
// elsewhere" - and it is right to: a program that includes this file without
// going through cloud_shadow.glsl would silently take the cut branch.
#if defined(CLOUD_MARCH_AVAILABLE)

// The field, the clock, the drift and the dimension test - all of which the cloud
// shadow reads from the same file, so that the layer and its shadow cannot
// disagree about where the clouds are.
#include "/environment/clouds/cloud_density.glsl"

// The offset the noise march starts its first sample at.
//
// NOTE: IT MOVES WITH THE FRAME NOW (batch 857), which is the whole of why the
// noise settles. See lib/cloudDither.glsl for what was wrong with a per-pixel
// offset alone.
#include "/lib/cloudDither.glsl"

// How much light a block of full-density cloud takes away, for the selected
// style. The blocky layer is twelve blocks thick and the realistic one is three
// thousand, so this is not one number - see CloudExtinction in cloud_shape.glsl.
#define CLOUD_EXTINCTION CloudExtinction()

// How many places along the sun's ray the blocky layer is read at, and so the
// number of times the loop below runs whether or not the segment needs that many.
// The step is a cell at most, so this is what bounds the cost of the light a cloud
// receives: four samples at 24 blocks each covers the length a sun ray crosses
// inside a twelve block layer at any sun angle worth looking at.
#define CLOUD_SUN_STEPS 4

// How fast the layer drifts, in blocks per GAME TICK (batch 822).
//
// Chosen to match the planar clouds, which move their sampling position by 0.04
// cloud heights per second - see cirrusCloudPlane - and a cloud height is about
// 192 blocks. The two layers therefore move together rather than against each
// other.
//
// ⚠️ THE UNIT IS TICKS NOW, AND THE NUMBER WAS DIVIDED BY TWENTY TO MATCH. The
// clock this is multiplied by is `CloudTime`, which used to be
// `frameTimeCounter` - seconds since the game was launched - and is now the
// world's own tick count, so that the layer is in step with the world rather than
// with the session. There are 20 ticks to a second, so the same physical speed is
// a number twenty times smaller.
//
// ⚠️ The division is HERE rather than in the option, and that is deliberate: the
// option is a MULTIPLIER on this constant, so dividing the constant keeps every
// value of the option meaning what it meant before. A player's saved settings
// therefore still describe the speed they chose.
//
// ⚠️ AND SINCE BATCH 853 IT IS NOT HERE EITHER - it is in cloud_density.glsl,
// because the shadow needs the same drift and this file is not on its include
// chain. The value is unchanged: 7.68 blocks/second = 0.384 blocks/tick. Measured
// in _chain/_team_bfog/drift_units_822.py.

// Light that bounces inside a cloud instead of passing straight through it.
//
// One pass of the light through the layer is what the transmittance of a cloud
// is: the fraction of the sun that reaches it without touching anything. The
// light that does touch something does not vanish, though - it scatters, and
// some of it comes out the far side, and out of the sides. Each further bounce
// has to cross less of the cloud than the last and carries less of the light
// than the last, so adding a few of them back is what keeps a thick cloud lit
// rather than letting it go black, while changing a thin one hardly at all.
//
// The octaves below are powers of the transmittance, which is the same thing as
// reducing the extinction: the light that crossed half as much cloud as the
// first pass is the square root of it. No exponentials, two multiplies each.
//
// It is deliberately not a phase function. What varies here is how much cloud
// the light is crossing, not which way it is going - and the direction is
// exactly what had to come out of this layer's lighting, see the note on
// CLOUD_BLOCKY_PHASE_FLAT. Nothing here may put it back.
// The three settings come first, and they have to: a macro is expanded where it
// is written, so the function below cannot be written above the bounds it counts
// to. (Same rule as the includes elsewhere in the pack - the preprocessor reads
// the file in order and nothing more.)
//
// How much of the bounces are used, against the flat transmittance the layer
// applies on its own. At zero this is the layer as it was.
//
// NOTE: ONE NAME BECAME TWO, BECAUSE THE TWO BRANCHES MEANT DIFFERENT THINGS BY IT.
// The blocky layer uses the value as the WEIGHT of a mix between its flat
// transmittance and the computed one: 1.0 is "computed entirely", 0.0 is "flat
// entirely". The noise styles ADD the bounces to a floor instead, so their value is
// a GAIN on the computed term and 0.0 still leaves the floor showing. One number
// drove both before, so the same slider position meant two different things
// depending on the style the user had picked.
#define CLOUD_BLOCKY_MULTIPLE_SCATTER 1.0 // [0.0 0.25 0.5 0.75 1.0]
#define CLOUD_NOISE_MULTIPLE_SCATTER 1.0 // [0.0 0.25 0.5 0.75 1.0]

// How many bounces to add up.
#define CLOUD_MULTIPLE_SCATTER_OCTAVES 2 // [1 2 3]

// What each bounce keeps of the one before it: how much of the light there is
// left, and how much of the cloud it has to cross. Halving both is what makes
// each octave the square root of the last.
#define CLOUD_MULTIPLE_SCATTER_FALLOFF 0.5 // [0.25 0.4 0.5 0.6 0.75]

float CloudMultipleScatter(float transmittance) {
	float total = 0.0;
	float weight = 1.0;
	float exponent = 1.0;
	float weightSum = 0.0;

	for (int i = 0; i < CLOUD_MULTIPLE_SCATTER_OCTAVES; i++) {
		total += weight * pow(transmittance, exponent);
		weightSum += weight;

		weight *= CLOUD_MULTIPLE_SCATTER_FALLOFF;
		exponent *= 0.5;
	}

	// Normalised, so that a cloud the light crosses freely still comes out at
	// the same brightness it always did: only what is being held back by the
	// cloud changes.
	return total / weightSum;
}

// What the blocky layer's direct light is multiplied by, in place of the phase
// function above.
//
// The phase function makes a cloud brighter or darker according to the angle
// between the direction it is being looked at from and the direction the light
// comes from - the bright rim around a cloud's lit side. The trouble is that
// that angle is what changes when the light hands over from the sun to the
// moon: the two sit in different parts of the sky, so the angle does not drift
// across the changeover, it reverses, and the phase function differed by a
// factor of forty between the two. A flat value has no angle in it, so there is
// nothing left there to jump.
//
// This is a deliberate trade rather than a fix: the layer loses the way its lit
// side used to stand out. It is one number, so it is also the dial for how
// bright the direct light on the clouds is at all.
//
// NOTE: THE TWO NOISE STYLES DO NOT USE THIS (batch 853). They have a light march
// that already varies with the sun's position, so a phase function adds to them
// instead of fighting them - see CLOUD_PHASE_G in cloud_shape.glsl.
//
// NOTE: THE NAME SAYS WHICH BRANCH SINCE THE SPLIT. It was `CLOUD_PHASE_FLAT`, which
// read like the counterpart of `CLOUD_PHASE_G` and sat beside it on the page; it is
// neither. `CLOUD_PHASE_G` is a Henyey-Greenstein asymmetry for the noise styles;
// this is the blocky layer's flat substitute for any phase function at all.
#define CLOUD_BLOCKY_PHASE_FLAT 1.10 // [0.00 0.05 0.10 0.15 0.20 0.25 0.30 0.35 0.40 0.45 0.50 0.55 0.60 0.65 0.70 0.75 0.80 0.85 0.90 0.95 1.00 1.05 1.10 1.15 1.20 1.25 1.30 1.35 1.40 1.45 1.50 1.55 1.60 1.65 1.70 1.75 1.80 1.85 1.90 1.95 2.00]

// How much light reaches the bottom of the layer, as a fraction of what reaches
// the top. What is above a cell shades it, so the underside of a cloud deck is
// darker than its top - the same thing Mellow's blocky clouds do, to both the
// ambient and the direct light, from 0.3 at the bottom of the layer to 1.0 at
// the top.
//
// 1.0 turns the falloff off and leaves the layer evenly lit.
#define CLOUD_LAYER_FALLOFF_BASE 0.25 // [0.00 0.05 0.10 0.15 0.20 0.25 0.30 0.35 0.40 0.45 0.50 0.55 0.60 0.65 0.70 0.75 0.80 0.85 0.90 0.95 1.00]

// What the blocky layer's direct light is multiplied by, in place of how much of
// it survives the cloud between the cell being shaded and the light.
//
// That fraction was the second thing that changed when the light handed over
// from the sun to the moon, for the same reason as the phase: it is measured
// along the line to the light, and that line points somewhere else afterwards.
// Taken out the same way, so that nothing in the layer's direct light depends
// on where the light is any more.
//
// What it costs is the difference between a thick cloud and a thin one: every
// cell is now lit by the same amount of light regardless of what stands between
// it and the sun. That is a flatter layer than before, deliberately.
//
// NOTE: ONE NAME BECAME TWO, AND NEITHER OF THEM IS THE OTHER ONE'S TWIN. In the
// blocky layer this number is the flat transmittance that the computed one is mixed
// TOWARDS, so it only shows through as `CLOUD_BLOCKY_MULTIPLE_SCATTER` falls below
// 1.0 - at the shipped 1.0 it is multiplied by zero and does nothing. In the noise
// styles it is an ADDITIVE FLOOR under the scattering term, so it shows at every
// setting, including the shipped one. Same number, different role; the names now say
// which is which.
#define CLOUD_BLOCKY_TRANSMITTANCE_FLAT 0.10 // [0.00 0.05 0.10 0.15 0.20 0.25 0.30 0.35 0.40 0.45 0.50 0.55 0.60 0.65 0.70 0.75 0.80 0.85 0.90 0.95 1.00]
#define CLOUD_NOISE_TRANSMITTANCE_BASE 0.10 // [0.00 0.05 0.10 0.15 0.20 0.25 0.30 0.35 0.40 0.45 0.50 0.55 0.60 0.65 0.70 0.75 0.80 0.85 0.90 0.95 1.00]

// ⚠️ BATCH 822 REMOVED A `frameTimeCounter` DECLARATION THAT STOOD HERE. The
// layer no longer reads it - it runs on the world's clock now, see CloudTime -
// and a uniform nothing reads is a uniform the duplicate check still counts.

// The pack's own cloud lighting, which already follows the sun, the moon, the
// time of day and the weather - see the "Cloud direct/ambient lighting" section
// of shaders.properties. Computing any of that here would be a second opinion
// that could disagree with the vanilla clouds the profiles can still use.
uniform vec3 cloudLightAmbient;
uniform vec3 cloudLightDirect;

// A diagnostic, on the same principle as the parallax one: paints the layer
// with the separate quantities its lighting is built from, so that a jump at a
// particular time of day can be attributed to one of them rather than guessed
// at. 0 is off and costs nothing - the branch below is compile-time.
//
// 1 - the direct light the layer is given, after everything that shapes it
// 2 - the fraction of that light which gets through the layer itself
// 3 - the phase function, ie, how much of it this viewing angle sees
//
// Each is written as `vec4(value, 1.0)`, so the value lands in R, G and B alike
// and alpha is one: there is no per-channel split to read. The three named
// quantities are all constants or uniforms except the first, so 2 and 3 paint a
// flat colour by construction and it is 1 that carries the picture. See the
// `#if defined(CLOUD_DEBUG) && CLOUD_DEBUG > 0` block in BlockyClouds.
#define CLOUD_DEBUG 0 // [0 1 2 3]

// The rest of the pack's cloud state. Declared only if the planar clouds are off,
// as they declare the same uniforms when they are on - nothing includes both,
// but a repeated declaration is an error, so the guard stays.
//
// ⚠️ THE NOISE STYLES NO LONGER READ THIS (batch 855). The blocky style still
// does, and it is the reason the declaration stays: a name that is declared
// sometimes and used always is the bug batch 853 spent a batch on, and removing
// this one would break the blocky path in exactly that way.
#ifndef CLOUDS_ENABLED
	uniform float cloudFade;
#endif

// The light direction, read out of view space against the world's axes.
//
// WHICH FORM BELOW IS EXACT DEPENDS ON HOW THE LOADER BUILDS shadowLightPosition,
// and nothing at run time can tell the two apart. The Iris trees in
// Iris_Source split cleanly: 1.20.1, 1.21.1 and 1.21.4 build it as a DIRECTION
// with w = 0, and the 1.21.11 tree - the one this pack's author runs, Iris 1.10.7
// in BATCH_LOG - builds it as a POSITION with w = 1. On that one the value carries
// gbufferModelView's translation column, and in a camera-relative modelview that
// column is the view bobbing's own offset: only the full 4x4 inverse takes it back
// out, while the 3x3 transpose leaves M3^T*b/100 behind - 0.03 to 0.3 degrees that
// swing with the walk. That is the same column, and the same argument, as
// sunPosition at composite1.fsh:1570.
//
// On a w = 0 loader the value holds no translation at all, the 3x3 transpose IS its
// exact inverse, and the 4x4 form would add |b|/100 to the light direction instead.
// Lengths cannot tell the two apart - both candidates are 100 blocks long to within
// half a block - so the loader's version is the only discriminator there is, and
// 1.10.0 is the threshold the trees support (1.21.4 ships Iris 1.8.x).
//
// The test is written so that BOTH answers are compiled and type-checked: with no
// loader macros defined it takes the w = 1 form, and a build that defines
// IRIS_VERSION below 1.10 takes the other. A test on MC_VERSION would leave one of
// the two never compiled here, which is how a version guard fails silently.
vec3 CloudLightWorld(vec3 lightView) {
#if !defined(IS_IRIS) || !defined(IRIS_VERSION) || IRIS_VERSION >= 11000
	// w = 1: a position. The fourth column is part of the value.
	return normalize((gbufferModelViewInverse * vec4(lightView, 1.0)).xyz);
#else
	// w = 0: a direction. The transpose is its exact inverse.
	mat3 view = mat3(gbufferModelView);
	vec3 lightDir = normalize(lightView);

	return vec3(
		dot(lightDir, view * vec3(1.0, 0.0, 0.0)),
		dot(lightDir, view * vec3(0.0, 1.0, 0.0)),
		dot(lightDir, view * vec3(0.0, 0.0, 1.0)));
#endif
}

// How much sunlight reaches `worldPos` without passing through the layer, where
// 1.0 is unobstructed and 0.0 is right behind a cloud.
//
// The layer uses this on itself: a cell is lit by how much light reaches it from
// the sun's side, which is what makes its top brighter than its underside and
// what stops a thick cloud from being lit the same as a thin one. It is not used
// to cast a shadow on the terrain - that is cloud_shadow.glsl, which is a separate
// entry point over the same field.
// ---------------------------------------------------------------------------
// The blocky style's march.
// ---------------------------------------------------------------------------

// NOTE: THE WHOLE BLOCKY MARCH IS COMPILED OUT WHEN ANOTHER STYLE IS SELECTED
// (batch 853). The dispatcher at the bottom of this file would be enough to make
// the right one RUN, and it is not enough to make the other one FREE: a function
// that is defined and never called is still compiled, and the blocky march is a
// grid traversal with a light march inside it. The style macros are in
// cloud_shape.glsl, next to the selector they are derived from.
#if defined(CLOUD_STYLE_BLOCKY)

float BlockyCloudTransmittance(vec3 worldPos, vec3 lightView) {
	if (!CloudDimension()) {
		return 1.0;
	}

	vec3 lightWorld = CloudLightWorld(lightView);

	// A light below the layer cannot be blocked by it from above, and a ray from a
	// point to a light that does not cross the layer is not blocked at all.
	//
	// Written as a fade across the horizon rather than a branch on it, because
	// this is one of the two places the layer's lighting used to step. The branch
	// returned before any of the geometry below ran, so a light crossing the
	// horizon switched this whole function between "the layer blocks it" and "the
	// layer does not" inside one frame. What makes that visible rather than
	// academic is that the light here is whichever of the sun and the moon is
	// higher (see shadowLightPosition at the call site), so crossing the horizon
	// is also when that switches bodies - direction and all.
	//
	// The crossing itself is still computed, with the elevation held just above
	// zero so that the divisions below stay finite; it is faded out of the result
	// instead of being skipped, so nothing steps as the light passes through.
	float lightAbove = smoothstep(-0.02, 0.02, lightWorld.y);

	if (lightAbove <= 0.0) {
		return 1.0;
	}

	vec3 lightCrossing = vec3(
		lightWorld.x, max(lightWorld.y, 0.02), lightWorld.z);

	float tBottom = (CloudLayerBottom() - worldPos.y) / lightCrossing.y;
	float tTop = (CloudLayerTop() - worldPos.y) / lightCrossing.y;
	float tEnter = min(tBottom, tTop);
	float tExit = max(tBottom, tTop);

	if (tExit <= 0.0 || tEnter > CloudFadeEnd()) {
		return 1.0;
	}

	tEnter = max(tEnter, 0.0);

	// Sampled a whole cell apart where the segment is long enough to need it, so
	// that the light cannot be walked past a cell between two samples, and
	// divided evenly where it is not. The loop runs a fixed number of times
	// either way, which is what keeps the cost of this predictable.
	//
	// Named sampleStep rather than step, because step is a GLSL built-in and a
	// variable of that name hides it for the whole function.
	float segment = tExit - tEnter;
	float sampleStep = min(CloudCellSize(), segment / float(CLOUD_SUN_STEPS));

	// The optical depth of everything the sun's light crosses on its way in.
	// Adding the cells up rather than keeping the densest one is what makes a
	// thick cloud darker than a thin one instead of both of them being equally
	// dark.
	//
	// The density is read a cell at a time, from the same quantised field the sky
	// layer is built of - so a cell's lit side and its shaded side meet at a hard
	// edge, which is the look the layer is made of. An earlier build averaged four
	// samples spread across the sun's ray instead, which softened that edge out to
	// about a cell's width. That was done to steady a shadow the layer cast on the
	// ground, and the ground shadow is gone (see BATCH_LOG.md §12.10), so the
	// softening only cost the look; this is the version before it.
	float tau = 0.0;

	for (int i = 0; i < CLOUD_SUN_STEPS; i++) {
		vec3 samplePos = worldPos
			+ lightCrossing * (tEnter + (float(i) + 0.5) * sampleStep);

		tau += CloudBlockyDensity(samplePos) * sampleStep;
	}

	// Faded in over the horizon rather than switched on at it - see above.
	return mix(1.0, exp(-tau * CLOUD_EXTINCTION), lightAbove);
}

// The blocky cloud layer as seen along a ray, ready to be composited over the sky:
// .rgb is the colour the layer is lit to in that direction and .a is how much of
// the sky it covers.
//
// `worldDir` is the direction of the ray and `cameraWorldPos` its origin, both
// in world space, and `lightView` is the direction the sun or moon is in, in
// view space, which is how the shader mod provides it and why it is read into
// the world here rather than passed that way. Zero is returned for a ray that
// cannot see the layer at all, which is most of them.
vec4 BlockyClouds(vec3 worldDir, vec3 cameraWorldPos, vec3 lightView) {

	if (!CloudDimension()) {
		return vec4(0.0);
	}

	// Turned into world axes for the reason given in CloudLightWorld above: the
	// direction the shader mod hands out has been through the inverse of the
	// camera's matrix, and that inverse is not quite the inverse of it while the
	// view is bobbing.
	vec3 lightWorld = CloudLightWorld(lightView);

	// The layer is entered from below by a ray going up and from above by one
	// going down, so both are marched - the entry and exit below already work
	// either way round, and the grid traversal does not care about the sign of
	// the direction.
	//
	// This used to reject every ray below the horizon, on the grounds that a ray
	// that is not going up cannot reach the layer from below. True, but it is
	// not the only way in: flown above the clouds, every ray points downwards,
	// so the whole layer was rejected up there and the sky below was empty. Only
	// a ray parallel to the layer never reaches it, and that is all this needs
	// to turn away.
	if (abs(worldDir.y) < 1.0e-6) {
		return vec4(0.0);
	}

	// Where the ray enters and leaves the layer. When the camera is inside the
	// layer the entry is the camera itself, which is what the clamp to zero
	// gives; when it is above the layer, looking down is what enters it and the
	// two distances are simply the other way round.
	float layerBottom = CloudLayerBottom();
	float layerThickness = CloudLayerThickness();

	float tBottom = (layerBottom - cameraWorldPos.y) / worldDir.y;
	float tTop = (layerBottom + layerThickness - cameraWorldPos.y) / worldDir.y;
	float tEnter = max(min(tBottom, tTop), 0.0);
	float tExit = min(max(tBottom, tTop), CloudFadeEnd());

	if (tEnter >= tExit) {
		return vec4(0.0);
	}

	// The march, in cell coordinates: one unit is one cell in the XZ plane, and
	// the ray's own length is the parameter being stepped along.
	float cellSize = CloudCellSize();
	vec3 entry = cameraWorldPos + worldDir * tEnter;
	vec2 drift = CloudDrift();
	vec2 planeOrigin = (entry.xz - drift) / cellSize;
	vec2 planeDir = worldDir.xz / cellSize;

	// A ray that is exactly axis-aligned has a zero component, and one divided
	// by that would be an infinity to carry around. Keeping the component
	// non-zero but absurdly small gives the same answer - that axis is simply
	// never the next boundary - without the infinity.
	vec2 safePlaneDir = sign(planeDir) * max(abs(planeDir), 1.0e-5);

	vec2 cell = floor(planeOrigin);
	vec2 cellStep = sign(planeDir);
	vec2 tDelta = abs(1.0 / safePlaneDir);
	vec2 tNext = (cell + max(cellStep, 0.0) - planeOrigin) / safePlaneDir;

	// Named marchDistance rather than distance, because distance is a GLSL
	// built-in and a variable of that name hides it for the whole function.
	float marchDistance = 0.0;
	float density = 0.0;

	for (int i = 0; i < VOLUMETRIC_CLOUD_BLOCKY_STEPS; i++) {
		density = CloudCellDensity(cell);

		if (density > 0.0) {
			break;
		}

		// Which boundary the ray reaches first, on either axis, and only that
		// one: stepping to both at once would cut the corner and skip the cells
		// in between.
		if (tNext.x < tNext.y) {
			cell.x += cellStep.x;
			marchDistance = tNext.x;
			tNext.x += tDelta.x;
		} else {
			cell.y += cellStep.y;
			marchDistance = tNext.y;
			tNext.y += tDelta.y;
		}

		if (marchDistance >= tExit - tEnter) {
			density = 0.0;
			break;
		}
	}

	if (density <= 0.0) {
		return vec4(0.0);
	}

	// How far the sight line travels inside the layer, which for a shallow angle
	// is a long way - the same reason a real cloud deck thickens towards the
	// horizon.
	//
	// This reads the layer's full thickness divided by |worldDir.y|, and it
	// does not know where the ray actually entered the layer. That is right for a
	// ray that crosses the whole slab (and it is why the deck thickens towards
	// the horizon), but it is wrong for any ray that does not: a ray that enters
	// through the top has less cloud below it than a full crossing, so the
	// underside seen when flying above the deck is given the same optical depth
	// as a ray climbing the full height from below. The value used is thickness
	// and not the entry/exit spans computed above.
	float slabLength = layerThickness / max(abs(worldDir.y), 1.0e-4);

	// Where on the sight line the layer was found, which decides how much of the
	// sky this part of it sees: the top of the layer is lit by it, the underside
	// is not.
	vec3 hitPos = entry + worldDir * marchDistance;
	float vertical = clamp((hitPos.y - layerBottom) / layerThickness, 0.0, 1.0);

	// How much of the sun survives the cloud between this cell and the sun,
	// which is what stops a thick cloud from being lit the same as a thin one.
	float sunTransmittance = BlockyCloudTransmittance(hitPos, lightView);

	#if defined(CLOUD_DEBUG) && CLOUD_DEBUG > 0
		// The three quantities the layer's lighting is made of, each on its own.
		// Whichever of them changes across a jump is the one to go and fix; the
		// other two are there so that a channel that does *not* change rules
		// itself out.
		if (CLOUD_DEBUG == 1) {
			return vec4(cloudLightDirect, 1.0);
		} else if (CLOUD_DEBUG == 2) {
			return vec4(vec3(CLOUD_BLOCKY_TRANSMITTANCE_FLAT), 1.0);
		} else {
			return vec4(vec3(CLOUD_BLOCKY_PHASE_FLAT), 1.0);
		}
	#endif

	// The sky's light, and the sun's, in the proportions the vanilla clouds use
	// - see cloudColor in shaders.properties, which is the ambient term plus
	// half the direct one.
	// Light falls off towards the bottom of the layer: what stands above a cell
	// shades it, so the underside of the deck is darker than its top.
	float layerLight = CLOUD_LAYER_FALLOFF_BASE
		+ (1.0 - CLOUD_LAYER_FALLOFF_BASE) * vertical;

	// The sun's share now knows how much cloud it had to cross. `sunTransmittance`
	// above is the one pass, and the octaves are the light that bounced inside
	// instead - so a cloud the light has to fight through stays lit by its own
	// scattering, and one the light crosses freely is unchanged.
	//
	// This is what CloudMultipleScatter is for, and it is the last thing the
	// layer's lighting was missing: the transmittance it uses below is a flat
	// value, which is what a thick cloud and a thin one used to be lit alike by.
	float scattered = CloudMultipleScatter(sunTransmittance);

	vec3 lit = layerLight * (
		cloudLightAmbient * mix(0.55, 1.0, vertical)
		+ cloudLightDirect * 0.5 * CLOUD_BLOCKY_PHASE_FLAT
			* mix(CLOUD_BLOCKY_TRANSMITTANCE_FLAT, scattered,
				CLOUD_BLOCKY_MULTIPLE_SCATTER));

	float tau = density * slabLength * CLOUD_EXTINCTION;
	float fade = 1.0 - smoothstep(
		CloudFadeStart(),
		CloudFadeEnd(),
		tEnter + marchDistance);

	// cloudFade is the pack's own cloud state: it is zero underwater, and it
	// follows the sunrise, so the layer is dimmer at the times of day the
	// vanilla clouds are.
	float alpha = (1.0 - exp(-tau)) * fade * cloudFade;

	return vec4(lit, alpha);
}

#endif /* CLOUD_STYLE_BLOCKY */

// ---------------------------------------------------------------------------
// The noise-built styles: realistic and fantasy.
// ---------------------------------------------------------------------------

// NOTE: AND THE SAME CUT FOR THIS ONE. The two noise styles share this march, so
// there is one copy of it rather than two - what differs between them is the
// field (cloud_density.glsl) and the two style-specific touches inside the loop.
#if defined(CLOUD_STYLE_NOISE)

// Henyey-Greenstein, the phase function a cloud scatters with.
//
// ⚠️ NORMALISED TWICE, AND BOTH ARE BATCH 854's DARKNESS FIX.
//
// First, the textbook form is
//
//     (1 - g^2) / (4 * PI * (1 + g^2 - 2g cos)^1.5)
//
// which integrates to 1 over the sphere - so its AVERAGE value is 1/(4 PI), about
// 0.08. Multiplying the sun's light by that makes every cloud eight percent as
// bright as it should be, which is exactly what the author saw: a dark grey mass
// that no amount of raising the light could rescue, because the light was being
// divided by forty before it arrived. Dropping the 4 PI fixes the scale.
//
// ⚠️ Second, and this is the one that matters for the picture: the function is
// then divided by its own value at cos = 0, so that a SIDE-LIT cloud comes out at
// exactly 1.0. Without that, the default g of 0.6 gave a side-lit cloud 0.40 - a
// sixty percent darkening applied to the commonest viewing angle there is, since
// the sun is beside the cloud most of the time. The author's "整体都非常暗淡" is
// that number.
//
// What the option then means is "how much brighter is a backlit cloud", not "how
// much darker is a side-lit one" - which is the useful direction, and the one that
// cannot make the whole sky dim.
//
// `cosTheta` is the cosine between the direction the light travels and the
// direction it is being looked at from, so +1 is looking straight into the sun.
float CloudPhase(float cosTheta, float g) {
	float g2 = g * g;

	// The value at cos = 0, which is what the result is normalised against.
	float side = (1.0 - g2) / pow(1.0 + g2, 1.5);

	float denominator = 1.0 + g2 - 2.0 * g * cosTheta;
	float phase = (1.0 - g2) / pow(max(denominator, 1.0e-4), 1.5);

	// NOTE: Clamped, because the forward lobe of a strong phase function reaches
	// tens of times the side-lit value and a single sample of it would blow the
	// cloud out to white. 4.0 keeps the silver lining without clipping the body.
	return min(phase / max(side, 1.0e-4), 4.0);
}

// The powder term: how much darker a cloud's thin parts are when the light is
// behind them.
//
// NOTE: THIS IS THE SINGLE MOST IMPORTANT TERM FOR MAKING A CLOUD READ AS A CLOUD
// (batch 854), and it is the one the first version was missing entirely. A cloud
// is not a uniformly lit solid: light entering a thin edge passes straight
// through, so the edge is DARK, while the thick middle scatters it back out and is
// bright. That inversion - dark rim, bright core, when backlit - is what the eye
// uses to read a cloud's shape.
//
// Without it, every cloud is a flat blob whose only shading is the light march,
// which varies slowly and reads as a gradient rather than as a form. That is
// exactly the author's report: "整个像一个大团块".
//
// The curve is the standard one (Schneider, Nubis): `1 - exp(-2 * density)`,
// which is 0 for empty space and approaches 1 for solid cloud.
float CloudPowder(float density) {
	return 1.0 - exp(-density * 2.0);
}

// How much light reaches a point inside the layer from the sun, by marching
// towards it.
//
// NOTE: THIS IS THE LIGHT MARCH, and it is what makes a noise-built cloud read as
// a body rather than as a flat shape. A blocky cell is lit by a handful of samples
// across a twelve-block layer; here the layer is three thousand blocks deep, so
// the march has to be longer and the answer is a gradient - the top of a cloud is
// bright, its underside is dark, and the transition is what the eye reads as
// volume.
//
// ⚠️ THE STEP GROWS GEOMETRICALLY (batch 854). The first version used a linear
// ramp, which spends most of its samples near the point and reaches only a short
// way into the cloud - so a thick cloud and a thin one came out the same, and the
// shading was flat. A geometric ramp reaches far enough to see the whole cloud
// while still resolving the part nearest the sample.
float NoiseCloudLightTransmittance(vec3 worldPos, vec3 lightWorld, int steps) {
	float thickness = CloudLayerThickness();

	// ⚠️ THIS IS HOW THE SHADED UNDERSIDE IS BUILT, so its reach is the whole point.
	// A cloud seen from below is lit only by light that has come through the cloud
	// above it, and that is a long path: with four samples reaching 71% of the layer
	// the underside got the average of four points and read evenly lit, which the eye
	// reads as thin - while the same cloud seen from above, where the sun arrives almost
	// directly, looked right.
	//
	// Six steps from 10% of the layer growing by 1.8 reach 413% of it, so nothing past
	// the near shell is missed. Sundial-Lite spends five samples here
	// (settings/CloudSettings.glsl:17) - the count is not the difference, the reach is.
	float stepLength = thickness * 0.10;

	float tau = 0.0;
	float distance = 0.0;

	// NOTE: THE WEIGHT IS THIS STEP'S LENGTH, NOT THE NEXT ONE'S. The loop used to
	// grow `stepLength` before weighing the sample, so every sample was measured with
	// the following step - and with a growth of 1.8 that made the whole optical depth
	// 1.8 times too large, darkening the interior of every cloud. Sundial-Lite weighs
	// and then grows (Cloud.glsl:183-194), which is also the physically sane order.
	for (int i = 0; i < steps; i++) {
		distance += stepLength;

		vec3 samplePos = worldPos + lightWorld * distance;

		tau += CloudDensityCoarse(samplePos) * stepLength;

		stepLength *= 1.8;
	}

	// Sundial's response, and it is the square root rather than the exponent that makes
	// a cloud read as a body: exp(-tau) saturates within a few blocks of entering the
	// cloud, so everything past the shell is equally black, while exp2(-sqrt(tau))
	// keeps a gradient across the whole middle of the optical range. With this layer's
	// extinction the two agree at a tau of about 1 and differ by a factor of seven at 10.
	return exp2(-sqrt(max(tau * CLOUD_EXTINCTION, 0.0)) * 1.44269502);
}

// The noise-built layer as seen along a ray.
//
// One march for both styles: they differ in the field (cloud_density.glsl) and in
// what is done with the result, not in how the ray is walked.
//
// ⚠️ AND IT HANDS BACK WHERE THE CLOUD WAS (batch 1037). `massDistance` is the
// transmittance-weighted mean distance of what absorbed - the depth the coverage
// actually came from - in blocks along the ray, and it is 0 wherever nothing
// absorbed. The temporal history needs it because it reprojects ONE world point,
// and until this batch that point was the shell's entry: a proxy for the cloud
// rather than the cloud, 2 to 4 times nearer than the mass it stands for. See
// cloud_composite.fsh and PLAN_b1037_cloud_anchor.md.
vec4 NoiseClouds(vec3 worldDir, vec3 cameraWorldPos, vec3 lightView,
	int stepsOverride, out float massDistance) {
	massDistance = 0.0;

	if (!CloudDimension()) {
		return vec4(0.0);
	}

	vec3 lightWorld = CloudLightWorld(lightView);

	if (abs(worldDir.y) < 1.0e-6) {
		return vec4(0.0);
	}

	float layerBottom = CloudLayerBottom();
	float layerThickness = CloudLayerThickness();

	// ⚠️ THE LAYER IS A SHELL, NOT A SLAB (batch 855).
	//
	// The old geometry was `t = (layerY - camY) / dir.y`, which is where a ray
	// crosses a horizontal PLANE. A plane has no far edge: it extends to the
	// horizon and beyond, so the only way to stop drawing it was to cut the march
	// at a fixed distance. That cut is what the author saw as the layer being
	// "boxed in" - below the angle at which the cut lands, the deck simply stops,
	// and the boundary is a line of constant elevation, which is a horizontal line
	// on screen.
	//
	// A shell between two radii has a far edge of its own. A ray leaving the
	// ground at a shallow angle meets the shell at a finite distance and leaves it
	// again, and the angle at which that stops happening is the angle at which the
	// ray is tangent to the shell - which is the horizon, not an arbitrary number.
	//
	// NOTE: THE ORIGIN IS THE CAMERA'S POSITION FROM THE PLANET'S CENTRE, and the
	// direction is the same unit vector. The two radii are the layer's floor and
	// ceiling, both measured from the centre - see CloudShellInner/Outer.
	vec3 shellOrigin = vec3(0.0, CLOUD_PLANET_RADIUS + cameraWorldPos.y, 0.0);

	// NOTE: THE HORIZONTAL COMPONENT IS KEPT AND THE VERTICAL ONE IS THE RAY'S
	// OWN. The shell is a sphere around the planet's centre, so the ray's azimuth
	// does not matter - only its elevation does. Building the direction this way
	// keeps the dot products below to one multiply each rather than a full 3D one.
	float horizontal = length(worldDir.xz);
	vec3 shellDir = vec3(horizontal, worldDir.y, 0.0);

	float tEnter = 0.0;
	float tExit = 0.0;

	if (!CloudShellSpan(shellOrigin, shellDir, tEnter, tExit)) {
		return vec4(0.0);
	}

	// NOTE: THE RAY MAY START INSIDE THE SHELL, which is the case when the camera
	// is above the layer's floor. CloudShellSpan returns a negative entry then,
	// and the march starts at the camera rather than behind it.
	tEnter = max(tEnter, 0.0);

	if (tEnter >= tExit) {
		return vec4(0.0);
	}

	// ⚠️ THE EARLY-OUT IS WHAT KEEPS THE SHELL AFFORDABLE (batch 855).
	//
	// Removing the fixed cut means rays that used to be rejected outright now
	// march - the ones just above the horizon, whose first sample is tens of
	// thousands of blocks away. Without this test they would cost a full march to
	// produce a cloud that is already fainter than the eye can see. The threshold
	// is the fade at the first sample: below one percent of full brightness there
	// is nothing to draw.
	//
	// NOTE: It is the FIRST sample's fade, not the entry distance, because the
	// fade is a length now. A ray that enters at 100000 blocks with a 30000-block
	// fade is at 3.6% and still worth marching; one that enters at 200000 is at
	// 0.1% and is not.
	float fadeDistance = CloudFadeDistance();

	if (exp(-tEnter / fadeDistance) < 0.01) {
		return vec4(0.0);
	}

	#if VOLUMETRIC_CLOUD_STYLE == 2
		int steps = VOLUMETRIC_CLOUD_REALISTIC_STEPS;
		int lightSteps = VOLUMETRIC_CLOUD_REALISTIC_LIGHT_STEPS;
	#else
		int steps = VOLUMETRIC_CLOUD_FANTASY_STEPS;
		int lightSteps = VOLUMETRIC_CLOUD_FANTASY_LIGHT_STEPS;
	#endif

	// NOTE: A CALLER MAY OVERRIDE THE VIEW COUNT, which is how the panorama gets its own
	// (see CloudPanoramaSteps). 0 means "use the option", and that is what the screen passes,
	// so the screen's march is untouched.
	//
	// ⚠️ THE LIGHT COUNT IS NOT OVERRIDDEN, AND THAT IS DELIBERATE. Its reach is not linear in
	// its count: the light march starts at a tenth of the layer and grows by 1.8 a step, so six
	// steps reach 413% of the layer while three reach 60%. Halving it would truncate the sun path,
	// understate tau and leave a cloud that is brighter and flatter than the one overhead - which
	// is exactly what a reflection must not do, because it is compared against the sky beside it.
	if (stepsOverride > 0) {
		steps = stepsOverride;
	}

	// b1026: EQUAL STEPS OVER THE REMAINING SEGMENT (was: step = max(MIN_STEP,
	// distance*STEP_GROWTH), count capped). The geometric form covered only the
	// first ~64 blocks of a 16-step march from inside the layer, so a horizontal
	// ray inside the deck sampled almost nothing - raising STEPS or lowering
	// GROWTH could not help. The Sundial/Vibroscat form divides the whole
	// remaining interval by the count, so an inside-camera ray re-derives fine
	// steps from its short chord. The count now follows the STEPS option as a
	// cap over ceil(len/target): short in-layer chords still spread over it,
	// long chords are bounded by the cap the option has always meant.
	float segmentLength = tExit - tEnter;
	int stepCount = int(clamp(ceil(segmentLength / CLOUD_TARGET_STEP), 1.0, float(steps)));
	float stepLengthEq = segmentLength / float(stepCount);

	// The dither, which is what stops the fixed step count from showing as bands.
	//
	// ⚠️ AND IT MOVES WITH THE FRAME NOW (batch 857). Bayer8 of the pixel alone is
	// the same value at the same pixel every frame, so a temporal filter averages
	// the same alias rather than a sequence of different ones - the noise is
	// permanent instead of something the filter removes. See lib/cloudDither.glsl.
	//
	// NOTE: THE OPTION IS A BOOLEAN SINCE 2026-11-27, so it is read with `#ifdef` rather
	// than compared against a value. That is not a style choice: the loader only treats a
	// name as a boolean option if some shader tests it with #ifdef or #ifndef, and a name
	// it does not recognise is a row that never appears in the menu.
	//
	// NOTE: THE OPTION NOW SELECTS THE BLUE-NOISE VOLUME (v1.1.0 step 1). Bayer8 is
	// an 8x8 grid, so at this step count its alias is a lattice the eye can find, and
	// a lattice is exactly what a low-frequency blue mask does not have. `CloudDither`
	// and its irrational walk stay, unchanged, for the option being off.
	#ifdef VOLUMETRIC_CLOUD_DITHER
		float dither = CloudDitherBlue(gl_FragCoord.xy);
	#else
		float dither = CloudDither(gl_FragCoord.xy, false);
	#endif

	// The phase, computed once for the whole ray: the angle between the light and
	// the view does not change along it.
	float cosTheta = dot(lightWorld, worldDir);
	float phase = CloudPhase(cosTheta, CLOUD_PHASE_G);

	// NOTE: THE PHASE IS FADED TO ISOTROPIC AS THE LIGHT CROSSES THE HORIZON, and
	// that is what removes the sunset step. lightWorld is the mod's
	// shadowLightPosition, which Iris SWAPS between the sun and the moon at the
	// moment the sun passes elevation zero, and the two bodies are exactly antipodal -
	// so cosTheta negates on one tick and a Henyey-Greenstein phase steps by an order
	// of magnitude. Measured at 0.6: 4.00 to 0.387, a 10.3x change in one frame.
	//
	// Both bodies are at y ~ 0 at that instant, so bs(lightWorld.y) is the distance
	// from the handover and is the one quantity that cannot step through it. Fading the
	// phase's deviation from 1.0 over the first 0.08 of it makes the swap invisible
	// while leaving the phase untouched in full daylight, which is the only time it
	// does anything useful.
	//
	// NOTE: THE ALTERNATIVE IS TO DROP THE PHASE, and that is what Sundial-Lite does -
	// its clouds have no phase function at all and get their angular response from the
	// atmosphere. That is a bigger change than this bug needs, and it is on the list.
	phase = mix(1.0, phase, smoothstep(0.0, 0.08, abs(lightWorld.y)));

	float transmittance = 1.0;
	vec3 scattered = vec3(0.0);

	// Batch 1037: the mass depth, weighted by exactly what the coverage is made of -
	// `absorbed * transmittance`, the same product that goes into `scattered` - and
	// sampled at each step's MIDPOINT rather than at the dithered sample position.
	// The midpoint is the part that matters: the dither moves every step within its
	// own step every frame, and an anchor that follows it would jitter in screen
	// space for no reason, which is the one thing a reprojection must not do.
	float centroidWeighted = 0.0;

	// ⚠️ ONE PHASE PER PIXEL PER FRAME, APPLIED AS A FRACTION OF EACH STEP (b1008).
	//
	// The march used to offset the whole ray once, `tEnter + stepLength * dither`, which is a
	// RIGID TRANSLATION: the far samples moved by the same absolute amount as the near one,
	// which is a fraction of the FIRST step and a much smaller fraction of their own. They
	// barely moved between frames and the shells survived a temporal filter.
	//
	// ⚠️ AND GIVING EVERY STEP ITS OWN PHASE (b1007) WAS WORSE, IN A WAY THE PICTURE SHOWED
	// AND THE ARITHMETIC EXPLAINS. The gap between two consecutive samples is
	// `s_i(1 - u_i) + s_(i+1) u_(i+1)`, so with INDEPENDENT phases it runs from zero to
	// `s_i + s_(i+1)` - 2.06 steps measured on a 5 degree ray from the ground. At that angle a
	// step is about 1080 blocks and the layer is 1000, so a two-step gap is a hole wider than
	// the whole layer: those columns read no cloud at all while their neighbours did. The step
	// sequence is a smooth function of the view angle, so the holes lined up in rows, and
	// raising the step count could not help - the gap is measured in steps, not in blocks.
	//
	// One phase keeps the reach and restores the spacing. `sample = d_i + s_i * u` gives a gap
	// between `s_i` and `s_(i+1)`, which is 1.00 to 1.06 steps for this growth, while the
	// offset is still proportional to the step - so every sample sweeps its own step over the
	// frame cycle and the far ones move a thousand blocks. Measured by step_geometry.py.
	//
	// NOTE: WITH VOLUMETRIC_CLOUD_DITHER OFF `dither` no longer changes per frame, so the
	// pattern is static - no flicker, which is what the option promises. Both paths share
	// this code on purpose.
	//
	// ⚠️ THE VARIABLE IS `stepPhase` AND NOT `phase`, AND THAT NAME IS THE WHOLE b1007/b1008 STORY.
	// `phase` is the Henyey-Greenstein phase function, computed once for the ray above. A local
	// of the same name inside this loop does not fail to compile - it SHADOWS the outer one, so
	// `cloudLightDirect * phase * powder` quietly multiplied the direct light by a random number
	// in [0,1) instead of by the phase function. The clouds were being lit by the dither.
	//
	// That is the rows of dashes the author photographed, and it is why they survived b1008:
	// nothing about where the samples were placed was ever wrong, so every measurement of
	// sample placement agreed with itself while the lighting was a random number.
	float distance = tEnter;

	for (int i = 0; i < steps; i++) {
		float stepLength = stepLengthEq;

		if (distance + stepLength > tExit) {
			stepLength = tExit - distance;

			if (stepLength <= 0.0) {
				break;
			}
		}

		float stepPhase = dither;
		vec3 samplePos = cameraWorldPos + worldDir * (distance + stepLength * stepPhase);

		float density = CloudDensity(samplePos);

		if (density > 0.0) {
			// How much of the sun reaches this sample.
			float sunTransmittance = NoiseCloudLightTransmittance(
				samplePos, lightWorld, lightSteps);

			// The light that bounced inside the cloud instead of passing
			// through it, which is what keeps a thick cloud lit rather than
			// black.
			float multiple = CloudMultipleScatter(sunTransmittance);

			// How far up the layer this sample is, which decides how much of the
			// sky's light reaches it: the top of a cloud sees the sky, the
			// underside does not.
			float vertical = clamp(
				(samplePos.y - layerBottom) / layerThickness, 0.0, 1.0);

			float layerLight = CLOUD_LAYER_FALLOFF_BASE
				+ (1.0 - CLOUD_LAYER_FALLOFF_BASE) * vertical;

			// ⚠️ THE POWDER TERM, which is what makes a cloud read as a form
			// rather than as a blob (batch 854). See CloudPowder.
			//
			// It is applied to the DIRECT light only, and that is deliberate: the
			// sky's light comes from every direction at once, so there is no
			// "behind" for it to be thin against. Applying it to the ambient term
			// as well would darken the whole cloud rather than its edges.
			float powder = CloudPowder(density);

			// The direct light is the phase function scaled by the powder term.
			// The two multiply rather than add because they answer different
			// questions: the phase says how much of the sun this ANGLE sees, and
			// the powder says how much of it this DEPTH lets through.
			vec3 direct = cloudLightDirect * phase * powder
				* (CLOUD_NOISE_TRANSMITTANCE_BASE
				+ multiple * CLOUD_NOISE_MULTIPLE_SCATTER);

			vec3 lit = layerLight * (
				cloudLightAmbient * mix(0.55, 1.0, vertical) + direct);

			// The fantasy style's outline: the shell of the cloud is darkened,
			// which draws a line round the silhouette.
			//
			// NOTE: It is applied to the LIGHT rather than to the alpha, because
			// an outline that changed the coverage would move the shape. What it
			// darkens is the part of the cloud that is on its way in from
			// nothing, which is exactly the boundary.
			#if VOLUMETRIC_CLOUD_STYLE == 3
				float shell = 1.0 - smoothstep(0.0, 0.45, density);
				lit *= 1.0 - shell * VOLUMETRIC_CLOUD_FANTASY_OUTLINE;
			#endif

			// The standard front-to-back compositing: this step's contribution is
			// what it absorbs, and what it does not absorb carries on.
			//
			// ⚠️ THE FADE IS APPLIED HERE, PER SAMPLE (batch 855). It used to be
			// one number for the whole column, chosen from where the ray entered
			// the layer - so a distant deck was uniformly dimmed rather than
			// thinning with distance, and the number changed with the ray's
			// elevation alone, which drew a horizontal band across the sky.
			//
			// NOTE: It multiplies the ABSORPTION rather than the colour, so a
			// faded sample contributes less light AND less opacity - which is what
			// makes the far part of the layer read as thinner cloud rather than as
			// darker cloud. Fading the colour alone would leave a grey wall.
			float sampleFade = exp(-distance / fadeDistance);

			float absorbed = (1.0 - exp(-density * stepLength * CLOUD_EXTINCTION))
				* sampleFade;

			scattered += lit * absorbed * transmittance;

			centroidWeighted += (distance + stepLength * 0.5) * absorbed * transmittance;

			transmittance *= 1.0 - absorbed;

			// Nothing behind this can be seen, so there is nothing left to pay
			// for.
			if (transmittance < 0.01) {
				break;
			}
		}

		distance += stepLength;
	}

	float alpha = 1.0 - transmittance;

	if (alpha <= 0.0) {
		return vec4(0.0);
	}

	// The weighted mean, which telescopes to `centroidWeighted / alpha` because
	// alpha IS the sum of those weights: `transmittance` starts at 1 and each step
	// multiplies it by `1 - absorbed`, so `1 - transmittance` is the sum of
	// `absorbed * transmittance` over the steps.
	massDistance = centroidWeighted / max(alpha, 1.0e-4);

	// NOTE: THE COLUMN-WIDE FADE IS GONE (batch 855), and so is the `cloudFade`
	// multiplier that stood beside it.
	//
	// `cloudFade` is the pack's own cloud state - zero underwater, and a quarter to
	// a half of full brightness depending on the sunrise. It was written for the
	// vanilla-shaped clouds, where a quarter opacity is a thin veil over a sky that
	// is already drawn. On a three-thousand-block layer it caps the whole deck at
	// 25% opacity at noon, which is why the noise behind it always showed through:
	// the layer could never be solid enough to hide its own aliasing.
	//
	// The underwater case it also covered is handled at the call site, which does
	// not draw the layer at all when the eye is in water.

	// The colour is the scattered light normalised by the coverage, because
	// `scattered` is already premultiplied by how much was absorbed - and the
	// caller mixes with `alpha`, so it wants the colour of the cloud itself.
	vec3 colour = alpha > 0.0 ? scattered / max(1.0 - transmittance, 1.0e-4) : vec3(0.0);

	return vec4(colour, alpha);
}

#endif /* CLOUD_STYLE_NOISE */

// The panorama's own view count: half the style's, floored so a low-tier preset cannot drive it
// to something absurd. The panorama is read by rough water and glass reflections at 512x256, where
// the samples the screen spends are invisible - it is the same march, asked for fewer samples.
//
// NOTE: THE STYLE TEST IS THE SAME ONE NoiseClouds MAKES, so the panorama halves whichever count
// the selected style actually marches. NOTE: ONLY THE VIEW COUNT. See the note on the override.
int CloudPanoramaSteps() {
	#if VOLUMETRIC_CLOUD_STYLE == 2
		int steps = VOLUMETRIC_CLOUD_REALISTIC_STEPS;
	#else
		int steps = VOLUMETRIC_CLOUD_FANTASY_STEPS;
	#endif

	// b1028: full count again (was halved). With the tile accumulating per texel the
	// extra samples cost ~3-6% of cloud reads and the silhouette no longer aliases.
	return steps;
}

// The layer, in whichever style is selected.
//
// This is the only entry point the deferred pass calls. The int is an override:
// 0 keeps the style's own option, which is what the screen passes.
//
// `massDistance` is the depth the layer's coverage came from, or 0 where the style
// marches no noise at all - the blocky style has no history to anchor, so its
// answer is whatever the caller already uses for "no cloud depth".
vec4 VolumetricClouds(vec3 worldDir, vec3 cameraWorldPos, vec3 lightView,
	int stepsOverride, out float massDistance) {
	massDistance = 0.0;

	#if defined(CLOUD_STYLE_NOISE)
		return NoiseClouds(worldDir, cameraWorldPos, lightView, stepsOverride,
			massDistance);
	#else
		return BlockyClouds(worldDir, cameraWorldPos, lightView);
	#endif
}

#endif /* CLOUD_MARCH_AVAILABLE */

#endif /* VOLUMETRIC_CLOUDS_INCLUDED */
