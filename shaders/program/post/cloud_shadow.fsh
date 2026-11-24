// Firmament: the cloud layer's shadow, resolved in screen space.
//
// Copyright (C) 2026 Remiiil1a. Part of Firmament, an edit of coderbot's
// Steadfast; see NOTICE.md for the licence this is distributed under.

// WHY THIS PASS EXISTS, given that the surface programs already multiply the
// cloud shadow into their sunlight. They do, and that is the better place for it
// - it darkens the sun rather than the finished picture. But it can only reach
// terrain this pack draws: the level-of-detail programs declare
// NEVER_RECEIVES_SHADOWS (dh_terrain.vsh:18) and never enter DirectLighting at
// all, and Voxy's terrain is compiled with EXTERNALLY_DEFINED_UNIFORMS and does
// not see the cloud layer either. See RECON_CLOUD_832.md for the whole of that.
//
// So this is the fallback half of the architecture: a screen-space buffer that
// covers whatever wrote the depth. It is deliberately NOT the primary path,
// because multiplying the finished colour dims the emissive surfaces, the
// reflections and the sky along with the sunlight, which is not what a cloud
// does.
//
// ⚠️ BATCH 833 IS THE SKELETON ONLY. The pass is written and compiles, and it is
// DISABLED by default (program.cloud_shadow.enabled in shaders.properties), so
// nothing runs it and the picture is exactly what it was. The march behind
// CloudShadowPass is the next batch's work.
//
// ⚠️ AND THE LoD TRANSLUCENT DECISION IS ALREADY MADE: level-of-detail
// translucent blocks do not get a cloud shadow. The author's call. It is why
// this pass reads one depth texture rather than two - the opaque one is the only
// one whose contents a shadow can be cast onto.

#version 150 compatibility

// The depth this pass resolves against.
//
// NOTE: TWO BUFFERS, NOT ONE (batch 847). The game's own terrain writes
// depthtex0 and Distant Horizons writes dhDepthTex0, and neither buffer holds
// both: a pixel the mod covers has its own depth below 1.0 and depthtex0 at the
// far plane, and a pixel the chunk renderer covers is the other way round. That
// is the same pair /program/post/copy_and_fog.fsh asks together, and for the same
// reason - the question here is "what is the nearest thing at this pixel", and
// only one of the two can answer it.
uniform sampler2D depthtex0;

#ifdef DISTANT_HORIZONS
	uniform sampler2D dhDepthTex0;

	// Distant Horizons draws with its own projection, because its view distance is
	// far past the game's. A depth from dhDepthTex0 has to be resolved with this
	// one or the position comes out at the wrong distance.
	//
	// NOTE: /program/world/lit.fsh records that this matrix is "not correct" in
	// some cases and that the pack works around it there. The workaround does not
	// apply here: that one is about the shadow map's own projection inside a
	// DH_TERRAIN program, and this is a post pass reading the mod's depth. The
	// same matrix is used by copy_and_fog.fsh for the same purpose.
	uniform mat4 dhProjectionInverse;
#endif

uniform vec3 cameraPosition;

// NOTE: THE MARKER IS NOT OPTIONAL HERE EITHER (batch 853), and it is the same
// defect as the one on shadowLightPosition above: /environment/clouds/
// cloud_shadow.glsl declares this uniform behind this marker, and this file
// declared it plainly. Both declarations were in the same translation unit, so
// the program did not compile.
#if !defined(GBUFFER_MODEL_VIEW_INVERSE_DECLARED)
#define GBUFFER_MODEL_VIEW_INVERSE_DECLARED
uniform mat4 gbufferModelViewInverse;
#endif

uniform vec2 windowToScreen;

// The light direction, in view space, as the loader reports it. Turned into
// world axes below, for the reason given in /environment/clouds/volumetric.glsl:
// the inverse of the camera's matrix is not quite its inverse while the view is
// bobbing, and a direction a degree or two out slides a cloud shadow by a block
// or two.
//
// NOTE: THE MARKER IS NOT OPTIONAL HERE (batch 853). /environment/clouds/
// cloud_shadow.glsl declares this same uniform for the surface programs, behind
// this marker, and this file includes it. Without the marker set, the two
// declarations collide and this program does not compile - which is what it did
// from batch 847, when the pass was turned on, until this batch. Nothing in the
// check chain compiles a program under program/post/, so nothing reported it.
#if !defined(SHADOW_LIGHT_POSITION_DECLARED)
#define SHADOW_LIGHT_POSITION_DECLARED
uniform vec3 shadowLightPosition;
#endif

#include "/environment/clouds/cloud_shadow.glsl"

/* DRAWBUFFERS:0 */

