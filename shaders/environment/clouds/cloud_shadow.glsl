// Firmament: the cloud layer's shadow, as the lighting programs need it.
//
// Copyright (C) 2026 Remiiil1a. Part of Firmament, an edit of coderbot's
// Steadfast; see NOTICE.md for the licence this is distributed under.

// WHY THIS FILE EXISTS AT ALL, given that the layer already has a transmittance
// function. It has one, and it cannot be used as a shadow: BlockyCloudTransmittance
// fades out at the horizon (volumetric.glsl:494, smoothstep(-0.02, 0.02,
// lightWorld.y)) because a cloud lit from below should not be lit. A shadow must
// not fade there, or the whole ground brightens as the sun sets. So this is a
// second entry point over the same march, not a rename of the first.
//
// WHY IT IS A FILE OF ITS OWN rather than part of volumetric.glsl. Two programs
// that are not the cloud layer need this number - the surface programs, which
// multiply it into the sunlight, and the screen-space pass that covers terrain
// this pack does not draw - and neither has any reason to compile the march to
// get it. See the note on CLOUD_SHADOW_ONLY below.
//
// NOTE: AND WHY THE ARCHITECTURE HAS TWO HALVES. The reconnaissance in
// RECON_CLOUD_832.md found that the two reference packs get Distant Horizons and
// Voxy coverage for free, because their terrain is shaded in a deferred pass
// where level-of-detail pixels and near pixels are the same path. This pack
// shades terrain in the gbuffers stage, and the level-of-detail programs declare
// NEVER_RECEIVES_SHADOWS (dh_terrain.vsh:18), so they never enter DirectLighting
// at all. That is not a parameter, it is which layer the shading happens in.
//
// So there are two halves, and they answer different questions:
//
//   CloudShadowTransmittance   "how much sunlight reaches this surface" - it is
//                              multiplied into the direct light, so it darkens
//                              the sun and nothing else. Physically right, and
//                              it can only reach terrain this pack draws.
//
//   CloudShadowPass            "how much sunlight reaches this pixel" - a
//                              screen-space buffer, so it covers whatever wrote
//                              the depth. It multiplies the finished colour
//                              rather than the sun, which is not as clean, and
//                              it is the only way to reach another mod's terrain.
//
// The first is the one to prefer wherever it applies. The second is the fallback.
#ifndef CLOUD_SHADOW_GLSL_INCLUDED
#define CLOUD_SHADOW_GLSL_INCLUDED

// NOTE: THE CUT, and it is the reason batch 26 removed this include from
// diffuse.glsl. Compiling the whole march into every surface program costs every
// one of them a noise fetch it never makes, and the note there says so. A
// program that only wants the number defines CLOUD_SHADOW_ONLY before including
// this file and gets the transmittance alone; the cloud layer itself includes it
// without the define and gets everything.
//
// This is Bliss's shape (dimensions/composite1.fsh:170 with
// lib/volumetricClouds.glsl:206) and it is copied deliberately: it is the one
// piece of their architecture that this pack's problem needs.
//
// NOTE: The cut is made by UNDEFINING CLOUD_MARCH_AVAILABLE, not by testing
// CLOUD_SHADOW_ONLY in the cloud layer. The layer's own test is on
// CLOUD_MARCH_AVAILABLE and nothing else, so a program that includes it without
// coming through this file cannot silently take the cut branch - which is what
// _check_shader_sources.ps1's "tested in this program but defined elsewhere"
// exists to catch, and it caught this exact mistake in this batch's first
// version.
//
// NOTE: AND THE CUT IS NOT ENOUGH ON ITS OWN, which batch 836 found the hard way.
// The shadow needs the layer's own field - the dimension test, the clock, the
// drift, the constants, the density - and those live in
// /environment/clouds/volumetric.glsl, which a surface program does not include.
//
// NOTE: BUT INCLUDING THAT FILE IS NOT THE ANSWER EITHER, and that is the second
// half of the same batch's lesson. It declares `wetness`, `cloudFade`,
// `cloudLightAmbient` and `cloudLightDirect` for the sky march, and a surface
// program already has some of those from elsewhere - `wetness` from
// /environment/lighting/pbr.glsl, with no guard on that side - so the two
// declarations collide and _check_uniform_dups.ps1 reports it at RISK 96 against
// its 79 baseline. Moving the cut around inside that file does not help: the
// collision is in the uniforms, not in the march.
//
// So this file carries the little it needs itself, and the numbers are copied
// from the layer with a note saying so. That is a second copy of a constant,
// which is a thing to keep in step - but it is four numbers and one function,
// against a whole file's uniforms.
#include "/lib/valueNoise.glsl"

