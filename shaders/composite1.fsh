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

#version 150 compatibility

// Whether this pass composites the volumetric fog - the pack's master switch for
// the medium, declared in /environment/effects/volumetric_fog.glsl and written
// again here.
//
// A pass that TESTS an option has to declare it (batch 581). An `#ifdef` on a
// macro that is not defined anywhere in this translation unit is false, so without
// this line the fog below would compile out of the frame entirely while every file
// still looked right. The check that would have caught it is
// `_check_shader_sources.ps1` rule 2, "an option tested in this program but defined
// elsewhere in the pack"; /program/post/postprocessing.fsh declares the same option
// for the same reason.
#define VOLUMETRIC_FOG

// The temporal anti-aliasing resolve.
//
// The gbuffer programs render the world with a sub-pixel offset that walks one
// step of a low-discrepancy sequence per frame (see /lib/taa.glsl, and the TAA
// section of shaders.properties for the sequence itself), and this pass is what
// turns those offset frames into a single smoother image, by averaging each one
// with a history of the ones before it.
//
// The history is reprojected with the previous frame's camera matrices, so that
// it lands in the right place while the camera moves. There are no motion
// vectors to reproject anything that moves on its own with, so instead the
// history is rejected wherever it disagrees with the current frame.
//
// This pass runs before the final one, so all of this happens in linear HDR
// light rather than on the tonemapped image.

// ⚠️ ASK FOR THE CLOUD MAP'S SAMPLER BEFORE ANYTHING INCLUDES IT (batch 914). Both
// environment/lighting/reflections.glsl (which defines SkyReflectionColor) and
// environment/lighting/environment_reflection.glsl reach for the panorama header, and whichever
// gets there first decides whether the real sampler or the zero-returning stub is baked in. The
// stub would compile into a perfectly green chain and a sky with no clouds in it, which is the
// mistake b910 made one file over.
#define CLOUD_PANORAMA_READ

#include "/lib/taa.glsl"

// The history buffer keeps its contents between frames, so that there is
// something to accumulate onto. If it were cleared every frame, this pass would
// only ever average the current frame with the clear color, which shows up as a
// dark, flat, smeared image rather than as anti-aliasing.
//
// The flag is declared here as well as in shaders.properties because the two
// loaders read it from different places.
const bool colortex3Clear = false;

const int R11F_G11F_B10F = 0;
const int RGBA16F = 0;
const int colortex3Format = RGBA16F;

// The cloud layer's own temporal history (batch 1020), in the same two
// declarations colortex3 gets above and for the same reasons: Iris reads the clear
// flag out of the GLSL sources, so it is declared here as well as in
// shaders.properties, and the format is spelled out because it has to be a float
// target - what the accumulation keeps is the cloud march's premultiplied HDR
// colour, and an 8-bit target would clip a bright cloud and quantise the 0.2
// sample this pass mixes in into banding.
//
// ⚠️ IT IS colortex11 BECAUSE THAT IS THE ONE THAT IS FREE, and batch 1018 is
// why that is worth saying. b1018 wrote this history to colortex16 and the pack
// would not load: Iris 1.8.x has MAX_COLOR_BUFFERS = 16, and RenderTargets.java
// 345-351 throws while the pipeline is being built for any index >= 16. colortex0
// to 15 were all spoken for then, so the design went back on the shelf. Batch 1019
// deleted the anti-aliasing's SMAA chain and left colortex10 and colortex11 with no
// reference anywhere in the pack; this takes 11 and leaves 10 empty.
const bool colortex11Clear = false;
const int colortex11Format = RGBA16F;

// BATCH 762: THE MIPMAP FLAG HAS TO BE DECLARED HERE, NOT WHERE THE BUFFER IS
// WRITTEN, AND THAT IS WHY BATCH 760 DID NOTHING.
//
// Batch 760 declared colortex4MipmapEnabled in program/post/copy_and_fog.fsh,
// which is the program that declares colortex4's FORMAT. That is the wrong place
// for a different flag: Iris reads the mipmap directives per program
// (ProgramDirectives, `colortex<N>MipmapEnabled`), and it builds the chain only
// for the buffers a COMPOSITE pass names (CompositeRenderer.setupMipmapping,
// called from the composite pass loop). copy_and_fog runs in the DEFERRED stage,
// and DeferredRenderer never generates a mipmap at all - so the flag was read,
// recorded against a pass that cannot use it, and the chain was never built.
// textureLod then returns level 0 for every level, which is a blur of zero.
//
// The declaration belongs in the pass that SAMPLES the chain, which is this one.
// Iris builds it after this pass runs, so the chain is built from this frame's
// copy - the deferred pass wrote colortex4 earlier in the frame.
const bool colortex4MipmapEnabled = true;

uniform sampler2D colortex0;

// The previous frame, resolved, which is what this pass accumulates onto.
//
// Declared by /environment/lighting/environment_reflection.glsl, which this pass
// includes above the first use of it (HistorySample); a uniform may only be
// declared once per program, and that include is where this pass's buffer
// declarations now live.
//
// Since batch 664 this buffer also carries the environment reflection, because
// the reflection is applied ahead of the resolve below. That is the point of the
// move - the resolve averages the reflection's dither - and the trade it brings,
// a reflection in the history that can trail something moving on its own, is
// recorded where the reflection is applied in main().

// The depth buffer that includes translucents, so that it matches what is
// actually in colortex0. (depthtex1 is the opaque-only depth, which the water
// reflections use.)
//
// Declared HERE rather than in /environment/lighting/environment_reflection.glsl,
// although that file reads this buffer too: the fog upscale above reads it long
// before that include, and a shader has to see a declaration before the code that
// uses it. The library is included lower in this file and uses this declaration.
// depthtex2 is the other way round - this pass only reads it in main(), which is
// below the include, so the library declares it.
uniform sampler2D depthtex0;

// The depth without the hand and without translucents (batch 635). The hand is in
// depthtex0 and absent from this one, so comparing the two is how a hand pixel is
// recognised without a mask buffer - the same pair the reflection's own
// hand-in-front test uses, in main().
//
// Also declared in /environment/lighting/environment_reflection.glsl.

// Distant terrain's depth, which is the only place it is written (batch 802).
//
// The mod draws its terrain into the same colour buffers this pack writes, but
// it keeps its depth in textures of its own - so depthtex0 and depthtex1 are the
// far plane at every pixel it covers, and any test that asks either of them
// "is anything here" answers no. Two places in this pack ask that question and
// both were wrong because of it: the End's sky overwrite in main(), and the
// cloud layer's occlusion test in /program/post/cloud_march.fsh.
//
// dhDepthTex0 is the one WITH translucents, which is the pair of depthtex0
// rather than of depthtex1 - the same choice the cloud layer makes, and for the
// same reason: what is wanted is the nearest thing at the pixel, whatever drew
// it.
#ifdef DISTANT_HORIZONS
	uniform sampler2D dhDepthTex0;

	// The mod's own projection, for the one thing this pass needs from it: the
	// distance to the terrain it drew. Iris registers dhProjectionInverse as a
	// per-frame uniform for EVERY program (MatrixUniforms.addDHMatrix), and the two
	// other programs that measure a DH distance - copy_and_fog and cloud_march -
	// declare it the same way.
	uniform mat4 dhProjectionInverse;
#endif

// The volumetric fog, which this pass composites into the frame in front of the
// resolve. See the note where it is added, near the bottom of the file.
uniform sampler2D colortex1;

// The sky light at this pixel, written by the surface programs and not touched
// since. It arrived with the environment reflection in batch 664: the reflection
// is faded out by it, and this pass reads it nowhere else. (Its other reader,
// copy_and_fog.fsh, declares its own copy.)
uniform sampler2D colortex2;

uniform mat4 gbufferProjectionInverse;
uniform mat4 gbufferModelViewInverse;
uniform mat4 gbufferPreviousProjection;
uniform mat4 gbufferPreviousModelView;

uniform vec3 cameraPosition;
uniform vec3 previousCameraPosition;

// THE WATER THE VIEW IS LOOKING THROUGH (batch 711).
//
// The two settings files that define the water, and the uniform that says the eye is
// in it. Both are needed by the absorption applied at the end of main(); the note
// there says why it is applied here and nowhere else.
#include "/environment/water/absorption_settings.glsl"
#include "/environment/water/absorption.glsl"

uniform int isEyeInWaterFog;

// The water's own colour, for the boundary fog below: its hue from the attenuation
// coefficients above (WaterFogHue), its brightness from the pack uniform in
// shaders.properties. Declared here rather than taken from environment/fog.glsl, which
// this pass does not include.
uniform float underwaterFogIntensity;

// How the boundary fog below turns the water's haze (UnderwaterHazePerMetre, from
// environment/water/absorption.glsl) into the distance it covers. At the gain below the
// water is twice the haze per block - 0.024 at BALANCED - which is 5.6% at ten blocks,
// 21% at twenty, 60% at forty and 91% at sixty-four: the near field is left alone and
// the far end of the frame is the water's colour. A denser preset brings that reach in
// by the same factor as the haze, because both sides read one number. The gain is a
// constant and not a second option on purpose - two knobs for one haze is how an
// underwater look ends up with two looks.
const float UNDERWATER_BOUNDARY_GAIN = 2.0;

// The distance the far plane is treated as. It only has to be far enough that the fog
// is saturated there; nothing measures it against anything else.
const float UNDERWATER_BOUNDARY_FULL = 128.0;

// VOLUMETRIC FOG BEGIN
//
// The fog's upscale, which this pass now owns. It used to live in the final pass,
// and it is a function rather than a file because the pack holds one invariant
// above tidiness: no new file goes into `shaders/` (see the brief, rule 4). The
// final pass still declares the medium's settings and its own debug views, so what
// it kept of the upscale is written out below where it is used.
//
// The three constants and the two functions are the filter, and the division of
// labour between them is the whole of it:
//
// * the GATE decides. A tap whose surface is more than FOG_UPSAMPLE_DEPTH_GATE
// blocks from this fragment's is dropped outright. A gate and not a weight,
// because a multiplier never rejects, it only reduces: measured across a one
// to three block gap - a kerb, a step, a fence rail, a leaf - a smooth weight
// passed 18%, 7.5% and 2.9% of the fog from the surface BEHIND onto the one in
// front, and that fog was marched to its own surface, so it is a different
// ray's answer. Bliss gates for the same reason.
// * the GAUSSIAN spatial weight makes that decision fade rather than step. Nine
// taps with exp(-d^2) over the three-by-three do not remove the ambiguity at a
// silhouette - nothing read at this resolution can - but they give it three
// candidates along each axis instead of two. A hard gate with bilinear weights
// alone is a mosaic on the four-pixel grid, which is what batch 572 was.

// The largest distance a weight comparison is ever given, in blocks.
//
// A depth at the far plane has no distance to contribute. The unprojection of
// depth 1.0 is the far end of the projection's own depth range: Minecraft sets a
// finite far plane, so that point is finite, but the same arithmetic on a
// projection whose far plane is at infinity divides by a w that reaches zero and
// gives +Inf, and two of those subtracted from each other are NaN rather than
// zero - a NaN weight, a NaN sum, and a black speckle on the frame.
//
// So the far plane is given this number instead, deliberately far past anything
// that can be drawn: the far plane is the vanilla view distance in blocks, 512 at
// the 32 chunks the game allows, and no surface in the frame is anywhere near ten
// thousand blocks away. Two distances that are both clamped were both at the far
// plane, and the weights of such a pair come out equal - which is the flat case
// this upscale has to reproduce exactly.
const float FOG_UPSAMPLE_MAX_DISTANCE = 1.0e4;

// How far apart in distance two points have to be before the fog stops sharing
// between them, in blocks.
//
// Absolute rather than a fraction of the distance, and that is geometric: a
// fence rail one block in front of a wall is one block in front of it whether the
// player is standing next to it or two hundred blocks away, and a threshold that
// grew with distance would keep the two blended together in the far field, which
// is where a soft edge is most visible.
//
// Its cost is the far field and it is a real one: a slope crossed by one fog
// texel changes depth by more than a block, so on distant terrain the gate rejects
// taps that are legitimately on the same surface. The taps on the pixel's own texel
// survive - their gap is zero by construction - so the result degrades to the plain
// read rather than to nothing.
const float FOG_UPSAMPLE_DEPTH_GATE = 1.0;

// The smallest weight sum the normalisation may divide by. Below it the plain
// bilinear read is the answer.
//
// The gate makes this MORE likely to be reached, not less: with a gate a tap is
// either fully in or fully out, so at a silhouette against a distant background it
// is entirely possible for none of them to pass. That is the right fallback rather
// than a compromise - a pixel whose every neighbour is another surface should show
// the fog of its own surface, and the bilinear read is the one weighted by area
// alone, needing no neighbour to agree about anything.
//
// 1e-30 sits eight decades above the smallest normal float (1.18e-38), so a sum
// that passes it is never denormal and the division keeps its full precision.
const float FOG_UPSAMPLE_WEIGHT_EPSILON = 1.0e-30;

// How far the surface at one pixel is from the eye, in blocks, from the depth the
// fog pass marched to and the matrix it marched with.
//
// The same linearisation the fog pass itself applies to the depth it stopped at,
// because both numbers the weights compare have to be the same quantity; a distance
// worked out any other way would be a different measurement of the same pixel.
//
// And one guarantee: what comes back is always a finite number, inside
// FOG_UPSAMPLE_MAX_DISTANCE, for any depth at all. Every weight is a difference of
// two of these, and a difference needs both sides to be numbers: Inf - Inf is NaN,
// and a NaN weight is a NaN sum and a black speckle on the frame. Two ways a
// distance could stop being a number, and both are closed here.
float FogViewDistance(ivec2 pixel, float depth) {
	// The far plane - and the sky, which is drawn with depth writing off and so
	// sits at exactly this depth - is not a place with a distance.
	//
	// Written inverted, `!(depth < 1.0)`, because a NaN fails every comparison:
	// an inverted test catches it and `depth >= 1.0` does not. A depth that is not
	// a number is exactly the input that must not reach a subtraction.
	if (!(depth < 1.0)) {
		return FOG_UPSAMPLE_MAX_DISTANCE;
	}

	// Everything below the near plane is pulled up to it: a depth outside 0..1
	// cannot come out of a depth buffer, but this clamp is what makes the matrix
	// product below finite for every input rather than only for the inputs the game
	// happens to produce.
	depth = max(depth, 0.0);

	vec2 ndc = vec2(pixel) * 2.0 / vec2(viewWidth, viewHeight) - 1.0;

	vec4 viewPosH = gbufferProjectionInverse * vec4(ndc, depth * 2.0 - 1.0, 1.0);

	float viewDistance = length(viewPosH.xyz / viewPosH.w);

	// A ceiling, because the division above is by a w that reaches zero at the
	// far end of the depth range. Written as a comparison rather than as min(),
	// because min() cannot order a NaN - a NaN fails this test and takes the
	// ceiling. That is what makes the guarantee above hold for every input.
	return viewDistance < FOG_UPSAMPLE_MAX_DISTANCE
		? viewDistance : FOG_UPSAMPLE_MAX_DISTANCE;
}

