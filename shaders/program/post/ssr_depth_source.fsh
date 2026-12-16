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

// Added 2026-12-16 by Remiiil1a for Firmament - batch 1043.
//
// THE HALF-RESOLUTION SSR DEPTH SOURCE (colortex12). The body of deferred3.fsh:
// this file is a library, included by that program and not compiled on its own.
//
// WHY A WRITER OF ITS OWN. deferred3 runs after the solid hand (beginHand, then
// renderSolid) and before the translucent geometry; Iris calls
// beginTranslucents, which copies the pre-translucent depth into depthtex1 and
// then renders the whole deferred array. deferred3 is in that array, so this
// pass can see depthtex1 (the opaque world plus the solid hand, no translucents)
// and write a snapshot that the translucent gbuffers and composite1 read later
// in the SAME frame.
//
// THE SOURCE IS depthtex1, NOT depthtex2. depthtex1 is the depth the existing
// reflections trace against and the domain handFade is built for: it has the
// solid hand in it but not the translucents. depthtex2 has neither the hand nor
// the translucents, and colortex4 (the colour the traces sample) is the deferred
// pass's copy of the world including the hand, so keeping the same source keeps
// the hand-fade decision meaningful. This writer never reads colortex12 itself.
//
// WHY R32F AND NATIVE DEPTH. The value is the depth buffer's raw value,
// non-linear and perspective-divided, so the trace's existing inverse projection,
// its existing comparisons and far-plane sentinel 1.0 stay exactly as they
// were; the only change is where five reads get their depth from. R32F keeps
// that value at full float32 precision. A half-float target would round deep
// native depths to 1.0 and turn terrain into the sky sentinel; a linear-distance
// store would need rewriting the depth reads and adding an explicit far sentinel, which
// is not this batch.
//
// EVERY HALF TEXEL IS WRITTEN, UNCONDITIONALLY, so colortex12Clear=false is safe
// and there is no clear to skip or stale frame to fall back on. A half texel
// covers the full-resolution texels whose centre falls nearest to it: on an
// even axis exactly two, on an odd axis mostly two and for a few three. The
// range is computed per axis by BlockStart below (the same split as
// floor(full * 0.5 texel centres)); min over the covered texels stores the
// NEAREST surface, because native depth increases monotonically with distance.
// This is a min-pooled source, not a copy: an occluder's silhouette can extend
// about one full-resolution pixel beyond its real edge because the nearer
// depth wins for the whole half texel. That is the cost of the source itself,
// acknowledged here rather than treated as equivalent to per-pixel depth.
//
// SCOPE (batch 1043): vanilla SSR that can read this source later in the same
// frame - the PBR environment reflection in composite1 (root, world-1, world1),
// vanilla water/ice/glass TranslucentLighting traces in gbuffers_water and the
// PBR entity trace in gbuffers_entities_translucent. The held-item hand trace
// in gbuffers_hand runs BEFORE this writer and stays on native depthtex2; DH
// water (dh_water) and Voxy water (lit_voxy) read their own depth textures and
// stay native, full-res; the water DH retry stays on native dhDepthTex1; and
// RefractTrace is refraction, not SSR, and stays full-res. No translucent
// reflection is added by this batch and the colour source remains colortex4.
// Static checks only at this point; no runtime claim is made here.

// R32F: one native depth value, full precision, red channel only. The name is
// declared above the format line because Iris reads the declaration as text
// while GLSL compiles it with the placeholder; the value is never used.
const int R32F = 0;
const int colortex12Format = R32F;

// Every texel is written on every frame below (initialised to 1.0, i.e. the far
// plane, then min'd over the block), so the buffer needs no clear.
const bool colortex12Clear = false;

// RENDERTARGETS rather than DRAWBUFFERS: DRAWBUFFERS is one character per
// attached buffer and cannot name a buffer above nine (`12` would be buffers 1
// and 2). This pass writes one buffer, colortex12.
/* RENDERTARGETS: 12 */

// depthtex1: opaque world + solid hand, no translucents; see the note above.
uniform sampler2D depthtex1;

// One axis of the full-res -> half-res partition. A half texel i (0 <= i < T,
// T = floor(F/2) = the half-res buffer size, at least 1 for tiny viewports)
// owns [start(i), start(i+1)) of the F full-res texels. start(i) is:
//   i >= T        -> F (so the final block ends at the full size)
//   F even        -> 2*i, giving [2i, 2i+2)
//   F odd         -> 2*i + (2*i > T ? 1 : 0), giving 2-wide blocks with the one
//                    3-wide block where the threshold crosses; e.g. F=7, T=3
//                    gives [0,2), [2,5), [5,7), and F=5, T=2 gives [0,2), [2,5).
// The blocks are contiguous, disjoint and cover [0, F) exactly once, so every
// full-res texel belongs to exactly one half texel and none is fetched twice or
// dropped. The reader (RaytraceDepthRead in lib/raytrace.glsl) resolves the
// full-res texel p nearest the sampled UV with floor(uv * fullResSize), clamps
// it, then maps p to its BlockStart owner with RaytraceHalfTexel: p >> 1 on
// even axes; on odd F=2T+1 (m = floor(T/2)) p >> 1 before the 3-wide block,
// m for the block [2m, 2m+3), and (p - 1) >> 1 after it. That reproduces the
// nearest full-res sample the old texture() fetch chose before halving - not
// floor(uv * halfSize): F=7, T=3, u=0.30 gives p=2 in [2,5) owned by half
// texel 1, while floor(0.30 * 3) = 0 would read half texel 0 and ignore p.
// The writer's BlockStart below and the reader's owner mapping agree exactly.
int BlockStart(int i, int full, int halfCount) {
	if (i >= halfCount) {
		return full;
	}
	int start = 2 * i;
	if ((full % 2) == 1 && start > halfCount) {
		start += 1;
	}
	return start;
}

void main() {
	// fullSize is the depthtex1 texture size, i.e. the full-resolution viewport.
	// halfSize is floor(fullSize/2), clamped up to at least 1 in each axis, and
	// equals the c12 target size; this pass's viewport is that half size.
	ivec2 fullSize = textureSize(depthtex1, 0);
	ivec2 halfSize = max(fullSize / 2, ivec2(1));
	ivec2 halfTexel = clamp(ivec2(gl_FragCoord.xy), ivec2(0), halfSize - 1);

	ivec2 from = ivec2(
		BlockStart(halfTexel.x, fullSize.x, halfSize.x),
		BlockStart(halfTexel.y, fullSize.y, halfSize.y));
	ivec2 to = ivec2(
		BlockStart(halfTexel.x + 1, fullSize.x, halfSize.x),
		BlockStart(halfTexel.y + 1, fullSize.y, halfSize.y));

	// At most 3x3 full-res texels are covered per half texel. Reads are clamped
	// to the full-size texture (no out-of-range fetch); the loops stop at the
	// actual range width, so even axes fetch exactly 2x2.
	float d = 1.0;
	for (int y = 0; y < 3; y++) {
		int sy = from.y + y;
		if (sy >= to.y) {
			break;
		}
		sy = clamp(sy, 0, fullSize.y - 1);
		for (int x = 0; x < 3; x++) {
			int sx = from.x + x;
			if (sx >= to.x) {
				break;
			}
			sx = clamp(sx, 0, fullSize.x - 1);
			d = min(d, texelFetch(depthtex1, ivec2(sx, sy), 0).r);
		}
	}

	// R32F uses the red channel only. The stored value is the raw depthtex1
	// sample; no linearisation is applied.
	gl_FragData[0] = vec4(d);
}
