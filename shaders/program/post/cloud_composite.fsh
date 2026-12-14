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

// Added 2026-12-12 by Remiiil1a for Firmament - batch 1022: the cloud composite,
// moved out of composite1 into a deferred pass of its own.
//
// WHY IT IS NOT IN composite1 ANY MORE, WHICH IS THE WHOLE OF THIS BATCH. Iris
// draws the translucent geometry AFTER the deferred array and BEFORE the composite
// passes: IrisRenderingPipeline.beginTranslucents() copies the pre-translucent
// depth and then calls deferredRenderer.renderAll(), while the composite passes run
// at the end of renderLevel(). composite1 is a composite pass, so a cloud composited
// there is written ON TOP of the glass, ice and water - the deck is drawn over the
// pane instead of behind it - and the depth its occlusion test reads (depthtex1) is
// the pre-translucent snapshot, which cannot see the glass either. deferred2 is the
// third entry of the deferred array: it runs after deferred1 has marched the layer
// into colortex15 and before a single translucent triangle is drawn. Everything
// drawn after it blends over colortex0 with its own alpha, so a pane in front of a
// cloud dims and tints that cloud by exactly the amount the pane is opaque - which
// is what the picture is missing.
//
// WHY NOT `deferred` ITSELF. colortex15 is written by deferred1, and deferred1 runs
// AFTER deferred. A deferred program that read the cloud buffer would read the
// previous frame's: the layer would trail a frame, and on the frame a world loads
// the buffer holds driver memory rather than a cloud.
//
// AND WHY NOT THE OTHER CANDIDATE - mask the cloud with depthtex0 and leave the
// composite in composite1. A translucent surface would refuse the composite for every
// pixel it covers, so the sky behind a pane would be drawn with no cloud in it and
// the shape of the gap would be the pane's silhouette. That is a hole, not occlusion.
//
// WHAT IS WHERE. deferred2.fsh at the pack root is the pass itself: a #version line
// and one #include, exactly the shape deferred1.fsh has for
// /program/post/cloud_march.fsh. This file is the body, and it is a library rather
// than a program - the dimension shim generator copies the root .fsh into world-1/
// and world1/, and this one is shared by all of them.

// The cloud layer's own history (batch 1020), in the two declarations Iris reads
// out of the sources: the format, and the clear flag. Both are also in
// shaders.properties, because the two loaders read them from different places.
//
// The format is spelled out because the buffer has to be a float target: what the
// accumulation keeps is the march's premultiplied HDR colour, and an 8-bit target
// would clip a bright cloud and quantise the 0.2 sample this pass mixes in into
// banding. The name has to be declared above the line that uses it; its value is
// never compiled - Iris reads the name - so it is zero, the same placeholder
// /program/post/cloud_march.fsh and copy_and_fog.fsh carry.
const int RGBA16F = 0;
const int colortex11Format = RGBA16F;

// The history accumulates, so it must not be cleared between frames.
//
// ⚠️ IT IS colortex11 BECAUSE THAT IS THE ONE THAT IS FREE: Iris 1.8.x has
// MAX_COLOR_BUFFERS = 16 and throws while the pipeline is built for any index >= 16
// (RenderTargets.java 345-351, which is what batch 1018 hit at index 16), and batch
// 1019's removal of the anti-aliasing's SMAA chain left colortex10 and colortex11
// unreferenced. This takes 11 and leaves 10 empty. The mechanics of the clear are
// the same as colortex3's, and the long note on `HistoryTapUsable` in composite1.fsh
// is where the title-screen case a clear flag alone does not cover is recorded.
const bool colortex11Clear = false;

// The two buffers this pass writes, in gl_FragData order: the scene, then the cloud
// layer's own history.
//
// RENDERTARGETS rather than DRAWBUFFERS, for the same reason
// /program/post/cloud_march.fsh uses it for colortex15: DRAWBUFFERS is one character
// per attached buffer, so it cannot name a buffer above nine - a DRAWBUFFERS 11
// would be buffer 1 twice, not buffer eleven - and colortex11 is exactly such an
// index. The RENDERTARGETS line below is the one that reaches it, and it takes a
// comma separated
// list of the attachment indices in gl_FragData order, the same form
// /program/world/lit.fsh uses for its five.
/* RENDERTARGETS: 0,11 */

// The scene, as the deferred passes left it. Full resolution and not cleared.
uniform sampler2D colortex0;

// The cloud layer, marched by deferred1 into a buffer smaller than the frame
// (batch 1015). The scale is VOLUMETRIC_CLOUD_RESOLUTION's, applied as
// `size.buffer.colortex15` in shaders.properties; what this pass does with it is
// CloudUpsample, below.
uniform sampler2D colortex15;

