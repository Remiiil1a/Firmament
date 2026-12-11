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

// Added 2026-12-11 by Remiiil1a for Firmament - the cloud march as a pass of its own.
//
// WHY THIS FILE EXISTS (batch 1014). The cloud layer is drawn inside the deferred
// pass today, per screen pixel, and the plan is to march it at a scale the player
// picks instead: half the pixels is a quarter of the work, a third is a ninth. A
// pass cannot change its own viewport, so the scaled march has to be a program of
// its own - deferred1, which Iris runs after deferred and before composite.
//
// ⚠️ NOTHING READS THIS BUFFER YET, AND THE PICTURE IS UNCHANGED. deferred still
// marches and composites the layer exactly as it did; this program writes
// colortex15 and there is no consumer until the next batch adds the depth-aware
// upsample to composite. That is deliberate: it is what lets that batch's picture
// difference be attributed to the upsample rather than to the march moving.
//
// IT WRITES EVERY TEXEL. colortex15Clear is false, so a pixel this program does
// not write holds last frame's value rather than black - every path below ends in
// a write, and the zero at the top of main() is the answer for all of them.
//
// The output is VolumetricClouds() unchanged and premultiplied: rgb is already
// multiplied by the coverage in a, which is the form the composite's
// `scene * (1 - a) + rgb` will want. See the return note in
// /environment/clouds/volumetric.glsl.

// RGBA16F: the scattering colour is HDR and the coverage needs an alpha, and
// RGBA8 would clip the middle of a cloud. The name has to be declared above the
// directive that uses it; its value is never compiled - Iris reads the name - so
// it is zero, exactly as in /program/post/copy_and_fog.fsh.
const int RGBA16F = 0;
const int colortex15Format = RGBA16F;

// Written every frame and on every path, so there is nothing to clear.
const bool colortex15Clear = false;

// colortex15 is the one target. RENDERTARGETS rather than DRAWBUFFERS, because
// DRAWBUFFERS is one character per attached buffer and cannot name a buffer above
// nine: "DRAWBUFFERS:15" is buffers 1 and 5 - the fog and the sky-light copy -
// and writing those from here would change the picture. See the note in
// composite4.fsh for the failure that established it.
/* RENDERTARGETS: 15 */

// The matrix the geometry was drawn with, and its inverse. A ray is built the way
// the deferred pass builds its own - from the fragment's screen position - but
// this pass runs at the buffer's size, so the position comes from
// textureSize(colortex15) and never from viewWidth/viewHeight: those are the
// frame's size everywhere else, and here the frame and the buffer are two
// different numbers.
uniform mat4 gbufferModelView;
uniform mat4 gbufferModelViewInverse;
uniform mat4 gbufferProjectionInverse;

// Where the camera is in the world, and the direction of the light that casts
// shadows, both for the march. The shadow-light marker is the one copy_and_fog
// uses: volumetric.glsl reaches cloud_shadow.glsl, which declares the same
// uniform for the surface programs.
uniform vec3 cameraPosition;

#if !defined(SHADOW_LIGHT_POSITION_DECLARED)
#define SHADOW_LIGHT_POSITION_DECLARED
uniform vec3 shadowLightPosition;
#endif

uniform sampler2D depthtex1;

// The buffer this pass writes, declared only to ask its size. textureSize reads
// no texel, which is what makes it legal in the pass that renders into it.
uniform sampler2D colortex15;

#ifdef DISTANT_HORIZONS
	uniform mat4 dhProjectionInverse;
	uniform sampler2D dhDepthTex0;
#endif

// VolumetricClouds(...), CloudShellSpan(...) and the dimension test - the same
// include chain the deferred pass uses, so the layer this pass marches is the
// layer that pass composites.
#include "/environment/clouds/volumetric.glsl"

// A point at `depth` on the ray through this fragment, in view space. The
// fragment's position is measured against the size of colortex15 because that is
// the viewport this pass draws into.
vec3 CloudMarchViewPos(mat4 inverseProjection, vec2 screenUv, float depth) {
	vec3 ndcPos = vec3(screenUv * 2.0 - 1.0, depth * 2.0 - 1.0);
	vec4 viewPosH = inverseProjection * vec4(ndcPos, 1.0);

	return viewPosH.xyz / viewPosH.w;
}

