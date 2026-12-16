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

// Added 2026-09-25 by Remiiil1a for Firmament - bloom's first pass: keep the
// part of the frame that blooms and drop it to half resolution.
// See BATCH_LOG.md 166.

#version 150 compatibility

// `layout(location = N) out ...` is a 330 feature, and this program declares
// `#version 150`. Declaring the extension is what makes the two legal together;
// every desktop driver exposes it in a compatibility profile, which is why this
// has always worked without being said. The layout is kept rather than dropped
// so that nothing about which output goes to which buffer changes (batch 603).
#extension GL_ARB_explicit_attrib_location : enable

// The threshold is applied here, before the picture is reduced, and that order
// is the opposite of what it looks like it should be. Testing after the blur
// would be cheaper - there would be a quarter of the pixels to test - and it is
// also wrong. A blur mixes a bright pixel with its neighbours, so a threshold
// that ran afterwards would be deciding on the mixed value: a small bright
// thing would fall below the threshold precisely because its light had been
// spread out, and the smaller and brighter the thing is, the less it would
// bloom. The glow would come from broad dim surfaces instead of from the
// torches and the lava it exists for.
//
// The reduction is a four-tap tent rather than the single bilinear fetch that
// halving a picture normally uses. Both average a 2x2 block - the bilinear
// filter does that on its own when the sample lands between four texels, which
// is where the position below puts it - but the tent reaches one texel further
// out in each direction, and that extra width is what keeps small bright things
// from flickering as they drift across the half-resolution grid.

uniform sampler2D colortex0;

// Both bloom levels use a floating-point format with an alpha channel, which
// lets values above white survive in them. An eight-bit normalized buffer
// cannot hold those values: the reduction and threshold need a floating-point
// level to preserve the bright end of the frame. This holds at every supported
// threshold, including the default 0.0 where the threshold passes the frame
// through unscaled.
// The tight level is no longer a buffer of its own: its RGBA16F format is the
// one colortex7 already declares in program/world/lit.fsh, and this pass borrows
// the bottom-left tile of that buffer.
// b1042a prep: bloom no longer uses colortex12 at all. Since b1043 that buffer
// is the half-resolution SSR depth source (deferred3), not a bloom target.

#include "/lib/bloom.glsl"

// colortex7 takes RENDERTARGETS rather than DRAWBUFFERS: DRAWBUFFERS cannot
// name a buffer above nine. The buffer is already declared and sized by
// program/world/lit.fsh; this pass only writes its bottom-left tight tile,
// scaled to half the frame in each axis. composite8 declares colortex13 and
// composite9 declares colortex14 in the same way.
/* RENDERTARGETS: 7 */

layout(location = 0) out vec4 bloomTight;

uniform float viewWidth;
uniform float viewHeight;

void main() {
	vec2 halfRes = vec2(viewWidth, viewHeight) * 0.5;

	// Where this fragment is, read as a position in the full-resolution frame.
	// It lands exactly between four of that frame's texels, which is what makes
	// each fetch below average a 2x2 block without any help.
	vec2 screenCoord = gl_FragCoord.xy / halfRes;
	vec2 reach = vec2(0.5) / halfRes;

	// The four corners of the tent, clamped into the frame: a fetch outside it
	// wraps, and at the border that would drag the opposite edge into the glow.
	vec2 lo = clamp(screenCoord - reach, vec2(0.0), vec2(1.0));
	vec2 hi = clamp(screenCoord + reach, vec2(0.0), vec2(1.0));

	// The frame as it was drawn. Batch 709 removed the highlight mask that used to
	// be subtracted from each of these, so a specular highlight is bloomed like
	// every other bright thing now - see lib/bloom.glsl for why.
	vec3 color = textureLod(colortex0, vec2(lo.x, lo.y), 0.0).rgb;
	color += textureLod(colortex0, vec2(hi.x, lo.y), 0.0).rgb;
	color += textureLod(colortex0, vec2(lo.x, hi.y), 0.0).rgb;
	color += textureLod(colortex0, vec2(hi.x, hi.y), 0.0).rgb;
	color *= 0.25;

	// This pass is drawn into the bottom-left tight tile of colortex7 by
	// scale.composite7 = 0.5 0 0 (b1042a prep). Iris keeps viewWidth and
	// viewHeight at the full frame size (ViewportUniforms reads the main render
	// target), so gl_FragCoord runs over the tile while halfRes above still
	// spans the whole frame. No clamp is needed on the write: the viewport
	// already ends at the integer tile size, and the next passes read there.
	bloomTight = vec4(color * BloomContribution(color, BLOOM_THRESHOLD), 1.0);
}
