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

// Added 2026-09-25 by Remiiil1a for Firmament - screen-space bloom.
// See BATCH_LOG.md 166.

// Bloom: the glow that spills out of anything brighter than the screen can
// show.
//
// A lens does this, and so does an eye. Light bright enough to saturate a pixel
// does not stop at the edge of the thing giving it off - it scatters inside the
// glass and lands on the pixels around it, which is why a torch seen at night
// has a halo rather than a hard outline. This is the screen-space imitation of
// that: take the parts of the frame that are brighter than white, blur them, and
// add the result back.
//
// It is built from colortex0 and added in final.fsh, before the tonemap, and
// both halves of that matter:
//
// * The input is the linear HDR frame, not the tonemapped one. "Brighter than
// white" only means anything before the curve: after the tonemap has run,
// everything above white has already been squashed flat and there is nothing
// left to find. It also means the blur averages light, which is what a
// weighted average of pixels is.
//
// * The result is added to the light rather than mixed into the finished
// value, so a bright pixel spills onto its neighbours without those
// neighbours losing their own color.
//
// What it deliberately does not do:
//
// * The godrays, the motion blur and the vignette are all added in final.fsh,
// after the bloom buffer has been built, so none of them feeds back into the
// glow: a shaft of light crossing the screen does not brighten what it
// crosses.
// * Nothing is carried across frames. Each frame's bloom is built from that
// frame alone, so it cannot smear or accumulate.
//
// Cost: four passes at half and quarter resolution, plus two fetches in
// final.fsh. The tight level is a half-resolution tile inside colortex7 rather
// than a buffer of its own (b1042a prep), so it is not a smaller allocation;
// the pixels each pass touches are still those of a half- or quarter-resolution
// image, and the whole chain is roughly two full-resolution passes' worth of
// texture bandwidth. Turning BLOOM off skips all four passes as well as the two
// fetches.

// Whether to draw the bloom at all.
//
// The four passes that build it are skipped whole when this is off - see
// program.composite7 through program.composite10 in shaders.properties - and
// final.fsh then adds nothing.
#define BLOOM

// How much of the blurred light is added back.
//
// This is the option that decides whether the effect reads as "the bright
// things have a glow around them" or as "someone smeared vaseline on the lens".
// It scales the sum of both bloom levels, so it is the only strength control
// there is.
#define BLOOM_STRENGTH 0.35 // [0.0 0.05 0.1 0.15 0.2 0.25 0.3 0.35 0.4 0.5 0.6 0.75 1.0 1.5 2.0]

// How bright a pixel has to be before any of it blooms.
//
// The frame is in linear light with 1.0 at white, so a pixel below 1.0 is
// simply not bright enough to have spilled anywhere. Lowering this starts
// pulling ordinary lit surfaces into the glow, which thickens the effect but
// washes the contrast out; raising it picks out only the genuinely overexposed
// things - the sun, lava, a torch flame.
//
// The default in the option list is 0.0, and at 0.0 this is not a threshold
// at all: the ramp in BloomContribution below leaves a contribution of exactly
// 1.0 for every pixel there is, so the blur is of the whole frame and adds a
// fixed fraction of it everywhere. With the values as shipped (0.0 here, 0.35
// BLOOM_STRENGTH) that is what the effect does; the "soft knee" and the
// overexposure framing only begin to apply once this is raised above 0.
//
// The fade is a soft knee rather than a hard cut. A hard cut puts a visible
// edge on every bright surface: pixels just above the threshold bloom and their
// neighbours just below do not, and what that looks like is a second copy of
// the object's outline offset by the blur radius.
#define BLOOM_THRESHOLD 0.0 // [0.0 0.25 0.5 0.75 1.0 1.25 1.5 2.0 3.0 5.0]