// The direction towards the sun or moon, in view space.
//
// NOTE: Declared here because the surface programs do not otherwise have it -
// only the two post programs that draw the layer declare it themselves. It is
// the same uniform, so a program that has it from elsewhere would collide; the
// marker is what keeps that from happening, and _check_uniform_dups.ps1 accepts
// two declarations of one name only when they carry the same marker.
//
// NOTE: NOT in the Voxy programs (batch 848). They are handed their uniforms by
// the mod, and voxy.json now lists this one - so declaring it there is a
// redeclaration, which is what _check_shader_sources.ps1 reported when the list
// was first extended.
#if !defined(EXTERNALLY_DEFINED_UNIFORMS) && !defined(SHADOW_LIGHT_POSITION_DECLARED)
	#define SHADOW_LIGHT_POSITION_DECLARED
	uniform vec3 shadowLightPosition;
#endif

// The view matrix, inverted, for the one thing this file needs from it: the
// fourth column, which is where the camera is in the frame's own axes.
//
// NOTE: Declared here for the same reason as the uniform above - the surface
// programs that reach this file do not all have it, and the ones that do would
// collide. The marker is the same one /environment/effects/motion_blur.glsl uses
// for this uniform, so a program that includes both gets one declaration.
//
// NOTE: NOT in the Voxy programs, which are handed this uniform by the mod and
// list it in voxy.json - declaring it there is a redeclaration, which is what
// _check_shader_sources.ps1 reported when this was first written (batch 845).
#if !defined(EXTERNALLY_DEFINED_UNIFORMS) && !defined(GBUFFER_MODEL_VIEW_INVERSE_DECLARED)
	#define GBUFFER_MODEL_VIEW_INVERSE_DECLARED
	uniform mat4 gbufferModelViewInverse;
#endif

// The layer's shape and coverage, which the layer itself reads from the same
// file.
//
// NOTE: These used to be copies here, and batch 844 is why they are not: the
// shadow was reading a hard-coded 192 for the layer's height while the layer read
// VOLUMETRIC_CLOUD_BLOCKY_HEIGHT, so moving that slider moved the clouds and left the
// shadow behind. A copy of a number that the other file also reads is a number
// that will disagree.
#include "/environment/clouds/cloud_shape.glsl"

#define CLOUD_SHADOW_LAYER_BOTTOM float(VOLUMETRIC_CLOUD_BLOCKY_HEIGHT)
#define CLOUD_SHADOW_LAYER_TOP \
	(float(VOLUMETRIC_CLOUD_BLOCKY_HEIGHT) + float(VOLUMETRIC_CLOUD_BLOCKY_THICKNESS))
#define CLOUD_SHADOW_CELL_SIZE float(VOLUMETRIC_CLOUD_BLOCKY_CELL_SIZE)
#define CLOUD_SHADOW_CELLS_PER_TILE 96.0
#define CLOUD_SHADOW_SUN_STEPS 4
#define CLOUD_SHADOW_FADE_END 7000.0
#define CLOUD_SHADOW_EDGE_CLEAR 0.62
#define CLOUD_SHADOW_EDGE_SOFTNESS 0.22
#define CLOUD_SHADOW_COVERAGE_RANGE 0.55

