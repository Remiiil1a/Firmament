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
// ⚠️ AND WHY THE ARCHITECTURE HAS TWO HALVES. The reconnaissance in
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

// ⚠️ THE CUT, and it is the reason batch 26 removed this include from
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
// ⚠️ The cut is made by UNDEFINING CLOUD_MARCH_AVAILABLE, not by testing
// CLOUD_SHADOW_ONLY in the cloud layer. The layer's own test is on
// CLOUD_MARCH_AVAILABLE and nothing else, so a program that includes it without
// coming through this file cannot silently take the cut branch - which is what
// _check_shader_sources.ps1's "tested in this program but defined elsewhere"
// exists to catch, and it caught this exact mistake in this batch's first
// version.
#if defined(CLOUD_SHADOW_ONLY)
	#undef CLOUD_MARCH_AVAILABLE
#endif

// BATCH 833 IS THE SKELETON ONLY. Both entry points return "nothing is in the
// way" so that the architecture can be checked against a picture that must not
// change. The march behind them is the next batch's work.

// How much sunlight reaches `worldPos` without passing through the layer.
//
// 1.0 is unobstructed and 0.0 is right behind a cloud. `lightWorldDir` points
// from the surface towards the light, in world axes.
//
// ⚠️ Not implemented in batch 833: returns 1.0, which is the identity for the
// multiply at the call site, so the picture is exactly what it was.
float CloudShadowTransmittance(vec3 worldPos, vec3 lightWorldDir) {
	return 1.0;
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
// ⚠️ Not implemented in batch 833: returns 1.0, and the pass that would call it
// is disabled by default, so nothing reads it yet.
vec4 CloudShadowPass(vec2 texcoord, float depth, vec3 cameraWorldPos, vec3 lightWorldDir) {
	return vec4(1.0);
}

// The lighting pass's side of the screen-space half: one fetch, no march.
//
// ⚠️ Not implemented in batch 833, for the same reason.
float SampleCloudShadow(sampler2D cloudShadowTex, vec2 texcoord) {
	return 1.0;
}

#endif // CLOUD_SHADOW_ONLY

#endif // CLOUD_SHADOW_GLSL_INCLUDED