// The glow is built from the frame exactly as it was drawn, specular highlights
// included.
//
// Batch 709 removed the option that could take the highlight back out
// (BLOOM_EXCLUDE_SPECULAR, and the full-resolution mask the terrain programs wrote
// into colortex15 for it) at the author's request. The reasoning behind the option
// was that a highlight is a picture of a light rather than a light; what that
// reasoning left out is that the glow is an imitation of the lens, and the one
// thing a camera blooms most of all is the sun on a polished floor. What went with
// the option is its cost: one buffer fewer for every surface program to write, and
// one fetch fewer per tap in the pass below.
//
// Note what this does not change: the bloom still cannot move a pixel that is not
// already bright, and BLOOM_THRESHOLD still decides what "bright" means - raising
// it is the way to keep the glow off a merely shiny surface.

// How far the glow spreads, as a multiple of the blur's own width.
//
// That width is about thirteen pixels at 1080p before this is applied. Raising
// this widens the halo and costs nothing extra: the tap count, not the radius,
// is what the passes pay for.
#define BLOOM_RADIUS 1.0 // [0.5 0.75 1.0 1.5 2.0 3.0 4.0]

// The weights the two levels are mixed with before being added to the frame.
//
// Two levels rather than one, because a single blur cannot be both tight and
// wide: a narrow one leaves the glow glued to the object, and a wide one loses
// the bright core and turns the screen into a haze. The half-resolution level
// supplies the tight part, and the quarter-resolution one, which is blurred
// twice, supplies the spread.
//
// These are constants rather than options on purpose. The ratio between them is
// what makes the result read as a halo rather than a smear, and it is not
// something a player has any way to judge from inside the game - whereas the
// total, which BLOOM_STRENGTH sets, is immediately visible.
const float BLOOM_TIGHT_WEIGHT = 0.35;
const float BLOOM_WIDE_WEIGHT = 0.65;

// How much of a pixel blooms: 0 for "not at all", 1 for "all of it".
//
// The knee is half the threshold, so the fade starts that far below it and
// reaches full contribution at the threshold itself. Both branches of the max
// are needed - the first is the soft part of the ramp, the second takes over
// once the pixel is bright enough for the fade to have finished.
float BloomContribution(vec3 color, float threshold) {
	// The strongest channel rather than the weighted average the rest of the
	// pack uses to judge brightness. The question here is not "how much light
	// does this pixel carry" but "is the display about to fail to show it", and
	// a display fails one channel at a time: soul fire is nearly pure blue, and
	// its luminance is a fourteenth of its blue channel, so judging it by
	// luminance would leave one of the few saturated lights in the game with no
	// halo at all while a white cloud of the same brightness got one.
	float brightness = max(max(color.r, color.g), color.b);

	// A threshold of zero would otherwise divide by zero below. It is a legal
	// setting - it means "bloom everything" - so the floor has to be here
	// rather than in the option's list.
	float knee = max(threshold * 0.5, 1.0e-5);

	float soft = clamp(brightness - threshold + knee, 0.0, 2.0 * knee);
	soft = soft * soft / (4.0 * knee);

	return max(soft, brightness - threshold) / max(brightness, 1.0e-5);
}

// A nine-tap Gaussian, run once per direction and five fetches per run.
//
// The four outer taps of a nine-tap kernel are paired up and each pair is read
// with one fetch halfway between its two texels, which is what the bilinear
// filter gives away for free - so one run costs five fetches instead of nine.
// The weights below are the ones that pairing produces: the centre keeps its own
// weight and the four paired taps take the centre weight's neighbours, so the
// nine add up to one across the 0.2270270270, four 0.3162162162 / 0.0702702703
// and the two halves that the pair fetches stand for.
//
// The samples are clamped into the frame rather than allowed to run off it: a
// buffer read outside its own range wraps, and what that would do here is drag
// the opposite edge's pixels into the glow along the border.
//
// The first level is no longer a buffer of its own. composite7 writes the tight
// half-resolution result into the bottom-left tile of colortex7, a full-size
// RGBA16F buffer that the materials have finished with before the bloom runs,
// so colortex12 is no longer allocated or read by any bloom pass (b1042a prep);
// since b1043 it holds the half-resolution SSR depth source (deferred3) instead.
// The helpers below own that layout: the tile is Tw x Th with
// Tw = floor(viewWidth * 0.5), Th = floor(viewHeight * 0.5), and every tight
// read clamps to the texel centres inside the tile before scaling to colortex7's
// full-frame UVs. Fetches outside that range would otherwise blend in the old
// material values of the neighbouring region on the right and above the tile.
//
// The callers include this file before they declare viewWidth and viewHeight,
// so the tile size is passed in as viewportSize rather than read from here.
vec2 BloomTightTexels(vec2 viewportSize) {
	// floor(W * 0.5), the integer extent of the viewport that composite7 writes.
	return floor(viewportSize * 0.5);
}

