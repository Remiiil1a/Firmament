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
// WHY THIS FILE EXISTS (batch 1014). The cloud layer used to be drawn inside the
// deferred pass, per screen pixel; it is now marched at a scale the player picks
// instead: half the pixels is a quarter of the work, a third is a ninth. A pass
// cannot change its own viewport, so the scaled march had to become a program of
// its own - deferred1, which Iris runs after deferred and before composite.
//
// ⚠️ deferred2 READS THIS BUFFER (batch 1015; the reader moved in batch 1022).
// deferred1 marches the layer here, at the option's scale, and the first thing
// deferred2 does is upsample it - depth-aware, so that the terrain behind a cloud
// edge does not bleed into the layer - and composite it over the scene ahead of
// the temporal resolve. The
// screen march that used to live in /program/post/copy_and_fog.fsh is gone with
// this batch; that file now runs the reflection panorama and nothing else.
//
// IT WRITES EVERY TEXEL. colortex15Clear is false, so a pixel this program does
// not write holds last frame's value rather than black - every path below ends in
// a write, and the zero at the top of main() is the answer for all of them.
//
// ⚠️ THE OUTPUT IS VolumetricClouds() UNCHANGED, AND IT IS NOT PREMULTIPLIED.
// It is the cloud's OWN colour over the coverage in `a`: volumetric.glsl divides
// `scattered` by `1 - transmittance` before returning, see the return note there.
// The premultiplication is the consumer's, once per upscale tap, in deferred2's
// CloudUpsample - writing `rgb * a` here as well would darken the layer twice.
//
// ⚠️ AND SINCE BATCH 1037 THERE IS A SECOND TARGET, AND IT IS THE POINT OF THE BATCH.
// The cloud's temporal history reprojects ONE world point per pixel, and it used to
// take that point from the shell's entry - which is where the ray meets the LAYER,
// not where the cloud it sees actually is. The march knows where it is: it hands
// back the transmittance-weighted mean distance of what absorbed, and that is what
// the second target carries. The history's own note in /program/post/cloud_composite.fsh
// has the measurement; PLAN_b1037_cloud_anchor.md has the model.

// RGBA16F: the scattering colour is HDR and the coverage needs an alpha, and
// RGBA8 would clip the middle of a cloud. The name has to be declared above the
// directive that uses it; its value is never compiled - Iris reads the name - so
// it is zero, exactly as in /program/post/copy_and_fog.fsh.
const int RGBA16F = 0;
const int colortex15Format = RGBA16F;

// R16F: one distance in blocks, no sign needed and no alpha. Half float carries
// about three decimal digits at the layer's own distances (a 0.5-block step at
// 1,000 and 8 at 10,000), which is far finer than the reprojection's error was
// when it used the entry instead.
const int R16F = 0;
const int colortex10Format = R16F;

// Written every frame and on every path, so there is nothing to clear.
const bool colortex15Clear = false;
const bool colortex10Clear = false;