// The scattered light of the fog, read at this fragment rather than wherever a
// bilinear read of the quarter-resolution buffer happened to land.
//
// A plain texture() of that buffer takes the four texels around the fragment and
// mixes them by area alone, and one of those texels can easily straddle a
// silhouette: a quarter-resolution texel is four pixels across, so its centre can
// sit on the wall while the rest of it covers the sky behind. Bilinear then mixes
// the fog of the sky into the wall, which is the halo this exists to remove. The
// depth buffer says which texels belong to this fragment's surface, so the filter
// asks the depth before it mixes.
// The one answer this function gives when the fog buffer holds something that is
// not a fog: no scattered light and full transmittance, which is the state the
// fog pass itself starts from and the one the picture reads as "the scene,
// unchanged".
//
// BATCH 792: THIS IS A FUNCTION NOW BECAUSE THE GUARD HAD THREE EXITS AND ONLY
// ONE OF THEM WAS CHECKED.
//
// `UpsampleVolumetrics` returns from three places - the full-resolution branch at
// the top, the weight-sum fallback in the middle, and the filtered result at the
// bottom - and the non-finite test used to sit on the last one only. The other
// two handed `colortex1`'s contents straight back:
//
//     if (fogSize == ivec2(viewWidth, viewHeight)) {
//         return texelFetch(colortex1, ...);          // unchecked
//     }
//     ...
//     if (!(weightSum > FOG_UPSAMPLE_WEIGHT_EPSILON)) {
//         return texture(colortex1, screenCoord);     // unchecked
//     }
//
// That is the reported bug. colortex1 is not cleared (colortex1Clear = false) and
// Iris allocates it with a null data pointer, so on the first frame after a world
// load it holds whatever the driver had in that memory. The weight-sum fallback
// is reached on exactly the pixels where the depth gate rejected every tap - and
// on a first frame with no valid depth history that is a large region, not a
// handful of edge pixels. What comes back is a NaN or an infinity, it is
// multiplied into the picture by `shown = shown * volumetrics.a + volumetrics.rgb`,
// and the tonemapper draws it as black.
//
// It spreads when the camera moves because the fog pass's own history read is
// reprojected: a bad texel is sampled by its neighbours as the view turns, and
// each of those is written back as a bad texel. It does not spread when the
// camera is still because that path reads the SAME texel with texelFetch, so a
// bad texel stays exactly where it is.
//
// The test is the pack's usual comparison form, because a NaN fails every
// comparison and so is rejected by the negation. A finite sixteen-bit value can
// never trip it: RGBA16F's largest finite value is 65504, so dot(x,x) tops out
// near 1.3e10 against a bound of 1e18.
vec4 FogOrNothing(vec4 fog) {
	if (!(dot(fog, fog) < 1.0e18)) {
		return vec4(0.0, 0.0, 0.0, 1.0);
	}

	return fog;
}

vec4 UpsampleVolumetrics(vec2 screenCoord, float depth) {
	ivec2 fogSize = textureSize(colortex1, 0);

	// The buffer at the frame's own size is the other setting
	// shaders.properties offers, and it needs no upscale at all: one fog texel is
	// one pixel, so the read is the write. Asked of the buffer rather than decided
	// by an #ifdef on the option, because the option is a property of the buffer and
	// the buffer is the authority on how big it is - the defect batch 533 is named
	// for was exactly those two disagreeing.
	if (fogSize == ivec2(viewWidth, viewHeight)) {
		return FogOrNothing(texelFetch(colortex1, clamp(ivec2(gl_FragCoord.xy),
			ivec2(0), fogSize - 1), 0));
	}

	vec2 fogTexel = screenCoord * vec2(fogSize) - 0.5;

	// The base is deliberately NOT clamped into the buffer, although it is
	// outside it at the frame's edge: on the first column of the frame floor() gives
	// -1, and on the last it gives the last texel, whose upper tap is one past the
	// end. Moving the base would move frac with it, and frac is what the spatial
	// weights are measured from - a base pulled inward on the first column leaves
	// frac negative, which hands the taps on its right a mirrored offset and turns
	// the filter into an extrapolation.
	ivec2 base = ivec2(floor(fogTexel));
	vec2 frac = fogTexel - vec2(base);

	ivec2 fogLast = fogSize - 1;
	ivec2 fullLast = ivec2(viewWidth, viewHeight) - 1;

	// The full-resolution pixel that stands at the centre of the fog texel at
	// `base`, which is the point its fog was built from.
	//
	// The 4 is the ratio between the two sizes at the quarter this pack ships the
	// buffer at, which is the only scale this branch can be reached with. Where the
	// allocation is the exact quarter of the frame that is the writer's own depth
	// pixel for this texel; a frame whose width or height is not a multiple of four
	// can leave the loader an integer allocation a fraction off the quarter, which
	// puts this a texel out at most - and a texel of error in a depth GATE is not a
	// texel of error in the fog.
	ivec2 fullTexel = base * 4 + ivec2(2);

	float fragmentDistance = FogViewDistance(ivec2(gl_FragCoord.xy), depth);

	vec4 sum = vec4(0.0);
	float weightSum = 0.0;

	for (int i = -1; i <= 1; i++) {
		for (int j = -1; j <= 1; j++) {
			// Skipped rather than clamped: with the base able to sit at the
			// buffer's edge this ring reaches one texel past it, and reading the edge
			// texel twice there would weight that texel three times over. The sum is
			// normalised at the bottom, so dropping a tap costs nothing but the tap.
			ivec2 tapTexel = base + ivec2(i, j);

			if (tapTexel.x < 0 || tapTexel.y < 0
				|| tapTexel.x > fogLast.x || tapTexel.y > fogLast.y) {
				continue;
			}

			vec2 offset = vec2(i, j) - frac;
			float spatial = exp(-dot(offset, offset));

			// Each tap's distance is taken through the tap's OWN pixel, not
			// through this fragment's: the ray that was marched to build this texel's
			// fog is the one through the centre pixel, and measuring the distance
			// along the fragment's ray instead tilts it and makes the taps disagree
			// with a surface they are standing on.
			//
			// Clamped into the depth texture, because texelFetch outside a texture
			// is undefined rather than clamped - a driver may return anything,
			// including a value that linearises to a NaN - and this ring reaches past
			// the frame's edges near the border. The distance is worked out at this
			// same clamped pixel, so the depth and the distance stay the pair they
			// were.
			ivec2 tapPixel = clamp(fullTexel + ivec2(i, j) * 4, ivec2(0), fullLast);
			float tapDepth = texelFetch(depthtex0, tapPixel, 0).r;

			float tapDistance = FogViewDistance(tapPixel, tapDepth);

			// The gap needs no guard of its own, which is the point of the bound
			// FogViewDistance holds: both distances are finite and inside
			// FOG_UPSAMPLE_MAX_DISTANCE, so the gap is finite - never Inf - Inf,
			// which is the NaN this guards against.
			float depthGap = abs(tapDistance - fragmentDistance);

			bool tapOnThisSurface = depthGap <= FOG_UPSAMPLE_DEPTH_GATE;

			float weight = tapOnThisSurface ? spatial : 0.0;

			sum += texelFetch(colortex1, tapTexel, 0) * weight;
			weightSum += weight;
		}
	}

	// Normalised, so the result is the weighted average of the taps rather than
	// their sum: the nine weights are a Gaussian kernel and do not add up to one,
	// and the taps at the buffer's edge are dropped outright, so the divisor is a
	// different number in every pixel.
	//
	// The test is a bound rather than `> 0.0`, and it is written inverted. Both
	// parts are load-bearing: a sum just above zero is weights that all belong to
	// something else being divided by each other for no reason, and every
	// comparison against a NaN is false, so a sum that has somehow become a NaN
	// takes this branch as well instead of being divided.
	if (!(weightSum > FOG_UPSAMPLE_WEIGHT_EPSILON)) {
		return FogOrNothing(texture(colortex1, screenCoord));
	}

	vec4 result = sum / weightSum;

	// The filtered path's own guard, kept where it was: the division cannot make a
	// non-finite value on its own - the weights are never negative, so the quotient
	// is bounded by the largest tap - but a tap that is already a NaN or an
	// infinity would carry straight through it. See FogOrNothing for why the other
	// two exits needed the same test.
	return FogOrNothing(result);
}

// VOLUMETRIC FOG END

// The one copy of the previous-frame reprojection. See /lib/reproject.glsl, and
// BATCH_LOG.md 210 for why this is a file and not three.
#include "/lib/reproject.glsl"

uniform vec2 windowToScreen;
uniform float blindness;

// The pack's sky, which this pass uses to take back the sky pixels in the End.
// Uniforms: dimension, biome_category, the atmosphere's own
#include "/environment/sky.glsl"

// The material model, for the option switches the environment reflection is
// built on, and the reflection helpers it calls.
#include "/environment/lighting/pbr.glsl"
#include "/environment/lighting/reflections.glsl"

// The trace's step budget, which is an option rather than the water reflections'
// constant. Has to be set before the include below, which only falls back to its
// own default if nobody has chosen one.
#define RAYMARCH_STEPS PBR_SSR_STEPS

#include "/lib/raytrace.glsl"

// The environment reflection, back in this pass as of batch 664.
//
// It has to come after the four includes above: EnvironmentReflection calls into
// the sky, the material model, the reflection helpers and the tracer. And it has
// to come before HistorySample and main(), because it is where the uniforms this
// pass uses for them are declared - colortex3, colortex4, depthtex0, depthtex1,
// depthtex2, gbufferProjection, gbufferModelView and windowToNdc - and a shader
// has to see a declaration before the code that uses it.
//
// Where it samples, and why that is no longer the resolved image, is at the top
// of that file. Where it is applied, and the trade that comes with applying it
// before the resolve, is in main().
#include "/environment/lighting/environment_reflection.glsl"

// TEMPORARY DIAGNOSTIC (b501): the End's sky and the view bob.
//
// Draws, over the End's sky, three pairs of dots at three fixed world directions.
// The bright dot of each pair is that direction taken through the matrix the
// Declared once, unconditionally and outside the conditional below: Iris reads
// this directive from the raw source text, so having one in each branch of an
// #if would leave it unclear which one applies. The list names the buffers in
// the order their gl_FragData outputs are written: index 0 is the colour,
// index 1 the history, index 2 the cloud layer's own history (batch 1020).
// All three are written whether anti-aliasing is on or off.
// colortex3 used to be skipped when it was off, because nothing read the
// buffer in that case - which stopped being true when the environment
// reflection moved into a pass of its own (batch 267): that pass read this one
// for the world to trace over. Batch 664 moved the reflection back into this
// pass and it traces colortex4 now, so colortex3 is this pass's own history
// again; it is still written unconditionally, because the write is what keeps
// the buffer flow through the pipeline the same on both settings.
//
// ⚠️ THE FORM CHANGED IN BATCH 1020, AND THE THIRD TARGET IS WHY. DRAWBUFFERS
// is read one character per attached buffer, so it reaches as far as nine and no
// further: /program/post/volumetric_fog.fsh keeps it because colortex1 is inside
// that reach, and /program/post/cloud_march.fsh had to change form for colortex15
// for the same reason. A two-character argument is two buffers rather than an
// ordinal - "DRAWBUFFERS:11" is buffer 1 twice, not buffer eleven - so the cloud
// history cannot be named that way at all, whatever the characters are.
// RENDERTARGETS is the directive that does reach it, and it takes a comma
// separated list of the attachment indices the GLSL writes to, in gl_FragData
// order: the same form /program/world/lit.fsh uses for its five. So the list
// below is colortex0, colortex3 and colortex11, in that order, and all three are
// written on every path.
/* RENDERTARGETS: 0,3,11 */

// The resolved image of the previous frame, at the given screen position,
// fetched with a Catmull-Rom filter rather than with the bilinear one that a
// plain texture() would use.
//
// Wherever the reprojected coordinate lands between texels - which is everywhere
// the camera is moving - a bilinear fetch blends the four neighbours around it,
// and the result is what gets accumulated and blended again next frame, and
// again the frame after that. The history is therefore low-pass filtered once
// per frame, and a moving camera slowly softens the picture it is accumulating.
// Catmull-Rom interpolates rather than approximates and carries small negative
// lobes, so detail that falls between texels passes through instead of being
// averaged away. This is how Mellow Shader's temporal filter fetches its history
// (texture_catmullrom_fast in global/post/taa.glsl, and its TAA_MODE 3); the
// neighbourhood clamp in main() is what keeps the overshoot at an edge from
// ringing.
//
// The two axes are resolved separately and only five of the sixteen taps that
// would take are kept, which is what makes it affordable.
// Whether a history texel may be allowed to contribute to the filtered sample.
//
// The test is "exactly zero, or not a number", and not "dark". colortex3 is
// RGBA16F (see colortex3Format at the top of this file), which DOES encode a NaN
// and an infinity - so the zero this looks for is not the buffer rounding a bad
// value away, it is a value that reached the buffer as zero. The distinction
// matters and was wrong here until batch 760: the note used to say the format was
// R11F_G11F_B10F, which has no NaN encoding, and the guard chain below was argued
// from that. The guard is still worth having - a zero written by something
// upstream is still not a colour - but it is not the mechanism the old note
// described, and a NaN now survives into the buffer rather than becoming a zero.
// A genuinely dark pixel is not exactly zero and passes.
//
// ⚠️ BATCH 791: THE ALPHA IS THE "WAS THIS TEXEL EVER WRITTEN" MARKER, AND THAT
// IS WHAT MAKES THE FIRST FRAME AFTER A WORLD LOAD SAFE.
//
// The write at the bottom of this file is
//
//     gl_FragData[1] = vec4(max(resolved, vec3(1.0e-7)), currentUsable ? 1.0 : 0.0);
//
// so the alpha this pack ever stores is EXACTLY 0.0 or EXACTLY 1.0 - never
// anything else, on any frame. A texel whose alpha is neither was not written by
// this pass, and on the first frame after a world load that is every texel:
// colortex3 is not cleared (colortex3Clear = false) and Iris allocates it with a
// null data pointer, so it holds whatever the driver had in that memory.
//
// WHY THE FRAME-COUNT GUARD ALONE IS NOT ENOUGH. `frameCounter >= 2` below is
// correct only while the counter is reset when the buffers are allocated. It is
// not: Iris pre-warms the pipeline at the title screen (Iris.java:152,
// `preparePipeline(DimensionId.OVERWORLD)`), which caches the dimension AND
// resets the counter, and the title screen then renders for as long as the player
// leaves it there - each of those frames advancing the counter
// (MixinGameRenderer.java:473). Entering the world calls preparePipeline again
// for a dimension that is already cached, so PipelineManager.java:27-29 does NOT
// reset it. The counter arrives in the world already large, both guards pass on
// the very first frame, and the history is read while it is still uninitialised.
//
// A pack reload does not show it because destroyEverything() calls
// destroyPipeline(), which clears `pipelinesPerDimension` (PipelineManager.java:90)
// - so the next preparePipeline DOES reset the counter and the guards fire. That
// asymmetry is exactly the reported symptom: first world entry yes, reload no.
//
// So the guard is on the CONTENT, which cannot lie, rather than on a frame count,
// which can. The frame-count test is kept as well: it is still the right answer
// when the counter is reset, and it costs one comparison.
bool HistoryTapUsable(vec4 tap) {
	bool written = tap.a == 0.0 || tap.a == 1.0;
	return written && (dot(tap.rgb, tap.rgb) < 1.0e18) && (tap.rgb != vec3(0.0));
}

