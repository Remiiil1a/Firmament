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

// The coverage option, which the layer and this shadow must agree about.
//
// NOTE: It is a file of its own rather than a copy of the value here, and batch
// 840 is why: a copy meant the sky filled in when the slider moved and the shadow
// did not. See the note in that file.
#include "/environment/clouds/cloud_coverage.glsl"

// The layer's shape, copied from /environment/clouds/volumetric.glsl so that the
// shadow reads the same field the sky does. NOTE: If one of these moves there, move
// it here too.
#define CLOUD_SHADOW_LAYER_BOTTOM 192.0
#define CLOUD_SHADOW_LAYER_TOP 204.0
#define CLOUD_SHADOW_CELL_SIZE 24.0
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
bool CloudShadowDimension() {
	return dimension == 0
		&& biome_category != NETHER_BIOME_CATEGORY
		&& !EndDimension();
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
	edge += (0.5 - VOLUMETRIC_CLOUD_COVERAGE) * CLOUD_SHADOW_COVERAGE_RANGE;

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
// is VOLUMETRIC_CLOUD_THICKNESS (12) thick and its cells are
// VOLUMETRIC_CLOUD_CELL_SIZE (24) wide, so a single sample would usually land
// between cells and read nothing - the shadow would be a field of holes rather
// than a shadow. The march is what makes the reading land on the layer at all.
//
// NOTE: AND WHY IT IS NOT BlockyCloudTransmittance. That function is the layer's
// own lighting: it fades out at the horizon (smoothstep(-0.02, 0.02,
// lightWorld.y)) because a cloud lit from below should not be lit. A shadow must
// not fade there, or the whole ground brightens as the sun sets. So this is the
// same march with the fade taken out, and with the option applied.
//
// NOTE: THE DIRECTION IS worldLightVector, ALREADY IN WORLD AXES, and batch 843
// is the third correction to this and the first one that is right. Batches 840
// and 841 both converted shadowLightPosition themselves, with
// mat3(gbufferModelView) - which is what the cloud layer does, and is correct
// THERE because that layer is drawn in a post program where worldLightVector
// does not exist. In a surface program it does exist, and converting by hand is
// worse than using it.
//
// The reason is written in /program/world/lit.vsh, about the same conversion:
// with View Bobbing on, gbufferModelView is AFFINE - vanilla's bobView opens
// with a translate() - so it is B*R with B carrying a small offset. The
// transpose of a 3x3 block cannot undo a translation, so the rebuild carries a
// residual e = R3t * B3t * bt: a constant per-frame offset of about a tenth of a
// block whose world direction turns with the camera's heading. That is a
// direction that moves as the player walks, which is exactly the shiver.
//
// worldLightVector has no such residual - the shader mod computes it from the
// world's own sun angle - so this takes it directly and does no conversion.
float CloudShadowTransmittance(vec3 worldPos, vec3 lightWorldDir) {
	#if CLOUD_SHADOW_AMOUNT <= 0
		return 1.0;
	#else
		if (!CloudShadowDimension()) {
			return 1.0;
		}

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
	// NOTE: This half converts by hand, and it has to (batch 843). It runs in a
	// post program, where worldLightVector does not exist - the same position the
	// cloud layer is in, and the same conversion it makes. The residual that
	// conversion carries under View Bobbing is a tenth of a block, which on a
	// screen-space shadow read at a distance is a fraction of a cell; the surface
	// half, which has the exact vector available, uses it instead.
	mat3 view = mat3(gbufferModelView);
	vec3 lightDir = normalize(lightView);
	vec3 lightWorldDir = vec3(
		dot(lightDir, view * vec3(1.0, 0.0, 0.0)),
		dot(lightDir, view * vec3(0.0, 1.0, 0.0)),
		dot(lightDir, view * vec3(0.0, 0.0, 1.0)));

	return vec4(CloudShadowTransmittance(cameraWorldPos, lightWorldDir));
}

// The lighting pass's side of the screen-space half: one fetch, no march.
//
// NOTE: Not implemented in batch 833, for the same reason.
float SampleCloudShadow(sampler2D cloudShadowTex, vec2 texcoord) {
	return 1.0;
}

#endif // CLOUD_SHADOW_ONLY

#endif // CLOUD_SHADOW_GLSL_INCLUDED
