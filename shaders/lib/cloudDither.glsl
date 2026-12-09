// The offset the cloud march starts its first sample at.
//
// Copyright (C) 2026 Remiiil1a. Part of Firmament, an edit of coderbot's
// Steadfast; see NOTICE.md for the licence this is distributed under.

// WHY THIS IS A FILE OF ITS OWN (batch 857). The march needs one number per pixel
// per frame, and every step of that ray derives its own offset from it. It used to
// be called twice - by the march and by the cloud shadow - so that the two agreed
// about where the sample was; b877 deleted the shadow and the second call went with
// it, which is why the numbers below now describe one caller.
//
// ⚠️ THE PROBLEM IT SOLVES IS NOT BANDING, IT IS ALIASING THAT NEVER SETTLES.
//
// A march with a fixed step count puts its samples at the same places in every
// pixel, so the layer reads as a stack of sheets. The pack's answer was Bayer8 of
// the pixel coordinate, which spreads the samples across the step - and that is
// correct as far as it goes. What it does not do is CHANGE: `Bayer8(gl_FragCoord)`
// is the same value at the same pixel on every frame, forever.
//
// A temporal filter averages successive frames. If the offset is the same every
// frame, what it averages is the same alias repeated, and it converges to that
// alias rather than to the mean of the step. The noise is therefore permanent
// rather than something the filter removes - which is what the author saw.
//
// NOTE: THE FIX IS SUNDIAL'S (libs/Common.glsl:71-77). Its `bayer64Temporal` adds
// `(frameCounter & 63) * sqrt(0.4)` to the ordered dither and takes the fraction.
// The irrational is the point: successive frames land in different parts of the
// tile rather than repeating every few frames, and 64 frames is long enough that
// the eye cannot find the cycle.
//
// NOTE: `& 63` rather than a modulo, because the frame counter is an int and the
// mask is one instruction. It also keeps the offset bounded, which matters because
// the value is added to a dither in [0, 1) and then fracted - a large frame count
// would lose precision in the fraction before the fract.
#ifndef CLOUD_DITHER_INCLUDED
#define CLOUD_DITHER_INCLUDED

#include "/lib/bayer8.glsl"

// The frame counter, which the shader mod supplies.
//
// ⚠️ THE MARKER IS NOT DECORATION. This file is reached from the deferred pass,
// which declares the counter itself (program/post/copy_and_fog.fsh), and from the
// surface programs through the cloud shadow - and a uniform may only be declared
// once per program. Whichever file arrives first declares it and the other is
// skipped.
#if !defined(FRAME_COUNTER_DECLARED)
	#define FRAME_COUNTER_DECLARED
	uniform int frameCounter;
#endif

// The spatiotemporal blue noise the march dithers with (v1.1.0 C0): 128 x 128 x 64
// bytes, one rank per texel. Declared here rather than in the march's own file because
// this is the file both dither paths already include, and because a sampler may only be
// declared once per program - the marker below is what makes that safe.
//
// NOTE: THE DECLARATION IS NOT GATED ON EXTERNALLY_DEFINED_UNIFORMS, and that is a
// decision rather than an omission. The Voxy programs define that marker and cannot be
// handed a custom texture - see the long note in /lib/cloudTexture.glsl - but no Voxy
// program reaches this file. The only route to it is deferred.fsh, which is
// /program/post/copy_and_fog.fsh, which includes /environment/clouds/volumetric.glsl.
// Adding the guard would put a branch that no stage compiles into a file whose entire
// job is to be compiled.
//
// NOTE: THE FILE IS img/stbn_scalar_128x128x64.dat and its .dat.mcmeta turns blur and
// clamp off. Neither flag is read by the function below, which uses texelFetch.
#if !defined(STBN_TEXTURE_DECLARED)
	#define STBN_TEXTURE_DECLARED
	uniform sampler3D stbn;
#endif

// How far the dither walks per frame, as a fraction of one step.
//
// NOTE: sqrt(0.4) is Sundial's constant and it is irrational, which is what makes
// the walk cover the interval rather than retracing a short cycle. Any irrational
// would do; this one is copied so that the two packs' noise has the same character.
const float CLOUD_DITHER_STEP = 0.6324555320336759;

