// Firmament — volumetric fog temporal resolve (batch 1046; depth anchor and
// depth-gated neighbourhood from b1055 P1, 2026-12-22; b1061 camera-still
// position test and far fallback anchor).
//
// The fog march in /composite.fsh writes THIS FRAME'S RAW scattering and
// absorbance into colortex1. This pass is its own quarter-resolution temporal
// resolve: it reads that raw with a 3x3 neighbourhood of fog texels, clamps the
// separately kept history image against the current raw's min/max, and mixes
// only 10% of the current raw into that bounded history. It then writes the
// resolved value to colortex1, which composite2.fsh reads for its depth-gated
// upscale and composites into the frame BEFORE its TAA resolve (b1055 P1; until
// b1054 that composite ran after the resolve, on `shown`).
//
// Current pass order (Iris dispatches composites in numeric order):
// composite = raw march, composite1 = this fog temporal resolve, composite2 =
// fog composite followed by the TAA resolve, composite3 = light bleed.
// Batch 1046 shifted the names into this order; the old names composite1/
// composite2 were the latter two before that batch.
//
// b1055 P1 changes in this pass (temporal attribution):
//   * DEPTH ANCHOR. When the camera moves, the history is reprojected from an
//     anchor point on THIS FRAME'S surface at this pixel: the depth is read from
//     depthtex0 at the fog texel's centre (the same pixel the raw pass marched
//     with), linearised to blocks by FogViewDistance (from lib/fog_distance.glsl,
//     the upscale's own arithmetic), and the anchor is placed that many blocks
//     along the ray. Sky or invalid depth (depth >= 1, NaN) and anything past
//     FOG_UPSAMPLE_MAX_DISTANCE fall back to the far fallback
//     FOG_DENOISE_ANCHOR_DISTANCE (1.0e5 blocks, b1061); a clamped distance of
//     1.0e4 is never used as an anchor. With the camera still the history
//     coordinate is this texel's own coordinate, as before (the centre depth is
//     still fetched for the gate below). b1061: still means BOTH the pose
//     matrix and cameraPosition are unchanged. The matrix carries the view
//     rotation and view bobbing, not the camera translation, so four equal
//     columns alone also held for walking straight with bobbing off and kept
//     stale history at the same screen texel. Pure translation now reprojects;
//     with bobbing on the matrix changes while walking, so it still reprojects;
//     only a fully unchanged camera (matrix and position equal) takes the
//     own-texel path. The previous-frame matrix already carries the previous
//     frame's bob translation, so ReprojectWorldPosition needs no extra
//     eye-offset term.
//   * DEPTH-GATED NEIGHBOURHOOD. The 3x3 raw envelope only admits a neighbour
//     whose depth distance differs from the centre's by at most
//     FOG_UPSAMPLE_DEPTH_GATE (the shared constant in fog_options.glsl, the same
//     value the upscale's tap gate uses), so a near wall and a far mountain do
//     not blend into one envelope. The raw neighbour texels are still fetched
//     for all eight neighbours; the gate only decides which of them enter
//     colMin/colMax. The centre is always in both (initialised to raw).
//     Depth cost: 1 centre + 8 neighbour depthtex0 fetches per fog texel.
//   * composite2 now composites the volumetric fog into its `current` BEFORE its
//     TAA resolve, so the TAA history it writes (gl_FragData[1]) carries fog too.
//     This pass is still the fog's own quarter-resolution temporal stage.
//
// The history is two persistent images (`fog_history` and `fog_history_b` in
// shaders.properties) rather than the previous contents of colortex1 itself.
// The frame parity `frameCounter & 1` picks which image is read and which is
// written, so no invocation ever reads and writes the same image in a frame.
// That is the structural difference from the old in-pass denoise: colortex1's
// read side and write side are different frames under Iris's flip, while these
// history images are dedicated and never flipped. There is no self-disagreement
// weight: the raw neighbourhood bounds decide what history is admissible, and
// the noisy raw sample never lowers its own history weight.

#version 150 compatibility

