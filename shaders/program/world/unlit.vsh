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

// Temporal anti-aliasing: the sub-pixel offset this frame is rendered with.
// Uniforms: frameCounter, viewWidth, viewHeight
#include "/lib/taa.glsl"

#ifdef SKY_BODY_SIZE
	// The two size options, and the loader's own name for the draw being submitted.
	#include "/environment/sky/body_size.glsl"
	uniform int renderStage;
	// Iris's own numbering, reproduced here the way shadow.vsh and sky.fsh reproduce theirs:
	// WorldRenderingPhase is NONE, SKY, SUNSET, CUSTOM_SKY, SUN, MOON, so SUN is 4 and MOON is 5.
	#define MC_RENDER_STAGE_SUN 4
	#define MC_RENDER_STAGE_MOON 5
#endif

out vec4 tinting;
out vec2 texcoord;

void main() {
	tinting = gl_Color;
	texcoord = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;

	// Compressed version of the transforms from lit.vsh
	// We must use the EXACT same order of operations or else
	// we will get Z-fighting from floating-point imprecision.
	//
	// Always keep this in sync with the transformations in
	// that file!
	vec4 vertex = gl_Vertex;

	#ifdef SKY_BODY_SIZE
		// ⚠️ THE SUN AND THE MOON ARE THE FLAT y=100 QUADS OF THE CELESTIAL PLANE (batch 963).
		// Their x and z are the lateral axes, so scaling those scales the disc about its own
		// centre and leaves its distance alone - "the same body, bigger", with no trigonometry:
		// the quad is a plane, not a sphere.
		//
		// Gated on renderStage rather than on the geometry, because the End's sky box arrives
		// through this same program; scaling its corners by two different factors tears it.
		if (renderStage == MC_RENDER_STAGE_SUN) {
			vertex.xz *= SUN_SIZE;
		} else if (renderStage == MC_RENDER_STAGE_MOON) {
			vertex.xz *= MOON_SIZE;
		}
	#endif

	vec4 viewPos = gl_ModelViewMatrix * vertex;
	gl_Position = gl_ProjectionMatrix * viewPos;

	// Temporal anti-aliasing: shift this frame's sample position inside the
	// pixel. Scaling by w keeps the offset constant in pixels rather than in
	// world space.
	gl_Position.xy += TaaJitter() * gl_Position.w;
}
