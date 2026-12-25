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

// Modified 2026-09-13 by Remiiil1a for Firmament - v0.1 (edit of coderbot's Steadfast).

// Show the picture this pass was handed on the left of the screen, and the one it
// writes on the right - the same split the temporal resolve has, one pass earlier.
//
// It exists because the resolve's own split answered its question and moved the
// search along: the dark blot that grows over the terrain is present in the frame
// the resolve is handed, which means the geometry or this pass put it there and
// the resolve is only keeping it. Of those two this is the cheap one to rule out.
//
// Left half: colortex0 as the surface programs left it. Right half: what this pass
// writes, after the fog and the reflections.
//
// Which side the blot is on is the reading: the left means the geometry drew it,
// the right means this pass made it. See BATCH_LOG.md 135.
//#define DEFERRED_DEBUG

// We must make a copy of colortex0 for forward-rendered reflections and
// refraction, as we cannot sample a texture we are rendering into.
//
// At this point in the file the copy is colortex4, below, and this is the
// program that declares its format. The note at the top of
// /program/post/light_bleed.fsh is the other half of this.
//
const int R11F_G11F_B10F = 0;
const int R8 = 0;
const int RG8 = 0;
const int RGBA8 = 0;

// We must write to colortex4, as per OptiFine/Iris specifications, that is the
// first colortex buffer number that gbuffers shaders can sample. colortex0-3
// are not bound in gbuffers shaders.
const int colortex4Format = R11F_G11F_B10F;

// BATCH 762: THE MIPMAP FLAG IS NOT DECLARED HERE, AND DECLARING IT HERE IS WHAT
// MADE BATCH 760 A NO-OP.
//
// Iris reads `colortex<N>MipmapEnabled` per program, and it builds the chain only
// for the buffers a COMPOSITE pass names (CompositeRenderer.setupMipmapping). This
// program runs in the DEFERRED stage, and DeferredRenderer never generates a
// mipmap - so a flag here is recorded against a pass that cannot use it and the
// chain is never built. `textureLod` then returns level 0 for every level, which
// is a blur of zero, and it looks exactly like "the blur is too weak".
//
// The flag lives in composite1.fsh, which is the pass that samples the chain. See
// the note there.

// Not cleared between frames, for the one reader that runs before this pass
// writes it: the hand's reflection, in lit.fsh, is taken from this buffer
// during the gbuffers stage - which is a frame earlier than everything else
// that reads it. What it finds there is the last finished frame, which is what
// Mellow Shader's reflection for a held item reads as well (see gaux1Clear in
// its global/configurations.glsl), and it is the only picture of the world that
// exists at that point in the frame.
//
// Everything that reads this buffer later in the frame is unaffected: the pass
// below writes all of it, every frame, so what they see is the current frame's
// copy whether or not the loader wiped it first.
const bool colortex4Clear = false;
// RGBA8 and not RG8 (batch 803). The RED channel is the sky light and the GREEN
// channel is the medium boundary mark (water; since batch 1060 also handed-off native
// translucent entities, see program/world/lit.fsh), as before; BLUE is the material ID the fragment
// was shaded with, which is what the diagnostic view below reads.
//
// The material ID is written because it is the one thing about a translucent
// surface that no buffer held: it is decoded per vertex from the block's own
// attributes and never reached a texture, so "is this pane being shaded as water"
// could only be answered by reading the code. It is now a number in a buffer.
//
// BLUE was already written as 0.0 by every writer, so widening the format costs
// nothing that was in use.
const int colortex2Format = RGBA8;
const int colortex5Format = R8;

// The cloud reflection panorama (batch 909) lives in colortex9, in the CLOUD_PANORAMA_WIDTH by
// CLOUD_PANORAMA_HEIGHT tile at
// its origin - /environment/clouds/cloud_panorama.glsl is where the mapping and the reasoning are.
//
// ⚠️ IT IS NOT CLEARED BETWEEN FRAMES, AND THAT IS THE WHOLE MECHANISM. The pass that reads it is
// the translucent gbuffer, which runs AFTER this one - the deferred array runs first, then the
// translucent geometry - so a reflection samples THIS frame's panorama. A clear would still be wrong
// for a different reason: it would leave every reflection looking into an empty buffer for the whole
// frame, which reads exactly like "the option does nothing". The flag is declared here as well as in shaders.properties
// because the two loaders read it from different places (see the note on colortex3Clear in
// composite1.fsh).
const int RGBA16F = 0;
const int colortex9Format = RGBA16F;
const bool colortex9Clear = false;