// `layout(...) image2D` and imageLoad/imageStore are 420 features in a 150
// program. Guarded by the loader's optional CUSTOM_IMAGES feature exactly as
// root shadow.fsh guards its imageStore; without it this pass is raw passthrough
// and the history image declarations are not compiled.
#ifdef IRIS_FEATURE_CUSTOM_IMAGES
#extension GL_ARB_shader_image_load_store : enable
#endif

// The volumetric fog options - the master switch VOLUMETRIC_FOG and the two
// temporal options (VOLUMETRIC_FOG_DENOISE and VOLUMETRIC_FOG_DENOISE_STRENGTH)
// - live in one shared header, fog_options.glsl, which is their only definition.
// The raw march's density file, this resolve and composite2.fsh include it, so
// Iris discovers each option once with one default/comment set. Do not duplicate
// their #define here.
#include "/environment/effects/fog_options.glsl"

// The raw fog buffer written by /composite.fsh (colortex1, 1/4 resolution by
// default, 1/1 with VOLUMETRIC_FOG_FULL_RES).
uniform sampler2D colortex1;
// This frame's depth buffer at full view resolution: the linear distance of
// each fog texel's corresponding pixel is the history anchor and the gate
// (b1055 P1). Read through FogViewDistance below; declared unconditionally, as
// are the include and FogViewDistance calls, so this file still compiles with
// VOLUMETRIC_FOG statically off (Iris skips this pass then).
uniform sampler2D depthtex0;
uniform float viewWidth;
uniform float viewHeight;

// Where this fog texel was on the previous frame, for camera motion.
uniform mat4 gbufferModelView;
uniform mat4 gbufferModelViewInverse;
uniform mat4 gbufferPreviousModelView;
uniform mat4 gbufferPreviousProjection;
uniform mat4 gbufferProjectionInverse;
uniform vec3 cameraPosition;
uniform vec3 previousCameraPosition;

// b1063 N2: Distant Horizons depth (WITH DH translucents) and its projection. DH
// pixels have depthtex0 at the far plane; the DH depth is linearised with
// dhProjectionInverse through FogViewDistanceDistant from /lib/fog_distance.glsl.
#ifdef DISTANT_HORIZONS
uniform sampler2D dhDepthTex0;
uniform mat4 dhProjectionInverse;
#endif

// Frame counter for parity between the two history images. Iris declares this
// in the composite stage; guard with the pack's usual marker so a second
// declaration from another include cannot collide.
#if !defined(FRAME_COUNTER_DECLARED)
#define FRAME_COUNTER_DECLARED
uniform int frameCounter;
#endif

// The two persistent RGBA16F history images. `image.fog_history = none ...`
// in shaders.properties means there is no sampler alias; they are accessed with
// imageLoad/imageStore only and never through texture(). Each frame reads the
// image written two frames ago (the last resolved frame) and writes the other,
// so no same-image read/write race exists inside the pass.
#ifdef IRIS_FEATURE_CUSTOM_IMAGES
layout(rgba16f) uniform image2D fog_history;
layout(rgba16f) uniform image2D fog_history_b;
#endif

// Must be included after the uniforms above: /lib/reproject.glsl declares no
// uniforms itself and needs gbufferPreviousProjection, gbufferPreviousModelView,
// previousCameraPosition, viewWidth and viewHeight in scope.
#include "/lib/reproject.glsl"

// The pack's one linearisation of scene depth for weight comparisons: provides
// FogViewDistance(ivec2 pixel, float depth) and FOG_UPSAMPLE_MAX_DISTANCE (1.0e4).
// It declares no uniforms itself and needs viewWidth, viewHeight and
// gbufferProjectionInverse in scope, so it follows the declarations above. The
// guarded header makes a second include harmless; this file had never included
// it before b1055 P1. Unconditional: the depth anchor and the depth gate both
// call FogViewDistance, and FOG_UPSAMPLE_DEPTH_GATE (the shared threshold they
// compare against) comes from /environment/effects/fog_options.glsl included at
// the top of this file. Neither is inside a VOLUMETRIC_FOG guard.
#include "/lib/fog_distance.glsl"

// The output is colortex1: its read side is this frame's raw, its write side is
// the resolved value that composite2 reads next. DRAWBUFFERS:1 names only
// colortex1; gl_FragData[0] reaches that same attachment.
/* DRAWBUFFERS:1 */