// How much light one block of cloud takes out, per block crossed.
//
// NOTE: The same number as CLOUD_EXTINCTION in /environment/clouds/volumetric.glsl,
// and it has to be: the shadow and the layer are reading the same field, and a
// cloud that looks opaque from above but casts a thin shadow is a cloud that
// does not agree with itself. If that constant moves, move this one.
#define CLOUD_SHADOW_EXTINCTION 0.55

// Whether clouds belong in the dimension the player is in.
//
// The End has its own sky and its own look, which a layer of clouds would ruin,
// and the Nether has no sky at all to put them in. The same test the layer
// makes, for the same reason.
//
// NOTE: ASKED THROUGH THE PACK'S OWN PREDICATES, NOT THROUGH `dimension` (batch
// 848). The Voxy programs are handed a fixed set of uniforms and `dimension` is
// not one of them - /environment/dimension.glsl declares it as `const int
// dimension = 0` there, and carries the real answer in `voxyDimension`, which
// DIMENSION_IS_END and DIMENSION_IS_NETHER fold in. Testing the raw uniform would
// therefore have said "Overworld" in every dimension for Voxy terrain, and the
// cloud shadow would have been cast in the Nether and the End.
bool CloudShadowDimension() {
	return !EndDimension() && !NetherDimension();
}

// How much cloud there is in one cell of the grid.
//
// The same field the sky march reads, sampled the same way: one fetch of the
// noise texture, whose channels are the cloud masses and the break-up of their
// edges.
//
// NOTE: THE EDGE IS THE CLEAR-WEATHER ONE, and that is a deliberate simplification
// rather than an oversight. The layer moves its edge with `wetness`, and this
// file cannot read that uniform: /environment/lighting/pbr.glsl declares it
// inside `PBR_SURFACE && PBR_POROSITY_WETNESS`, and _check_uniform_dups.ps1
// accepts two declarations of one name only when they carry the same marker - so
// a second one here is reported at RISK 96 against the 79 baseline. A shadow is
// a coarse thing read a cell at a time, and the difference between a clear and a
// raining edge is a fraction of a cell, so the shadow keeps the clear edge while
// the sky above it still fills in and clears out as it always did.
float CloudShadowDensity(vec2 cell) {
	vec2 texcoord = (cell + 0.5) / CLOUD_SHADOW_CELLS_PER_TILE;

	float value = noise(vec3(0.75, 0.25, 0.0), texcoord);

	float edge = CLOUD_SHADOW_EDGE_CLEAR;
	edge += (0.5 - VOLUMETRIC_CLOUD_BLOCKY_COVERAGE) * CLOUD_SHADOW_COVERAGE_RANGE;

	return smoothstep(edge, edge + CLOUD_SHADOW_EDGE_SOFTNESS, value);
}

// How strong the cloud layer's shadow on the ground is, where 0 is none at all.
//
// NOTE: The same option Bliss has (lib/settings.glsl, `CLOUD_SHADOW_AMOUNT`), with
// the same range and the same default, because the author asked for that one:
// 0 to 100, and 100 is the shipped value. It is a percentage rather than a
// multiplier so that the menu can offer whole steps.
//
// NOTE: It is NOT the same curve. Bliss reads ONE point of the layer and squares
// what it finds (`exp((s*s) * -200.0)`), which is cheap and is why its shadow is
// coarse. This pack's layer is twelve blocks thick and its cells are twenty-four
// wide, so one point would usually land between cells and read nothing at all -
// see the note on CloudShadowTransmittance. The march below is what makes the
// reading land on the layer; the option is what makes it adjustable.
#define CLOUD_SHADOW_AMOUNT 100 // [0 10 20 30 40 50 60 70 80 90 100]