// Two targets: the layer's colour and coverage, then the depth it came from.
// RENDERTARGETS rather than DRAWBUFFERS, because DRAWBUFFERS is one character per
// attached buffer and cannot name a buffer above nine: a DRAWBUFFERS 15 would be
// buffers 1 and 5 - the fog and sky-light copy - and writing those from here would
// change the picture. The limit is the same one spelled out above the DRAWBUFFERS
// in /program/post/volumetric_fog.fsh.
/* RENDERTARGETS: 15,10 */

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

	// Batch 1037: 0 means "no cloud depth here", and the reader falls back to the
	// shell's entry for it - which is exactly what this pass's answer was before
	// this batch, so a texel with no cloud keeps the old behaviour.
	float massDistance = 0.0;

	#if defined(VOLUMETRIC_CLOUDS) && defined(CLOUD_MARCH_AVAILABLE)
		if (CloudDimension()) {
			// The scene's depth is full resolution and this pass is not, so one
			// fragment stands for a square of scene texels rather than for one. The
			// occlusion test below reads all of the square's corners.
			ivec2 sceneSize = ivec2(textureSize(depthtex1, 0));
			ivec2 sceneMax = sceneSize - 1;
			vec2 scenePerTexel = vec2(sceneSize)
				/ vec2(textureSize(colortex15, 0));
			ivec2 footprint = ivec2(gl_FragCoord.xy);

			vec3 worldDir = CloudMarchWorldDir(screenUv);

			float layerDistance = 0.0;
			float layerExit = 0.0;

			vec3 shellOrigin = vec3(
				0.0, CLOUD_PLANET_RADIUS + cameraPosition.y, 0.0);
			vec3 shellDir = vec3(
				length(worldDir.xz), worldDir.y, 0.0);

			// A ray that misses the shell has no cloud on it at all, and
			// VolumetricClouds(...) returns a zero for it - so it is answered here,
			// for free, rather than by a march that would find nothing.
			if (CloudShellSpan(
				shellOrigin, shellDir, layerDistance, layerExit)) {
				// The entry clamped to the camera: CloudShellSpan returns a NEGATIVE
				// entry when the ray starts inside the shell, which is the case with
				// the eye above the layer's floor - and then the cloud begins at the
				// camera and is in front of everything the ray reaches.
				float layerEntry = max(layerDistance, 0.0);

				// ⚠️ THE OCCLUSION TEST IS CONSERVATIVE, AND THAT IS WHAT THE
				// UPSCALE NEEDS (batch 1015).
				//
				// One sample decided this until now: the scene depth under this
				// fragment's centre, against the layer's entry distance. At half
				// resolution that turns every terrain silhouette into a hard 2x2 block
				// of cloud-or-no-cloud decided by one pixel, and no upsample can repair
				// it: on the side that lost its cloud there is no neighbour left to
				// interpolate from.
				//
				// So the four full-resolution texels at the corners of this texel's
				// footprint are measured instead, and the cloud is skipped only when
				// EVERY one of them is nearer than the layer's entry. A texel that
				// straddles a silhouette therefore marches, even though part of what it
				// covers is terrain, and the pixels that are really terrain are cut at
				// full resolution by deferred2's CloudUpsample - which is why that
				// filter weighs a tap by the scene depth at the tap against the scene
				// depth at the pixel being written.
				bool everyCornerNearer = true;

				for (int i = 0; i < 2; i++) {
					for (int j = 0; j < 2; j++) {
						// The corner texels in the SCENE's grid: the footprint's own
						// corners, scaled by how many scene texels one cloud texel
						// covers, and clamped at the frame's edge.
						ivec2 cornerTexel = clamp(ivec2(
							(vec2(footprint) + vec2(float(i), float(j)))
								* scenePerTexel),
							ivec2(0), sceneMax);
						vec2 cornerUv = (vec2(cornerTexel) + 0.5)
							/ vec2(sceneSize);

						// The corner's distance STARTS at "nothing in front", not at
						// the far plane: a distance read from the far plane is the
						// inverse projection's w collapsing, and this is reached at
						// pixels where one depth buffer holds the far plane and the other
						// holds terrain. A corner that holds nothing - the sky - keeps
						// this value, and is therefore never nearer than the layer.
						float cornerDistance = 1.0e30;
						float cornerDepth = texelFetch(
							depthtex1, cornerTexel, 0).r;

						if (cornerDepth < 1.0) {
							cornerDistance = length(CloudMarchViewPos(
								gbufferProjectionInverse, cornerUv,
								cornerDepth));
						}

						#ifdef DISTANT_HORIZONS
							float distantDepth = texelFetch(
								dhDepthTex0, cornerTexel, 0).r;

							if (distantDepth < 1.0) {
								cornerDistance = min(
									cornerDistance,
									length(CloudMarchViewPos(
										dhProjectionInverse, cornerUv,
										distantDepth)));
							}
						#endif

						if (!(cornerDistance < layerEntry)) {
							everyCornerNearer = false;
						}
					}
				}

				if (!everyCornerNearer) {
					// 0 keeps the style's own step count, as the deferred pass does.
					gl_FragData[0] = VolumetricClouds(
						worldDir, cameraPosition, shadowLightPosition, 0,
						massDistance);
				}
			}
		}
	#endif

	gl_FragData[1] = vec4(massDistance);
}
