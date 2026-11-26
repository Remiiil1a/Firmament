// The offset the cloud march starts its first sample at.
//
// Copyright (C) 2026 Remiiil1a. Part of Firmament, an edit of coderbot's
// Steadfast; see NOTICE.md for the licence this is distributed under.

// WHY THIS IS A FILE OF ITS OWN (batch 857). The march needs one number per pixel
// per frame, and that number has to be the same for the view march and for the
// light march inside it - otherwise the two disagree about where the sample is and
// the cloud's shading is offset from its shape. One function, called twice.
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

// How far the dither walks per frame, as a fraction of one step.
//
// NOTE: sqrt(0.4) is Sundial's constant and it is irrational, which is what makes
// the walk cover the interval rather than retracing a short cycle. Any irrational
// would do; this one is copied so that the two packs' noise has the same character.
const float CLOUD_DITHER_STEP = 0.6324555320336759;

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

#endif // CLOUD_DITHER_INCLUDED