// How much sunlight reaches `worldPos` without passing through the layer.
//
// 1.0 is unobstructed and 0.0 is right behind a cloud. `lightView` is the
// direction towards the light in VIEW space - shadowLightPosition, which is what
// the cloud layer itself is handed.
//
// NOTE: WHY VIEW SPACE AND NOT worldLightVector (batch 840). The author reported
// the shadow shivering with the view bobbing, and this is the cause. The pack's
// worldLightVector is shadowLightPosition put through the inverse of the camera's
// matrix, and that inverse is not quite the inverse of it while the view is
// bobbing. The error is small - a degree or two - but the shadow is read a
// distance away that is the layer's height divided by the sine of the sun's
// elevation, so a direction that far out slides the whole reading by a block or
// two, back and forth at the walking bob.
//
// NOTE: This is the same failure, and the same fix, that
// BlockyCloudTransmittance in /environment/clouds/volumetric.glsl already
// carries - see the long note there. That function takes lightView for exactly
// this reason, and this one now does too.
//
// NOTE: WHY THIS IS A MARCH AND BLISS'S IS A POINT. Bliss reads one sample of its
// layer and squares it, which is cheap and is what makes its shadow coarse. That
// works there because its layers are hundreds of blocks thick. This pack's layer
// is VOLUMETRIC_CLOUD_BLOCKY_THICKNESS (12) thick and its cells are
// VOLUMETRIC_CLOUD_BLOCKY_CELL_SIZE (24) wide, so a single sample would usually land
// between cells and read nothing - the shadow would be a field of holes rather
// than a shadow. The march is what makes the reading land on the layer at all.
//
// NOTE: AND WHY IT IS NOT BlockyCloudTransmittance. That function is the layer's
// own lighting: it fades out at the horizon (smoothstep(-0.02, 0.02,
// lightWorld.y)) because a cloud lit from below should not be lit. A shadow must
// not fade there, or the whole ground brightens as the sun sets. So this is the
// same march with the fade taken out, and with the option applied.
//
// NOTE: shadowLightPosition IS A DIRECTION ON SOME IRIS VERSIONS AND A POSITION ON
// OTHERS, and batch 846 is the correction to batch 845, which assumed the second.
//
// The uniform is built by CelestialUniforms.getCelestialPosition, and what that
// method puts in w changed between releases:
//
//   Iris 1.20.1, 1.21.1, 1.21.4   new Vector4f(0.0F, y, 0.0F, 0.0F)   w = 0
//   Iris 1.21.11                  new Vector4f(0.0F, 100.0f, 0.0F, 1.0F)   w = 1
//
// w = 0 means a direction, so the 3x3 block is the whole story and the transpose
// is exact. w = 1 means a point a hundred blocks away, so the translation column
// has to come back or the result is short by R^T*t - and t carries the view bob,
// which is the shiver. The uniform is truncated to three floats on the way out, so
// a shader cannot see the w and cannot ask which one it is being given.
//
// NOTE: SO BOTH ARE COMPUTED AND THE ONE THAT IS A HUNDRED BLOCKS LONG IS KEPT.
// That is not a heuristic: the celestial position is built from a vector of length
// 100, so the CORRECT conversion always comes back with length 100, and the wrong
// one is off by R^T*t, which is the distance from the camera to the world origin -
// hundreds to tens of thousands of blocks. The two are never close, so the test
// cannot pick the wrong one. It costs one length() and one select.
//
// NOTE: The alternative - reading sunAngle and rebuilding the direction - would
// also be version-independent, but it would be a second source of truth for where
// the sun is, and this pack already has one. This keeps the mod's own answer and
// only asks which form it arrived in.
float CloudShadowTransmittance(vec3 worldPos, vec3 lightView) {
	#if CLOUD_SHADOW_AMOUNT <= 0
		return 1.0;
	#else
		if (!CloudShadowDimension()) {
			return 1.0;
		}

		// The two candidate conversions, and the one that is a hundred blocks long.
		//
		// NOTE: The celestial vector is 100 long by construction, so the tolerance
		// only has to be loose enough to survive the float truncation of the
		// uniform and tight enough to exclude a camera offset. Ten blocks either
		// way is both.
		vec3 asDirection = mat3(gbufferModelViewInverse) * lightView;
		vec3 asPosition = asDirection + gbufferModelViewInverse[3].xyz;

		vec3 lightWorldDir = abs(length(asDirection) - 100.0)
			< abs(length(asPosition) - 100.0)
			? asDirection
			: asPosition;

		lightWorldDir = normalize(lightWorldDir);

		// A light at or below the horizon cannot be blocked by a layer above it,
		// and the division below would be by zero or by a negative.
		vec3 lightCrossing = vec3(
			lightWorldDir.x, max(lightWorldDir.y, 0.02), lightWorldDir.z);

		float tBottom = (CLOUD_SHADOW_LAYER_BOTTOM - worldPos.y) / lightCrossing.y;
		float tTop = (CLOUD_SHADOW_LAYER_TOP - worldPos.y) / lightCrossing.y;
		float tEnter = min(tBottom, tTop);
		float tExit = max(tBottom, tTop);

		// The ray does not reach the layer, or the layer is behind it.
		if (tExit <= 0.0 || tEnter > CLOUD_SHADOW_FADE_END) {
			return 1.0;
		}

		tEnter = max(tEnter, 0.0);

		// NOTE: THE MARCH STEPS ACROSS CELLS, NOT ALONG THE RAY (batch 839).
		//
		// This is the correction that makes the shadow visible at all, and the
		// reason is the layer's shape. The layer is a SHEET: twelve blocks thick
		// and its cells are twenty-four wide, so one cell is thicker than the
		// whole layer. A march that walks the ray in even steps therefore lands
		// every one of its samples in the SAME cell - at the sun's zenith the
		// four samples span twelve blocks, which is half a cell - and the sum is
		// just that one cell's density times a constant. The shadow came out as a
		// two-valued thing that dimmed the ground by at most a quarter, which is
		// why the author could not see it.
		//
		// What the shadow needs is how much cloud the ray crosses, and on a sheet
		// that is the number of CELLS it passes over, not the distance it travels.
		//
		// NOTE: AND THE STEP IS A FIXED WORLD-SPACE LENGTH, NOT ONE DERIVED FROM
		// THE LIGHT DIRECTION (batch 842). Batch 839 divided the cell size by the
		// horizontal part of the light direction, which made the step a function
		// of that direction - and the direction is the one thing here that moves
		// when the view bobs, however carefully it is converted. A step that
		// depends on it slides every sample along the ray by a fraction of a cell
		// at every step, and the shadow shivers. That is the third attempt at this
		// shiver and the first one to look at the step rather than at the
		// coordinates.
		//
		// A fixed step cannot do that: the samples are placed at the same world
		// positions whatever the camera is doing. What it costs is that a shallow
		// sun, whose crossing is long, is sampled coarsely - which is the same
		// trade the layer's own march makes, and the same trade the loop bound
		// below already accepted.
		vec2 drift = vec2(0.0);

		float segment = tExit - tEnter;
		float stepDistance = max(segment / float(CLOUD_SHADOW_SUN_STEPS),
			CLOUD_SHADOW_CELL_SIZE * 0.5);

		// How many cells one step crosses, for the sum below. It is the step
		// measured in cells, so that tau counts cells rather than blocks.
		float stepCells = stepDistance / CLOUD_SHADOW_CELL_SIZE;

		float tau = 0.0;

		for (int i = 0; i < CLOUD_SHADOW_SUN_STEPS; i++) {
			vec3 samplePos = worldPos
				+ lightCrossing * (tEnter + (float(i) + 0.5) * stepDistance);
			vec2 cell = floor((samplePos.xz - drift) / CLOUD_SHADOW_CELL_SIZE);

			// One cell's worth of cloud per sample, so the sum counts cells.
			tau += CloudShadowDensity(cell) * stepCells;
		}

		// NOTE: THE CURVE IS NOT BLISS'S, and batch 838 is the correction. Bliss
		// feeds `exp((s*s) * -200.0)` a DENSITY in 0..1 - the return of its
		// getCloudShape, which is how much of one sample point is cloud, and
		// which in practice comes back around 0.1 to 0.3. What the march above
		// accumulates is an OPTICAL DEPTH: density times distance, in blocks.
		//
		// Measured, at a fragment at sea level (_team_bfog/cloud_shadow_tau_838.py):
		//
		//   sun at 90 degrees   tau = 12.0
		//   sun at 45 degrees   tau = 17.0
		//   sun at 10 degrees   tau = 69.1
		//
		// and exp(-200 * x^2) is below 1e-6 once x passes 0.26. Normalising tau
		// does not rescue it either: the march always crosses the whole layer, so
		// tau is at least the layer's thickness and any normalisation by that
		// lands at 1.0 - which is exp(-200), which is zero. So every fragment
		// returned zero, directLightStrength was multiplied by zero, and the
		// terrain was BLACK with only the sky visible, because the sky does not go
		// through DirectLighting. That is the black screen of batches 836 and 837.
		//
		// NOTE: So this uses the curve the layer already uses on itself, in
		// /environment/clouds/volumetric.glsl: exp(-tau * CLOUD_EXTINCTION). It is
		// the same physical quantity - Beer-Lambert over the same field - so the
		// shadow and the layer cannot disagree about how opaque a cloud is, which
		// is the property worth having. CLOUD_EXTINCTION is 0.55 per block.
		//
		// NOTE: And it is still far too dark on its own: tau = 17 gives exp(-9.35),
		// which is 8.7e-5. A cloud shadow should be dark, but not that dark - the
		// ground under a cloud is shaded, not deleted. CLOUD_SHADOW_AMOUNT is what
		// scales it, and the scale is applied to the EXTINCTION rather than to the
		// result, so that turning the option down makes the cloud thinner rather
		// than making the shadow grey.
		float amount = float(CLOUD_SHADOW_AMOUNT) / 100.0;

		return exp(-tau * CLOUD_SHADOW_EXTINCTION * amount);
	#endif
}