// b1028: the writer also reads last frame's tile (Iris flips main/alt per pass:
// this pass reads main = previous frame, writes alt = this frame, like the cloud
// history in cloud_composite). Direction-indexed, so no reprojection is needed.
#if !defined(EXTERNALLY_DEFINED_UNIFORMS)
uniform sampler2D colortex9;
#endif

// Water absorption configuration, has wide-reaching impacts across the
// codebase.
#include "/environment/water/absorption_settings.glsl"

// The attenuation itself used to be included here, for the underwater term this
// pass applied to the whole frame (batch 677). Batch 711 removed that term - the
// reason is at the note inside ApplyFog - so this file no longer computes water
// absorption at all. The settings include above stays: WATER_ABSORPTION_METHOD
// still selects the surface programs' path, and this file reads it for the fog.

// vec4 Fog(...)
//
// At this point in the file only the legacy wrapper is asked for: Fog() takes
// the sky colour, fragDistance, borderFragDistance and skyLightStrength, and
// returns rgb already multiplied by its fog factor with the transmittance in
// a - the blend the callers below do. FogV2, which hands the strength back
// through an out parameter instead, is not called from here.
#include "/environment/fog.glsl"

// EndDimension() / NetherDimension() for the border-only hand-off below.
#include "/environment/dimension.glsl"

// vec3 SkyColor(vec3 worldDir), and SkyDither(vec2 fragCoord, vec3 skyColor)
#include "/environment/sky.glsl"

// The material model, for the Fresnel term and the option switches its
// environment reflection is built on. Nothing here is read from a resource pack:
// this pass has no material textures bound and no need for them.
#include "/environment/lighting/pbr.glsl"

// BATCH 777: THE FRAME NUMBER, DECLARED BEFORE THE REFLECTION NOISE NEEDS IT.
//
// This pass is the one include graph that reaches reflections.glsl without
// passing through lib/taa.glsl, diffuse.glsl or volumetric_fog.fsh - deferred.fsh
// includes this file and nothing else - so it is the one place the shared marker
// has to be declared here rather than inherited. See the note at the same
// declaration in lib/taa.glsl for why the marker exists at all.
#if !defined(FRAME_COUNTER_DECLARED)
#define FRAME_COUNTER_DECLARED
uniform int frameCounter;
#endif

// PbrReflectionDirection, PbrReflectionFresnel, PbrReflectionPossible
#include "/environment/lighting/reflections.glsl"

// The trace's step budget, which is an option rather than the water reflections'
// constant: this trace runs on every smooth pixel of the screen, and spending
// the same number of steps on all of them as on a surface of water is a
// different proposition. Has to be set before the include below, which only
// falls back to its own default if nobody has chosen one.
#define RAYMARCH_STEPS PBR_SSR_STEPS

// Raytrace(...), for the screen-space reflection
#include "/lib/raytrace.glsl"

uniform mat4 gbufferModelView;
uniform mat4 gbufferModelViewInverse;
uniform mat4 gbufferProjection;
uniform mat4 gbufferProjectionInverse;
uniform vec2 windowToNdc;

// Where the camera is in the world. The cloud layer is a place rather than a
// direction - it sits at a height, and the camera has to be located against it -
// and this pass still marches it for the reflection panorama at the bottom of
// main(). The screen layer moved to /program/post/cloud_march.fsh in batch 1015.
uniform vec3 cameraPosition;

// The direction of the light that casts shadows, straight from the shader mod
// and already in view space. A sky pixel has no surface program behind it to
// have read this, so it is read here, and the cloud layer turns it into world
// axes itself - for the reason given in /environment/clouds/volumetric.glsl.
//
// NOTE: THE MARKER IS WHAT KEEPS THIS FROM BEING DECLARED TWICE (batch 853).
// /environment/clouds/cloud_shadow.glsl declares the same uniform for the surface
// programs, behind this marker - and this file reaches that one through
// volumetric.glsl. Without the marker set here, the two declarations collide and
// the program does not compile. The same marker is set in
// /program/post/cloud_shadow.fsh, which had the same collision.
#if !defined(SHADOW_LIGHT_POSITION_DECLARED)
#define SHADOW_LIGHT_POSITION_DECLARED
uniform vec3 shadowLightPosition;
#endif

