// Firmament: the star field.
//
// Copyright (C) 2026 Remiiil1a. Part of Firmament, an edit of coderbot's
// Steadfast; see NOTICE.md for the licence this is distributed under.

// The pack used to leave the vanilla star quads to the game and fill whatever
// it recognized as one with pure white. That recognition was a flat-colour
// test, the game's own sky quad fails it only by luck, and in rain it stopped
// failing it - which is what turned the whole sky white. See
// program/world/sky.fsh for that story.
//
// With the white gone there was nothing left drawing stars, so this draws them
// instead. A texture would have to be shipped and bound for that, and the sky
// already has a direction to work from, so the field is generated: a grid of
// cells is laid over the view direction, most cells are empty, and every cell
// that is not holds one point with its own position, brightness and colour.
//
// This costs 27 cell hashes per sky fragment, and up to twice that many hash
// evaluations - `StarHash(c)` is always called once per cell, and `StarHash(c +
// 31.7)` is called for the cells that pass the density test as well. The empty
// cells - the large majority - cost one hash and nothing else, which is why the
// density can stay this low without the loop being the expensive part.
//
// At the default STAR_DENSITY of 0.08 that majority is about 92% of cells.
#ifndef SKY_STARS_GLSL_INCLUDED
#define SKY_STARS_GLSL_INCLUDED

// rainStrength and worldSunVector both arrive from environment/sky.glsl, which
// is included ahead of this file: this reads the two of them and declares
// neither, so that a program which includes the sky can only ever end up with
// one declaration of each.

// Draw stars at all. Named values rather than 0 and 1, so that the menu shows
// it as the switch every other toggle in the pack is, rather than as a number.
#define STARS

// The peak brightness of a single star, before the tonemapper. This is the one
// knob that decides whether the field reads as a sky or as a light show.
#define STAR_BRIGHTNESS 36.0 // [0.5 1.0 1.5 2.0 3.0 5.0 8.0 12.0 16.0 24.0 36.0]

// Cells across the sky sphere. More cells means more stars and smaller ones.
#define STAR_CELLS 48.0 // [16.0 24.0 32.0 48.0 64.0 96.0]

// The fraction of cells that hold a star.
#define STAR_DENSITY 0.48 // [0.01 0.02 0.03 0.05 0.08 0.12 0.2 0.3 0.4 0.48]

// A star's radius, in cells. At the default of 48 cells this is under a fifth
// of a degree - about 3.4 pixels across at 1080p - which is what a star
// should be. Past that it stops reading as a point.
#define STAR_RADIUS 0.10 // [0.05 0.1 0.15 0.25 0.35 0.45]

// The shape a star is drawn with (batch 816).
//
// ⚠️ A SQUARE IS NOT A ROUNDED-OFF CIRCLE. The two differ in what they do at the
// sub-pixel scale, which is the only scale a star lives at: a disc smaller than a
// pixel fades out as it shrinks, while a square keeps its corners and reads as a
// crisp point until it is gone. That is why a square star field looks sharper and
// a round one looks softer, and it is a taste rather than a correctness question.
#define STAR_SHAPE_ROUND 0
#define STAR_SHAPE_SQUARE 1
#define STAR_SHAPE STAR_SHAPE_ROUND // [STAR_SHAPE_ROUND STAR_SHAPE_SQUARE]

// Whether a star takes its colour from its spectral class or is plain white
// (batch 816).
//
// ⚠️ THE SEVEN CLASSES ARE NOT SEVEN EQUAL SLICES, and the weights below are the
// point of the option rather than a detail. A real sky is dominated by the cool
// classes: O and B are rare, A and F are common, G is the sun's own class, and K
// and M are the most numerous of all. Picking uniformly would give a field that
// is a third blue and a seventh red, which is not what a sky looks like.
#define STAR_COLOUR_WHITE 0
#define STAR_COLOUR_SPECTRAL 1
// Retro keeps the stars white; the other two use the spectral classes. See
// environment/style_profile.glsl.
#if STYLE_PROFILE == 2
	#define STAR_COLOUR STAR_COLOUR_WHITE
#else
	#define STAR_COLOUR STAR_COLOUR_SPECTRAL
#endif

// How saturated the spectral colour is, where 1.0 is the class's own colour
// painted straight on and 0.0 is white.
//
// ⚠️ BATCH 818: THE DEFAULT IS 1.0, AND THE AUTHOR ASKED FOR IT IN THOSE WORDS -
// "just paint it the corresponding colour". The two previous attempts at realism
// (a strength of 0.55, then a normalised strength of 0.85) both read as "barely
// tinted" on screen, because a star is a few pixels and a few pixels of a
// desaturated colour is white. This is a shader, not a photograph.
#define STAR_COLOUR_STRENGTH 1.0 // [0.0 0.25 0.5 0.75 1.0]

