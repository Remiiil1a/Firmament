// Firmament — volumetric fog temporal resolve (batch 1046).
//
// The fog march in /composite.fsh writes THIS FRAME'S RAW scattering and
// absorbance into colortex1. This pass is its own quarter-resolution temporal
// resolve: it reads that raw with a 3x3 neighbourhood of fog texels, clamps the
// separately kept history image against the current raw's min/max, and mixes
// only 10% of the current raw into that bounded history. It then writes the
// resolved value to colortex1, which composite2.fsh reads for its depth-gated
// upscale and composites into the frame AFTER its TAA resolve.
//
// Current pass order (Iris dispatches composites in numeric order):
// composite = raw march, composite1 = this fog temporal resolve, composite2 =
// TAA resolve followed by the fog upsample/composite, composite3 = light bleed.
// Batch 1046 shifted the names into this order; the old names composite1/
// composite2 were the latter two before that batch.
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

// The output is colortex1: its read side is this frame's raw, its write side is
// the resolved value that composite2 reads next. DRAWBUFFERS:1 names only
// colortex1; gl_FragData[0] reaches that same attachment.
/* DRAWBUFFERS:1 */

// The previous frame's history anchor sits a fixed distance along this ray.
// It has no depth in it, so the point does not flip at a silhouette when the
// ray passes from a near surface to a distant one; the same value is used while
// the camera is still or moving.
const float FOG_DENOISE_ANCHOR_DISTANCE = 64.0;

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
		// Current-frame raw's centre plus its eight neighbours, in fog texels.
		vec4 colMin = raw;
		vec4 colMax = raw;
		for (int j = -1; j <= 1; j++) {
			for (int i = -1; i <= 1; i++) {
				if (i == 0 && j == 0) {
					continue;
				}
				vec4 tap = texelFetch(colortex1,
					clamp(coord + ivec2(i, j), ivec2(0), fogSize - 1), 0);
				colMin = min(colMin, tap);
				colMax = max(colMax, tap);
			}
		}

		#ifdef IRIS_FEATURE_CUSTOM_IMAGES
			// Where this fog texel was on the previous frame's screen. When the
			// camera has not moved or turned this is its own texel; otherwise
			// reproject an anchor point at a fixed ray distance through the
			// previous frame's matrices. The ray direction comes through the
			// transpose of the view rotation so it is in WORLD axes, and the
			// inverse's translation is the eye offset for bobbing - the same
			// arithmetic the fog march and old denoise used.
			vec2 fogCoord = gl_FragCoord.xy;
			vec2 fogUv = fogCoord / max(vec2(fogSize), vec2(1.0));
			ivec2 historyCoord = coord;
			bool hasHistoryPosition = true;

			bool cameraStill =
				all(equal(gbufferModelView[0], gbufferPreviousModelView[0]))
				&& all(equal(gbufferModelView[1], gbufferPreviousModelView[1]))
				&& all(equal(gbufferModelView[2], gbufferPreviousModelView[2]))
				&& all(equal(gbufferModelView[3], gbufferPreviousModelView[3]));

			if (!cameraStill) {
				vec2 ndc = fogUv * 2.0 - 1.0;
				vec4 midPoint = gbufferProjectionInverse * vec4(ndc, 0.0, 1.0);
				vec3 viewDirection = normalize(midPoint.xyz / midPoint.w);
				vec3 rayDirection = normalize(transpose(mat3(gbufferModelView)) * viewDirection);
				vec3 eyeOffset = gbufferModelViewInverse[3].xyz;
				vec3 anchorWorldPos = cameraPosition + eyeOffset
					+ rayDirection * FOG_DENOISE_ANCHOR_DISTANCE;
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