// VolumetricClouds(...), the pack's own cloud layer. See
// /environment/clouds/volumetric.glsl for what it is, why it is a march of its own
// rather than part of the sky, and what it costs. Since batch 1015 this file asks
// it one question - the reflection panorama below; the screen layer is marched by
// /program/post/cloud_march.fsh.
//
// Included here rather than with the includes above, because the layer reads the
// camera's position, the camera's matrix and the light direction, and those are
// declared in between: a shader has to see a uniform's declaration before the
// code that uses it, even when the two end up in the same file once the includes
// are done.
#include "/environment/clouds/volumetric.glsl"

// The direction map the reflection reads clouds from (batch 909). It has to come after
// volumetric.glsl, because the panorama is a march of that same cloud field, and after the
// uniforms above, for the same reason that file does.
#include "/environment/clouds/cloud_panorama.glsl"

uniform sampler2D colortex2;
uniform sampler2D colortex0;
uniform sampler2D depthtex1;

// The pre-hand opaque depth, for the hand exclusion below. In deferred, depthtex1
// is the opaque + hand depth (the solid hand is drawn and writes it), while depthtex2
// holds the opaque depth BEFORE the hand. A hand pixel has depthtex1 < depthtex2, so
// `!(depthtex1 < depthtex2)` is hand-free. This build's only depthtex2 declaration.
uniform sampler2D depthtex2;

// ⚠️ HOW MUCH LIGHT THE STRIKE THROWS (batch 949). The bolt itself is drawn by the pack's own
// gbuffers_lightning (batch 948); what it never did was light anything. This is that half: a
// column of light at the strike and a splash where it lands, added to the scene here because this
// is the last pass where the colour is still opaque-only and depthtex1 still matches it pixel for
// pixel - so the translucents blend over the lightning afterwards and water and glass dim it, which
// is what they do to any other light.
//
// 0.0 turns the lighting off and leaves the bolt and the sky flash alone.
#define LIGHTNING_BOLT_LIGHT 1.0 // [0.0 0.5 1.0 1.5 2.0]

// The strike's position, in PLAYER SPACE: Iris hands over `bolt - unshifted camera`, so this is
// comparable with the fragment's own player-space position and must NOT have cameraPosition added
// to it (that one is shifted). See the note where it is used.
uniform vec4 lightningBoltPosition;
// The previous frame, resolved. The screen-space reflection traces against the
// depth buffer below and reads the colour it finds here: this frame's own
// colortex0 is being written by this very pass, so it cannot be sampled at
// arbitrary points, and the deferred copy of it is not written yet either.
uniform sampler2D colortex3;

#ifdef DISTANT_HORIZONS
	uniform mat4 dhProjectionInverse;
	uniform sampler2D dhDepthTex0;
#endif

// The view-space position of the fragment at the given depth.
//
// Note: w must be 1.0 in these homogenous coordinates, as 1.0 means a point in
// space rather than a vector, and this is a point - depth is where the surface
// is, not a direction. The 1.0 is passed explicitly below and divided out
// afterwards.
vec3 ViewPosFromDepth(mat4 inverseProjection, float depth) {
	vec3 ndcPos = vec3(gl_FragCoord.xy * windowToNdc, depth * 2.0) - 1.0;
	vec4 viewPosH = inverseProjection * vec4(ndcPos, 1.0);

	return viewPosH.xyz / viewPosH.w;
}

// Guarded native Overworld and End dry opaque background air. Only in the
// VOLUMETRIC_FOG && ATMOSPHERE_FOG default-water-absorption compile arm, deferred
// runs after the solid hand and before translucents. These are the pixels the raw
// march and its analytic tail unify: Overworld or End and not the Nether, eye in dry air,
// not blind, an opaque background pixel (depthtex1 < 1), and NOT the hand
// (!(depthtex1 < depthtex2); the solid hand wrote depthtex1, depthtex2 is pre-hand
// and shallower). Everything else keeps the full old Fog. First-version known edge:
// deferred cannot know which of these opaque backgrounds translucent water / glass
// will paint over later, so those backgrounds already drop the old cubic here and
// take the unified tail; translucent surfaces' own FogV2 calls are untouched, but
// the pixel as a whole is not claimed to be bit-identical to b1056. P2c will handle
// the translucents themselves.
bool ApplyFogBorderOnly(float testDepth) {
	if ((dimension != 0 && dimension != 1) || NetherDimension()) {
		return false;
	}
	if (isEyeInWaterFog != 0 || !(blindness <= 0.0001)) {
		return false;
	}
	if (!(testDepth < 1.0)) {
		return false;
	}
	float preHandDepth = texelFetch(depthtex2, ivec2(gl_FragCoord), 0).r;
	return !(testDepth < preHandDepth);
}