// Whether bright stars are drawn larger than faint ones (batch 816).
//
// ⚠️ THIS IS THE ONE THAT MAKES THE FIELD READ AS DEPTH RATHER THAN AS NOISE.
// Without it every star is the same disc and the only difference between them is
// brightness, which the eye reads as a flat scatter of dots. With it the bright
// ones spread - which is what a real optical system does to a bright point, and
// what makes a constellation legible.
// Fantasy sizes stars by magnitude, so its field reads as a sky; the other two draw
// them even. See environment/style_profile.glsl.
#if STYLE_PROFILE == 0
	#define STAR_SIZE_BY_MAGNITUDE
#endif
#ifdef STAR_SIZE_BY_MAGNITUDE
	// How much larger the brightest star is than the faintest, as a multiple.
	// 1.0 is every star the same size.
	#define STAR_SIZE_CONTRAST 2.2 // [1.0 1.4 1.8 2.2 3.0 4.0]
#endif

// Three values in [0, 1) from one cell coordinate. The same construction the
// rest of the pack uses for its screen-space noise, so there is only one kind
// of hash to reason about.
vec3 StarHash(vec3 cell) {
	return fract(sin(vec3(
		dot(cell, vec3(127.1, 311.7, 74.7)),
		dot(cell, vec3(269.5, 183.3, 246.1)),
		dot(cell, vec3(113.5, 271.9, 124.6)))) * 43758.5453);
}

#ifdef STAR_COLOUR_SPECTRAL
	// ⚠️ THE GUARD IS `#if`, NOT `#ifdef`, and that is not a detail. The option
	// above is a SELECTOR - it holds one of two named values - so testing whether
	// the name is defined is true whichever one was picked, and the white branch
	// would never compile. The same mistake in the shape option below would leave
	// the square unreachable.
	#if STAR_COLOUR == STAR_COLOUR_SPECTRAL
		// The seven spectral classes, as the colour each one's light arrives in.
		//
		// ⚠️ The name is CamelCase rather than ALL_CAPS on purpose. The pack's
		// assembly check treats an all-caps identifier as a macro unless it can see
		// a `const NAME =` declaration for it, and its pattern does not match an
		// ARRAY declaration - so an all-caps array name is reported as "written but
		// never defined", which is a false alarm but a loud one. CamelCase is what
		// the pack's other arrays use anyway.
		//
		// ⚠️ BATCH 818 MADE THESE MORE SATURATED, and the reason is the same one
		// that raised the strength: the old table was authored to be realistic, and
		// a realistic star colour is nearly white. These are the colours a player
		// can NAME when they look at the sky - which is the point of the option.
		//
		// Every entry has a channel at 1.0, so painting one costs no luminance: the
		// star is exactly as bright as it was, and only its hue changes.
		//
		// The order matters: the weights below index into this array.
		const vec3 StarClassColours[7] = vec3[7](
			vec3(0.45, 0.62, 1.00),  // O - the hot blue ones
			vec3(0.62, 0.78, 1.00),  // B - blue-white
			vec3(0.82, 0.90, 1.00),  // A - white with a blue cast
			vec3(1.00, 1.00, 1.00),  // F - white
			vec3(1.00, 0.94, 0.72),  // G - the sun's own yellow-white
			vec3(1.00, 0.76, 0.45),  // K - orange
			vec3(1.00, 0.55, 0.35)); // M - the cool red ones

		// Which class a star belongs to, from a uniform value.
		//
		// ⚠️ THE WEIGHTS ARE THE POINT. A real sky is dominated by the cool
		// classes: O and B are rare, A and F are common, G is the sun's own class,
		// and K and M are the most numerous of all. Picking uniformly would give a
		// field that is a third blue and a seventh red, which is not what a sky
		// looks like.
		//
		// The cumulative boundaries, in the same order as the array above:
		//   O  0.00 - 0.02   (2%)
		//   B  0.02 - 0.07   (5%)
		//   A  0.07 - 0.20   (13%)
		//   F  0.20 - 0.38   (18%)
		//   G  0.38 - 0.58   (20%)
		//   K  0.58 - 0.80   (22%)
		//   M  0.80 - 1.00   (20%)
		int StarSpectralClass(float roll) {
			if (roll < 0.02) return 0;
			if (roll < 0.07) return 1;
			if (roll < 0.20) return 2;
			if (roll < 0.38) return 3;
			if (roll < 0.58) return 4;
			if (roll < 0.80) return 5;
			return 6;
		}
	#endif
#endif