// The world-space direction of this fragment's ray, turned from view space with
// the matrix the geometry was drawn with rather than its inverse - the same
// reason the deferred pass gives at its own ray.
vec3 CloudMarchWorldDir(vec2 screenUv) {
	vec3 viewDir = normalize(CloudMarchViewPos(
		gbufferProjectionInverse, screenUv, 1.0));
	mat3 viewRotation = mat3(gbufferModelView);

	return vec3(
		dot(viewDir, viewRotation * vec3(1.0, 0.0, 0.0)),
		dot(viewDir, viewRotation * vec3(0.0, 1.0, 0.0)),
		dot(viewDir, viewRotation * vec3(0.0, 0.0, 1.0)));
}

void main() {
	// Where this fragment is on the screen, asked of the target this pass is
	// rendering into. See the note on the textureSize declaration above.
	vec2 screenUv = gl_FragCoord.xy / vec2(textureSize(colortex15, 0));

	// The answer for every path that does not draw a cloud: the blocky style,
	// which has no noise march to run; a dimension the layer keeps out of; and a
	// pixel the layer is behind. Written first so that no path can leave the
	// buffer holding last frame's value.
	gl_FragData[0] = vec4(0.0);

	#if defined(VOLUMETRIC_CLOUDS) && defined(CLOUD_MARCH_AVAILABLE) && defined(CLOUD_STYLE_NOISE)
		if (CloudDimension()) {
			// The scene's depth is full resolution and this pass is not, so the
			// texel is the one this fragment's centre lands on - point-sampled,
			// for the reason the volumetric fog's note gives: a bilinear read at
			// an edge averages two surfaces and invents a distance that belongs
			// to neither.
			ivec2 sceneSize = ivec2(textureSize(depthtex1, 0));
			ivec2 sceneTexel = clamp(
				ivec2(screenUv * vec2(sceneSize)), ivec2(0), sceneSize - 1);
			float sceneDepth = texelFetch(depthtex1, sceneTexel, 0).r;

			// The layer belongs to the sky: a pixel nothing has drawn in is the
			// sky, and distant terrain keeps its depth in a buffer of its own.
			bool cloudInFront = sceneDepth >= 1.0;

			#ifdef DISTANT_HORIZONS
				float distantDepth = texelFetch(dhDepthTex0, sceneTexel, 0).r;
				cloudInFront = cloudInFront && distantDepth >= 1.0;
			#endif

			vec3 worldDir = CloudMarchWorldDir(screenUv);

			// Whether the layer is in front of whatever this pixel holds, which
			// is not the same question as whether the pixel is sky: flown above
			// the deck, every pixel it covers has terrain behind it. Measured the
			// way the deferred pass measures it - the shell's entry against the
			// scene's distance along the same ray.
			if (!cloudInFront && abs(worldDir.y) > 1.0e-4) {
				float layerDistance = 0.0;
				float layerExit = 0.0;

				vec3 shellOrigin = vec3(
					0.0, CLOUD_PLANET_RADIUS + cameraPosition.y, 0.0);
				vec3 shellDir = vec3(
					length(worldDir.xz), worldDir.y, 0.0);

				if (!CloudShellSpan(
					shellOrigin, shellDir, layerDistance, layerExit)) {
					layerDistance = -1.0;
				}

				// 1.0e30 rather than the far plane: a distance read from the far
				// plane is the inverse projection's w collapsing, and this branch
				// is reached at pixels where one buffer holds the far plane and
				// the other holds terrain. See the deferred pass.
				float sceneDistance = 1.0e30;

				if (sceneDepth < 1.0) {
					sceneDistance = length(CloudMarchViewPos(
						gbufferProjectionInverse, screenUv, sceneDepth));
				}

				#ifdef DISTANT_HORIZONS
					if (distantDepth < 1.0) {
						sceneDistance = min(
							sceneDistance,
							length(CloudMarchViewPos(
								dhProjectionInverse, screenUv,
								distantDepth)));
					}
				#endif

				cloudInFront = layerDistance > 0.0
					&& layerDistance < sceneDistance;
			}

			if (cloudInFront) {
				// 0 keeps the style's own step count, as the deferred pass does.
				gl_FragData[0] = VolumetricClouds(
					worldDir, cameraPosition, shadowLightPosition, 0);
			}
		}
	#endif
}