// A UV in the tight tile's own 0..1 space to the full-frame UV that reads it.
// The UV is first clamped to the tile's real texel centres, [0.5, Tw - 0.5] and
// [0.5, Th - 0.5] in tile texels, and only then scaled by Tw / W, Th / H into
// colortex7's full-frame UVs. Clamping to 0 or to the full-frame edge instead
// would let bilinear filtering on the right and top edges reach into colortex7's
// material region.
vec2 BloomTightUv(vec2 tileUv, vec2 viewportSize) {
	vec2 texels = BloomTightTexels(viewportSize);
	vec2 tileTexel = clamp(tileUv * texels, vec2(0.5), max(texels - 0.5, vec2(0.5)));
	return tileTexel / viewportSize;
}

// The one read of the tight tile: composite8's four tight taps, final's main
// tight read and every CasTap neighbour all go through this. tileUv is the UV
// the old half-resolution tight buffer was sampled at; the bilinear fetch is
// kept, only its address moves into colortex7's bottom-left tile. The wide
// buffers are not read here.
vec3 BloomSampleTight(sampler2D tightTile, vec2 tileUv, vec2 viewportSize) {
	return textureLod(tightTile, BloomTightUv(tileUv, viewportSize), 0.0).rgb;
}

// There is no guard for a non-finite value in here, and that is not an
// oversight, but the argument is no longer the old one about the format of the
// tight buffer. Since b1042a prep this blur samples colortex14 and colortex13
// (quarter resolution), and those are written by the wide chain from the tight
// tile in colortex7, which is RGBA16F and can represent NaN, an infinity and a
// negative. What keeps non-finite values out is the chain that fills it, not
// the container: composite7 reads colortex0, an R11F_G11F_B10F buffer with no
// exponent of its own, so its inputs are non-negative and finite; it averages
// them, multiplies by BloomContribution with a 1e-5 floor on both the knee and
// the brightness divisor, and writes RGBA16F. composite8 averages those finite
// values into colortex13; composite9 and composite10 only blur values clamped
// into the frame. No pass in the current chain introduces a negative or a
// non-finite value. A blur is
// the worst possible place for one to appear, since it would spread over the
// whole screen rather than stay where it was, so a new writer, a new source, or
// a change to that arithmetic needs this argument re-checked. Nothing in this
// function checks: a caller handing it a buffer that holds a non-finite value
// would get it spread.
vec3 BloomBlur(sampler2D source, vec2 screenCoord, vec2 direction, vec2 texelSize) {
	vec2 first = direction * texelSize * 1.3846153846;
	vec2 second = direction * texelSize * 3.2307692308;

	vec3 color = textureLod(source, screenCoord, 0.0).rgb * 0.2270270270;
	color += textureLod(source, clamp(screenCoord + first, vec2(0.0), vec2(1.0)), 0.0).rgb * 0.3162162162;
	color += textureLod(source, clamp(screenCoord - first, vec2(0.0), vec2(1.0)), 0.0).rgb * 0.3162162162;
	color += textureLod(source, clamp(screenCoord + second, vec2(0.0), vec2(1.0)), 0.0).rgb * 0.0702702703;
	color += textureLod(source, clamp(screenCoord - second, vec2(0.0), vec2(1.0)), 0.0).rgb * 0.0702702703;

	return color;
}