// The cloud layer's own history (batch 1020): last frame's premultiplied colour in
// rgb and its coverage in a. Iris swaps the main and alt sides of a buffer when the
// pass ends, so a pass that reads what it writes reads the previous frame - which is
// exactly the accumulation.
uniform sampler2D colortex11;

// The depth the layer's coverage came from (batch 1037), written by the march that
// produced colortex15: one distance in blocks along this pixel's ray, 0 where that
// texel has no cloud. It exists because the history reprojects ONE world point, and
// until this batch the point was the shell's entry - the layer's near side, 2 to 4
// times nearer than the cloud the pixel shows. See the anchor's note in main().
uniform sampler2D colortex10;

// The depth the occlusion test compares the layer against. depthtex1 is the opaque
// pass's depth, and it is the right buffer HERE for two reasons that agree: it is
// what composite1 read before batch 1022 moved the composite out, and this pass runs
// before any translucent geometry, so the opaque depth is the whole scene's depth.
uniform sampler2D depthtex1;

uniform mat4 gbufferProjectionInverse;
uniform mat4 gbufferModelViewInverse;
uniform mat4 gbufferPreviousProjection;
uniform mat4 gbufferPreviousModelView;

uniform vec3 cameraPosition;
uniform vec3 previousCameraPosition;

// gl_FragCoord to the 0..1 screen coordinate the history is sampled in - the same
// custom uniform composite1 declares from shaders.properties.
uniform vec2 windowToScreen;

// viewWidth and viewHeight are the FRAME's size, and they are needed here even
// though the cloud buffer is a fraction of it: see CloudUpsample for the two
// coordinate spaces.
uniform float viewWidth;
uniform float viewHeight;

// The frame counter is read by the cloud history's warm-up guard. It is declared
// with the pack's shared marker rather than by including /lib/taa.glsl: that file
// would bring TaaJitter and the TAA options as well, and this pass is not the
// resolve. The marker is the same one, so a program that ever includes both still
// declares this uniform exactly once.
#if !defined(FRAME_COUNTER_DECLARED)
#define FRAME_COUNTER_DECLARED
uniform int frameCounter;
#endif

// Distant terrain's depth, which is the only place it is written (batch 802).
//
// The mod draws its terrain into the same colour buffers this pack writes, but it
// keeps its depth in textures of its own - so depthtex0 and depthtex1 are the far
// plane at every pixel it covers, and a test that asks either of them "is anything
// here" answers no. dhDepthTex0 is the one WITH translucents, which is the pair of
// depthtex0 rather than of depthtex1: what is wanted here is the nearest thing at
// the pixel, whatever drew it.
//
// dhProjectionInverse is the mod's own projection, for the one thing this pass needs
// from it: the distance to the terrain it drew. Iris registers it as a per-frame
// uniform for EVERY program (MatrixUniforms.addDHMatrix), and the two other programs
// that measure a DH distance - copy_and_fog and cloud_march - declare it the same way.
#ifdef DISTANT_HORIZONS
	uniform sampler2D dhDepthTex0;
	uniform mat4 dhProjectionInverse;
#endif

// ---------------------------------------------------------------------------
// FogViewDistance, and the ceiling it is given, for the depth weight in the
// upsample below.
//
// One definition for the whole pack, in /lib/fog_distance.glsl: this pass weighs a
// tap against the centre pixel with the same linearisation composite1's fog upscale
// uses, and the copy batch 1022 left here is gone. That file's header records the
// guarantee the function makes and the one question it must not be asked (b1017:
// its ceiling reads as a real distance for the sky).
// ---------------------------------------------------------------------------
#include "/lib/fog_distance.glsl"

// The pack's one motion vector, for the cloud history's reprojection. It declares no
// uniforms of its own: it requires the caller to have declared gbufferPreviousProjection,
// gbufferPreviousModelView, previousCameraPosition and viewWidth/viewHeight first - all
// of which are above - and this pass is the third program in the pack to call it, after
// composite1's resolve and the motion blur.
#include "/lib/reproject.glsl"

