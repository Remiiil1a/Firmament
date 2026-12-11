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
// channel is the water mask, both as before; BLUE is the material ID the fragment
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
// the translucent gbuffer, which runs BEFORE this one, so a reflection samples the previous frame's
// panorama. A clear would leave every reflection looking into an empty buffer, which reads exactly
// like "the option does nothing". The flag is declared here as well as in shaders.properties
// because the two loaders read it from different places (see the note on colortex3Clear in
// composite1.fsh).
const int RGBA16F = 0;
const int colortex9Format = RGBA16F;
const bool colortex9Clear = false;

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
// and this is the pass that draws it.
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
// /environment/clouds/volumetric.glsl for what it is, why it is drawn here rather
// than with the sky, and what it costs.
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

vec3 ApplyFog(
	mat4 inverseProjection,
	vec3 fragCoord,
	vec3 background,
	float skyLight
) {
	// Project back to view space from the fragment coordinates
	vec3 viewPos = ViewPosFromDepth(inverseProjection, fragCoord.z);

	// Into world axes through the matrix the geometry was drawn with, for the
	// reason given where the cloud layer's ray is turned the same way, below.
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
	vec4 fog = Fog(sky, fragDistance, fragDistance, skyLight);

	return background * fog.a + fog.rgb;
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
		// a point, and it is turned into the world's axes the same way the cloud
		// layer's ray and the fog's own position are, for the reason given at
		// those two places: the matrix the geometry was drawn with is not quite
		// the inverse of the one the camera is described by while the view is
		// bobbing.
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

	#if defined(VOLUMETRIC_CLOUDS) && defined(CLOUD_MARCH_AVAILABLE)
		// The cloud layer belongs to the sky and to nothing else, and a pixel the
		// depth buffer says has nothing in front of it is exactly a sky pixel.
		//
		// This is the only place it can be drawn: it needs a direction and a
		// camera position rather than a surface, and it needs the depth buffer to
		// be finished, so that it can both be occluded by the terrain and shadow
		// the terrain - the surface programs do the second half of that from
		// BlockyCloudTransmittance.
		bool skyPixel = depth >= 1.0;

		// Distant terrain's depth, read once for the two tests below that need it.
		//
		// 1.0 is the far plane, which is what this holds when the mod is not
		// drawing anything at the pixel - and also what it holds everywhere when
		// the mod is not installed, since the branch that reads it is compiled
		// out and the initialiser is all that is left.
		float dhDepth = 1.0;

		#ifdef DISTANT_HORIZONS
			// Distant terrain is drawn into this buffer but writes its depth to a
			// texture of its own, so the test above does not see it: without this
			// the layer would be drawn over terrain that is in front of it.
			dhDepth = texelFetch(dhDepthTex0, ivec2(gl_FragCoord), 0).r;
			skyPixel = skyPixel && dhDepth >= 1.0;
		#endif

		// The ray, turned from view space into world axes the same way the
		// surface programs turn their positions: by dotting it against the
		// world's axes taken from the matrix the geometry was drawn with,
		// rather than through that matrix's inverse. The two agree except for
		// the inverse's own error while the view is bobbing, and that error is
		// enough to make a cloud layer visibly shift - subtly in the sky, and
		// plainly in the hard-edged shadow it casts on the ground.
		vec3 cloudViewRay = normalize(
			ViewPosFromDepth(gbufferProjectionInverse, 1.0));
		mat3 viewRotation = mat3(gbufferModelView);
		vec3 cloudRay = vec3(
			dot(cloudViewRay, viewRotation * vec3(1.0, 0.0, 0.0)),
			dot(cloudViewRay, viewRotation * vec3(0.0, 1.0, 0.0)),
			dot(cloudViewRay, viewRotation * vec3(0.0, 0.0, 1.0)));

		// Whether the layer is in front of whatever this pixel holds, which is
		// not the same question as whether this pixel is sky.
		//
		// Flown above the clouds, every pixel the layer covers has terrain behind
		// it and there is no sky left to draw the layer on, which is why the
		// clouds used to disappear up there. The layer is measured against the
		// scene instead: how far along this ray it sits, against how far away the
		// scene at this pixel is. Both directions are the same expression - a ray
		// going up and a ray going down reach the layer at a positive distance,
		// because the sign of the height difference and the sign of the ray's
		// vertical component are the same.
		bool cloudInFront = skyPixel;

		if (!cloudInFront && abs(cloudRay.y) > 1.0e-4) {
			// ⚠️ THE LAYER'S DISTANCE IS MEASURED THE WAY THE LAYER IS DRAWN
			// (batch 855). This used to be `(CloudLayerBottom() - cameraPosition.y)
			// / cloudRay.y`, which is where the ray crosses a horizontal PLANE -
			// and the noise styles no longer draw a plane, they draw a shell. The
			// two agree to within a percent above five degrees of elevation and
			// disagree by a quarter at one degree, which is exactly the band where
			// the layer is faintest and the occlusion test decides whether it is
			// drawn at all.
			//
			// NOTE: The blocky style still draws a slab, and for it the shell's
			// entry is the same number to within the curvature over twelve blocks -
			// which is nothing. So one expression serves both, and it is the one
			// the march itself uses.
			float layerDistance = 0.0;
			float layerExit = 0.0;

			vec3 shellOrigin = vec3(
				0.0, CLOUD_PLANET_RADIUS + cameraPosition.y, 0.0);
			vec3 shellDir = vec3(length(cloudRay.xz), cloudRay.y, 0.0);

			if (!CloudShellSpan(shellOrigin, shellDir, layerDistance, layerExit)) {
				layerDistance = -1.0;
			}

			// BATCH 802: THE SCENE'S DISTANCE IS MEASURED AGAINST WHICHEVER DEPTH
			// BUFFER ACTUALLY HOLDS THE SCENE HERE.
			//
			// This read depthtex1 alone, and distant terrain is not in it: the mod
			// keeps its depth in dhDepthTex0, so at every pixel it covers this
			// compared the layer against the far plane. The far plane is further
			// than the layer, so the layer was judged to be in front and drawn
			// over the distant terrain - which is the author's report that the
			// clouds are always drawn on top of it.
			//
			// The two buffers are not interchangeable and neither is a fallback
			// for the other: each holds the nearest surface of the geometry its
			// own renderer drew, and a pixel can have either, both or neither.
			// What is wanted is the nearest of the two, so both are measured and
			// the smaller distance wins. A pixel with nothing in either is the far
			// plane in both, and the skyPixel test above has already taken it.
			//
			// dhDepthTex0 rather than dhDepthTex1, although the buffer it is paired
			// with here is depthtex1 and that one is the opaque-only pair. The
			// reason is where this pass sits rather than what the two textures
			// mean: this is the DEFERRED stage, which runs after the mod's opaque
			// pass and before its translucent one (dh_water.fsh defines
			// AFTER_DEFERRED), so at this moment dhDepthTex0 holds only the mod's
			// OPAQUE geometry and the two are the same picture. Either name would
			// read correctly today; this one is chosen because it is the pair that
			// stays correct if this test is ever moved later in the frame, where
			// the translucent half would be in the buffer and the opaque one would
			// not.
			//
			// The distant one is measured through its own projection, because the
			// mod's near and far planes are not the game's - the same reason
			// ViewPosFromDepth takes the matrix as an argument rather than
			// assuming one.
			//
			// Each buffer is only measured where it holds something, and the
			// starting value is "nothing in front" rather than a distance read
			// from the far plane. That is not tidiness: the far plane is where
			// the inverse projection's w collapses, so asking it for a position
			// is a division by zero - and this branch is now reached at exactly
			// the pixels where the game's own buffer holds the far plane and the
			// mod's holds terrain, which is the case that used to be impossible
			// here. A distance that is not a number would fail the comparison
			// below and take the layer out of the picture instead of putting it
			// behind the terrain, which is a different bug with the same cause.
			float sceneDistance = 1.0e30;

			if (depth < 1.0) {
				sceneDistance = length(
					ViewPosFromDepth(gbufferProjectionInverse, depth));
			}

			#ifdef DISTANT_HORIZONS
				if (dhDepth < 1.0) {
					sceneDistance = min(
						sceneDistance,
						length(ViewPosFromDepth(dhProjectionInverse, dhDepth)));
				}
			#endif

			cloudInFront = layerDistance > 0.0
				&& layerDistance < sceneDistance;
		}

		if (cloudInFront) {
			// 0 keeps the style's own step count here: the screen march is
			// unchanged, and only the panorama asks for its own.
			vec4 cloud = VolumetricClouds(
				cloudRay, cameraPosition, shadowLightPosition, 0);
			scene = mix(scene, cloud.rgb, cloud.a);
		}
	#endif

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

		scene = ApplyFog(
			gbufferProjectionInverse,
			vec3(gl_FragCoord.xy, depth),
			scene,
			skylight
		);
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
				scene = ApplyFog(
					dhProjectionInverse,
					vec3(gl_FragCoord.xy, depth),
					scene,
					skylight
				);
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
	// The tile is filled from scratch every frame, so there is no accumulation here - a static
	// camera sees a stable picture because the clouds are stable, not because anything is averaged.
	// The march is dithered, so a still frame does carry a little grain; it is the TAA pass that
	// resolves it, exactly as it does for the sky behind it.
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
			gl_FragData[3] = VolumetricClouds(
				cloudPanoramaRay, cameraPosition, shadowLightPosition,
				CloudPanoramaSteps());
		} else {
			gl_FragData[3] = vec4(0.0);
		}
	#else
		gl_FragData[3] = vec4(0.0);
	#endif
}