vec3 HistorySample(vec2 coord) {
	vec2 size = vec2(viewWidth, viewHeight);
	vec2 position = coord * size;

	// The texel the coordinate sits in, and the offset within it.
	vec2 center = floor(position - 0.5) + 0.5;
	vec2 f = position - center;
	vec2 f2 = f * f;
	vec2 f3 = f2 * f;

	// The tension: 0.65 is Mellow's value, between the 0.5 of a Catmull-Rom
	// spline and the 1.0 of a linear one.
	float c = 0.65;
	vec2 w0 = -c * f3 + 2.0 * c * f2 - c * f;
	vec2 w1 = (2.0 - c) * f3 - (3.0 - c) * f2 + 1.0;
	vec2 w2 = -(2.0 - c) * f3 + (3.0 - 2.0 * c) * f2 + c * f;
	vec2 w3 = c * f3 - c * f2;

	vec2 w12 = w1 + w2;
	vec2 invSize = 1.0 / size;

	// Clamped, because the taps reach a texel or two past the coordinate and the
	// history is not to be read from outside itself.
	vec2 middle = clamp((center + w2 / w12) * invSize, 0.0, 1.0);
	vec2 low = clamp((center - 1.0) * invSize, 0.0, 1.0);
	vec2 high = clamp((center + 2.0) * invSize, 0.0, 1.0);

	// Each tap is checked before it is allowed to contribute, and that is the
	// guard against the black blot growing. It belongs here rather than in the
	// clamp in main(), because this is where the growing happens: the filter
	// reaches two texels and carries negative lobes, so one black texel is not
	// merely read - it is spread into the pixels around it with a weight, and each
	// of those is a black history over a clean frame the frame after. The
	// statistical clamp cannot stop that, because every step of it is small and
	// plausible. Never letting the black into the sum can.
	vec3 color = vec3(0.0);
	float total = 0.0;
	float weight;

	vec4 tap4;
		tap4 = texture(colortex3, vec2(middle.x, middle.y)).rgba;
	weight = w12.x * w12.y * tap4.a;
	if (HistoryTapUsable(tap4)) { color += tap4.rgb * weight; total += weight; }

		tap4 = texture(colortex3, vec2(middle.x, low.y)).rgba;
	weight = w12.x * w0.y * tap4.a;
	if (HistoryTapUsable(tap4)) { color += tap4.rgb * weight; total += weight; }

		tap4 = texture(colortex3, vec2(low.x, middle.y)).rgba;
	weight = w0.x * w12.y * tap4.a;
	if (HistoryTapUsable(tap4)) { color += tap4.rgb * weight; total += weight; }

		tap4 = texture(colortex3, vec2(high.x, middle.y)).rgba;
	weight = w3.x * w12.y * tap4.a;
	if (HistoryTapUsable(tap4)) { color += tap4.rgb * weight; total += weight; }

		tap4 = texture(colortex3, vec2(middle.x, high.y)).rgba;
	weight = w12.x * w3.y * tap4.a;
	if (HistoryTapUsable(tap4)) { color += tap4.rgb * weight; total += weight; }

	// Every tap unusable is the one case this cannot answer, and it is a real
	// one: a frame in which the whole neighbourhood was not a number leaves the
	// history black at all five. Returning black there would keep it black, but the
	// caller's own exactly-zero test replaces a black sample with the current
	// frame - which is the value that has to win that case. So black is returned on
	// purpose, as a signal rather than as a colour.
	//
	// And the same is done for a *negative* or vanishing total, which the
	// arithmetic allows now that the sum is over the taps that survived rather than
	// over all five. The weights carry negative lobes, so a set in which only those
	// survive sums below zero - and dividing by it would produce a large, entirely
	// plausible-looking colour, which is worse than an obvious black because the
	// exactly-zero test downstream would not catch it. Treating the unusable sum as
	// "no history" sends it down the same path as the all-black case.
	if (total < 1.0e-4) {
		return vec3(0.0);
	}

	// The taps left out have weight too, so the result is normalised by the sum of
	// the ones that were kept - now including any dropped for being black - rather
	// than trusting them to add up to one.
	return color / total;
}

// The cloud layer, marched by deferred1 into a buffer smaller than the frame
// (batch 1015). The scale is VOLUMETRIC_CLOUD_RESOLUTION's, applied as
// `size.buffer.colortex15` in shaders.properties; what this pass does with it is
// CloudUpsample, below.
uniform sampler2D colortex15;

// The cloud layer's own history (batch 1020): last frame's premultiplied colour in
// rgb and its coverage in a, written to gl_FragData[2] by this pass. Iris swaps the
// main and alt sides of a buffer when the pass ends, so a composite that reads what
// it writes is reading the previous frame - which is exactly the accumulation.
uniform sampler2D colortex11;

// The layer's geometry, for the one test the upsample cannot make: whether the layer is in
// front of this pixel's surface. `/environment/clouds/cloud_shape.glsl` is self-contained -
// options, the layer's heights, and CloudShellSpan - and declares no uniform at all, which is
// why it can be included by a pass that has none of the march's machinery.
#include "/environment/clouds/cloud_shape.glsl"

// The world direction of this pixel's ray, turned out of view space with the INVERSE model
// view. The deferred pass uses the transpose of the forward matrix, which is the same rotation
// only while the matrix is orthonormal - and view bobbing makes it affine (PROGRESS 5.1).
vec3 CloudPixelWorldDir(vec2 screenUv) {
	vec4 viewPosH = gbufferProjectionInverse
		* vec4(screenUv * 2.0 - 1.0, 1.0, 1.0);

	return mat3(gbufferModelViewInverse) * normalize(viewPosH.xyz / viewPosH.w);
}

// Where the nearest surface at this pixel is, in blocks, and whether there is one.
//
// ⚠️ THIS IS NOT FogViewDistance, AND THE OVERLAP OF ONE LINE IS THE WHOLE OF
// BATCH 1017. FogViewDistance is built for the UPSAMPLE's tap weights: both numbers a
// weight subtracts are of its kind, and it ends in a ceiling so that difference can
// never be Inf - Inf. That ceiling is right there and wrong here, twice:
//
//   THE SKY READS EXACTLY THE CEILING. FogViewDistance answers 1.0e4 for a pixel with
//   no surface, because the far plane "is not a place with a distance" - and the gate
//   then asked `enter < 1e4` of a ray that enters the layer 96,448 blocks away on the
//   horizon. Every ray below 4.14 degrees of elevation failed it, so the layer was not
//   composited there at all: a horizon-parallel hard edge, at a distance no fade
//   option can move. Measured by _team_bfog/d3_gate_1017.py.
//
//   REAL GEOMETRY PAST TEN THOUSAND BLOCKS READS AS IF IT WERE AT TEN. Distant
//   Horizons draws terrain out there and this file's note on dhDepthTex0 says the
//   mod's depth is the only place it exists - so the gate compared the layer against
//   the sky instead of against that terrain. That is b802's "clouds are always drawn
//   on top of the distant terrain" arriving from the other side.
//
// So the honest number: uncapped, from whichever buffer holds the nearest surface, and
// a separate answer for "nothing here" - because that is not a distance, and the two
// cases are not the same question. Same arithmetic as the deferred pass had before
// b1015 deleted it.
bool CloudSceneDistance(ivec2 pixel, out float sceneDistance) {
	sceneDistance = 1.0e30;

	vec2 ndc = vec2(pixel) * 2.0 / vec2(viewWidth, viewHeight) - 1.0;

	float depth = texelFetch(depthtex1, pixel, 0).r;
	if (depth < 1.0) {
		vec4 viewPosH = gbufferProjectionInverse
			* vec4(ndc, depth * 2.0 - 1.0, 1.0);
		sceneDistance = length(viewPosH.xyz / viewPosH.w);
	}

	// dhDepthTex0 is the one WITH translucents - the pair of depthtex0 rather than of
	// depthtex1 - and this file already makes that choice for the End's sky. What is
	// wanted here is the nearest thing at the pixel, whatever drew it.
	#ifdef DISTANT_HORIZONS
		float dhDepth = texelFetch(dhDepthTex0, pixel, 0).r;
		if (dhDepth < 1.0) {
			vec4 dhViewPosH = dhProjectionInverse
				* vec4(ndc, dhDepth * 2.0 - 1.0, 1.0);
			sceneDistance = min(
				sceneDistance, length(dhViewPosH.xyz / dhViewPosH.w));
		}
	#endif

	return sceneDistance < 1.0e30;
}

// Whether the layer stands between the eye and whatever this pixel holds.
//
// ⚠️ THIS IS THE TEST THE DEFERRED PASS USED TO MAKE (b1015 deleted it from there, and this
// puts it back where the silhouette is). The upsample's depth weight cannot do this job: it
// compares the depth of a tap against the depth of the centre pixel, so a terrain pixel and a
// cloud texel whose centre is also terrain agree perfectly and the cloud is painted onto the
// land - a one-to-three pixel rim along the near side of every ridge, trunk and chunk edge.
//
// `sceneDistance` comes from CloudSceneDistance above and is only meaningful when
// `sceneIsSky` is false: a pixel with no surface has no distance to compare against,
// and comparing one anyway is what b1015's version of this function did (b1017).
//
// `layerEntry` is how far along the ray the layer is first entered, in blocks, and
// it is handed back because this function has already computed it: CloudShellSpan
// answers it, and batch 1020's cloud history needs the world point of the cloud it
// is trying to accumulate. It is 0.0 for every answer except a true one - a ray
// that misses the shell, or a layer behind the surface, leaves it at zero, and the
// caller must not read it in those cases. The DECISION is unchanged; only the
// number it was made with comes back with it.
bool CloudLayerInFront(vec3 worldDir, float sceneDistance, bool sceneIsSky,
	out float layerEntry) {
	layerEntry = 0.0;

	if (abs(worldDir.y) < 1.0e-4) {
		return false;
	}

	vec3 shellOrigin = vec3(0.0, CLOUD_PLANET_RADIUS + cameraPosition.y, 0.0);
	vec3 shellDir = vec3(length(worldDir.xz), worldDir.y, 0.0);

	float enter = 0.0;
	float exit = 0.0;

	if (!CloudShellSpan(shellOrigin, shellDir, enter, exit)) {
		return false;
	}

	// The span has hit, so this is the layer's entry whatever the two tests below
	// decide - the sky path returns true from here, and the history wants the entry
	// for those pixels too.
	layerEntry = enter;

	// ⚠️ A PIXEL WITH NOTHING IN IT IS NOT COMPARED TO A DISTANCE AT ALL (b1017).
	//
	// This is the line b1015 deleted: the deferred pass had `bool cloudInFront =
	// skyPixel;` and asked the shell only whether the ray met it. The distance test
	// exists to answer "is the layer in front of this surface", and a pixel with no
	// surface has no such question - the layer is in front of the far plane by
	// construction. Asking it anyway is what put the one-ten-thousand cap into the
	// picture, as a fixed elevation instead of a fade.
	if (sceneIsSky) {
		return true;
	}

	// NOTE: `enter > 0.0` IS KEPT AS IT WAS, and what it does when the camera is INSIDE
	// the shell is worth writing down: CloudShellSpan answers a ZERO entry there, so the
	// test refuses the composite and the layer disappears from the screen while the
	// player is inside it. That is not this batch's regression - the deferred pass had
	// the same `> 0.0` before b1015 - so it is recorded in PROGRESS.md section 7 rather
	// than changed here, where it would ride along with a fix the author has to be able
	// to attribute on its own.
	return enter > 0.0 && enter < sceneDistance;
}

// How fast the upscale's depth weight gives up on a tap, per unit of scene depth.
//
// ⚠️ A TUNED NUMBER, NOT A DERIVED ONE. The two depths compared here are the
// window-space ones the pack reads everywhere, not distances in blocks, so the
// unit is the depth buffer's own squashed one and the value cannot be argued out
// of anything in this file. Moving it UP sharpens the cloud's edge - fewer taps
// from the far side of a silhouette survive - and starts cutting the layer along
// the geometry it crosses; moving it DOWN softens the edge back towards the plain
// bilinear upscale this pass had before the depth test. 0.5 is where the design
// started, and it is the number to move first if terrain colour shows along a
// cloud edge.
const float CLOUD_UPSAMPLE_DEPTH_FALLOFF = 0.005;

// colortex15 at the frame's size, blended with the four texels this pixel lands
// between, and weighted so that a tap standing on different geometry does not get
// a vote.
//
// ⚠️ THE TWO TEXTURES ARE AT DIFFERENT SIZES, so there are two coordinate
// spaces in here and they must not be mixed up:
//
//   the cloud  this pixel's position in the cloud buffer's own texel grid is
//              fragCoord * textureSize(colortex15) / vec2(viewWidth, viewHeight),
//              with the half-texel offset of a texel CENTRE added - which is the
//              `+ 0.5` before the scale and the `- 0.5` after it;
//   the scene  full resolution, so a cloud tap is looked up at the fraction of the
//              frame its cell covers rather than at its index.
//
// The depth weight is what stops the bleed. Bilinear alone averages four clouds
// regardless of what is behind them, so at every depth discontinuity - a hilltop
// against the sky, a trunk, the edge of a chunk - it smears cloud over geometry it
// does not belong to and pulls terrain colour into the cloud's edge. A tap whose
// scene depth is far from this pixel's loses its weight, and what is left is
// renormalised, so the answer is still a blend of the neighbours that actually
// stand on this pixel's surface.
//
// ⚠️ THE TAPS ARE PREMULTIPLIED HERE, and that is not decoration.
// volumetric.glsl returns the cloud's OWN colour with the coverage in `a` - it
// divides `scattered` by `1 - transmittance` before returning - so four taps mean
// nothing until each is turned into `rgb * a`. The composite in main() then reads
// the returned rgb as already multiplied, which is why it is a plain
// `scene * (1.0 - a) + rgb`.
vec4 CloudUpsample(vec2 fragCoord, float sceneDepthHere) {
	ivec2 cloudSize = textureSize(colortex15, 0);
	vec2 cloudScale = vec2(cloudSize) / vec2(viewWidth, viewHeight);
	vec2 screenScale = 1.0 / cloudScale;

	// NOTE: NO `+ 0.5` ON `fragCoord` (b1016). `gl_FragCoord` is already at a pixel's
	// centre, so adding another half texel put every tap half a texel out: at full
	// resolution the four-tap blend became a half-pixel-shifted 2x2 average instead of
	// the passthrough it has to be.
	vec2 uv = fragCoord * cloudScale - 0.5;
	ivec2 corner = ivec2(floor(uv));
	vec2 within = fract(uv);

	ivec2 sceneMax = ivec2(textureSize(depthtex1, 0)) - 1;

	vec4 weighted = vec4(0.0);
	vec4 bilinear = vec4(0.0);
	float weightSum = 0.0;

	for (int i = 0; i < 2; i++) {
		for (int j = 0; j < 2; j++) {
			ivec2 tap = corner + ivec2(i, j);
			vec4 cloudTap = texelFetch(
				colortex15, clamp(tap, ivec2(0), cloudSize - 1), 0);
			cloudTap = vec4(cloudTap.rgb * cloudTap.a, cloudTap.a);

			float tapWeight = (i == 0 ? 1.0 - within.x : within.x)
				* (j == 0 ? 1.0 - within.y : within.y);
			ivec2 tapPixel = clamp(
				ivec2((vec2(tap) + 0.5) * screenScale),
				ivec2(0), sceneMax);
			float tapDepth = texelFetch(depthtex1, tapPixel, 0).r;

			// NOTE: THE WEIGHT IS A DIFFERENCE OF DISTANCES IN BLOCKS, not of the raw
			// depth buffer values, and that is the whole reason it can cut. The buffer is
			// non-linear: the sky reads 1.0 and a hilltop five hundred blocks nearer reads
			// about 0.9995, so a weight taken on those two numbers is 0.9998 - no cut at
			// all, which is what this line did before it was measured. FogViewDistance is
			// the pass's own lineariser and it ceilings at 10,000 blocks, so the sky
			// saturates while real geometry does not.
			float depthWeight = exp(-abs(
				FogViewDistance(tapPixel, tapDepth)
				- FogViewDistance(ivec2(fragCoord), sceneDepthHere))
				* CLOUD_UPSAMPLE_DEPTH_FALLOFF);

			weighted += cloudTap * (tapWeight * depthWeight);
			bilinear += cloudTap * tapWeight;
			weightSum += tapWeight * depthWeight;
		}
	}

	// Every tap was rejected - geometry thinner than one cloud texel on all four
	// sides: a fence, a chain, the rim of a pane. Dividing by the sum would be a
	// division by nearly zero, and the depth has nothing to say in that case, so the
	// plain bilinear blend is the answer. It is also the continuous one: it is what
	// the weighted sums converge to as the weights go to zero together.
	if (weightSum < 1.0e-5) {
		return bilinear;
	}

	return weighted / weightSum;
}