// How far the offset walks from one STEP of a ray to the next (b1007).
//
// NOTE: THIS IS A DIFFERENT JOB FROM CLOUD_DITHER_STEP ABOVE, which walks the same pixel
// from frame to frame. This one walks down one ray, from one sample to the next, and the
// value is the golden ratio rather than sqrt(0.4) because at sixteen steps the question is
// stratification: `fract(x + i * 0.618...)` puts sixteen phases as far apart as sixteen
// phases can be, where any other irrational leaves some pairs closer than they need to be.
const float CLOUD_STEP_STRIDE = 0.6180339887498949;

// The offset, in [0, 1), for this pixel on this frame.
//
// `animate` is the option: with it off the result is Bayer8 of the pixel alone,
// which is what the pack did before this batch and is kept so that a player who
// turns the temporal resolve off does not get a flickering sky.
float CloudDither(vec2 fragCoord, bool animate) {
	float dither = Bayer8(fragCoord);

	if (animate) {
		dither = fract(dither + float(frameCounter & 63) * CLOUD_DITHER_STEP);
	}

	return dither;
}

// The offset, in [0, 1), from the blue-noise volume, for this pixel on this frame.
//
// x and y pick the pixel inside the 128x128 tile, so the dither stays anchored to the
// screen exactly as Bayer8 was; z picks the frame in the 64-frame cycle the volume was
// built for. `texelFetch` and not `texture`: the value has to be the byte that was
// baked, with no filtering and no wrap, and the frame number is an integer rather than
// a coordinate with a derivative.
//
// NOTE: THE CAST AND THE MASK ARE BOTH EXPLICIT ON PURPOSE. `& 127` is one instruction
// and it wraps, which is what a tiling dither wants; `mod()` on the float coordinate
// would wrap too but costs a reciprocal and starts losing bits above 2^23 pixels.
//
// NOTE: THE VOLUME'S TEMPORAL HALF IS NOT REFERENCE GRADE. Its independent gate is 33 of
// 39 and the six rows it fails are all about the spectrum of the residual after K frames
// (Firmament-Programs/stbn/NOTES.md, section 2). What it does have is the
// stratification, which is the property a dither needs: the accumulated mask's 8x8
// block variance is 0.0033 at K=16 against the reference's 0.0304.
//
// NOTE: THE TOP BYTE MAPS TO EXACTLY 1.0, which puts that pixel's first sample where its
// second one already is. It is one pixel in 16384 and not worth a branch.
//
// NOTE: THE TWO PATHS DO NOT PUT THE FIRST SAMPLE IN THE SAME PLACE, and the size of
// the difference is worth knowing before anyone A/Bs it. Bayer8's own note says its
// tile tops out at 0.757, so the value it returns averages 0.379 - the old first
// sample sat 38% of the way into the step, every frame. A full byte range averages
// 0.5. Over the 64-frame cycle both converge to the same place (measured 0.4987 for
// the walk against 0.5000 for the volume), so this is a per-frame shift of about a
// tenth of a step and not a change of brightness.
//
// ⚠️ AND IT IS NOT A UNIFORMITY WIN. Measured per 8x8 block over the accumulated mask
// at K=1/4/16 frames, the walk reads 0.0000/0.0000/0.0000 and the volume reads
// 0.1299/0.0221/0.0033. The reference sits at 0.1273/0.0477/0.0304, so the volume is
// reference class - but the walk's EXACT zero is the 8-pixel lattice itself: an
// 8-periodic pattern balances every 8x8 block perfectly on every frame, which is a
// property of the grid and not of the dither's quality. What the volume buys is a
// pattern with no lattice in it, and a per-pixel 64-frame mean that converges more
// tightly (std 1.12 in 1/255 of a step against the walk's 2.03). See
// Firmament-Programs/stbn/stbn_dither_check.py.
float CloudDitherBlue(vec2 fragCoord) {
	ivec2 cell = ivec2(fragCoord) & 127;
	int slice = frameCounter & 63;

	return texelFetch(stbn, ivec3(cell, slice), 0).r;
}

#endif // CLOUD_DITHER_INCLUDED
