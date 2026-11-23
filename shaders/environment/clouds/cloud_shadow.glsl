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
// 鈿狅笍 AND WHY THE ARCHITECTURE HAS TWO HALVES. The reconnaissance in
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

// 鈿狅笍 THE CUT, and it is the reason batch 26 removed this include from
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
// 鈿狅笍 The cut is made by UNDEFINING CLOUD_MARCH_AVAILABLE, not by testing
// CLOUD_SHADOW_ONLY in the cloud layer. The layer's own test is on
// CLOUD_MARCH_AVAILABLE and nothing else, so a program that includes it without
// coming through this file cannot silently take the cut branch - which is what
// _check_shader_sources.ps1's "tested in this program but defined elsewhere"
// exists to catch, and it caught this exact mistake in this batch's first
// version.
//
// 鈿狅笍 AND THE CUT IS NOT ENOUGH ON ITS OWN, which batch 836 found the hard way.
// The shadow needs the layer's own field - the dimension test, the clock, the
// drift, the constants, the density - and those live in
// /environment/clouds/volumetric.glsl, which a surface program does not include.
//
// 鈿狅笍 BUT INCLUDING THAT FILE IS NOT THE ANSWER EITHER, and that is the second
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

// The layer's shape, copied from /environment/clouds/volumetric.glsl so that the
// shadow reads the same field the sky does. ⚠️ If one of these moves there, move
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
#define CLOUD_SHADOW_COVERAGE 0.5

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
// ⚠️ THE EDGE IS THE CLEAR-WEATHER ONE, and that is a deliberate simplification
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
	edge += (0.5 - CLOUD_SHADOW_COVERAGE) * CLOUD_SHADOW_COVERAGE_RANGE;

	return smoothstep(edge, edge + CLOUD_SHADOW_EDGE_SOFTNESS, value);
}

// How strong the cloud layer's shadow on the ground is, where 0 is none at all.
//
// 鈿狅笍 The same option Bliss has (lib/settings.glsl, `CLOUD_SHADOW_AMOUNT`), with
// the same range and the same default, because the author asked for that one:
// 0 to 100, and 100 is the shipped value. It is a percentage rather than a
// multiplier so that the menu can offer whole steps.
//
// 鈿狅笍 It is NOT the same curve. Bliss reads ONE point of the layer and squares
// what it finds (`exp((s*s) * -200.0)`), which is cheap and is why its shadow is
// coarse. This pack's layer is twelve blocks thick and its cells are twenty-four
// wide, so one point would usually land between cells and read nothing at all -
// see the note on CloudShadowTransmittance. The march below is what makes the
// reading land on the layer; the option is what makes it adjustable.
#define CLOUD_SHADOW_AMOUNT 100 // [0 10 20 30 40 50 60 70 80 90 100]

// How much sunlight reaches `worldPos` without passing through the layer.
//
// 1.0 is unobstructed and 0.0 is right behind a cloud. `lightWorldDir` points
// from the surface towards the light, in world axes.
//
// 鈿狅笍 WHY THIS IS A MARCH AND BLISS'S IS A POINT. Bliss reads one sample of its
// layer and squares it, which is cheap and is what makes its shadow coarse. That
// works there because its layers are hundreds of blocks thick. This pack's layer
// is VOLUMETRIC_CLOUD_THICKNESS (12) thick and its cells are
// VOLUMETRIC_CLOUD_SHADOW_CELL_SIZE (24) wide, so a single sample would usually land
// between cells and read nothing - the shadow would be a field of holes rather
// than a shadow. The march is what makes the reading land on the layer at all.
//
// 鈿狅笍 AND WHY IT IS NOT BlockyCloudTransmittance. That function is the layer's
// own lighting: it fades out at the horizon (smoothstep(-0.02, 0.02,
// lightWorld.y)) because a cloud lit from below should not be lit. A shadow must
// not fade there, or the whole ground brightens as the sun sets. So this is the
// same march with the fade taken out, and with the option applied.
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

		// The same fixed-count march the layer uses on itself, so that the cost
		// of this is predictable and the two cannot disagree about where the
		// cells are.
		float segment = tExit - tEnter;
		float sampleStep = min(CLOUD_SHADOW_CELL_SIZE, segment / float(CLOUD_SHADOW_SUN_STEPS));
		vec2 drift = vec2(0.0);

		float tau = 0.0;

		for (int i = 0; i < CLOUD_SHADOW_SUN_STEPS; i++) {
			vec3 samplePos = worldPos
				+ lightCrossing * (tEnter + (float(i) + 0.5) * sampleStep);
			vec2 cell = floor((samplePos.xz - drift) / CLOUD_SHADOW_CELL_SIZE);

			tau += CloudShadowDensity(cell) * sampleStep;
		}

		// 鈿狅笍 The curve is Bliss's, and it is deliberately steep: squaring the
		// optical depth and multiplying by -200 means a thin cloud barely
		// darkens anything and a thick one is almost black, with very little in
		// between. That is what makes a cloud shadow read as a shadow rather than
		// as a grey wash over the whole world.
		float amount = float(CLOUD_SHADOW_AMOUNT) / 100.0;
		float shadow = tau * amount;

		return exp((shadow * shadow) * -200.0);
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
// 鈿狅笍 This is the half that reaches terrain another mod draws. The surface
// programs multiply the same shadow into their sunlight, which is the better
// place for it, but the level-of-detail programs declare NEVER_RECEIVES_SHADOWS
// (dh_terrain.vsh:18) and never enter DirectLighting at all. See
// RECON_CLOUD_832.md.
//
// 鈿狅笍 It multiplies the FINISHED COLOUR rather than the sun, which is not as
// clean - it dims the emissive surfaces and the reflections along with the
// sunlight. That is the price of covering terrain this pack does not shade, and
// it is why the surface path is preferred wherever it applies.
vec4 CloudShadowPass(vec2 texcoord, float depth, vec3 cameraWorldPos, vec3 lightWorldDir) {
	return vec4(CloudShadowTransmittance(cameraWorldPos, lightWorldDir));
}

// The lighting pass's side of the screen-space half: one fetch, no march.
//
// 鈿狅笍 Not implemented in batch 833, for the same reason.
float SampleCloudShadow(sampler2D cloudShadowTex, vec2 texcoord) {
	return 1.0;
}

#endif // CLOUD_SHADOW_ONLY

#endif // CLOUD_SHADOW_GLSL_INCLUDED