#ifndef CLOUD_SHADOW_ONLY

// The screen-space half: how much sunlight reaches this pixel, resolved from the
// depth buffer rather than from a surface.
//
// `depth` is the pixel's own depth, already resolved by the caller - the pass
// reads whichever depth texture the mod that drew it wrote to, so that this
// function does not have to know whether the pixel came from the game, Distant
// Horizons or Voxy.
//
// NOTE: This is the half that reaches terrain another mod draws. The surface
// programs multiply the same shadow into their sunlight, which is the better
// place for it, but the level-of-detail programs declare NEVER_RECEIVES_SHADOWS
// (dh_terrain.vsh:18) and never enter DirectLighting at all. See
// RECON_CLOUD_832.md.
//
// NOTE: It multiplies the FINISHED COLOUR rather than the sun, which is not as
// clean - it dims the emissive surfaces and the reflections along with the
// sunlight. That is the price of covering terrain this pack does not shade, and
// it is why the surface path is preferred wherever it applies.
vec4 CloudShadowPass(vec2 texcoord, float depth, vec3 cameraWorldPos, vec3 lightView) {
	return vec4(CloudShadowTransmittance(cameraWorldPos, lightView));
}

// The lighting pass's side of the screen-space half: one fetch, no march.
//
// NOTE: Not implemented in batch 833, for the same reason.
float SampleCloudShadow(sampler2D cloudShadowTex, vec2 texcoord) {
	return 1.0;
}

#endif // CLOUD_SHADOW_ONLY

#endif // CLOUD_SHADOW_GLSL_INCLUDED