// b1063 N2: the Distant Horizons terrain/water background hand-off. Same guards as
// ApplyFogBorderOnly (Overworld/End, not Nether, dry, non-blind, a real surface below
// 1.0) but WITHOUT the native pre-hand comparison: on DH pixels depthtex2 is 1.0
// while the DH depth is below 1.0, so the native hand term would reject every DH
// pixel. A native hand pixel has depthtex1 from the hand, so it never reaches this
// branch's else-arm; the DH depth behind a hand is drawn with the DH projection and
// the native hand keeps its old Fog.
bool ApplyFogBorderOnlyDistant(float testDepth) {
	if ((dimension != 0 && dimension != 1) || NetherDimension()) {
		return false;
	}
	if (isEyeInWaterFog != 0 || !(blindness <= 0.0001)) {
		return false;
	}
	return testDepth < 1.0;
}

vec3 ApplyFogCore(
	mat4 inverseProjection,
	vec3 fragCoord,
	vec3 background,
	float skyLight,
	bool borderOnly
) {
	// Project back to view space from the fragment coordinates
	vec3 viewPos = ViewPosFromDepth(inverseProjection, fragCoord.z);

	// Into world axes through the matrix the geometry was drawn with rather than
	// through its inverse: the two agree except for the inverse's own error while
	// the view is bobbing, and that error is enough to make a position built this
	// way visibly shift. The cloud march in /program/post/cloud_march.fsh turns its
	// ray the same way, for the same reason.
	mat3 viewRotation = mat3(gbufferModelView);
	vec3 cameraRelativePos = vec3(
		dot(viewPos, viewRotation * vec3(1.0, 0.0, 0.0)),
		dot(viewPos, viewRotation * vec3(0.0, 1.0, 0.0)),
		dot(viewPos, viewRotation * vec3(0.0, 0.0, 1.0)));

	vec3 worldSpaceVector = normalize(cameraRelativePos);
	vec3 sky = SkyDither(fragCoord.xy, SkyColor(worldSpaceVector));

	// There is no water absorption here any more, and that is batch 711.
	//
	// B677 ported upstream 0.9.0's term - the whole frame multiplied by
	// WaterAttenuation(water column + view distance) under the surface - and b678,
	// b679 and b681 each tried to repair it. The column came from the pixel's own
	// sky light, which is a real reading for a world surface and no reading at all
	// for a model: an entity or the hand writes the light the game gives it, so the
	// hand and the player's own model were read as sixteen metres down and came out
	// the colour of the water behind them.
	//
	// B711 removed the term instead of repairing it, along with the per-fragment copy
	// of the same physics in /environment/lighting/diffuse.glsl. What absorbs water
	// now is the water medium in program/post/volumetric_fog.fsh, which attenuates
	// per step of the view ray and is applied to the finished frame in composite1 -
	// once, to everything, with no light map involved. See the note at the top of
	// /environment/water/absorption.glsl.

	// Compute the fog against the sky background
	float fragDistance = max(
		abs(cameraRelativePos.y),
		length(cameraRelativePos.xz)
	);
	// borderOnly keeps the independent edge band and the sky gradient, and skips only
	// the old closed-form air (cubic + rain haze); every other caller gets old Fog.
	vec4 fog = borderOnly
		? FogBorderOnly(sky, fragDistance, fragDistance, skyLight)
		: Fog(sky, fragDistance, fragDistance, skyLight);

	return background * fog.a + fog.rgb;
}

// The original public ApplyFog signature and behaviour, unchanged for every old
// fallback path; it routes to ApplyFogCore with borderOnly = false (full old Fog).
// b1063 N2: the DH dry-air hand-off uses ApplyFogCore(..., true) via
// ApplyFogBorderOnlyDistant; the remaining callers keep this wrapper.
vec3 ApplyFog(
	mat4 inverseProjection,
	vec3 fragCoord,
	vec3 background,
	float skyLight
) {
	return ApplyFogCore(inverseProjection, fragCoord, background, skyLight, false);
}