// The light the star field adds in the given direction.
//
// Takes a unit world direction, the same one SkyColor() is given, so that the
// stars and the sky agree about where the sky is.
vec3 SkyStars(vec3 worldDir) {
#ifndef STARS
	return vec3(0.0);
#else
	// Stars belong to the night. They fade in with the sun rather than
	// switching on at it, they fade out with the last of the daylight, and rain
	// covers them the same way it greys the sky.
	float night = smoothstep(0.0, -0.12, worldSunVector.y);
	night *= 1.0 - rainStrength;
	// And nothing below the horizon: that part of the sky quad is the plane the
	// game draws under the world, not sky.
	night *= smoothstep(-0.02, 0.08, worldDir.y);

	if (night <= 0.0) {
		return vec3(0.0);
	}

	vec3 p = worldDir * STAR_CELLS;
	vec3 cell = floor(p);
	vec3 f = fract(p);

	vec3 total = vec3(0.0);

	// A star may sit anywhere in its cell and its radius reaches past the cell
	// wall, so the neighbours have to be visited as well as the cell the
	// fragment is in.
	for (int x = -1; x <= 1; x++) {
		for (int y = -1; y <= 1; y++) {
			for (int z = -1; z <= 1; z++) {
				vec3 offset = vec3(float(x), float(y), float(z));
				vec3 c = cell + offset;

				// Whether this cell holds a star at all. This is what makes the
				// loop cheap: the other 92% of the cells stop here at the
				// default STAR_DENSITY of 0.08.
				vec3 h = StarHash(c);

				if (h.x >= STAR_DENSITY) {
					continue;
				}

				// Where in the cell, measured from this fragment's cell so that
				// the neighbours can be compared against f directly.
				vec3 centre = offset + StarHash(c + 31.7);

				// Brightness: a uniform value cubed, so that most of the field
				// is faint and a few stars carry it.
				float magnitude = h.y * h.y * h.y;

				// ⚠️ The radius follows the magnitude, which is what makes the
				// field read as depth rather than as a flat scatter of dots. A
				// real optical system spreads a bright point wider than a faint
				// one, and that is the whole of the effect.
				float radius = STAR_RADIUS;
				#ifdef STAR_SIZE_BY_MAGNITUDE
					radius *= mix(1.0, STAR_SIZE_CONTRAST, magnitude);
				#endif

				// ⚠️ BATCH 819: THE REACH IS THE SHAPE'S OWN, NOW THAT THE SPIKES
				// ARE GONE. It was computed from whichever of the shape and the
				// spikes was larger; with the spikes removed only the square has a
				// reach longer than the core's radius.
				float reach = radius;

				#if STAR_SHAPE == STAR_SHAPE_SQUARE
					// A cube's corner is sqrt(3) times its half-edge away, and the
					// cell is a cube, so that is how far the square can reach.
					reach = radius * 1.7320508;
				#endif

				float d = length(f - centre);
				if (d >= reach) {
					continue;
				}

				#if STAR_COLOUR == STAR_COLOUR_SPECTRAL
					// The class is picked from a value the position hash does not
					// already use, so that a star's colour and its place are
					// independent - a field where the blue ones cluster would read
					// as a gradient rather than as a sky.
					//
					// ⚠️ BATCH 818: THE COLOUR IS PAINTED, NOT MIXED. The author's
					// words: a shader does not have to be realistic, it has to look
					// good - and the previous two attempts at realism both failed to
					// be visible. b817 normalised the class to full brightness and
					// then mixed it towards white by a strength, which is a defensible
					// model of an atmosphere and reads as "barely tinted" on screen.
					//
					// So the class's own colour is used as it stands. The array is
					// authored at full brightness already - every entry has a channel
					// at 1.0 - so this costs nothing in luminance and the hue is
					// exactly what the table says.
					vec3 tint = StarClassColours[
						StarSpectralClass(StarHash(c + 71.3).x)];
				#else
					vec3 tint = vec3(1.0);
				#endif

				// A tight core: the falloff is squared twice, which keeps the
				// bright part of the star down around a tenth of its radius and
				// leaves the rest as a faint halo. Squared only once - the
				// obvious way to write this - the whole disc stays bright and
				// the field reads as a haze of soft blobs rather than as stars.
				//
				// ⚠️ BATCH 818: THE CLAMP IS THE WHOLE OF THE RING THE AUTHOR
				// PHOTOGRAPHED. What stood here was
				//
				//     float core = 1.0 - d / radius;
				//     core *= core;
				//
				// and outside the core `1.0 - d / radius` is NEGATIVE - which the
				// squaring turns back into a positive number that GROWS with
				// distance. So the region beyond the core lit up instead of fading
				// out, brightest at the far edge of the reach: a bright ring with a
				// dark middle, which is exactly the screenshot. At the spike reach
				// of 2.5 radii the value was 5.06, five times the core's own peak.
				//
				// The square branch already clamped, which is why the two shapes
				// looked like different bugs rather than one.
				float core = max(1.0 - d / radius, 0.0);
				core *= core;

				#if STAR_SHAPE == STAR_SHAPE_SQUARE
					// ⚠️ A square is the same falloff measured with the CHEBYSHEV
					// distance rather than the Euclidean one, which is what makes
					// it a square instead of a disc. The core is recomputed from
					// that distance so the two shapes have the same profile along
					// their axes and differ only in their corners.
					float squareD = max(abs(f.x - centre.x), max(
						abs(f.y - centre.y), abs(f.z - centre.z)));
					float squareCore = max(1.0 - squareD / radius, 0.0);
					squareCore *= squareCore;
					core = squareCore * squareCore;
				#else
					core *= core;
				#endif

				float light = magnitude * core;

				total += tint * light;
			}
		}
	}

	return total * (night * STAR_BRIGHTNESS);
#endif
}

#endif // SKY_STARS_GLSL_INCLUDED
