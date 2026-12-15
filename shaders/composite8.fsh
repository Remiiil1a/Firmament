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

// Added 2026-09-25 by Remiiil1a for Firmament - bloom's second pass: reduce the
// bright parts again, to a quarter of the screen.
// See BATCH_LOG.md 166.

#version 150 compatibility

// `layout(location = N) out ...` is a 330 feature, and this program declares
// `#version 150`. Declaring the extension is what makes the two legal together;
// every desktop driver exposes it in a compatibility profile, which is why this
// has always worked without being said. The layout is kept rather than dropped
// so that nothing about which output goes to which buffer changes (batch 603).
#extension GL_ARB_explicit_attrib_location : enable

// The wide half of the bloom, built by reducing what composite7 kept rather
// than by blurring it very widely at half resolution. Reducing is not only
// cheaper - each texel here stands for sixteen of the original frame's, so the
// blur that follows travels four times as far across the picture for the same
// tap count - it is also smoother, since every step of the way has averaged
// real neighbours rather than reaching past them.
//
// There is no threshold here. It has already been applied, and applying it
// twice would not be the same threshold: the values arriving here have been
// averaged, so a second test at the same number would reject a dim halo that
// the first one deliberately kept.

// The tight level is the bottom-left half-resolution tile of colortex7, which
// composite7 wrote under scale.composite7 = 0.5 0 0 (b1042a prep). The reads
// below go through BloomSampleTight, which maps their local UVs into that tile
// and clamps to its texel centres; this buffer is only ever addressed as a tile.
uniform sampler2D colortex7;

// Declared here rather than in composite10, which is the other pass that writes
// colortex13: the format belongs to the buffer, not to the pass, and declaring
// it twice invites the two declarations to drift apart.
const int RGBA16F = 0;
const int colortex13Format = RGBA16F;

#include "/lib/bloom.glsl"

/* RENDERTARGETS: 13 */

layout(location = 0) out vec4 bloomWide;

uniform float viewWidth;
uniform float viewHeight;

void main() {
	vec2 quarterRes = vec2(viewWidth, viewHeight) * 0.25;

	// The same trick as composite7's, one level down: this position lands
	// between four of the tight tile's texels, so each fetch averages a 2x2 block
	// of that tile, which is a 4x4 block of the frame. The tile lives in
	// colortex7's bottom-left quarter at half resolution; BloomSampleTight does
	// the mapping and the clamp inside the tile (b1042a prep).
	vec2 screenCoord = gl_FragCoord.xy / quarterRes;
	vec2 reach = vec2(0.5) / quarterRes;
	vec2 viewSize = vec2(viewWidth, viewHeight);

	vec3 color = BloomSampleTight(colortex7, clamp(screenCoord + vec2(-reach.x, -reach.y), vec2(0.0), vec2(1.0)), viewSize);
	color += BloomSampleTight(colortex7, clamp(screenCoord + vec2(reach.x, -reach.y), vec2(0.0), vec2(1.0)), viewSize);
	color += BloomSampleTight(colortex7, clamp(screenCoord + vec2(-reach.x, reach.y), vec2(0.0), vec2(1.0)), viewSize);
	color += BloomSampleTight(colortex7, clamp(screenCoord + vec2(reach.x, reach.y), vec2(0.0), vec2(1.0)), viewSize);
	color *= 0.25;

	bloomWide = vec4(color, 1.0);
}
