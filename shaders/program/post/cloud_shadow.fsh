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

// The depth this pass resolves against, and the reason it is a parameter rather
// than a constant: the mod that drew the pixel decides which buffer holds its
// depth, and this pass must not have to know. The caller passes depthtex0 for
// the game's own terrain and dhDepthTex0 for Distant Horizons.
uniform sampler2D depthtex0;

uniform vec3 cameraPosition;
uniform mat4 gbufferModelViewInverse;
uniform mat4 gbufferProjectionInverse;
uniform vec2 windowToScreen;

// The light direction, in view space, as the loader reports it. Turned into
// world axes below, for the reason given in /environment/clouds/volumetric.glsl:
// the inverse of the camera's matrix is not quite its inverse while the view is
// bobbing, and a direction a degree or two out slides a cloud shadow by a block
// or two.
uniform vec3 shadowLightPosition;

#include "/environment/clouds/cloud_shadow.glsl"

/* DRAWBUFFERS:0 */

void main() {
	vec2 screenCoord = gl_FragCoord.xy * windowToScreen;

	// The sky is not a surface, so no shadow can fall on it. Its depth is exactly
	// 1.0, as no geometry was drawn.
	float depth = texture(depthtex0, screenCoord).r;
	if (depth >= 1.0) {
		gl_FragData[0] = vec4(1.0);
		return;
	}

	// The pixel's position in world space, rebuilt from its depth. This is the
	// same reconstruction the other screen-space passes do, and it is why this
	// pass needs the projection inverse.
	vec3 ndcPos = vec3(screenCoord, depth) * 2.0 - 1.0;
	vec4 viewPosH = gbufferProjectionInverse * vec4(ndcPos, 1.0);
	vec3 viewPos = viewPosH.xyz / viewPosH.w;
	vec3 cameraRelativePos = (gbufferModelViewInverse * vec4(viewPos, 1.0)).xyz;
	vec3 worldPos = cameraRelativePos + cameraPosition;

	// NOTE: shadowLightPosition goes straight through, in view space, and is not
	// turned into world axes here (batch 840). CloudShadowTransmittance makes that
	// conversion itself, against gbufferModelView, for the reason given in
	// /environment/clouds/volumetric.glsl: the inverse of the camera's matrix is
	// not quite its inverse while the view is bobbing, and a direction a degree or
	// two out slides a cloud shadow by a block or two. Converting here with
	// gbufferModelViewInverse would put the error back.
	gl_FragData[0] = CloudShadowPass(screenCoord, depth, worldPos, shadowLightPosition);
}
