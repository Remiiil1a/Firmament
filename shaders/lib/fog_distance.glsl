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

// Added 2026-12-12 by Remiiil1a for Firmament - batch 1022.

// The pack's one linearisation of the scene depth for WEIGHT COMPARISONS.
//
// Two passes weigh a difference of view distances: the fog's upscale in
// composite2.fsh, and the cloud upsample in /program/post/cloud_composite.fsh (run
// by deferred2.fsh). Both numbers a weight subtracts have to be the same quantity,
// so both read this one arithmetic. Until batch 1022 there were two byte-identical
// copies of it, and two copies of a linearisation drift without anything looking
// wrong until a cloud edge and a fog edge disagree about where a surface is.
//
// ⚠️ THIS IS NOT AN OCCLUSION TEST, AND BATCH 1017 IS WHAT THAT COST. FogViewDistance
// ends in a ceiling, FOG_UPSAMPLE_MAX_DISTANCE = 1.0e4: that is right for a
// difference of weights - it is what keeps Inf - Inf from becoming a NaN - and
// wrong for anything that compares a distance against real geometry. The sky reads
// exactly the ceiling, so a gate written `enter < 1e4` rejected the horizon; real
// terrain past ten thousand blocks read as if it were at ten. The cloud's own scene
// distance is a separate, uncapped function in /program/post/cloud_composite.fsh
// (CloudSceneDistance) for exactly that reason, and the two answer different
// questions: that one says where the surface is, this one says what value a weight
// is given.
//
// The arithmetic is the fog upscale's original composite1 arithmetic, moved here unchanged.

#ifndef FOG_DISTANCE_INCLUDED
#define FOG_DISTANCE_INCLUDED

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

// How far the surface at one pixel is from the eye, in blocks, from the depth the
// fog pass marched to and the matrix it marched with.
//
// The same linearisation the fog pass itself applies to the depth it stopped at,
// because both numbers the weights compare have to be the same quantity; a distance
// worked out any other way would be a different measurement of the same pixel.
// Native depths use gbufferProjectionInverse here; a Distant Horizons depth uses
// FogViewDistanceDistant below (b1063 N2) with dhProjectionInverse.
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

#ifdef DISTANT_HORIZONS
// b1063 N2: the same weight-comparison distance for a Distant Horizons depth.
// dhDepthTex0/dhDepthTex1 are written with the DH projection (its near/far pair,
// same fov/aspect as the gbuffer projection), so the unprojection MUST use
// dhProjectionInverse. The caller declares dhProjectionInverse (and viewWidth /
// viewHeight) in scope; composite1, composite2 and cloud_composite all do.
float FogViewDistanceDistant(ivec2 pixel, float depth) {
	if (!(depth < 1.0)) {
		return FOG_UPSAMPLE_MAX_DISTANCE;
	}
	depth = max(depth, 0.0);
	vec2 ndc = vec2(pixel) * 2.0 / vec2(viewWidth, viewHeight) - 1.0;
	vec4 viewPosH = dhProjectionInverse * vec4(ndc, depth * 2.0 - 1.0, 1.0);
	float viewDistance = length(viewPosH.xyz / viewPosH.w);
	return viewDistance < FOG_UPSAMPLE_MAX_DISTANCE
		? viewDistance : FOG_UPSAMPLE_MAX_DISTANCE;
}
#endif

#endif /* FOG_DISTANCE_INCLUDED */