// The far fallback anchor distance, a fixed distance along this ray for pixels
// with no usable surface depth. Until b1055 P1 the anchor ALWAYS sat at a fixed
// distance: it had no depth in it, so the point did not flip at a silhouette,
// but it also did not follow the surface under it: a fog texel at the end of
// the frame, or on a foreground wall, reprojected a point 64 blocks away.
// b1055 P1 keeps this as the FALLBACK only: the anchor now sits on this frame's
// surface at the pixel's depth (anchorDistance = centerDistance), and this
// constant is used when the centre depth is sky/invalid (depthtex0 >= 1.0 or
// NaN) or its distance reached FOG_UPSAMPLE_MAX_DISTANCE. It is never the anchor
// for real geometry nearer than that ceiling; a clamped 1.0e4 is never used as
// the anchor. b1061 moves the fallback from 64 blocks to 1.0e5 blocks: sky fog
// is directional and has no finite anchor surface, while a 64-block world point
// slides under translation and view bobbing (up to about 8 px at 0.4 blocks of
// travel, 1920x1080). At 1.0e5 blocks the fallback behaves as a direction: the
// same sweep is below 0.01 px (denoise_model.py, offline model only).
const float FOG_DENOISE_ANCHOR_DISTANCE = 1.0e5;

#ifdef VOLUMETRIC_FOG_DENOISE
// An image is created zero-filled and is zero-filled again on a resize; the
// real fog always has a transmittance in [0,1] and non-negative radiance. The
// all-zero texel is therefore the one history value this pass never produced,
// and it is rejected in favour of this frame's raw. A NaN or infinity is also
// rejected (the comparison idiom fails for both under negation).
bool FogHistoryUsable(vec4 h) {
	return h.r >= 0.0 && h.g >= 0.0 && h.b >= 0.0 && h.a >= 0.0 && h.a <= 1.0
		&& h.r <= 1.0e6 && h.g <= 1.0e6 && h.b <= 1.0e6
		&& !(h.r == 0.0 && h.g == 0.0 && h.b == 0.0 && h.a == 0.0);
}
#endif