void main() {
	// NOTE: NOTHING TO DO WITHOUT DISTANT HORIZONS (batch 847).
	//
	// This pass exists for one reason: the surface programs multiply the cloud
	// shadow into their sunlight, and Distant Horizons' terrain never reaches them
	// - dh_terrain.vsh declares NEVER_RECEIVES_SHADOWS, so it never enters
	// DirectLighting. With the mod absent there is no such terrain, and every pixel
	// this pass could touch is one the surface path already handled.
	//
	// NOTE: The pass is enabled unconditionally in shaders.properties rather than
	// on a condition, and that is deliberate. Iris evaluates `program.<name>.enabled`
	// against the OPTION values, not against the preprocessor - BooleanParser's
	// processValue falls back to the default for a name it does not know, and
	// DISTANT_HORIZONS is a macro the mod defines, not an option this pack
	// declares. Writing `enabled=DISTANT_HORIZONS` would therefore have disabled
	// the pass on every machine, including the ones with the mod. The macro test
	// belongs here, where it is a real preprocessor test.
	//
	// ⚠️ AND THE TEST HAS TO WRAP THE WHOLE BODY, NOT JUST AN EARLY RETURN (batch
	// 853). The first version of this was
	//
	//     #if !defined(DISTANT_HORIZONS)
	//         gl_FragData[0] = vec4(1.0);
	//         return;
	//     #endif
	//     ... the rest of main() ...
	//
	// which reads as "do nothing without the mod" and is not: a `return` is a
	// RUNTIME early out, so everything below it is still in the translation unit
	// and still has to compile. Without the mod there is no dhDepthTex0 and no
	// dhProjectionInverse, so the program failed with `C1503: undeclared
	// identifier "dhDepthTex0"` - on every machine without Distant Horizons, which
	// is most of them. This is the same mistake batch 835 made with SkyNebula, and
	// the same answer: only the preprocessor removes a name.
	#if !defined(DISTANT_HORIZONS)
		gl_FragData[0] = vec4(1.0);
	#else
		vec2 screenCoord = gl_FragCoord.xy * windowToScreen;

		// WHICH DEPTH BUFFER HOLDS THIS PIXEL, and the answer decides everything
		// else.
		//
		// NOTE: The two are asked together rather than one after the other,
		// because either can hold the nearest surface at a pixel and the question
		// is "did anything at all draw here". A pixel the mod covers has its own
		// depth below 1.0 and depthtex0 at the far plane; a pixel the chunk
		// renderer covers is the other way round; a pixel neither covers is the
		// far plane in both, which is the sky. This is the same test
		// /program/post/copy_and_fog.fsh makes, and the note there is where it was
		// worked out (batch 802).
		float vanillaDepth = texture(depthtex0, screenCoord).r;
		float dhDepth = texture(dhDepthTex0, screenCoord).r;

		// NOTE: ONLY DISTANT TERRAIN IS SHADED HERE (batch 847). Near terrain
		// already had this shadow multiplied into its sunlight in DirectLighting,
		// which is the better place for it - it darkens the sun rather than the
		// finished colour, so it leaves the emissive surfaces and the reflections
		// alone. Multiplying it again here would darken near terrain twice.
		//
		// So the pass writes the identity for everything it is not responsible
		// for, and the only pixels it touches are the ones Distant Horizons drew.
		bool isDistant = vanillaDepth >= 1.0 && dhDepth < 1.0;

		if (!isDistant) {
			gl_FragData[0] = vec4(1.0);
			return;
		}

		// The pixel's position in world space, rebuilt from its depth.
		//
		// NOTE: THE ORIGIN IS THE MISSING TERM, and batch 841 is the third time
		// this pack has had to learn it. The obvious spelling - pushing the view
		// position through the whole 4x4 - is wrong, and wrong in a way that looks
		// like a direction problem: it applies the rotation twice, once to the ray
		// and once to the offset, so the position it produces swings with the view
		// bob. The shadow then moves with the camera, which is what the author
		// reported after batch 840.
		//
		// The pack already has this written down, in
		// /program/post/volumetric_fog.fsh: a DIRECTION needs the 3x3 block and
		// nothing else, and a POSITION needs the fourth column, which no
		// rearrangement of the 3x3 can supply. Batch 596 there changed the ray from
		// one spelling of the rotation to the other and expected the sway to stop;
		// it could not have, because the two spellings are identical. The error was
		// never in the ray's direction.
		//
		// So: the ray through the 3x3, the origin from the fourth column, and the
		// camera's own position added on top - which is the same shape Bliss uses
		// (lib/overworld_fog.glsl:290) and the same shape the fog here uses.
		//
		// NOTE: The depth and the projection are the MOD's here, not the game's,
		// and that is the whole of what makes this pixel distant. Resolving a
		// dhDepthTex0 value with gbufferProjectionInverse would put the surface at
		// the wrong distance - the mod's projection reaches much further - and the
		// shadow would be read against a point that is not where the terrain is.
		vec3 ndcPos = vec3(screenCoord, dhDepth) * 2.0 - 1.0;
		vec4 viewPosH = dhProjectionInverse * vec4(ndcPos, 1.0);
		vec3 viewPos = viewPosH.xyz / viewPosH.w;

		mat3 viewRotation = mat3(gbufferModelViewInverse);
		vec3 worldOffset = viewRotation * viewPos;
		vec3 worldPos = gbufferModelViewInverse[3].xyz + cameraPosition + worldOffset;

		// NOTE: shadowLightPosition goes straight through, in view space, and is
		// not turned into world axes here (batch 840). CloudShadowTransmittance
		// makes that conversion itself, against gbufferModelView, for the reason
		// given in /environment/clouds/volumetric.glsl: the inverse of the camera's
		// matrix is not quite its inverse while the view is bobbing, and a
		// direction a degree or two out slides a cloud shadow by a block or two.
		//
		// NOTE: `dhDepth` rather than a name called `depth` (batch 853). The
		// original passed `depth`, which nothing in this program declares - the
		// pass has depthtex0 and dhDepthTex0 and no third one - so the program
		// failed with `C1503: undeclared identifier "depth"` on every machine that
		// HAS Distant Horizons. The two defects in this file were therefore
		// complementary: without the mod it failed on dhDepthTex0, and with it on
		// `depth`, so the pass has never compiled in any configuration.
		//
		// The value passed is the pixel's own depth, which is what the parameter
		// means. CloudShadowPass does not read it today - it resolves the shadow
		// from the world position alone - but it is the right argument to hand it,
		// and handing it the wrong one would be a trap for whoever makes it read.
		gl_FragData[0] = CloudShadowPass(
			screenCoord, dhDepth, worldPos, shadowLightPosition);
	#endif
}
