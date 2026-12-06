// The noise the final write adds, so an 8-bit gradient steps everywhere instead of
// along a line.
//
// Copyright (C) 2026 Remiiil1a. Part of Firmament, an edit of coderbot's
// Steadfast; see NOTICE.md for the licence this is distributed under.

// WHY THIS EXISTS. Everything the frame passes through before this point is 11/11/10-bit
// float; the one place it becomes 8 bits is the write at the end of
// program/post/postprocessing.fsh. A smooth gradient rounded to 8 bits shows its
// rounding boundaries as bands, and the eye is good at finding them. Adding half a step
// of per-pixel noise before the rounding moves each boundary per pixel, so the band
// becomes noise the eye does not resolve - which is the whole of what dithering is.
//
// The amount is one 8-bit step, 1/255, centred on zero; COLOR_DITHER_STRENGTH scales
// it, and 1.0 is the textbook value. 0 is off, which is why the strength row can stand
// on its own even though the switch above is on by default.
//
// WHY NOT BAYER8 (lib/bayer8.glsl). Bayer8 is returned divided by 1.3 and its own
// maximum is about 0.757, so it is not symmetric about 0.5 - using it here would tint
// every gradient slightly darker. The interleaved gradient noise below is uniform in
// [0, 1) by construction, so its mean is 0.5 and the light it adds averages to zero.
//
// WHY NO FRAME TERM. This is a spatial dither on a value that is about to be quantised
// once, not a sampled effect: the same pixel gets the same noise every frame, so a
// still frame shows a still pattern rather than flicker, and TAA has nothing to
// average. lib/cloudDither.glsl adds a frame term for the opposite reason - its noise
// feeds a filter that must converge.

#ifndef DITHER_INCLUDED
#define DITHER_INCLUDED

// Declared here because this is the only file that reads them. COLOR_DITHER is on by
// default (a bare define); the loader leaves the line commented out when the user
// turns it off, and every test below is a #ifdef, which is what makes the loader
// recognise the name as an option at all (see _chain/_check_menu_tree.ps1 rule 9).
#define COLOR_DITHER
#define COLOR_DITHER_STRENGTH 1.0 // [0.0 0.25 0.5 0.75 1.0 1.25 1.5 2.0]

// Interleaved gradient noise (Jimenez, 2014): one number per pixel in [0, 1) whose
// spectrum has no grid the eye can lock onto, unlike the 8x8 Bayer tile.
float DitherIGN(vec2 pixel) {
	return fract(52.9829189 * fract(dot(pixel, vec2(0.06711056, 0.00583715))));
}

// Takes and returns sRGB, because that is the space the step is measured in: after
// LinearToSrgb the values are what the 8-bit write rounds, so the noise belongs there
// and not in linear light.
vec3 DitherSrgb8(vec3 srgb) {
#ifdef COLOR_DITHER
	srgb += (DitherIGN(gl_FragCoord.xy) - 0.5) * (COLOR_DITHER_STRENGTH / 255.0);
#endif
	// The clamp is the OFF path as well: with the option off, or the strength at 0,
	// this is the only line the function runs.
	return clamp(srgb, 0.0, 1.0);
}

#endif // DITHER_INCLUDED