// How much of the cloud's accumulated history each frame keeps.
//
// 0.80 is a five-frame history: 1 / (1 - 0.80) = 5. Vibroscat runs 24 frames and
// Bliss 0.875 (eight), and both are longer, because a dither that is several pixels
// wide needs more frames averaged than a one-pixel one. This pack takes the shorter
// history on purpose: the reprojection here is camera-only, so wind that drifts the
// layer is not tracked, and the longer the history the further a moving edge is
// dragged behind its cloud. Five frames is where the deck stops looking dithered
// without the layer visibly trailing - raise it if the deck is still noisy, lower it
// if the trail shows.
//
// It is a constant rather than an option: it is a reconstruction parameter, not a
// preference. Move this line, not the menu.
const float CLOUD_HISTORY_STRENGTH = 0.80;

// Whether one tap of the cloud's history may contribute to the filtered sample.
//
// ⚠️ THIS IS NOT HistoryTapUsable, AND THE DIFFERENCE IS WHY IT EXISTS.
// HistoryTapUsable's alpha test is colortex3's written-marker: this pass writes
// exactly 0.0 or 1.0 there, so an alpha that is neither was never written by this
// pass - which is what makes the first frame after a world load safe even though the
// frame counter is not (see the long note on it).
//
// colortex11's alpha is a cloud's REAL COVERAGE: 0 is the march's "nothing here"
// and anything up to 1 is a partial cloud. It cannot carry that marker, so the
// content test has to be a range test instead:
//
//   * exactly 0 is no cloud at that texel, and no cloud is no history to keep;
//   * a coverage outside 0..1 cannot have been written by this pass. `clear = false`
//     only turns off the PER-FRAME clear: Iris still clears every buffer it creates,
//     once, when the pipeline is built (RenderTargets' fullClearRequired, which the
//     clear pass honours whatever the buffer's own flag says). So the first frame
//     reads zeros, and a zero coverage is rejected by the test above. What is left
//     is the pipeline being reused: the title screen runs this dimension, so a world
//     entered from it starts from that run's last frame, which is a legal-looking
//     cloud and is NOT caught here. Nothing bounds that but the reprojection tests
//     above and the 0.8 per frame decay - which is why it is a one-off fade and not a
//     blot: no clamp feeds itself here, so the value can only shrink;
//   * a colour that is not a number fails dot(v, v) < 1.0e18 - a NaN fails every
//     comparison - so the conjunction rejects it. colortex11 is RGBA16F and does
//     encode one, so the colour is tested rather than assumed.
bool CloudHistoryTapUsable(vec4 tap) {
	return tap.a > 0.0 && tap.a <= 1.0
		&& (dot(tap.rgb, tap.rgb) < 1.0e18);
}

// The cloud layer's history at the given screen position, filtered with the same
// Catmull-Rom as HistorySample above: the same tension, the same five taps, and the
// same normalisation by the sum of the taps that survived.
//
// What differs is the data and the availability test. The data is the whole vec4,
// not the colour alone: colortex11 holds premultiplied colour in rgb and coverage in
// a (CloudUpsample's own convention), so rgb and a are filtered by the same kernel
// and the answer stays premultiplied - `current * (1 - a) + rgb` in main() then
// means there what it meant before. The kernel's weights are therefore the taps'
// weights by themselves, NOT multiplied by the tap's coverage the way
// HistorySample's are (there that factor is the written-marker, not a colour).
// Weighting the colour by its coverage and normalising it separately would give the
// same premultiplied answer in exact arithmetic, but only one sum cannot drift once
// the negative lobes make both overshoot.
//
// Coverage 0 is refused rather than given a zero weight on purpose: a negative lobe
// times a tap that was never cloud would subtract from a cloud that is. "No cloud
// here" is not a sample, it is the absence of one.
//
// The all-unusable answer is a sentinel, vec4(0.0, 0.0, 0.0, -1.0), not black. A
// black cloud is a value this filter can legitimately produce, and the caller has to
// fall back to the current frame when nothing was usable - alpha is real coverage and
// can never be negative, so -1 is outside the range and `cloudHistory.a > 0.0`
// rejects it without a second flag being carried around. The same answer is returned
// when the kept weights sum to something that is not positive, which the negative
// lobes allow and HistorySample answers with black for the same reason.
vec4 CloudHistorySample(vec2 coord) {
	vec2 size = vec2(viewWidth, viewHeight);
	vec2 position = coord * size;

	// The texel the coordinate sits in, and the offset within it.
	vec2 center = floor(position - 0.5) + 0.5;
	vec2 f = position - center;
	vec2 f2 = f * f;
	vec2 f3 = f2 * f;

	// The tension: 0.65 is Mellow's value, between the 0.5 of a Catmull-Rom
	// spline and the 1.0 of a linear one.
	float c = 0.65;
	vec2 w0 = -c * f3 + 2.0 * c * f2 - c * f;
	vec2 w1 = (2.0 - c) * f3 - (3.0 - c) * f2 + 1.0;
	vec2 w2 = -(2.0 - c) * f3 + (3.0 - 2.0 * c) * f2 + c * f;
	vec2 w3 = c * f3 - c * f2;

	vec2 w12 = w1 + w2;
	vec2 invSize = 1.0 / size;

	// Clamped, because the taps reach a texel or two past the coordinate and the
	// history is not to be read from outside itself.
	vec2 middle = clamp((center + w2 / w12) * invSize, 0.0, 1.0);
	vec2 low = clamp((center - 1.0) * invSize, 0.0, 1.0);
	vec2 high = clamp((center + 2.0) * invSize, 0.0, 1.0);

	// Only the taps that pass the test contribute, and the weights of the ones that
	// did not are left out of the total as well - which is the normalisation
	// HistorySample uses. The five are checked in the same order and fetched at the
	// same coordinates as there.
	vec4 color = vec4(0.0);
	float total = 0.0;
	float weight;
	vec4 tap4;

	tap4 = texture(colortex11, vec2(middle.x, middle.y));
	weight = w12.x * w12.y;
	if (CloudHistoryTapUsable(tap4)) { color += tap4 * weight; total += weight; }

	tap4 = texture(colortex11, vec2(middle.x, low.y));
	weight = w12.x * w0.y;
	if (CloudHistoryTapUsable(tap4)) { color += tap4 * weight; total += weight; }

	tap4 = texture(colortex11, vec2(low.x, middle.y));
	weight = w0.x * w12.y;
	if (CloudHistoryTapUsable(tap4)) { color += tap4 * weight; total += weight; }

	tap4 = texture(colortex11, vec2(high.x, middle.y));
	weight = w3.x * w12.y;
	if (CloudHistoryTapUsable(tap4)) { color += tap4 * weight; total += weight; }

	tap4 = texture(colortex11, vec2(middle.x, high.y));
	weight = w12.x * w3.y;
	if (CloudHistoryTapUsable(tap4)) { color += tap4 * weight; total += weight; }

	if (total < 1.0e-4) {
		return vec4(0.0, 0.0, 0.0, -1.0);
	}

	return color / total;
}