// The layer's geometry, for the one test the upsample cannot make: whether the layer
// is in front of this pixel's surface. /environment/clouds/cloud_shape.glsl is
// self-contained - options, the layer's heights, CloudShellSpan and the CLOUD_HISTORY
// option this pass tests - and declares no uniform at all, which is why it can be
// included by a pass that has none of the march's machinery.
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

	// b1026: inside the shell CloudShellSpan answers a ZERO entry (the layer starts at
	// the camera), so enter <= 0.0 means "already in the layer" and the composite is
	// admitted instead of leaving the whole screen cloudless. Outside the shell every
	// hit has a positive entry, so this branch changes nothing there. The <= also
	// covers the negative-root wording two other consumers carry. PROGRESS 7.7.
	return enter <= 0.0 || enter < sceneDistance;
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

	// The scene as the deferred passes left it. Nothing translucent has been drawn yet -
	// that is this pass's whole reason - so this is the opaque frame plus the volumetric
	// fog copy_and_fog composited into it.
	vec3 current = texelFetch(colortex0, pixel, 0).rgb;

	// ⚠️ THE CLOUD LAYER IS COMPOSITED HERE, AND THE PASS IS NOT A CHOICE
	// (batch 1015); the filter itself is CloudUpsample above.
	//
	// It cannot go in composite. Iris requires every draw buffer of a pass to be the
	// same size, and composite writes the volumetric fog, which is quarter-size
	// (`size.buffer.colortex1=0.25 0.25`). The scene is the frame's size, so putting
	// the layer over it needs a pass whose targets are all that size - this one:
	// its two targets (0 and 11, see the directive above) are both full resolution.
	//
	// It has to come before composite1's resolve, which is the only consumer of the
	// dither: the march is dithered, and that resolve is what averages it away.
	// Composited after the resolve, every dithered sample would reach the screen at full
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
	// ⚠️ THE ANCHOR IS THE DEPTH THE COVERAGE CAME FROM (batch 1037), NOT THE ENTRY.
	//
	// What this pass accumulates is a LINE INTEGRAL: the coverage is everything the
	// ray absorbed between the layer's near side and its far side. The point that
	// goes into the reprojection has to stand for that whole integral, and until this
	// batch it was the shell's ENTRY - where the ray meets the layer, not where the
	// cloud it sees actually is. Measured on the CPU (Firmament-Programs/volumetric_clouds/
	// history_trail.py): the mass the coverage comes from sits 2.1 times past the
	// entry at 650 blocks altitude, 3.9 times past it at 740, 3.1 times at 400. A
	// reprojection that moves the sample by the entry's motion while the cloud moves
	// by the mass's leaves a 2-to-4-fold error every frame, and 0.80 of that error
	// survives the next frame - which is the trail the author reported: with the
	// camera turning, 76% of the previous frame was still in the picture.
	//
	// The march now hands the depth back (colortex10, written by /program/post/
	// cloud_march.fsh), so this uses the cloud instead of a proxy for it. Same
	// model, same scene: the residual drops to 10% of the previous frame, and the
	// picture lands closer to the converged truth than a frame with no history at
	// all - which is what a correct reprojection is supposed to do.
	//
	// ⚠️ AND WHERE THERE IS NO DEPTH IT FALLS BACK TO THE ENTRY, which is why
	// CloudLayerInFront still hands one back: a texel the march found no cloud in
	// writes 0, and the blocky style has no noise march to write a depth at all.
	// Those pixels keep exactly the behaviour they had before this batch.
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
			// The march's own depth for this pixel's cloud texel. Nearest texel
			// rather than filtered: an anchor is a distance to reproject, and
			// interpolating across a texel that has no cloud (0) would invent one
			// halfway between a cloud and the sky.
			ivec2 cloudSize = ivec2(textureSize(colortex10, 0));
			ivec2 cloudTexel = clamp(
				ivec2(gl_FragCoord.xy * vec2(cloudSize) / vec2(viewWidth, viewHeight)),
				ivec2(0), cloudSize - 1);
			float massDistance = texelFetch(colortex10, cloudTexel, 0).r;

			float anchorDistance = massDistance > 0.0
				? massDistance
				: cloudLayerEntry;

			vec3 cloudWorldPos = cameraPosition
				+ cloudWorldDir * max(anchorDistance, 1.0);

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

	// Out it goes with the cloud in it, and from here on the translucents blend over
	// it. Alpha is 1, as composite1's own write was: nothing downstream reads
	// colortex0's alpha, and 0 would be a lie about coverage.
	gl_FragData[0] = vec4(current, 1.0);

	// The layer's own history (batch 1020), alongside it. Written on every path,
	// including with CLOUD_HISTORY off, where `cloudAccumulated` is just `cloudLayer`:
	// a declared target that nothing writes holds whatever was in the buffer, and the
	// moment the option came back on that is what the accumulation would start from.
	// Off this is a dead store; on it is the next frame's history.
	gl_FragData[1] = cloudInFront ? cloudAccumulated : vec4(0.0);
}
