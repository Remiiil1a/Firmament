// Firmament: the noise the nebula is built from.
//
// Copyright (C) 2026 Remiiil1a. Part of Firmament, an edit of coderbot's
// Steadfast; see NOTICE.md for the licence this is distributed under.

// ⚠️ WHY THIS FILE EXISTS AT ALL. The pack had no fractal noise before batch 819:
// every effect it draws is either a hash of a cell or a sum of a few sines. A
// nebula cannot be built that way - what makes one read as gas rather than as a
// gradient is that its structure repeats at every scale, which is what fBm is -
// so this is the one place the pack carries a real noise function.
//
// The construction is the standard one and the notes say where each part comes
// from rather than pretending it is novel:
//
//   value noise      a hash at each lattice corner, smoothly interpolated
//   fBm              the same noise summed over octaves, each half the amplitude
//                    and twice the frequency of the last
//   domain warping   the coordinate is displaced by two more fBm fields before
//                    the final sample, which is what turns smooth blobs into the
//                    curling filaments a nebula is made of
//
// The domain-warp step is the one that matters and it is worth stating plainly:
// sampling fBm at p gives smooth cloud; sampling it at p + w, where w is itself
// fBm, gives the same cloud with its own shape folded through it. That is the
// whole trick, and it is why a nebula needs three fBm evaluations rather than
// one.
#ifndef SKY_NOISE_GLSL_INCLUDED
#define SKY_NOISE_GLSL_INCLUDED

// A hash of a 2D lattice point, in [0, 1).
//
// The constants are the usual irrational-ish ones; what matters is that the three
// dot products are not multiples of each other, so that neighbouring lattice
// points do not hash to neighbouring values.
float NoiseHash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

// Value noise: a hash at each corner of the cell, interpolated with a curve that
// is flat at both ends.
//
// ⚠️ The smoothstep is not decoration. Linear interpolation of hashes gives
// creases along every lattice line, and those creases survive every octave of the
// fBm below - so the nebula would be built out of visible squares. The cubic
// makes the value and its first derivative continuous at the corners, which is
// what removes them.
float ValueNoise(vec2 p) {
	vec2 cell = floor(p);
	vec2 f = fract(p);

	// The smoothstep curve, applied per axis.
	vec2 u = f * f * (3.0 - 2.0 * f);

	float a = NoiseHash(cell);
	float b = NoiseHash(cell + vec2(1.0, 0.0));
	float c = NoiseHash(cell + vec2(0.0, 1.0));
	float d = NoiseHash(cell + vec2(1.0, 1.0));

	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

// Fractal Brownian motion: the same noise at several scales, summed.
//
// ⚠️ Each octave is HALF the amplitude and TWICE the frequency of the one before,
// which is what makes the result look like one object rather than like several
// noises added together. The ratio is the whole of the effect: equal amplitudes
// give a field that is equally detailed everywhere, and a nebula is not - it is
// large soft shapes with fine structure on top.
//
// The rotation between octaves is not strictly necessary but it is cheap and it
// stops the octaves lining up along the same lattice lines, which is visible as a
// cross-hatch in the final image.
float Fbm(vec2 p, int octaves) {
	float total = 0.0;
	float amplitude = 0.5;
	float frequency = 1.0;

	// A fixed rotation, so that the octaves do not share a lattice.
	const mat2 rotation = mat2(0.8, -0.6, 0.6, 0.8);

	for (int i = 0; i < octaves; i++) {
		total += ValueNoise(p * frequency) * amplitude;
		p = rotation * p;
		frequency *= 2.0;
		amplitude *= 0.5;
	}

	return total;
}

// The same, but remapped to [0, 1] rather than to the sum's own range.
//
// ⚠️ The sum of n octaves with amplitudes 0.5, 0.25, ... approaches 1.0 but never
// reaches it, so the raw result lives in roughly [0, 1) already - but its mean is
// 0.5 and its spread is narrow, which reads as a flat grey field. This stretches
// it back out so that the caller can use it as a coverage.
float FbmNormalised(vec2 p, int octaves) {
	return clamp(Fbm(p, octaves) * 1.4, 0.0, 1.0);
}

// Domain warping: displace the coordinate by two independent fBm fields, then
// sample a third.
//
// ⚠️ THE TWO OFFSETS MUST BE INDEPENDENT, and that is what the different biases
// are for. Sampling both at the same coordinate would give w.x == w.y, which
// displaces every point along the diagonal - a shear, not a warp. The biases are
// the ones the standard treatment uses.
//
// `strength` is how far a point is pushed. At 0.0 this is plain fBm; past about
// 2.0 the shapes start to fold through themselves, which is the look a nebula
// wants.
float WarpedFbm(vec2 p, int octaves, float strength) {
	vec2 warp = vec2(
		Fbm(p + vec2(3.1, 1.7), octaves),
		Fbm(p + vec2(7.7, 5.3), octaves));

	return FbmNormalised(p + warp * strength, octaves);
}

// The same warp, ITERATED (batch 823).
//
// ⚠️ ONE WARP BENDS THE FIELD; WARPING THE WARP MAKES IT ROLL. This is the
// difference between the nebula's look and a smoke plume's, and it is the reason
// this function exists rather than the one above being reused.
//
// The construction is Inigo Quilez's, and the nesting is the whole of it:
//
//     q = fbm(p)                 the first warp
//     r = fbm(p + q * strength)  the second, sampled in the first's displaced space
//     f = fbm(p + r * strength)  the third, sampled in the second's
//
// Each level bends the coordinate space the next one is sampled in, so the
// distortions compound: the first gives gentle curves, the second bends those
// curves into swirls, and the third is the marbled, turbulent field that no
// number of extra octaves at fixed coordinates can produce - because plain
// octaves are all evaluated at undistorted positions and stay isotropic.
//
// ⚠️ THE COST IS THREE TIMES THE ONE ABOVE, and that is why it is a separate
// function rather than a parameter. A caller that only needs a bent field should
// not pay for a rolling one.
float IteratedWarpedFbm(vec2 p, int octaves, float strength) {
	vec2 q = vec2(
		Fbm(p + vec2(0.0, 0.0), octaves),
		Fbm(p + vec2(5.2, 1.3), octaves));

	vec2 r = vec2(
		Fbm(p + q * strength + vec2(1.7, 9.2), octaves),
		Fbm(p + q * strength + vec2(8.3, 2.8), octaves));

	return FbmNormalised(p + r * strength, octaves);
}

#endif // SKY_NOISE_GLSL_INCLUDED