void main() {
	// texelFetch & gl_FragCoord used like this are a perfect way to copy a
	// texture.
	//
	// ivec2 cast functionality per the GLSL specification:
	//
	// > When constructors are used to convert a floating-point type to an
	// > integer type, the fractional part of the floating-point value is
	// > dropped.
	//
	// gl_FragCoord per the GLSL reference:
	// https://registry.khronos.org/OpenGL-Refpages/gl4/html/gl_FragCoord.xhtml
	//
	// > By default, gl_FragCoord assumes a lower-left origin for window
	// > coordinates and assumes pixel centers are located at half-pixel
	// > centers. For example, the (0.5, 0.5) location is returned for the
	// > lower-left-most pixel in the window.
	vec3 background = texelFetch(colortex0, ivec2(gl_FragCoord), 0).rgb;

	float depth = texelFetch(depthtex1, ivec2(gl_FragCoord), 0).r;

	// A pixel that nothing drew at all, in a direction that points below the
	// horizon, is given the sky. Batch 451.
	//
	// The game does not cover that part of the view with any geometry. Its sky is
	// drawn as quads - a star field, the sky's own colour, and the dark plane the
	// game puts below the horizon - and a ray that leaves the camera almost level
	// and sinks slowly, which is every ray that crosses a lake to the far side of
	// it, passes under all of them. What is left in those pixels is the colour the
	// buffer was cleared to, which is black.
	//
	// Nothing ever looked at them until this pack did. The game's own water does
	// not refract the world behind it, so it never sampled them, and this pack's
	// water only reaches that far on level-of-detail terrain - where the water's
	// refraction lands on those black pixels and the surface comes out as a flat
	// black band under the horizon. Which is exactly what was reported.
	//
	// The test is deliberately narrow, because the depth alone cannot make it:
	// depthtex1 is 1.0 for the sky as well as for an untouched pixel, since the
	// sky is drawn with depth writing off. The colour is what separates them - the
	// clear colour is exactly black, and everything drawn before this pass writes
	// something that is not - so the beacon beam, the glint on a held item, the
	// End's light flash and the star field are all left alone here whether or not
	// they wrote depth, and so is anything a future pass draws below the horizon.
	// Whether anything at all had been drawn at this pixel by the time this pass
	// runs, recorded before the fill below gives it a colour - batch 679.
	//
	// The fill stays, and its underwater branch stays with it: a pixel nothing has
	// drawn in yet is where the passes that run after this one paint, and they paint
	// over whatever is left here, so what this file writes underneath them cannot be
	// seen. What must not happen is the *other* use of the same question, further
	// down - the branch that replaces the sky with the water's colour asked the depth
	// buffer, and everything drawn after this pass has no depth in it either. That is
	// what put the water's colour where the player's own model and its held item are,
	// and made them show the water through themselves.
	bool unwrittenPixel = depth >= 1.0 && background == vec3(0.0);

	if (unwrittenPixel) {
		// The far plane through the inverse projection is a direction rather than
		// a point, and it is turned into the world's axes the same way the fog's own
		// position above is, for the reason given there: the matrix the geometry was
		// drawn with is not quite the inverse of the one the camera is described by
		// while the view is bobbing.
		vec3 viewPosAtFar = ViewPosFromDepth(gbufferProjectionInverse, 1.0);
		mat3 viewRotation = mat3(gbufferModelView);
		vec3 worldDir = normalize(vec3(
			dot(viewPosAtFar, viewRotation * vec3(1.0, 0.0, 0.0)),
			dot(viewPosAtFar, viewRotation * vec3(0.0, 1.0, 0.0)),
			dot(viewPosAtFar, viewRotation * vec3(0.0, 0.0, 1.0))));

		// Batch 675: underwater these pixels are not sky, and that is what made
		// the surface look like a bright band at the horizon in the author's
		// screenshot. The fill above was written for a camera in the air, where
		// the ray that crosses a lake and leaves under the sky quads is looking
		// at the sky. Under the surface the same ray is looking at more water, and
		// the colour of more water is the water's own fog colour - upstream
		// 0.9.0 returns exactly this in its fog function for a pixel nothing drew
		// while the eye is under the surface, which is where its fix for the
		// horizon underwater came from.
		if (isEyeInWaterFog == 1) {
			background = underwaterFogIntensity * WaterFogHue();
		} else if (worldDir.y < 0.0) {
			// Below the horizon only. Above it the sky quads do cover the view, and a
			// pixel up there that is black is black sky and not a hole.
			background = SkyDither(
				gl_FragCoord.xy,
				SkyColor(worldDir) + SkyNebula(worldDir) + SkyStars(worldDir));
		}
	}

	// colortex4 is a copy of the image for reflection and refraction, and does
	// not apply fog.
	//
	// The environment reflection is deliberately not part of it: this is the
	// buffer the water reflections read, and a surface reflecting a world that
	// already has reflections baked into it would be feeding itself.
	gl_FragData[0] = vec4(background, 1.0);

	float skylight = texelFetch(colortex2, ivec2(gl_FragCoord), 0).r;

	vec3 scene = background;

	// ⚠️ THE CLOUD LAYER IS NO LONGER DRAWN HERE (batch 1015).
	//
	// It was, per screen pixel, in the block that stood at this point - a ray, the
	// shell's entry, the comparison against the scene's distance, and the
	// VolumetricClouds(...) call mixed over `scene`. All of it moved to
	// /program/post/cloud_march.fsh, which the deferred1 program includes, because
	// the layer now marches at a fraction of the frame's size and a pass cannot
	// change its own viewport: the scaled march had to become a program of its own.
	// /composite1.fsh is the other half - it upsamples that buffer and composites it
	// ahead of the temporal resolve, which is where this block used to put the layer.
	//
	// The reflection panorama at the bottom of main() stays here on purpose: it
	// marches its own rays into a fixed-size tile rather than into a scaled one, and
	// it is the only march this file still runs.

	#ifdef DEFERRED_DEBUG
		// Left half, what the surface programs left in colortex0; right half, what
		// this pass is about to write. One look says whether the dark blot that
		// grows over the terrain comes from the geometry or from here - see the
		// note on DEFERRED_DEBUG at the top of this file, and BATCH_LOG.md 135.
		//
		// windowToNdc rather than windowToScreen: this pass declares the first and
		// not the second, and a coordinate multiplied by it is 1.0 at the middle of
		// the screen rather than 0.5.
		scene = gl_FragCoord.x * windowToNdc.x < 1.0 ? background : scene;
	#endif

#if WATER_ABSORPTION_METHOD == REFRACTION_ASSISTED || defined(VOXY)
	if (depth < 1.0) {
		vec3 viewPos = ViewPosFromDepth(gbufferProjectionInverse, depth);

		// The reflection goes on before the fog, so that a reflection far away
		// fades into the distance exactly as the surface it is on does.

		// Only the guarded native Overworld dry opaque, non-hand pixel takes the
		// border-only hand-off; non-default water absorption, VOXY and every other
		// pixel keep the full old Fog. Since b1063 N2 the DH pixels below take the
		// same border-only hand-off with their own predicate and projection.
		#if defined(VOLUMETRIC_FOG) && defined(ATMOSPHERE_FOG) && WATER_ABSORPTION_METHOD == REFRACTION_ASSISTED && !defined(VOXY)
		if (ApplyFogBorderOnly(depth)) {
			scene = ApplyFogCore(
				gbufferProjectionInverse,
				vec3(gl_FragCoord.xy, depth),
				scene,
				skylight,
				true
			);
		} else {
			scene = ApplyFog(
				gbufferProjectionInverse,
				vec3(gl_FragCoord.xy, depth),
				scene,
				skylight
			);
		}
		#else
		scene = ApplyFog(
			gbufferProjectionInverse,
			vec3(gl_FragCoord.xy, depth),
			scene,
			skylight
		);
		#endif
	} else {
		// Batch 677: under water there is no sky to be seen. The light arriving
		// from that direction came through the whole water column, and what is
		// left of it is the water's own colour - which is what upstream 0.9.0
		// returns for the same case.
		//
		// This is the band at the far edge of the water in the author's
		// screenshot: the game's sky, drawn before this pass, with nothing here
		// to attenuate it because this branch only ever ran the fog for pixels
		// that had geometry in them. A water surface covers the sky most of the
		// time, and where it does the surface's own absorption deals with it -
		// but at the edge of a chunk, or wherever the surface geometry stops
		// short, the raw sky was on screen and bright.
		if (isEyeInWaterFog == 1) {
			// ... and only where the sky itself had already drawn, which is batch 679
			// and the reason this branch used to eat the player's own model.
			//
			// "No depth in depthtex1" is not the question "did anything draw here":
			// that buffer is a copy taken before the passes that run after this one -
			// the translucent ones, and with them the player model's second skin layer,
			// the hand and the held item - so everything they draw is still at the far
			// plane here, and unwritten everywhere else. The only trace they leave in
			// this pass is that nothing has been drawn in the pixel yet, which is what
			// `unwrittenPixel` recorded above. A sky pixel is not unwritten, by
			// contrast: the sky quads put their colour in it and write no depth, so its
			// depth is the far plane and its colour is the sky. That difference is all
			// this branch has to go on, this early in the frame, and it is enough.
			if (!unwrittenPixel) {
				scene = underwaterFogIntensity * WaterFogHue();
			}
		}

		#ifdef DISTANT_HORIZONS
			depth = texelFetch(dhDepthTex0, ivec2(gl_FragCoord), 0).r;
			if (depth < 1.0) {
				// b1063 N2: DH pixels (native depthtex0/1 are at the far plane here)
				// follow the native hand-off in dry Overworld/End air; every other
				// state (ATMOSPHERE_FOG/VOLUMETRIC_FOG off, other absorption, VOXY,
				// wet eye, blindness, Nether, other dim) keeps the full old Fog.
				#if defined(VOLUMETRIC_FOG) && defined(ATMOSPHERE_FOG) && WATER_ABSORPTION_METHOD == REFRACTION_ASSISTED && !defined(VOXY)
				if (ApplyFogBorderOnlyDistant(depth)) {
					scene = ApplyFogCore(
						dhProjectionInverse,
						vec3(gl_FragCoord.xy, depth),
						scene,
						skylight,
						true
					);
				} else {
					scene = ApplyFog(
						dhProjectionInverse,
						vec3(gl_FragCoord.xy, depth),
						scene,
						skylight
					);
				}
				#else
				scene = ApplyFog(
					dhProjectionInverse,
					vec3(gl_FragCoord.xy, depth),
					scene,
					skylight
				);
				#endif
			}
		#endif
	}

	// ⚠️ THE STRIKE'S OWN LIGHT (batch 949). Two terms, both in player space:
	//
	//   the column  a broad glow around the bolt's vertical axis, so a strike lights the walls and
	//               the ground within a dozen blocks of it instead of only the sky;
	//   the splash  a small, much brighter disc at the strike's own height, which is what reads as
	//               "it hit there".
	//
	// Both fade with lightningFlash - the pack's smoothed strike pulse - so they appear and decay
	// with the flash above rather than sticking around for a frame longer than it does. Nothing
	// here is gated on a #if: with LIGHTNING_BOLT_LIGHT at 0 the two multiplies are the whole cost,
	// and a light that only shows up on some builds is worse than two multiplies.
	{
		// This pass has no fragment position of its own, so it comes from the depth it is about to
		// colour, which is the opaque depth and therefore the surface the light lands on. A sky
		// pixel reads the far plane and gets lit at the end of the ray, which is the air between
		// the eye and the bolt - that is the glow in the sky, and it is wanted.
		vec3 fragViewPos = ViewPosFromDepth(
			gbufferProjectionInverse,
			texelFetch(depthtex1, ivec2(gl_FragCoord), 0).r);
		vec3 fragmentPlayer = (gbufferModelViewInverse * vec4(fragViewPos, 1.0)).xyz;
		vec3 boltPlayer = lightningBoltPosition.xyz;
		float strikeLight = step(0.5, lightningBoltPosition.w)
			* clamp(lightningFlash, 0.0, 2.0) * LIGHTNING_BOLT_LIGHT;
		if (strikeLight > 0.0) {
			float horizontal = length(fragmentPlayer.xz - boltPlayer.xz);
			float height = abs(fragmentPlayer.y - boltPlayer.y);
			float band = 1.0 - smoothstep(60.0, 160.0, height);
			float column = exp(-horizontal * horizontal / 288.0) * band;
			float splash = exp(-horizontal * horizontal / 18.0)
				* exp(-height * height / 6.0);
			scene += (vec3(0.55, 0.70, 1.00) * column * 1.2
				+ vec3(0.85, 0.92, 1.00) * splash * 4.0) * strikeLight;
		}
	}

	// colortex0 from here on out will now be a complete image of the scene with
	// fog applied, so that translucents can blend fog.
	gl_FragData[1] = vec4(scene, 1.0);

	// colortex5 is an immutable copy of colortex2.
	// They both store skylight.
	gl_FragData[2] = vec4(vec3(skylight), 1.0);

	/* DRAWBUFFERS:4059 */
#else
	// This is the branch that does not apply fog: taken when the water
	// absorption method is not the refraction-assisted one, or when VOXY is
	// defined, since that is the condition the #if above tests. Nothing here
	// applies fog and the scene has no fogged output of its own yet. It still
	// has to be written, because the environment reflection belongs to the
	// scene rather than to the copy - and in this configuration the reflection
	// is the only reason this pass runs at all unless something else asked for
	// it.
	//
	// Note that the fog in this configuration was applied by the surface
	// programs themselves, which means the reflection added here is not fogged
	// with it. That is the price of adding it after the fact in this
	// configuration; the refraction-assisted one above gets it right.
	// Batch 672 removed a declaration here: the branch used to open with
	// `vec3 viewPos = ViewPosFromDepth(...)` and nothing read it. It was a
	// leftover of the shape the refraction-assisted branch above has, where the
	// same line is fed to ApplyFog - and in this branch the fog has already been
	// applied by the surface programs themselves (lit.fsh defines APPLY_FOG
	// whenever the absorption method is not the refraction-assisted one), so
	// there is nothing here for a fog call to do. The audit had reported it as a
	// code question; batch 672 answers it by deleting the line.
	//
	// Note that this branch is not the shipped one: with the refraction-assisted
	// absorption - the only value that ships - the branch above is the one
	// compiled, and the assembled deferred program carries DRAWBUFFERS:405.
	// So the fog was already a fullscreen pass in the deferred program rather
	// than a per-fragment cost in every gbuffer program, which is the change
	// upstream 0.9.0 is credited with in the triage. The evidence is in the
	// front end's assembly: gbuffers_terrain.fsh has no FogV2 in it at all, and
	// gbuffers_water.fsh has eleven because the water is drawn after this pass
	// and fogs itself.

	gl_FragData[1] = vec4(scene, 1.0);

	/* DRAWBUFFERS:409 */
#endif

	// ⚠️ THE CLOUD REFLECTION PANORAMA (batch 909). This program is the only one that can reach the
	// cloud march, so it is the one that fills the direction map the reflections read - see
	// /environment/clouds/cloud_panorama.glsl.
	//
	// It is written for EVERY fragment because this program now names colortex9 as a render target,
	// and a fragment shader cannot leave one of its outputs undefined: outside the tile the value is
	// a zero, and nothing ever reads that part of the buffer.
	//
	// b1028: the tile now accumulates per texel (same direction, same texel every frame),
	// Bliss-style: 94% history + 6% current, first two frames take the current frame whole.
	// The dither grain is averaged away here instead of reaching the reflections; wind is
	// not frozen - density still moves with time, only the sampling noise is held still.
	#if defined(VOLUMETRIC_CLOUDS)
		ivec2 cloudPanoramaTexel = ivec2(gl_FragCoord.xy) - CLOUD_PANORAMA_ORIGIN;

		if (cloudPanoramaTexel.x >= 0 && cloudPanoramaTexel.y >= 0
			&& cloudPanoramaTexel.x < CLOUD_PANORAMA_WIDTH
			&& cloudPanoramaTexel.y < CLOUD_PANORAMA_HEIGHT) {
			vec3 cloudPanoramaRay = CloudPanoramaDirection(
				(vec2(cloudPanoramaTexel) + 0.5)
					/ vec2(CLOUD_PANORAMA_WIDTH, CLOUD_PANORAMA_HEIGHT));

			// The panorama is read by rough water and glass reflections at
			// 512x256, so it marches at half the screen's VIEW count - see
			// CloudPanoramaSteps. Only the view count: the light march's reach is
			// exponential in its count and halving it would mis-shade the cloud.
			// The last argument is the cloud's mass depth (batch 1037), which only the
			// screen layer's temporal history reads. The panorama has no reprojected
			// history at all - its accumulation is the same-texel EMA below - so the
			// answer is discarded here rather than carried somewhere it would not be
			// used.
			float panoMassDistance = 0.0;

			vec4 panoNow = VolumetricClouds(
				cloudPanoramaRay, cameraPosition, shadowLightPosition,
				CloudPanoramaSteps(), panoMassDistance);

			vec4 panoPrev = texelFetch(
				colortex9, CLOUD_PANORAMA_ORIGIN + cloudPanoramaTexel, 0);
			float panoMix = frameCounter >= 2 ? 0.06 : 1.0;
			gl_FragData[3] = mix(panoPrev, panoNow, panoMix);
		} else {
			gl_FragData[3] = vec4(0.0);
		}
	#else
		gl_FragData[3] = vec4(0.0);
	#endif
}