void main() {
	ivec2 pixel = ivec2(gl_FragCoord.xy);
	vec2 screenCoord = gl_FragCoord.xy * windowToScreen;

	vec3 current = texelFetch(colortex0, pixel, 0).rgb;

	// ⚠️ THE CLOUD LAYER IS COMPOSITED HERE, AND THE PASS IS NOT A CHOICE
	// (batch 1015); the filter itself is CloudUpsample above.
	//
	// It cannot go in composite. Iris requires every draw buffer of a pass to be the
	// same size, and composite writes the volumetric fog, which is quarter-size
	// (`size.buffer.colortex1=0.25 0.25`). The scene is the frame's size, so putting
	// the layer over it needs a pass whose targets are all that size - this one:
	// DRAWBUFFERS:03 are both full resolution.
	//
	// It has to be here, at the top, rather than after the resolve: the march is
	// dithered, and the resolve below is what averages that dither away. Composited
	// after the resolve, every dithered sample would reach the screen at full
	// strength, and the layer would look like noise rather than like cloud.
	//
	// Premultiplied, because CloudUpsample returns its taps in that form.
	float sceneDepthHere = texelFetch(depthtex1, pixel, 0).r;
	vec4 cloudLayer = CloudUpsample(gl_FragCoord.xy, sceneDepthHere);

	// NOTE: THE EXACT TEST GATES THE COMPOSITE (b1016), and the upsample only supplies the
	// smooth edge inside the region it admits. See CloudLayerInFront for why the weight
	// cannot stand in for it.
	vec3 cloudWorldDir = CloudPixelWorldDir(
		gl_FragCoord.xy / vec2(viewWidth, viewHeight));

	// ⚠️ AND IT ASKS A DIFFERENT QUESTION THAN IT DID IN b1016 (b1017): the distance
	// it compares against is now the honest one from CloudSceneDistance, and a pixel
	// with no surface is admitted on the shell hit alone. FogViewDistance stays where
	// it belongs - in the upsample's tap weights above.
	float sceneDistanceHere = 0.0;
	bool sceneIsSky = !CloudSceneDistance(pixel, sceneDistanceHere);

	// ⚠️ THE LAYER GETS ITS OWN TEMPORAL HISTORY HERE (batch 1020), and this
	// block is the whole of the decoupling. It sits in front of the scene resolve -
	// that is not a choice, see the note above - which puts it in front of the
	// resolve's variance clamp as well, and the clamp is what it has to get away
	// from.
	//
	// The clamp is built for a dither that moves one pixel per frame: it takes the
	// 3x3 neighbourhood of the current frame and cuts the history to the mean plus
	// or minus TAA_CLAMP deviations. b1015 changed the cloud's dither from 1 px to
	// 2-3 px blocks, and the layer is marched at half or a third of the screen, so
	// at a third ONE CLOUD TEXEL IS 3x3 SCREEN PIXELS. The statistics read
	// colortex0, where the cloud arrives through this pass's own composite - so of
	// the nine samples exactly ONE carries the cloud and eight are whatever is
	// behind it, and a bright cloud over a dark background is the 1-of-9 shape that
	// b1021's note at the clamp is about. The band also narrows against the noise:
	// measured in b1017 as clamp/noise 5.15 -> 3.31, the layer's history was being
	// cut away by a test
	// that has nothing to say about it. Both reference packs keep the cloud out of
	// the scene clamp; this is the same answer, on a buffer of the layer's own.
	//
	// ⚠️ THERE IS NO CLAMP ON THIS HISTORY, and that is the deliberate
	// difference from the scene's. The clamp exists to throw away history that
	// disagrees, and what it would be asked to judge here is the block-constant
	// dither it cannot see. The price is the trail recorded against
	// CLOUD_HISTORY_STRENGTH: a moving edge is dragged for about five frames.
	//
	// ⚠️ THE ONE APPROXIMATION: THE CLOUD'S DISTANCE IS THE LAYER'S ENTRY.
	// The march samples the cloud somewhere along the ray, not at its entry, and the
	// point that goes into the history has to be one the camera can reproject - so
	// this uses the entry, which CloudLayerInFront has already computed (that is why
	// it hands it back now). The error is zero at the near edge of a cloud and grows
	// with the ray's depth inside the layer; the alternative is marching a second
	// time here, which is the cost this pass cannot pay.
	//
	// NOTE: the distance is floored at one block, and that is not cosmetic. A camera
	// inside the shell gets an entry of exactly zero from CloudShellSpan, and the sky
	// branch of CloudLayerInFront returns before the `enter > 0.0` test - so those
	// pixels would hand ReprojectWorldPosition a point at the camera, where the
	// projection's w is about zero. offScreen would catch the result, so it would be
	// safe and would throw away every history sample in exactly the place the layer is
	// around the player. A floor of one block keeps them.
	float cloudLayerEntry = 0.0;
	bool cloudInFront = CloudLayerInFront(
		cloudWorldDir, sceneDistanceHere, sceneIsSky, cloudLayerEntry);

	// The b1017 path, and what the two branches below start from: with
	// CLOUD_HISTORY off this is what is composited, the same expression the pass
	// used before b1018.
	vec4 cloudAccumulated = cloudLayer;

	#ifdef CLOUD_HISTORY
		if (cloudInFront) {
			vec3 cloudWorldPos = cameraPosition
				+ cloudWorldDir * max(cloudLayerEntry, 1.0);

			Reprojection cloudReprojection =
				ReprojectWorldPosition(cloudWorldPos, screenCoord);

			// The same two reprojection tests the scene's history gets, plus the
			// frame counter because this buffer has no written-marker (see
			// CloudHistoryTapUsable). The camera-only part is the approximation above:
			// wind that moves the cloud between frames is not in here at all.
			bool cloudHistoryUsable = !cloudReprojection.offScreen
				&& !cloudReprojection.behindCamera && frameCounter >= 2;

			vec4 cloudHistory = cloudHistoryUsable
				? CloudHistorySample(cloudReprojection.previousCoord)
				: vec4(0.0);

			// ⚠️ NO VARIANCE CLAMP HERE, and this is the one place where the
			// cloud is treated differently from the scene on purpose. The test is only
			// "is what came back a colour": the sentinel CloudHistorySample returns
			// when no tap was usable carries alpha -1, and the same rejection covers
			// a history that failed the reprojection or the frame counter.
			if (dot(cloudHistory, cloudHistory) < 1.0e18
				&& cloudHistory.a > 0.0) {
				cloudAccumulated = mix(
					cloudHistory, cloudLayer, 1.0 - CLOUD_HISTORY_STRENGTH);

				// ⚠️ AND THE COVERAGE IS CLAMPED AFTER THE MIX, which is b1018's
				// review finding rather than its author's first draft. The Catmull-Rom
				// taps carry negative lobes, so the filtered coverage can overshoot
				// past 1 - and `current * (1 - a)` below would then take a NEGATIVE
				// amount of the scene away, while the `a <= 1` in
				// CloudHistoryTapUsable would refuse the whole frame's history next
				// time round. A cloud that brightens and then freezes.
				cloudAccumulated.a = clamp(cloudAccumulated.a, 0.0, 1.0);
			}
		}
	#endif

	if (cloudInFront) {
		current = current * (1.0 - cloudAccumulated.a) + cloudAccumulated.rgb;
	}

	// Kept as it arrived, for the debug view below: the repair further down would
	// otherwise hide exactly what that view exists to show - and since batch 664
	// the environment reflection is added to `current` after this line, so the
	// left half of that view is the frame with no reflection in it either.
	//
	// It does carry the cloud layer composited above, and that is the right answer
	// for this view: the layer is part of the scene this pass is handed, not a
	// repair this pass makes to it (batch 1015).
	vec3 currentRaw = current;

	// Whether what the geometry wrote here is a colour at all.
	//
	// This is the one place a bad value can be caught before it becomes permanent.
	// Everything downstream reads this buffer back - the neighbourhood below, the
	// clamp that is built from it, and the history this pass writes - so a pixel
	// that is not a number does not just spoil one frame: it spoils the average of
	// everything around it, and then it is written into the history for the next
	// frame to read. That is what a black blot that grows until it covers the
	// terrain is, and it needs no help from any one effect: with a long enough
	// history the clamp's own neighbourhood is black too, mean and deviation are
	// both zero, and the region holds itself in place until the view turns far
	// enough for the reprojection to fall off the screen and reset it.
	//
	// One bound rather than three tests, because a NaN fails every comparison:
	// "is this inside the range I can use" is false of it, which is why the
	// negation is the check. See BATCH_LOG.md 131.
	bool currentUsable = dot(current, current) < 1.0e18;

	// BATCH 758: THE ENVIRONMENT REFLECTION IS COMPUTED HERE AND APPLIED AFTER
	// THE RESOLVE.
	//
	// Batches 664 and 674 are the history of the other arrangement. 664 moved the
	// reflection into this pass so the history would average its dither; 674
	// widened the neighbourhood clamp by |reflectionDelta| so the clamp would not
	// cut the reflected part back out. Both were right about what they solved, and
	// together they made a reflection live as long as the picture around it -
	// about 1/(1-0.85) = 6.7 frames at the TAA_STRENGTH of the day. That is
	// the author's trailing, lagging water reflection.
	//
	// BATCH 778: the default was 0.125 then, a 1.1-frame history, and b1013 moved it
	// to 0.85 - about 6.7 frames - which is what pushes the swing this note describes
	// onto whatever rides in that history. The arrangement below is unchanged:
	// trail this note describes is gone. The arrangement below is unchanged -
	// the reflection is still composited after the resolve - and that is why the
	// reflection does not trail. What the short history buys is the swing the
	// author reported in 777; see the note on TAA_STRENGTH in lib/taa.glsl.
	//
	// Neither reference pack puts a reflection in its temporal history. Sundial
	// composites in Composite0 through Composite3 and resolves in Composite7 and
	// Composite9; Bliss composites in composite1.fsh and resolves in
	// composite5.fsh. In both the reflection is an INPUT to the resolve, not part
	// of its history, so it is never averaged across frames and cannot trail.
	//
	// So the trace still happens here - it needs this pixel's depth and material,
	// and it is the same work either way - but the result is applied to `resolved`
	// below rather than to `current`. The two values are declared outside the
	// branch so that they survive to that point.
	//
	// WHAT THIS COSTS, and why it is not paid in the history. The trace dithers its
	// ray start, and a reflection applied after the resolve is a fresh noisy sample
	// with nothing downstream to average it - which is exactly why 664 moved it.
	// The answer is not to put it back: it is to stop the trace needing a temporal
	// average. `traceDither` in environment_reflection.glsl is a spatial dither
	// now, so one frame of it is already as smooth as the average used to be. See
	// the note there.
	//
	// One-step rollback: `git -C Firmament revert <this commit>`.
	vec3 environmentReflection = vec3(0.0);
	vec3 reflectionWeight = vec3(0.0);

	#if defined(PBR_SSR)
	// The view position is rebuilt here rather than passed in: this pass has only
	// the pixel it is writing, and every buffer it needs is read by coordinate.
	//
	// depthtex1 rather than depthtex0: the tracer marches the opaque depth buffer,
	// so the ray has to start on the surface that buffer describes. depthtex0 has
	// the translucents in it, and at any pixel where a water or glass surface is
	// in front the two are different surfaces - so the ray would set out from the
	// glass and immediately meet the block behind it, which is a reflection of the
	// wrong thing from the wrong place.
	float reflectionDepth = texelFetch(depthtex1, pixel, 0).r;

	// Whether the hand is in front of whatever this pixel's opaque depth
	// describes - see the note on depthtex2 above. A pixel the item covers is the
	// item's to shade, and no reflection of the world behind it may be computed
	// for it, let alone replace any of its colour.
	//
	// Which buffer holds the hand, corrected in batch 634 from the TAA audit: Iris
	// and OptiFine both document depthtex2 as the depth WITHOUT the hand and
	// without translucents, so the hand is in depthtex0 and absent from depthtex2
	// - the opposite of what this test assumed until then, which made it false at
	// every pixel and left the hand shaded with the reflection of the wall behind
	// it. Comparing against depthtex2 this way is true exactly where something is
	// in the frame that depthtex2 does not have. Translucents satisfy it too, and
	// they are already refused below by seenThrough.
	bool handInFront = texelFetch(depthtex0, pixel, 0).r
		< texelFetch(depthtex2, pixel, 0).r;

	if (reflectionDepth < 1.0 && !handInFront) {
		vec3 reflectionNdc = vec3(
			gl_FragCoord.xy * windowToNdc,
			reflectionDepth * 2.0) - 1.0;
		vec4 reflectionViewPosH =
			gbufferProjectionInverse * vec4(reflectionNdc, 1.0);
		vec3 reflectionViewPos =
			reflectionViewPosH.xyz / reflectionViewPosH.w;

		// Whether this pixel is being looked at through something translucent,
		// which the reflection declines to be computed for - see the note on the
		// parameter in environment_reflection.glsl.
		//
		// The two depth buffers answer it between them: only one of them has the
		// translucent pass in it, so the one with the translucents in it being the
		// nearer of the two means there is a water, ice or glass surface in front
		// of whatever is drawn at this pixel.
		bool seenThrough = texelFetch(depthtex0, pixel, 0).r
			< texelFetch(depthtex1, pixel, 0).r;

		// How much of the environment this pixel takes, as a colour, out of the
		// function as well as the colour it takes: with energy conservation on,
		// that fraction is what the reflection replaces in the picture rather than
		// something added to it. Declared above, so that it survives to the point
		// after the resolve where it is applied.

		// Whether the trace found the world, and how far away what it found was.
		// Both are read by the reflection debug view below.
		bool reflectionHit;
		float reflectionHitDistance;
		// Why the trace missed, for the readout below (batch 939). 0 when it hit.
		float reflectionMissReason;

		environmentReflection = EnvironmentReflection(
			reflectionViewPos,
			texelFetch(colortex2, pixel, 0).r,
			seenThrough,
			// Whether this pixel may take the wet share: 0 for entities, 1 for everything else
			// (batch 943, written in lit.fsh at the gl_FragData[1] write).
			texelFetch(colortex2, pixel, 0).a,
			reflectionWeight,
			reflectionHit,
			reflectionHitDistance,
			reflectionMissReason);

		// The reflection is checked here, before anything is done with it.
		//
		// This is the only guard it needs now. In composite3 there were two of
		// them, and they cleaned two different values: the one added to the
		// picture, and the one written to a private history. Only the second sat
		// at the end of the pass, which is how a non-finite reflection used to
		// black out its pixel every frame without ever growing in a buffer - and
		// why that black blot came and went with the view angle. There is no
		// private history any more: the anti-aliasing history is the only one, and
		// what is added to `current` here is what reaches it.
		//
		// Zero rather than something clever. A reflection that cannot be trusted
		// is not a reflection, and adding nothing is the only replacement that
		// cannot make the picture worse.
		// ⚠️ THE WEIGHT NEEDED THE SAME GUARD AS THE COLOUR, AND THAT IS BATCH 932.
		//
		// The check below only ever tested the colour. `reflectionWeight` is applied as
		// `resolved * (1 - weight) + reflection`, so a non-finite weight poisons every pixel it
		// touches no matter how clean the colour is - and b927 is what put a new, large population
		// of pixels through this path (wet ground, weight up to 0.75, where before it was nothing
		// but polished surfaces). The author's report dates the black patches at lightning to that
		// batch and to no earlier one, which is what this line is for. Clamped as well as tested:
		// a weight outside 0..1 is not a weight.
		if (!(dot(environmentReflection, environmentReflection) < 1.0e18)
			|| !(dot(reflectionWeight, reflectionWeight) < 1.0e18)) {
			environmentReflection = vec3(0.0);
			reflectionWeight = vec3(0.0);
		}

		reflectionWeight = clamp(reflectionWeight, 0.0, 1.0);

		#if PBR_DEBUG == PBR_DEBUG_REFLECTION
		// A READOUT, not a picture of the reflection, and that is the whole point
		// of the change (batch 627).
		//
		// Every round of this investigation guessed which gate had refused a
		// surface, and each guess cost a build and a screenshot. Three numbers
		// settle it at a glance, and none of them is visible in any other debug
		// view:
		//
		// red   - the reflectance the material buffer holds, times four so
		// that a dielectric's few percent is visible at all
		// green - the smoothness gate that reflectance and the roughness
		// produce, 0..1, after the metal threshold is applied
		// blue  - 1 where the material buffers were actually written for this
		// pixel (the stored normal is a unit vector) and 0 where they
		// were not
		//
		// A surface with no reflection is now diagnosable from one frame:
		// blue 0            - the program that drew this pixel never wrote the
		// material buffers at all
		// blue 1, green 0   - the material is there and too rough to reflect
		// blue 1, green > 0 - it should reflect, so whatever is missing is
		// further down
		// For a dropped item against a block side by side that is the whole
		// question, and it is three colours rather than three builds.
		//
		// It also has to COMPILE, which the previous version did not: it
		// still referenced PBR_MIN_REFLECTION_DISTANCE after that constant was
		// deleted in batch 622, and nothing in the check chain ever compiles a
		// debug view, so the break was invisible until someone asked for the
		// view. The chain now has a stage that checks every PBR_ identifier used
		// in the tree is defined somewhere.
		// Red is scaled by four so that a dielectric`s few percent is not
		// indistinguishable from zero on screen: 0.04 arrives as 0.16.
		//
		vec4 readMaterial = texelFetch(colortex7, pixel, 0);
		vec4 readReflectance = texelFetch(colortex8, pixel, 0);
		float readMetalness = step(0.5, readReflectance.a * 255.0);

		// Blue has a state per fault rather than two, because "the buffers were
		// never written", "they were written and the trace missed", and which of
		// the ways it missed, and "the trace hit" are different faults, and one
		// screenshot can hold all of them:
		//
		// 0.0        nothing was written - the program never filled colortex7
		// 0.14       written, and the trace refused: the ray started at or behind
		//            the camera plane (exit 1)
		// 0.22       written, refused: the ray has no forward length (exit 2)
		// 0.30       RETIRED IN BATCH 940 - it used to mean that the solve found
		//            no screen edge and no far plane (exit 3); the trace now caps
		//            that bound and marches instead of refusing the ray, so
		//            nothing writes this. Reading it again means the cap was
		//            undone.
		// 0.38       written, and the ray marched its whole length and hit nothing
		//            (exit 4) - the ordinary miss, and the one the sky fills
		// 0.40 .. 0.475 a HIT, but not from a crossing: the ray only went BEHIND
		//            something within reach of the silhouette fill (exit 6, batch
		//            941). Brighter still means farther, 0.40 at nought blocks and
		//            0.475 at three. This is the value that separates "the ray met
		//            the surface" from "the ray was merely beside it".
		// 0.5 .. 1.0 written, and the trace hit; brighter means farther, so a
		// very dim hit is something a few centimetres away
		//
		// ⚠️ THE FOUR MISS CODES ARE BATCH 939 and they replace a single 0.35. The author's own
		// readout showed the white areas were misses and that PBR_SSR_STEPS 48 changed nothing, so
		// the question was never "is the ladder too coarse" but "which of four different misses is
		// this" - and each has a different fix.
		float readWritten = dot(readMaterial.xyz, readMaterial.xyz) > 0.5
			? 1.0
			: 0.0;

		float readBlue = readWritten;
		if (readWritten > 0.5) {
			if (!reflectionHit) {
				readBlue = 0.06 + 0.08 * reflectionMissReason;
			} else if (reflectionMissReason > 5.5) {
				// ⚠️ BATCH 941: A HIT FROM THE SILHOUETTE FILL, DRAWN IN THE GAP.
				//
				// The fill at the end of ScreenSpaceRaytrace returns true for a surface the ray
				// only passed BEHIND, and until this batch that painted the same bright blue as a
				// real crossing. The author's rim read `#50bac8` (blue 0.578, a hit at 0.6 blocks)
				// and 0.6 blocks is exactly the distance of the first forward surface at a
				// silhouette - which is what this fill finds. The two kinds had to be told apart
				// before deciding which one to fix.
				readBlue = 0.40 + 0.025 * reflectionHitDistance;
			} else {
				readBlue = clamp(0.5 + reflectionHitDistance * 0.125, 0.5, 1.0);
			}
		}

		// Straight to the colour output, and the resolve below is skipped: a
		// readout averaged with the anti-aliasing history is no longer a readout.
		// This is also what the block did in composite3, where nothing resolved
		// after it - the move changed nothing about what it shows.
		// ⚠️ batch 927: the green channel is the weight the reflection actually uses, so it has
		// to ask PbrReflectionWeight. Showing the dry gate here would read as "too rough to
		// reflect" (green 0) on ground the pass is drawing a reflection on - a readout that
		// lies about the thing it exists to explain.
		float readSkyLight = texelFetch(colortex2, pixel, 0).r;
		gl_FragData[0] = vec4(
			clamp(dot(readReflectance.rgb, vec3(0.33333)) * 4.0, 0.0, 1.0),
			clamp(PbrReflectionWeight(readMaterial.w, readMetalness, readSkyLight),
				0.0, 1.0),
			readBlue,
			1.0);

		// The second output is still written, because this pass has one and
		// leaving it unwritten would leave colortex3 undefined for the frame
		// rather than merely un-anti-aliased. It gets the current frame instead of
		// the resolve, which is exactly "no history", so the diagnostic does not
		// leave a trail of itself in the buffer the next frame reads.
		gl_FragData[1] = vec4(
			max(current, vec3(1.0e-7)),
			currentUsable ? 1.0 : 0.0);

		// The third target is written here too, and that is a review finding on
		// b1018 rather than tidiness: a RENDERTARGETS entry that a path never writes
		// holds whatever was in the buffer, so this view, which returns early frame
		// after frame, would leave the cloud's history frozen for as long as it was
		// open, and the accumulation would resume from stale content when it closed.
		gl_FragData[2] = cloudInFront ? cloudAccumulated : vec4(0.0);

		return;
		#endif
		// BATCH 758: THE REFLECTION IS NO LONGER APPLIED HERE.
		//
		// It used to be, and batches 664 and 674 are the history of that: 664 moved
		// the reflection into this pass so that the history would average its
		// dither, and 674 widened the neighbourhood clamp by |reflectionDelta| so
		// that the clamp would not cut the reflected part back out again. Both were
		// correct about what they were solving, and together they made the
		// reflection live as long as the picture around it - about 1/(1-0.85) = 6.7
		// frames at the default TAA_STRENGTH. That is the author's trailing and
		// lagging water reflection.
		//
		// Neither reference pack does this. Sundial composites its reflection in
		// Composite0 through Composite3 and runs TAA in Composite7 and Composite9;
		// Bliss composites in composite1.fsh and runs TAA in composite5.fsh. In
		// both, the reflection is an INPUT to the temporal resolve rather than part
		// of its history, so it is never averaged across frames and cannot trail.
		//
		// So the reflection is applied after the resolve now, below. What that
		// costs is the dither averaging the move was made for, and the answer is
		// not to keep the reflection in the history: it is to stop the trace from
		// needing a temporal average at all. See the note on traceDither in
		// environment_reflection.glsl, which is now a spatial dither.
		//
		// `reflectionWeight` and `environmentReflection` are unchanged in meaning -
		// only the point at which they are applied has moved.
	}
	#endif

	vec3 resolved;

	#ifndef TAA
		// The pass runs even with anti-aliasing switched off, so that the buffer
		// flow through the pipeline does not change; with it off, this is just a
		// copy.
		resolved = currentUsable ? current : vec3(0.0);
	#else
	ivec2 screenSize = ivec2(viewWidth, viewHeight);

	// Reconstruct the absolute world position of this fragment, so that the
	// previous frame's camera can be applied to it. Working in absolute terms
	// rather than camera-relative is what makes this survive the camera moving.
	float depth = texelFetch(depthtex0, pixel, 0).r;

	// The sub-pixel jitter is deliberately NOT taken back out here, and this is
	// worth spelling out, because the arithmetic makes it look as though it
	// should be.
	//
	// It is true that the depth at this pixel belongs to a surface the jittered
	// camera moved by up to half a pixel, so reconstructing from this pixel's own
	// coordinate does land slightly to the side of the surface that was actually
	// sampled. What that costs is a sub-pixel error in one lookup.
	//
	// Subtracting TaaJitter() costs more, and not in a way the subtraction itself
	// shows: it makes the position the history is read from depend on this frame's
	// jitter. The history is accumulated at the pixel's own index, so the picture
	// held in it is displaced a little further every frame, in the direction of
	// that frame's jitter. That offset does not settle. Under a still camera it
	// settles into an oscillation of roughly the jitter times 1 / (1 - TAA_STRENGTH)
	// - several times the sub-pixel error it was meant to remove - and it reads as
	// the whole picture shaking. It grows with TAA_JITTER, so that option is what
	// makes it visible first, and it is why the subtraction was reverted in
	// BATCH_LOG.md 119.
	//
	// The jitter belongs to the current frame's sampling, not to the history's
	// indexing: the frames that carry it are the ones being averaged, and the
	// average is what removes it.
	// The depth this is reprojected from is not necessarily this pixel's own.
	//
	// At a silhouette this pixel's depth belongs to whatever is behind the edge,
	// while the pixel is mostly showing the thing in front of it - and reprojecting
	// the surface behind the edge drags the history of the front surface along with
	// it. What the pixel actually shows is best guessed by the nearest of its
	// neighbours, so that is the depth the reprojection is built from, and the
	// offset that comes back is applied to this pixel's own coordinate.
	//
	// Mellow Shader (get_closest_depth in global/post/taa.glsl), Bliss
	// (closestToCamera5taps in dimensions/composite5.fsh) and Sundial
	// (getClosestDepth in Composite7.frag) each arrived at this separately, and
	// that agreement is the strongest thing the survey found. See
	// BATCH_LOG.md 210.3.
	vec2 anchorCoord = screenCoord;
	float anchorDepth = depth;

	for (int ti = -1; ti <= 1; ti++) {
		for (int tj = -1; tj <= 1; tj++) {
			// The centre of the 3x3 is this pixel, whose depth is already in
			// anchorDepth: it was read from this very texel above, and the clamp
			// below is an identity on this pixel's own coordinate. Reading it again
			// could only compare that value with itself, and the test below is
			// strict, so the iteration cannot change anything - it is skipped rather
			// than paid for. Written against the loop counters, so that the eight
			// that remain keep the order they had: with a strict test it is the
			// first of two equally near neighbours that wins, and which one that is
			// decides the coordinate the history is reprojected from.
			if (ti == 0 && tj == 0) {
				continue;
			}

			ivec2 at = clamp(pixel + ivec2(ti, tj), ivec2(0), screenSize - 1);
			float candidate = texelFetch(depthtex0, at, 0).r;

			if (candidate < anchorDepth) {
				anchorDepth = candidate;
				anchorCoord = (vec2(at) + 0.5) * windowToScreen;
			}
		}
	}

	vec3 anchorNdc = vec3(anchorCoord * 2.0 - 1.0, anchorDepth * 2.0 - 1.0);
	vec4 anchorViewH = gbufferProjectionInverse * vec4(anchorNdc, 1.0);
	vec3 anchorViewPos = anchorViewH.xyz / anchorViewH.w;
	vec3 anchorWorldPos =
		(gbufferModelViewInverse * vec4(anchorViewPos, 1.0)).xyz + cameraPosition;

	// The held item is not reprojected like the world, because it does not move
	// like the world: it is attached to the camera, so it stays put relative to it
	// while the world slides past. Reprojecting it with the camera's translation
	// makes it drag its own history along with the walking, which is the smearing
	// you see on a sword mid-swing.
	//
	// The trick is to cancel the translation without a second function: the shared
	// reprojection subtracts previousCameraPosition from whatever it is given, so
	// handing it the point *plus* (previousCameraPosition - cameraPosition) leaves
	// it holding the camera-relative position - which is rotation only. Mellow
	// Shader does the same thing by skipping the delta above a hand depth
	// (global/post/taa.glsl), and Bliss zeroes the held item's vector outright.
	//
	// The threshold is on the game's own non-linear depth, so it is an
	// empirical number rather than a distance, and it is Mellow's. Getting it
	// wrong is not catastrophic - world geometry nearer than it gets reprojected
	// by rotation alone, which is a small error in a small part of the frame.
	const float TAA_HAND_DEPTH = 0.56;

	// The held item, keyed on the predicate the branch below already trusts
	// (batch 634, from the TAA audit). The hand is attached to the camera, so it
	// sits at the same place on screen from one frame to the next: its history is
	// its own previous pixel, and it does not need the world`s reprojection - which
	// on a moving camera is what drags its history along and smears a sword mid-swing.
	//
	// It is inert while the camera is still, because the reprojection round-trips
	// onto the anchor there and the coordinate comes out the same either way.
	// Recognised by the buffers rather than by the depth threshold: the hand is in
	// depthtex0 and absent from depthtex2, so anything the two disagree about is
	// something depthtex2 does not have. (The threshold the translation cancellation
	// above uses is Mellow's guess at the same question; this reads the answer.)
	ivec2 handTexel = ivec2(gl_FragCoord.xy);
	bool handPixel = texelFetch(depthtex0, handTexel, 0).r
		< texelFetch(depthtex2, handTexel, 0).r;

	vec3 reprojectFrom = anchorDepth > TAA_HAND_DEPTH
		? anchorWorldPos
		: anchorWorldPos + (previousCameraPosition - cameraPosition);

	// Where that point was on screen last frame. Both halves of the answer come
	// from the one copy of that arithmetic, in /lib/reproject.glsl.
	Reprojection reprojection =
		ReprojectWorldPosition(reprojectFrom, anchorCoord);
	vec2 previousScreenCoord = handPixel
		? screenCoord
		: screenCoord + (reprojection.previousCoord - anchorCoord);

	bool offScreen = handPixel ? false : reprojection.offScreen;
	bool behindCamera = handPixel ? false : reprojection.behindCamera;

	// Gather the neighbourhood of the current frame, which serves two purposes:
	// it bounds what the history is allowed to say, and it provides the blurred
	// version used for sharpening below.
	vec3 neighborhoodSum = vec3(0.0);
	vec3 neighborhoodSquareSum = vec3(0.0);
	float neighborhoodCount = 0.0;

	// The brightest value the current frame shows in this pixel's own
	// neighbourhood, which the clamp below uses to tighten its upper end.
	vec3 neighborhoodMaximum = vec3(-1.0e18);

	for (int x = -1; x <= 1; x++) {
		for (int y = -1; y <= 1; y++) {
			// The centre of the 3x3 is this pixel, whose colour was read once at the
			// top of the pass. Fetching it here would return that same texel - same
			// texture, same level, same coordinate, since the clamp below is an
			// identity on this pixel's own coordinate - under the same test, so it
			// is folded in after the loop (see the note there) and the iteration is
			// skipped rather than paid for. The loop counters make the test constant,
			// so no branch survives compilation.
			if (x == 0 && y == 0) {
				continue;
			}

			ivec2 offsetPixel = clamp(pixel + ivec2(x, y),
				ivec2(0), screenSize - 1);
			vec3 neighbor = texelFetch(colortex0, offsetPixel, 0).rgb;

			// The same test as on the centre pixel, and for the same reason: one
			// pixel that is not a number would otherwise make the mean, the
			// deviation and the clamp that is built from them all NaN, which turns
			// a single bad pixel into a region of them. A neighbour that cannot be
			// used is left out of both sums and counted as nothing.
			if (!(dot(neighbor, neighbor) < 1.0e18)) {
				continue;
			}

			neighborhoodSum += neighbor;
			neighborhoodSquareSum += neighbor * neighbor;
			neighborhoodCount += 1.0;
			neighborhoodMaximum = max(neighborhoodMaximum, neighbor);
		}
	}

	// The centre's own contribution, which the loop above skips. This pixel is
	// one of its own nine neighbours, and currentUsable is the very test the loop
	// applies to a neighbour - the same expression, on the value that loop would
	// have read - so both sums, the count and the maximum are made of the same
	// nine values, and of the same number of them, as before.
	//
	// What is not the same, and cannot be while the fetch is saved, is the
	// order the sum is added up in: the centre was the fifth of nine addends and
	// is now the ninth, and floating-point addition is not associative. Both sums,
	// and what is derived from them - the mean, the variance, and the two bounds
	// the history is clamped to - can therefore differ in their last few bits.
	// The maximum is not in that list: colortex0 is R11F_G11F_B10F, an unsigned
	// format with no negative zero in it, so the largest of the nine is the
	// largest of the nine whichever order they arrive in.
	if (currentUsable) {
		// currentRaw rather than current, and that is the whole of batch 665: the
		// eight fetched neighbours have no reflection in them (colortex0 does not
		// carry one), so the ninth - the centre, folded in here - must not either,
		// or the bound this band produces is a bound for a different picture than
		// the one the history holds. See the note on reflectionDelta above.
		neighborhoodSum += currentRaw;
		neighborhoodSquareSum += currentRaw * currentRaw;
		neighborhoodCount += 1.0;
		neighborhoodMaximum = max(neighborhoodMaximum, currentRaw);
	}

	// No usable neighbour at all would leave the maximum at its starting
	// value, which is not a bound a colour can be clamped to. The loop cannot
	// leave it there: the clamped pixel coordinates make it at least one.
	if (neighborhoodCount < 1.0) {
		neighborhoodMaximum = currentRaw;
	}

	// Divided by how many neighbours were usable rather than by nine: a skipped
	// neighbour is not a zero, and counting it as one would pull the mean down.
	float neighborDivisor = max(neighborhoodCount, 1.0);
	vec3 neighborhoodMean = neighborhoodSum / neighborDivisor;

	// The centre pixel repaired from its neighbourhood, when the geometry wrote
	// something that is not a colour there. The mean of the pixels around it is a
	// plausible value and a finite one, which is all this has to be: it is read by
	// the clamp, by the resolve and by the write to the history below, and any of
	// those three would carry a value that is not a number into the next frame.
	if (!currentUsable) {
		current = neighborhoodMean;
	}

	// Variance clipping, from Salvi's "An Excursion in Temporal Supersampling".
	//
	// Bounding the history by the minimum and maximum of the neighbourhood
	// sounds reasonable but is far too permissive on textured surfaces: a 3x3
	// box around a detailed block texture already spans most of its contrast,
	// so almost any stale sample is accepted and the texture slowly averages
	// itself into a smudge. Bounding by the neighbourhood's mean plus or minus
	// a multiple of its standard deviation follows the actual distribution of
	// the pixels instead, which keeps detail while still rejecting samples that
	// do not belong.
	//
	// The standard deviation is derived from the mean and the mean of the
	// squares, which the loop above accumulates as it goes.
	vec3 variance = max(
		neighborhoodSquareSum / neighborDivisor - neighborhoodMean * neighborhoodMean,
		vec3(0.0));
	vec3 deviation = sqrt(variance);

	// The history is fetched only when there is a coordinate to fetch it with.
	// HistorySample's floor, clamp and texture are all undefined for a coordinate
	// that is not a number - and a driver is free to answer one with a perfectly
	// ordinary colour from the edge of the texture, which would then sail past
	// every check below because it looks exactly like a valid history.
	bool historyUsable = !offScreen && !behindCamera && frameCounter >= 2;
	vec3 history = historyUsable ? HistorySample(previousScreenCoord) : current;

	// A history that is not a number, or is infinite, is replaced rather than left
	// to the clamp. The clamp does happen to save a -Inf - clamp(-Inf, a, b) is a -
	// but that is the arithmetic being kind rather than a decision this code made,
	// and it does nothing at all for a NaN. One bound asks the whole question:
	// a NaN fails every comparison, so "is this inside the range I can use" is
	// false of it and of both infinities.
	if (!(dot(history, history) < 1.0e18)) {
		history = current;
	}

	// A history that is exactly black is treated as no history at all.
	//
	// This is Mellow Shader's guard, and it is taken from there because it is the
	// one thing in that resolve this pack did not have - see `if (PrevColor ==
	// vec3(0)) return Color;` in global/post/taa.glsl.
	//
	// WHAT IT IS FOR, CORRECTED IN BATCH 760. The note here used to say that
	// colortex3 is R11F_G11F_B10F, which cannot encode a NaN, so a value that was
	// not a number came back as an ordinary zero - and that this guard was what
	// caught it. colortex3 is RGBA16F (see colortex3Format at the top of this
	// file), which DOES encode a NaN and an infinity, so that mechanism does not
	// exist. The guard is kept because the case it actually covers is real: a zero
	// that something upstream wrote, which the clamp below cannot tell from a
	// genuine black because every bound there is built to allow black - a shadow is
	// black, and the lower end is floored at zero on purpose.
	//
	// ⚠️ THE CONSEQUENCE OF THE OLD NOTE BEING WRONG IS WORTH RECORDING, because it
	// is why the black blot was chased for so long: five guards in this pass were
	// argued from "the buffer cannot hold a NaN", and for colortex3 that premise is
	// false. A NaN now survives into the buffer rather than becoming a zero, so if
	// the blot ever returns, the first thing to check is whether it is a NaN that
	// reached colortex3 - not whether a zero did.
	//
	// An exact zero is what it is looking for and not "very dark", because very
	// dark is a shadow and this is not. A pixel that was genuinely black last frame
	// takes the current frame here instead of the history, so it stops
	// accumulating for as long as it stays black - a little of the dither is left
	// in the darkest parts of the image, which is the price of a blot that
	// otherwise never stops. See BATCH_LOG.md 159.
	if (history == vec3(0.0)) {
		history = current;
	}

	if (frameCounter < 2 || offScreen || behindCamera) {
		// Nothing trustworthy has been accumulated yet, or the pixel was not on
		// screen last frame.
		history = current;
	}

	// The lower bound is floored at zero, and that is not tidiness.
	//
	// The history is fetched with Catmull-Rom, whose negative lobes undershoot on
	// the bright side of an edge - and a specular highlight on a metal is exactly
	// that shape: a bright line lying on a dark surface. The neighbourhood there
	// has a low mean and a large deviation, so "the mean minus TAA_CLAMP
	// deviations" is itself negative, the clamp has nothing to pull the undershoot
	// back to, and a negative colour is drawn as black. It reads as sparse dark
	// speckles along the edge of the highlight, which is where it was found - and
	// only on the resolved side of the split view, which is what says it is this
	// pass and not the geometry. See BATCH_LOG.md 134.
	vec3 historyLower = max(neighborhoodMean - TAA_CLAMP * deviation, vec3(0.0));
	vec3 historyUpper = neighborhoodMean + TAA_CLAMP * deviation;

	// A floor under the lower bound, measured against the current frame's mean and
	// not against its darkest value, which is a no-op here: the loop this bounds
	// lives in the history alone, and a bound read from there cannot stop it.
	// this exists to stop.
	//
	// The upper end is tightened by the neighbourhood's brightest value as well,
	// which can only ever reject a history brighter than anything the frame shows
	// nearby.
	//
	// The two cannot cross: the mean times a fraction of at most one is at or below
	// the mean, the mean is at or below the statistical upper end, and the
	// neighbourhood's brightest value is at or above its mean - so the lower end is
	// never above the upper one, whatever the deviation does.
	historyUpper = min(historyUpper, neighborhoodMaximum);

	// ⚠️ BATCH 1021: THE BAND'S UPPER END MAY NOT EXCLUDE THIS PIXEL'S OWN VALUE.
	//
	// A pixel brighter than its own neighbourhood gets its history clipped to the
	// statistical bound, and it does so every frame, which reads as a steady dimming
	// and not as noise. The arithmetic is one bright sample in nine: a mean of d/9 and
	// a deviation of 0.314d, so `mean + TAA_CLAMP * deviation` is 0.504d at the shipped
	// 1.25. The band is cut to about half of whatever is standing there; what reaches
	// the screen is higher than that, because the blend and the pull-back below both
	// keep some of the fresh sample - roughly 0.55d at the shipped history weight.
	// TAA_CLAMP 3.0 puts the same bound at 1.054d, past this pixel's own value, so the
	// clipping stops - which is why raising it was the workaround.
	//
	// The upper end exists to reject a history BRIGHTER than this frame shows nearby.
	// This pixel's own value is not that: it is this frame, and after the NaN repair
	// above it is always finite. So reaching it loosens nothing about stale bright
	// history - a bright history over a dark pixel is still cut by the bound above.
	//
	// NOTE: THIS IS A GUARANTEE NEITHER BLISS NOR THIS PACK HAD. Bliss's clamp is the
	// same `moments -/+ 1.25 * standardDev` (composite5.fsh:375), so it clips a lone
	// bright pixel in exactly the same way; it is only less visible there because its
	// blend factor is 0.125, a 1.1-frame history. The centre sample is already in the
	// statistics, so having it there does NOT buy this - what buys it is capping the
	// upper end with the centre's value, which is the line below.
	//
	// AND IT IS THE UPPER END ONLY. The lower bound has the mirror bug (a lone dark
	// pixel in a bright neighbourhood is lifted the same way) and does not get the
	// same treatment here: it is a different symptom and it has not been reported.
	historyUpper = max(historyUpper, current);

	// BATCH 777: THE BAND IS WIDENED BY THE REFLECTION THAT IS ACTUALLY APPLIED.
	//
	// The widening has been here since batch 674 and it has never done anything.
	// It was built from `current - currentRaw`, and those two are the same value:
	// `current` is read from colortex0 at the top of this function and is only
	// ever reassigned when it is not usable at all, while `currentRaw` is a copy
	// taken between the two. So the difference was exactly zero on every pixel of
	// every frame, and the band was never widened by anything.
	//
	// What that cost is the whole of the author's noise report. The reflection is
	// applied to `resolved` further down, and `resolved` is what is written to the
	// history - so the history carries a reflection while the band is built from
	// colortex0, which does not. The reflected part of the history therefore looks
	// like a stale sample, is clamped back to the scene's brightness every frame,
	// and is then re-added at full strength. The reflection never accumulated: it
	// was a single-frame sample wearing a temporal filter's clothes.
	//
	// So the delta is built from the reflection itself. `environmentReflection` is
	// already weighted by `reflectionWeight` (see the return in
	// environment_reflection.glsl), so it is the amount this pixel's picture gains
	// from the reflection, and that is exactly how far the band has to move to
	// admit last frame's copy of it.
	//
	// A pixel with no reflection has both at zero and keeps exactly the bounds it
	// had.
	vec3 reflectionDelta = environmentReflection;

	// The history as it arrived, kept so that the pull-back below can measure how
	// far the clamp had to move it. Nothing else reads it.
	vec3 historyUnclamped = history;

	history = clamp(
		history,
		historyLower - abs(reflectionDelta),
		historyUpper + abs(reflectionDelta));

	// BATCH 781: A SAMPLE THE CLAMP HAD TO MOVE IS REPLACED BY THE NEIGHBOURHOOD
	// MEAN, NOT MERELY MOVED TO THE EDGE OF THE BAND.
	//
	// This is Bliss's line (dimensions/composite5.fsh:393), and it is the one
	// piece of its resolve this pack did not have:
	//
	//   clampedframeHistory = mix(clampedframeHistory, momentsA,
	//       clamp(abs(clampedframeHistory - frameHistory)/clampedframeHistory,
	//           0.0, 1.0));
	//
	// `momentsA` there is the 3x3 neighbourhood mean, which is this pass's
	// `neighborhoodMean`, and its `colMin`/`colMax` are `momentsA -/+ 1.25 *
	// standardDev`, which are this pass's `historyLower`/`historyUpper`. So the
	// port is direct and the two resolves are otherwise the same arithmetic.
	//
	// WHAT IT FIXES. The clamp alone answers "how far may this sample be from the
	// neighbourhood" and stops there: a sample that fails is dragged to the edge
	// of the band and then blended at full weight, so a stale sample still
	// contributes - it contributes the band's edge instead of itself. The
	// pull-back asks the next question, "if it had to be dragged, was it ever
	// this pixel's history at all", and answers by replacing it with the current
	// neighbourhood mean. The ratio is how far the clamp moved it, relative to
	// what it ended up as, so:
	//
	// * a sample the clamp left alone has ratio 0 and passes through untouched -
	//   the pull-back is inert on every pixel that was not already wrong;
	// * a sample the clamp had to move has ratio 1 and becomes the mean.
	//
	// The ramp between them is short, and worth knowing before tuning it. The
	// ratio is the movement over what the clamp produced, so it reaches one at
	// about twice the band's edge - `_chain/_team_bfog/pullback_781.py` measures, for a
	// band of [0.0387, 0.0702]: a sample of 0.075 is pulled 7%, 0.090 28%,
	// 0.120 71%, and 0.150 and above are replaced outright. So a sample barely
	// outside the band is nudged toward the mean and a genuinely stale one is
	// rejected, which is the behaviour the line is for - but it is a ramp, not a
	// switch, and a band this narrow makes it a steep one.
	//
	// ⚠️ THE DENOMINATOR IS GUARDED, AND THAT IS NOT DEFENSIVE PROGRAMMING.
	// Bliss divides by `clampedframeHistory` and gets away with it because its
	// history is floored at 1e-7 and its band is never floored at zero. This
	// pass floors `historyLower` at zero on purpose (see the note above it,
	// BATCH_LOG.md 134: a specular highlight's Catmull-Rom undershoot is
	// negative, and a negative colour draws as black), so a clamped history of
	// exactly zero is an ordinary pixel here - a shadow, or the dark side of an
	// edge. Dividing by it is 0/0, and a NaN in colortex3 is the blot that grows
	// (BATCH_LOG.md 158): it fails every comparison in the clamp, so it is
	// written back and the next frame's Catmull-Rom fetch spreads it to the
	// pixels beside it.
	//
	// The guard makes both zero cases come out right rather than merely finite:
	// a clamped zero against a non-zero history scores a ratio far above one and
	// is clamped to one, so it becomes the mean - which is what a sample that had
	// to be dragged all the way to zero deserves; and a clamped zero against a
	// zero history scores zero, so a pixel that was black and stayed black keeps
	// its zero instead of being lifted to the neighbourhood's brightness.
	//
	// The denominator is the MAGNITUDE of what the clamp produced, because the
	// widened lower bound above is `historyLower - abs(reflectionDelta)` and that
	// is negative wherever the reflection is non-zero - so unlike Bliss's, this
	// pass's clamped history can be negative, and a signed denominator would flip
	// the ratio's sign and with it the direction of the pull.
	vec3 historyMoved = abs(history - historyUnclamped)
		/ max(abs(history), vec3(1.0e-7));

	history = mix(history, neighborhoodMean, clamp(historyMoved, 0.0, 1.0));

	// How far this pixel moved since the previous frame, in pixels.
	// Measured from this pixel to where this pixel's history was - the anchor's own
	// velocity is a different quantity, since the anchor is a neighbouring texel.
	vec2 velocity = (screenCoord - previousScreenCoord) * vec2(viewWidth, viewHeight);

	// How much of the history is kept is decided by how much the pixel moved, the
	// way Mellow Shader's temporal filter does it (global/post/taa.glsl: its blend
	// factor runs from exp(-|velocity|^2) scaled between two limits).
	//
	// This is what makes a long history usable. A long history is the only way to
	// average the noise out of an image - the dither of the godrays moves every
	// frame precisely so that this can - but a long history is also
	// what smears anything that moves on its own, and there are no motion vectors
	// here to reproject those with. Splitting the two by motion gives the noise
	// reduction where the picture is holding still and drops back to a short
	// history where it is not.
	//
	// ⚠️ BATCH 1018: THE TERM IS IN PIXELS PER FRAME, AND THE OLD NUMBERS MADE IT A
	// FRAME-RATE SWITCH. `velocity` is pixels per frame, and exp(-|v|^2) is already
	// 0.368 at ONE pixel - so a pixel of motion took the weight from 0.85 to 0.69
	// and leaked 31% of each frame's sub-pixel jitter instead of 15%; at two pixels
	// it hit the 0.7 floor and leaked 40%. Two pixels per frame is the same walking
	// speed at 30 fps that one pixel is at 60, so the low frame rate paid the floor
	// - and that is the author's report that the whole picture shimmers more, the
	// lower the frame rate. Measured on an edge (taa_jitter_model_1018.py): 0.058 px
	// of per-frame wobble standing still, 0.096 at 1 px/frame, 0.118 at 2, against a
	// visibility threshold near 0.05.
	//
	// Both reference packs keep the blend factor constant in motion - Bliss 0.125,
	// Vibroscat 0.10 - and spend their ghosting budget on the variance clamp rather
	// than on the history weight. This is that shape: the weight barely moves, and
	// the clamp above is what rejects history that does not belong.
	//
	// So the pixel scale is in the expression: 8 px/frame is where the weight starts
	// to fall, which is past a walk and into a sprint, and the floor moved from 0.7
	// to 0.92 - a leak of 15% -> at most 21.4% at full-blown motion, against 40%
	// before. Revert: TAA_MOTION_SCALE 1.0 and 0.92 -> 0.7 restores b1017 exactly.
	const float TAA_MOTION_SCALE = 8.0;
	float stillness = exp(-dot(velocity, velocity)
		/ (TAA_MOTION_SCALE * TAA_MOTION_SCALE));
	float historyWeight = TAA_STRENGTH * mix(0.92, 1.0, stillness);

	// The weight is checked before it is used, and this is the last place in
	// this pass where a value that is not a number can still get in.
	//
	// ⚠️ THE PREMISE OF THIS NOTE WAS WRONG UNTIL BATCH 760, AND THE GUARD IS KEPT
	// ANYWAY. It used to say that colortex0 and colortex3 are both
	// R11F_G11F_B10F, an unsigned format with no encoding for a NaN, so whatever
	// the surfaces write arrives here finite. colortex0 is that format
	// (program/post/postprocessing.fsh), but colortex3 is RGBA16F (see
	// colortex3Format at the top of this file) and DOES encode a NaN and an
	// infinity. So the argument "the buffers cannot carry one, therefore the only
	// source is arithmetic in this function" does not hold for the history.
	//
	// What does hold is the part that matters: velocity is built from a clip-space
	// division by its own w, and a clip position that is zero in both is 0/0, so
	// the weight can be a NaN whatever the buffers can store. offScreen catches
	// that coordinate and replaces history with current for it; the weight is built
	// from the same velocity and was never checked, and mix(current, current, NaN)
	// is a NaN.
	//
	// Why a NaN here is worse than one frame of one pixel: it does not stay a NaN.
	// colortex3 can hold it, but the next frame reads it back through the clamp
	// below, and a NaN fails every comparison there - so it is not clamped to
	// anything, it is written back, and the Catmull-Rom fetch hands it to the
	// pixels beside it. That is a blot that starts somewhere and grows. See
	// BATCH_LOG.md 158.
	//
	// Zero rather than anything else: a weight of zero means this pixel is taken
	// from the current frame and not from the history at all, which is the one
	// answer that cannot be wrong about a frame that is known to be finite.
	if (!(historyWeight >= 0.0 && historyWeight <= 1.0)) {
		historyWeight = 0.0;
	}

	resolved = mix(current, history, historyWeight);

	// And the result, before it reaches the history. It is a hedge: resolved is
	// built from the expressions above, and every one of them is finite by the
	// argument in the note, but if a black blot is what follows from being
	// wrong - and it does, because the buffer cannot hold a NaN and turns one
	// into a zero the next frame reads as a black history - it is one test.
	if (!(dot(resolved, resolved) < 1.0e18)) {
		resolved = current;
	}

	// Averaging frames together softens the image, which is the price of the
	// anti-aliasing; a little sharpening puts the edge definition back without
	// reintroducing the aliasing. The reference is the neighbourhood mean.
	resolved += TAA_SHARPEN * (resolved - neighborhoodMean);
	#endif

	#if END_SKY != END_SKY_OFF
		// The End's sky belongs to this pack, and this is the last point at which
		// that can be enforced.
		//
		// Anything drawn into the sky by something else survives everything the
		// pack's own sky programs do, because it is drawn after them: the light
		// flash added in Minecraft 1.21.9 is one example, and it arrives as a
		// patch of whatever texture was left bound rather than as anything
		// recognizable. Rather than chase down which program draws each such
		// thing, anything at all left in the sky is replaced with the sky, which
		// is also the only answer that stays correct when the next version adds
		// another one.
		//
		// A depth of exactly 1.0 means nothing was drawn here at all, which is
		// what the sky is - the sky programs paint color without touching depth.
		//
		// BATCH 802: AND DISTANT TERRAIN IS NOT "NOTHING", THOUGH IT LOOKS LIKE
		// IT HERE. The mod keeps its depth in dhDepthTex0, so at every pixel it
		// covers depthtex0 holds the far plane and this test said "sky" - and
		// then painted the End's sky over the distant terrain. That is the whole
		// of the author's report that the pack's distant terrain is missing in
		// the End: it was drawn, and this line replaced it.
		//
		// The two buffers are asked together rather than one after the other,
		// because either can hold the nearest surface at a pixel and the answer
		// wanted is "did anything at all draw here". A pixel the mod covers has
		// its own depth below 1.0 and depthtex0 at the far plane; a pixel the
		// chunk renderer covers is the other way round; a pixel neither covers
		// is the far plane in both, which is the sky.
		bool nothingDrawn = texelFetch(depthtex0, pixel, 0).r >= 1.0;

		#ifdef DISTANT_HORIZONS
			nothingDrawn = nothingDrawn
				&& texelFetch(dhDepthTex0, pixel, 0).r >= 1.0;
		#endif

		if (EndDimension() && nothingDrawn) {
			vec3 ndcPos = vec3(screenCoord * 2.0 - 1.0, 1.0);
			vec4 viewVecH = gbufferProjectionInverse * vec4(ndcPos, 1.0);
			vec3 viewVec = normalize(viewVecH.xyz / viewVecH.w);

			// Note: w must be 0.0 in homogenous coordinates, as 1.0 means a
			// point in space rather than a vector.
			vec3 worldDir = (gbufferModelViewInverse * vec4(viewVec, 0.0)).xyz;

			// The axis the End's giant is placed along, which is the mod's sunPosition
			// turned into a world direction. That takes the FULL 4x4 inverse with w = 1:
			// sunPosition is built with w = 1, so the translation column is part of what
			// it holds, and only that form takes it back out. The 3x3 form the pack's
			// worldSunVector uses leaves that column behind divided by 100 - a residual
			// that swings once per step, which the End's lens magnifies into the wobble
			// b504 removed (BATCH_LOG.md b502 has the source citations).
			//
			// This is the AXIS, not the ray: the ray above keeps w = 0.0, which is what
			// a direction wants. The two are not interchangeable.
			vec3 giantAxisExact = normalize((gbufferModelViewInverse
				* vec4(sunPosition, 1.0)).xyz);

			resolved = SkyDither(gl_FragCoord.xy,
				SkyColorWithEndAxis(worldDir, giantAxisExact))
				* max(0.0, 1.0 - 10.0 * blindness);
		}
	#endif

	// The environment reflection has already been applied, above, to `current`.
	//
	// Its effect on the history written below is the whole of batch 664, so it is
	// spelled out here: `resolved` is the frame the next one accumulates onto, so
	// this frame's reflection is in the history now. The neighbourhood clamp above
	// is what decides how much of it survives there, and it is worth being exact
	// about which way it cuts: eight of its nine values are read from colortex0 and
	// carry no reflection, while the ninth is this pixel's own `current`, which
	// does carry one. So the clamp's own upper end is at least this frame's
	// reflective value - the reflection is not clamped away - while the mean and
	// the lower end sit around the surface's reflection-free brightness, which is
	// what rejects a stale reflection that no longer matches the frame. Before the
	// move the reflection deliberately stayed out of this buffer; now it is
	// deliberately in it, because being in it is what averages the dither. The
	// trade that comes with that is recorded where the reflection is applied.
	//
	// The fog below goes the other way and is still kept out of the history: its
	// own temporal stage would otherwise be averaged twice. The two are not a
	// contradiction - they are the difference between a sample that has no
	// temporal stage of its own (the reflection) and one that does (the fog).

	// BATCH 758: THE ENVIRONMENT REFLECTION IS APPLIED HERE, AFTER THE RESOLVE.
	//
	// BATCH 766: AND IT IS STILL IN THE HISTORY, WHICH IS WHAT 758 GOT WRONG.
	//
	// 758 moved the reflection from `current` to `resolved` and claimed that took it
	// out of the temporal history. It did not: line 1537 writes `max(resolved, ...)`
	// to the history, and `resolved` is what carries the reflection. So the
	// reflection has been in the history from 664 until now, and 758 changed nothing
	// about that - it only removed the two things that made being there work, the
	// clamp widening and the frame term of the trace dither. The result was a
	// reflection in the history whose noise the history could not average, which is
	// the author's report: the SSR reflection shows clear noise.
	//
	// So the reflection stays here, and the two things that make it work are back.
	// What that costs is the trailing 758 was trying to remove: a reflection lives
	// about as long as the picture around it. At the TAA_STRENGTH of the day that
	// was 6.7 frames; at the 0.125 default of batch 778 it is 1.1, so the trail is
	// short. The author chose the long-history side of this trade in 766 - noise
	// the history can average, over a reflection that never trails - and 778 moved
	// to the other side because the long history made the reflection swing as the
	// camera moved.
	//
	// The energy-conservation form is unchanged - the reflection replaces the
	// fraction of the surface's own light that it represents, rather than being
	// added on top - because that is a property of the compositing, not of when it
	// happens.
	#if defined(PBR_SSR)
		#if PBR_ENERGY_CONSERVATION
			resolved = resolved * (vec3(1.0) - reflectionWeight)
				+ environmentReflection;
		#else
			resolved += environmentReflection;
		#endif
	#endif

	// What the screen shows, which is the resolved frame unless the debug view
	// below is on. The history written underneath is the resolved frame either
	// way: a diagnostic must not change what it is diagnosing.
	vec3 shown = resolved;

	#ifdef TAA_DEBUG
		// Left half, what this pass was handed; right half, what it made of it.
		// See the note on TAA_DEBUG in lib/taa.glsl for how to read it.
		shown = gl_FragCoord.x < viewWidth * 0.5 ? currentRaw : resolved;

		// And the one fact the source cannot settle (batch 635, from the TAA
		// audit): whether the held item's own depth is in depthtex0 at all.
		//
		// The whole question of why the hand is not anti-aliased turns on it. If the
		// hand is in depthtex0, this pass has a usable anchor for it and the hand is
		// being resolved at the full weight already - so the jagged edge comes from
		// somewhere after this pass. If it is not, every hand pixel anchors on the world
		// behind it, the far plane divides by a zero and the history is thrown away -
		// which is exactly "no anti-aliasing at all, however still the camera is".
		//
		// PAINTED RED WHERE THE HAND IS IN depthtex0. One screenshot of a first-person
		// hand with TAA_DEBUG on answers it: red hand - it is in the buffer, look
		// downstream; hand unchanged - it is not, and the fix is a mask rather than
		// anything in this pass's arithmetic.
		ivec2 debugTexel = ivec2(gl_FragCoord.xy);
		if (texelFetch(depthtex0, debugTexel, 0).r
			< texelFetch(depthtex2, debugTexel, 0).r) {
			shown = vec3(1.0, 0.0, 0.0);
		}
	#endif

	// THE WATER BETWEEN THE EYE AND WHAT IT SEES (batch 711).
	//
	// One line of physics, applied once, to the finished frame: light travelling
	// through water is attenuated by exp(coefficients * distance), and the distance
	// is the one the depth buffer already holds for this pixel. Nothing in it needs
	// to know what drew the pixel, and that is the whole point - the two copies this
	// replaces each asked the fragment's own light map how deep it was, and a model's
	// light map is not a reading of the water above it (LESSONS 68 and 87). A world
	// surface's sky light is a real reading and was the right answer there, but the
	// hand, an entity and the player's own body in third person carry no sky
	// component under the surface at all, so they were read as sixteen metres down
	// and multiplied into the colour of the water behind them. That was the author's
	// "see-through", and b678, b679 and b681 each patched one of the two copies.
	//
	// Why HERE. This pass sees everything the frame has: the opaque scene, the
	// translucents, and the models drawn after the deferred pass - the player's own
	// body in third person, the held item, armour - which is exactly the set the
	// per-fragment term got wrong. It is also after the resolve, like the fog below it,
	// so the absorption is not accumulated into the history.
	//
	// What is deliberately NOT here: the water column above the surface. Upstream
	// estimated it from the sky light, and that estimate is what broke; a pixel on its
	// own cannot read it honestly. What the column was standing in for - a surface deep
	// under water being darker - the game's own light map already provides, because a
	// surface that deep is lit by the little sky light that reaches it. The strength
	// knob is WATER_CHARACTER, read by WaterAttenuation.
	//
	// AND THE BOUNDARY FOG (batch 715).
	//
	// The absorption above only multiplies what is already there; it cannot hide an
	// edge between two things, because it treats both sides the same. What the author
	// kept seeing at the edge of the loaded chunks is exactly that kind of edge, and it
	// survived every attempt to fix it at the source: the cut face of the water, the
	// water surface, the sky past the render distance and the level-of-detail water are
	// drawn by four different programs, and a fog applied per fragment can only ever
	// reach the ones that come through the surface shaders. Mellow and Bliss both end up
	// fogging the FINISHED FRAME instead (Mellow's get_border_fog, Bliss's
	// underWaterAbsorbance_insidePOV), which is the one place where what drew a pixel no
	// longer matters.
	//
	// So this is a distance fog toward the water's own colour, applied here on the
	// finished frame: everything the pass has, whichever program drew it, including the
	// far plane, which is the "nothing behind the water" case.
	//
	// The distance is the same one the absorption uses. A pixel with no geometry in it
	// has no distance, so it takes the full one - the far plane is the one direction
	// that is entirely water, and the deferred pass already paints it the water's colour
	// (batch 677); this makes sure of it for a pixel that reaches here with anything else
	// in it.
	//
	// The strength is UnderwaterHazePerMetre() - derived from the water's own attenuation
	// coefficients, so the haze thins and thickens with WATER_CHARACTER (batch 718) -
	// scaled by the gain defined near the top of this file. One number for the water's
	// haze, now reaching every pixel of the frame rather than only the ones the surface
	// programs drew.
	#if WATER_ABSORPTION_METHOD == REFRACTION_ASSISTED
		if (isEyeInWaterFog == 1) {
			float waterPixelDepth = texelFetch(depthtex0, pixel, 0).r;

			vec2 waterNdc = vec2(pixel) * 2.0 / vec2(viewWidth, viewHeight) - 1.0;
			vec4 waterViewH = gbufferProjectionInverse
				* vec4(waterNdc, waterPixelDepth * 2.0 - 1.0, 1.0);

			// The far plane divides by a zero, so it is not a place with a distance; it
			// is the case this fog exists for, and it takes the full range.
			float waterDistance = waterPixelDepth < 1.0
				? length(waterViewH.xyz / waterViewH.w)
				: UNDERWATER_BOUNDARY_FULL;

			if (waterPixelDepth < 1.0) {
				shown *= WaterAttenuation(waterDistance);
			}

			float waterBoundaryFog = 1.0 - exp(-pow(
				waterDistance * UnderwaterHazePerMetre()
					* UNDERWATER_BOUNDARY_GAIN, 2.0));

			shown = mix(shown, underwaterFogIntensity * WaterFogHue(), waterBoundaryFog);
		}
	#endif

	// VOLUMETRIC FOG: THE COMPOSITE
	//
	// THIS PLACEMENT IS THE WHOLE OF BATCH 581. The fog used to be added in
	// `final`, the last pass in the frame, so the pack's temporal resolve had never
	// seen a single pixel of it: every frame's fog was a fresh noisy sample and the
	// only thing averaging it was the fog pass's own denoise, which works on a
	// quarter-resolution buffer and cannot use the frame's motion vectors or its
	// neighbourhood clamp. Bliss composites its fog in `composite3`, well before its
	// own temporal filter, and that is the structural half of why eight samples look
	// smooth there: the fog is resolved by the same machinery as the rest of the
	// frame, over a full-resolution history, at no extra cost because the frame was
	// going to be resolved anyway.
	//
	// It is added AFTER the resolve and BEFORE the history is written, and both
	// halves of that are load-bearing:
	//
	// * after the resolve, because the fog is not part of the picture the resolve
	// accumulates. Its own temporal stage lives in the fog pass and runs on a
	// buffer of its own; feeding fog into this pass's input as well would
	// average it twice, at two different resolutions with two different sets of
	// weights, and the second average would be of a signal the first had already
	// filtered - which is how a filter turns into a smear;
	// * before the write below, because the point of the move is that the fog is
	// then in the frame for everything downstream: the environment reflection
	// traces over this buffer, the bloom is built from it, and the final pass
	// reads it. Nothing downstream needs to know the fog is there.
	//
	// The history written below is the resolved frame WITHOUT the fog, on purpose.
	// The history is what the next frame's resolve accumulates onto, so fog in it
	// would be re-resolved every frame: a feedback loop whose gain is the TAA
	// strength, and this pack has already paid once for a loop like that (the
	// reflection feedback whose symptom was a black blot that grew). Keeping it out
	// costs nothing - the fog is added afresh every frame from a buffer that does its
	// own accumulating.
	#ifdef VOLUMETRIC_FOG
		// The depth is read here rather than taken from the resolve above: the
		// resolve's own depth is its anchor's, chosen from a neighbourhood, and this
		// filter wants THIS pixel's - see FogViewDistance, which both numbers it
		// compares have to be measured with for the comparison to mean anything.
		float fogOwnDepth = texelFetch(depthtex0, pixel, 0).r;

		vec4 volumetrics = UpsampleVolumetrics(screenCoord, fogOwnDepth);

		shown = shown * volumetrics.a + volumetrics.rgb;
	#endif

	gl_FragData[0] = vec4(shown, 1.0);

	// The history written here is the resolved image, not the raw frame:
	// accumulating already-resolved frames is what gives the effect its
	// temporal reach.
	//
	// Written whether anti-aliasing is on or off. It used to be written only when
	// it was on, because nothing read the buffer otherwise - which stopped being
	// true when the environment reflection moved to its own pass, since that pass
	// reads this one for the world to trace over. Skipping the write left it
	// holding whatever the last frame with anti-aliasing on had put there. With
	// anti-aliasing off nothing below reads it, so this is a plain copy of the
	// current frame: the same thing the resolve produces when it has nothing to
	// accumulate onto.
	gl_FragData[1] = vec4(
		max(resolved, vec3(1.0e-7)),
		currentUsable ? 1.0 : 0.0);

	// The cloud's own history (batch 1020), alongside the two above. Written on
	// every path, including with CLOUD_HISTORY off, where `cloudAccumulated` is just
	// `cloudLayer`: a declared target that nothing writes holds whatever was in the
	// buffer, and the moment the option came back on that is what the accumulation
	// would start from. Off, this is a dead store; on, it is the next frame's
	// history.
	gl_FragData[2] = cloudInFront ? cloudAccumulated : vec4(0.0);
}