void main() {
	ivec2 fogSize = textureSize(colortex1, 0);
	ivec2 coord = ivec2(gl_FragCoord.xy);
	vec4 raw = texelFetch(colortex1, coord, 0);

	vec4 resolved = raw;

	#ifdef VOLUMETRIC_FOG_DENOISE
		// CENTRE DEPTH AND DISTANCE (b1055 P1): read once per fog texel, used by
		// BOTH the depth-gated neighbourhood below and the depth anchor further
		// down. The fog texel at `coord` stands for a full-resolution view pixel:
		// the centre of the fog texel in UV, mapped to the view pixel whose texel
		// centre contains it, clamped into the view. `viewSize` is the view in
		// full-resolution pixels; `fogUv` is this texel's UV in the fog buffer
		// (texel centre, (coord + 0.5) / fogSize), which is the same UV the raw
		// pass marched its ray through and the same UV the history reprojection
		// below uses.
		// FogViewDistance(pixel, depth) returns the scene distance in blocks and
		// is guaranteed finite and <= FOG_UPSAMPLE_MAX_DISTANCE (1.0e4). For sky
		// or any invalid depth (depth >= 1.0, or NaN) it returns that ceiling:
		// the centre distance of a sky pixel is 1.0e4, never a NaN.
		ivec2 viewSize = ivec2(viewWidth, viewHeight);
		vec2 fogUv = (vec2(coord) + 0.5) / max(vec2(fogSize), vec2(1.0));
		ivec2 depthPixel = clamp(ivec2(fogUv * vec2(viewWidth, viewHeight)),
			ivec2(0), viewSize - 1);
		float centerDepth = texelFetch(depthtex0, depthPixel, 0).r;
		bool centerDistant = false;
		#ifdef DISTANT_HORIZONS
			if (!(centerDepth < 1.0)) {
				float dhCenterDepth = texelFetch(dhDepthTex0, depthPixel, 0).r;
				if (dhCenterDepth < 1.0) {
					centerDepth = dhCenterDepth;
					centerDistant = true;
				}
			}
		#endif
		#ifdef DISTANT_HORIZONS
		float centerDistance = centerDistant ? FogViewDistanceDistant(depthPixel, centerDepth) : FogViewDistance(depthPixel, centerDepth);
		#else
		float centerDistance = FogViewDistance(depthPixel, centerDepth);
		#endif

		// Current-frame raw's centre plus its eight neighbours, in fog texels.
		// The centre is always in the envelope (colMin and colMax start at raw).
		vec4 colMin = raw;
		vec4 colMax = raw;
		for (int j = -1; j <= 1; j++) {
			for (int i = -1; i <= 1; i++) {
				if (i == 0 && j == 0) {
					continue;
				}
				ivec2 tapCoord = clamp(coord + ivec2(i, j), ivec2(0), fogSize - 1);
				// The raw neighbour is fetched for ALL EIGHT neighbours, exactly
				// as before b1055 P1 (the 9 raw colortex1 fetches per fog texel
				// are unchanged). The depth gate below only decides whether this
				// neighbour enters colMin/colMax; it never changes the raw fetch
				// count.
				vec4 tap = texelFetch(colortex1, tapCoord, 0);

				// DEPTH GATE ON THE NEIGHBOUR (b1055 P1). The neighbour's fog
				// texel stands for the full-resolution pixel at the centre of
				// `tapCoord`, mapped the same way as the centre above; its depth
				// is read from depthtex0 at that pixel and linearised with the
				// one shared FogViewDistance. FOG_UPSAMPLE_DEPTH_GATE is the
				// shared constant from fog_options.glsl (1.0 blocks, the same
				// hard gate the upscale uses; not an exp falloff, not a local
				// copy). A gap of exactly the gate passes (the rejection is
				// strict >, so taps within <= the gate are kept). Both distances
				// are finite and inside FOG_UPSAMPLE_MAX_DISTANCE, so the gap is
				// finite: two sky taps have the same ceiling and gap 0, a sky tap
				// against any real surface has a gap above the gate unless the
				// surface is right at the ceiling. Each admitted neighbour then
				// updates the envelope; a rejected one is left out of both.
				// Depth cost: the centre 1 + 8 neighbours = 9 depthtex0 fetches
				// per fog texel (see the cost note in the b1055 plan).
				ivec2 tapPixel = clamp(ivec2((vec2(tapCoord) + 0.5) / vec2(fogSize)
					* vec2(viewWidth, viewHeight)), ivec2(0), viewSize - 1);
				float tapDepth = texelFetch(depthtex0, tapPixel, 0).r;
				bool tapDistant = false;
				#ifdef DISTANT_HORIZONS
					if (!(tapDepth < 1.0)) {
						float dhTapDepth = texelFetch(dhDepthTex0, tapPixel, 0).r;
						if (dhTapDepth < 1.0) {
							tapDepth = dhTapDepth;
							tapDistant = true;
						}
					}
				#endif
				#ifdef DISTANT_HORIZONS
				float tapDistance = tapDistant ? FogViewDistanceDistant(tapPixel, tapDepth) : FogViewDistance(tapPixel, tapDepth);
				#else
				float tapDistance = FogViewDistance(tapPixel, tapDepth);
				#endif
				if (abs(tapDistance - centerDistance) > FOG_UPSAMPLE_DEPTH_GATE) {
					continue;
				}

				colMin = min(colMin, tap);
				colMax = max(colMax, tap);
			}
		}

		#ifdef IRIS_FEATURE_CUSTOM_IMAGES
			// Where this fog texel was on the previous frame's screen. When the
			// camera has not moved or turned this is its own texel; otherwise
			// reproject an anchor point through the previous frame's matrices.
			// The anchor is ON THIS FRAME'S SURFACE since b1055 P1: `anchorDistance`
			// is the centre distance read above (already in blocks along this
			// ray), except for sky/invalid depth or the ceiling, where it is the
			// far fallback FOG_DENOISE_ANCHOR_DISTANCE (1.0e5 blocks, b1061).
			// The ray direction comes through the transpose of the view
			// rotation so it is in WORLD axes, and the inverse's translation is
			// the eye offset for bobbing - the same arithmetic the fog march and
			// old denoise used. `fogUv` is the one declared above (texel centre
			// UV); it is used for the ray and for ReprojectWorldPosition.
			ivec2 historyCoord = coord;
			bool hasHistoryPosition = true;

			// b1061: a still camera must be unchanged in BOTH pose and world
			// position. gbufferModelView holds the view rotation and the view
			// bobbing, not the camera translation (that is cameraPosition), so
			// the four matrix columns alone are equal while walking straight
			// with bobbing off. That pure translation used to take the
			// own-texel path and kept history in place while the world moved;
			// it now reprojects. With bobbing on the matrix changes while
			// walking, so it still reprojects. The previous
			// matrix already contains the previous frame's bob translation, so
			// ReprojectWorldPosition's previousCameraPosition subtraction is
			// already the previous view-space origin; do not subtract an eye
			// offset again.
			bool cameraStill =
				all(equal(gbufferModelView[0], gbufferPreviousModelView[0]))
				&& all(equal(gbufferModelView[1], gbufferPreviousModelView[1]))
				&& all(equal(gbufferModelView[2], gbufferPreviousModelView[2]))
				&& all(equal(gbufferModelView[3], gbufferPreviousModelView[3]))
				&& all(equal(cameraPosition, previousCameraPosition));

			if (!cameraStill) {
				// Depth anchor: this frame's surface distance at this fog texel,
				// or the far fallback FOG_DENOISE_ANCHOR_DISTANCE for sky/invalid
				// depth (centerDepth not below 1.0) and for a distance at the
				// ceiling. The two-part test keeps a clamped 1.0e4 from ever
				// being used as an anchor.
				float anchorDistance = FOG_DENOISE_ANCHOR_DISTANCE;
				if (centerDepth < 1.0 && centerDistance < FOG_UPSAMPLE_MAX_DISTANCE) {
					anchorDistance = centerDistance;
				}
				vec2 ndc = fogUv * 2.0 - 1.0;
				vec4 midPoint = gbufferProjectionInverse * vec4(ndc, 0.0, 1.0);
				vec3 viewDirection = normalize(midPoint.xyz / midPoint.w);
				vec3 rayDirection = normalize(transpose(mat3(gbufferModelView)) * viewDirection);
				vec3 eyeOffset = gbufferModelViewInverse[3].xyz;
				vec3 anchorWorldPos = cameraPosition + eyeOffset
					+ rayDirection * anchorDistance;
				Reprojection rep = ReprojectWorldPosition(anchorWorldPos, fogUv);
				hasHistoryPosition = !rep.offScreen && !rep.behindCamera;
				if (hasHistoryPosition) {
					historyCoord = clamp(ivec2(rep.previousCoord * vec2(fogSize)),
						ivec2(0), fogSize - 1);
				}
			}

			// Frame parity: read the image holding last frame's result, write
			// the other image. The image written two frames ago is overwritten
			// only after its contents were consumed last frame.
			bool readA = (frameCounter & 1) == 0;
			vec4 history = readA
				? imageLoad(fog_history_b, historyCoord)
				: imageLoad(fog_history, historyCoord);
			if (hasHistoryPosition && FogHistoryUsable(history)) {
				vec4 clamped = clamp(history, colMin, colMax);
				resolved = mix(clamped, raw, 1.0 - VOLUMETRIC_FOG_DENOISE_STRENGTH);
			} else {
				resolved = raw;
			}
			resolved.a = clamp(resolved.a, 0.0, 1.0);
			// Store at this texel's own coordinate: the history for the next
			// frame is where this resolved value belongs, not the coordinate it
			// was read from.
			if (readA) {
				imageStore(fog_history, coord, resolved);
			} else {
				imageStore(fog_history_b, coord, resolved);
			}
		#else
			resolved = raw;
		#endif
	#endif

	if (!(dot(resolved, resolved) < 1.0e18)) {
		resolved = vec4(0.0, 0.0, 0.0, 1.0);
	}

	gl_FragData[0] = resolved;
}
