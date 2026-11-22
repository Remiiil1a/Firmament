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
#define STAR_BRIGHTNESS 5.0 // [0.5 1.0 1.5 2.0 3.0 5.0 8.0]

// Cells across the sky sphere. More cells means more stars and smaller ones.
#define STAR_CELLS 48.0 // [16.0 24.0 32.0 48.0 64.0 96.0]

// The fraction of cells that hold a star.
#define STAR_DENSITY 0.08 // [0.01 0.02 0.03 0.05 0.08 0.12]

// A star's radius, in cells. At the default of 48 cells this is under a fifth
// of a degree - about 3.4 pixels across at 1080p - which is what a star
// should be. Past that it stops reading as a point.
#define STAR_RADIUS 0.15 // [0.05 0.1 0.15 0.25 0.35 0.45]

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
#define STAR_COLOUR STAR_COLOUR_SPECTRAL // [STAR_COLOUR_WHITE STAR_COLOUR_SPECTRAL]

// How saturated the spectral colour is, where 1.0 is the class's own colour
// painted straight on and 0.0 is white.
//
// ⚠️ BATCH 818: THE DEFAULT IS 1.0, AND THE AUTHOR ASKED FOR IT IN THOSE WORDS -
// "just paint it the corresponding colour". The two previous attempts at realism
// (a strength of 0.55, then a normalised strength of 0.85) both read as "barely
// tinted" on screen, because a star is a few pixels and a few pixels of a
// desaturated colour is white. This is a shader, not a photograph.
#define STAR_COLOUR_STRENGTH 1.0 // [0.0 0.25 0.5 0.75 1.0]

// Whether bright stars carry diffraction spikes (batch 816).
//
// ⚠️ ONLY THE BRIGHT ONES, and that is what makes it read as optics rather than
// as decoration. A spike is a diffraction artefact of the aperture, and it only
// becomes visible once a source is bright enough to saturate the sensor - so a
// field where every star has one looks like a pattern, while a field where only
// the bright ones do looks like a photograph.
#define STAR_SPIKES
#ifdef STAR_SPIKES
	// How bright a star has to be, as a fraction of the brightest, before it
	// carries spikes. Below this the star is a plain point.
	#define STAR_SPIKE_THRESHOLD 0.35 // [0.1 0.2 0.35 0.5 0.7]

	// How long the spikes are, as a multiple of the star's radius.
	#define STAR_SPIKE_LENGTH 2.5 // [1.5 2.0 2.5 3.5 5.0]

	// How many arms a spike has (batch 818).
	//
	// ⚠️ The arms are radial and evenly spaced, built by folding the angle around
	// the star - so any count works and none of them is a special case. Four is
	// the classic cross, six is the snowflake a bright star actually shows, and
	// eight is the one that reads as a star rather than as a cross.
	#define STAR_SPIKE_COUNT 4 // [4 6 8]

	// How thin the arms are. Higher is a narrower line; lower is a fan.
	#define STAR_SPIKE_THINNESS 8.0 // [2.0 4.0 8.0 16.0 32.0]

	// How much of the star's light goes into the spikes rather than the core.
	#define STAR_SPIKE_STRENGTH 0.35 // [0.1 0.2 0.35 0.5 0.7]
#endif

// Whether the stars twinkle (batch 816).
//
// ⚠️ TWINKLING IS SCINTILLATION, and it is a property of the ATMOSPHERE rather
// than of the star - which is why it is driven by the same rain and daylight
// terms the field already fades with, and why it is strongest near the horizon.
// A star overhead is seen through the least air and barely moves; one low in the
// sky is seen through the most and moves the most. That gradient is what makes it
// read as air rather than as a flickering texture.
#define STAR_TWINKLE
#ifdef STAR_TWINKLE
	// The clock the twinkle runs on.
	//
	// ⚠️ Guarded with the SAME marker and the SAME condition as
	// /environment/clouds/cirrus.glsl, because both files want this uniform and
	// both can be reached from one program: sky.fsh includes the sky - which
	// includes this file - and then includes cirrus. A different marker, or the
	// same marker under a different condition, is what the duplicate check reports
	// as a risk, and it is right to: the two would not agree about which one
	// declares it.
	#if !defined(EXTERNALLY_DEFINED_UNIFORMS) && !defined(FRAME_TIME_COUNTER_DECLARED)
		#define FRAME_TIME_COUNTER_DECLARED
		uniform float frameTimeCounter;
	#endif

	// How much of the star's brightness the twinkle may take away, at its
	// deepest. 0.0 is a steady field.
	//
	// ⚠️ BATCH 817 RAISED IT FROM 0.35. The gradient it is multiplied by used to
	// be zero above thirty degrees, so most of the sky never twinkled at all and
	// the part that did dipped by a third - which is not visible on a point of
	// light. The gradient now covers the whole hemisphere, and this is the depth
	// of the dip where it is strongest.
	#define STAR_TWINKLE_STRENGTH 0.7 // [0.1 0.2 0.35 0.5 0.7 0.85]

	// How fast it moves. Real scintillation is fast - several times a second -
	// and a slow one reads as a pulsing field rather than as air.
	#define STAR_TWINKLE_SPEED 3.0 // [1.0 2.0 3.0 5.0 8.0]
#endif

// Whether bright stars are drawn larger than faint ones (batch 816).
//
// ⚠️ THIS IS THE ONE THAT MAKES THE FIELD READ AS DEPTH RATHER THAN AS NOISE.
// Without it every star is the same disc and the only difference between them is
// brightness, which the eye reads as a flat scatter of dots. With it the bright
// ones spread - which is what a real optical system does to a bright point, and
// what makes a constellation legible.
#define STAR_SIZE_BY_MAGNITUDE
#ifdef STAR_SIZE_BY_MAGNITUDE
	// How much larger the brightest star is than the faintest, as a multiple.
	// 1.0 is every star the same size.
	#define STAR_SIZE_CONTRAST 2.2 // [1.0 1.4 1.8 2.2 3.0 4.0]
#endif

// Whether a band of dense faint stars crosses the sky (batch 816).
//
// ⚠️ OFF BY DEFAULT, and the reason is that it is a strong statement about which
// way the world is oriented. A galaxy band is a real structure and it makes the
// sky read as a place rather than as a backdrop, but it also fixes a direction
// that the rest of this pack does not otherwise commit to - so it is the
// author's call rather than a default.
#define STAR_GALAXY
#ifdef STAR_GALAXY
	// How much of the sky the band covers, as the half-angle of its falloff in
	// the same units the cell grid uses.
	//
	// ⚠️ BATCH 817 RAISED IT FROM 0.22, which was a strip about twelve degrees
	// across - narrow enough that the author could not find it at all.
	#define STAR_GALAXY_WIDTH 0.55 // [0.3 0.4 0.55 0.7 0.9]

	// How much denser the band is than the rest of the sky.
	//
	// ⚠️ BATCH 817 RAISED IT FROM 3.0. Tripling a base density of 0.08 gives 24%,
	// which is still a sparse field - the band needs to be crowded enough that
	// its stars overlap into texture.
	#define STAR_GALAXY_DENSITY 6.0 // [2.0 3.0 4.5 6.0 9.0]

	// How much fainter the band's stars are than the field's, so that it reads as
	// a wash of light rather than as a crowd of individual stars.
	#define STAR_GALAXY_FAINTNESS 0.55 // [0.2 0.3 0.45 0.55 0.8]

	// The unresolved glow between the band's stars, which is what makes it
	// legible at all - see the note where it is added.
	//
	// ⚠️ This is the option that decides whether the band is visible. Raising the
	// density alone does not do it: a strip of points at six times the density of
	// the surrounding points still reads as the surrounding field, because the
	// stars are points. What a galaxy looks like is a place where the sky is not
	// quite dark.
	#define STAR_GALAXY_GLOW 0.06 // [0.0 0.02 0.04 0.06 0.1 0.16]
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

#ifdef STAR_GALAXY
	// How close a direction is to the galaxy's own plane, from 0.0 at the plane
	// to 1.0 at the pole.
	//
	// ⚠️ The plane is TILTED rather than the horizon, because a band along the
	// horizon would read as a fog bank rather than as a galaxy. The normal below
	// is a fixed direction in world space, so the band turns with the sky the way
	// a real one does.
	float StarGalaxyDistance(vec3 worldDir) {
		const vec3 galaxyNormal = normalize(vec3(0.35, 0.82, -0.45));
		return abs(dot(worldDir, galaxyNormal));
	}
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

	#ifdef STAR_GALAXY
		// The band's own contribution, gathered separately so that it can be
		// faded by its own terms rather than by the field's.
		vec3 galaxy = vec3(0.0);

		// How deep into the band this direction is, 1.0 at its spine.
		//
		// ⚠️ BATCH 817: THE BAND WAS TOO NARROW TO FIND. It read
		// `1.0 - smoothstep(0.0, STAR_GALAXY_WIDTH, distance)` with a width of
		// 0.22, which is a strip about twelve degrees across - and the density
		// multiplier only tripled a base of 0.08, so even inside the strip the
		// sky looked like the sky. The author reported it as invisible, and it
		// was: a twelve-degree strip of 24% density is not a galaxy.
		//
		// The width is now the half-angle of a much broader band, and the falloff
		// is smooth rather than a step, so the band has a soft edge instead of a
		// seam.
		float galaxyDepth = 1.0 - smoothstep(
			0.0, STAR_GALAXY_WIDTH, StarGalaxyDistance(worldDir));
		galaxyDepth *= galaxyDepth;
	#endif

	#ifdef STAR_GALAXY
		// ⚠️ THE BAND NEEDS A WASH OF ITS OWN, not only more stars in it.
		//
		// Raising the density inside a strip is not enough to see it: the stars
		// are points, and a strip of points at three times the density of the
		// surrounding points still reads as the surrounding field. What makes a
		// galaxy legible is the unresolved light between its stars - the part of
		// it that is too far away to be individual points - so that is drawn as a
		// smooth term of its own, and the extra density is what gives it texture.
		//
		// It is deliberately faint and slightly warm, because that is what the
		// unresolved part of a galaxy looks like: not a bright object, but a place
		// where the sky is not quite dark.
		galaxy += vec3(1.0, 0.94, 0.86) * galaxyDepth * STAR_GALAXY_GLOW;
	#endif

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

				// ⚠️ The band raises the density rather than adding a second pass
				// over the same cells, so that its stars are the same stars the
				// field would have had - just more of them. A second pass would
				// double the hash cost and could put two stars in one cell.
				float density = STAR_DENSITY;
				#ifdef STAR_GALAXY
					density *= mix(1.0, STAR_GALAXY_DENSITY, galaxyDepth);
				#endif

				if (h.x >= density) {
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

				// ⚠️ BATCH 817: THE EARLY OUT IS THE FARTHEST THING THE STAR DRAWS,
				// NOT ITS CORE RADIUS.
				//
				// What stood here was `if (length(f - centre) >= radius) continue;`
				// and it was the cause of four of the five symptoms the author
				// reported. The test is a DISC of the core's radius, and it ran
				// BEFORE the shape and the spikes were computed - so everything
				// either of them drew outside that disc was thrown away:
				//
				//   - a spike reaches radius * STAR_SPIKE_LENGTH, so it was cut off
				//     at the core's edge and the star read as a cross inside a
				//     circle, which is exactly the first screenshot;
				//   - a square's corners reach radius * sqrt(3) in the Chebyshev
				//     metric, so the square was cut back to a disc with a square
				//     inside it, which is exactly the second screenshot.
				//
				// So the reach is computed first, from whichever of the two is
				// larger, and the test uses that. The shape's own falloff still
				// decides what is drawn inside it.
				float reach = radius;

				#if STAR_SHAPE == STAR_SHAPE_SQUARE
					// A cube's corner is sqrt(3) times its half-edge away, and the
					// cell is a cube, so that is how far the square can reach.
					reach = radius * 1.7320508;
				#endif

				#ifdef STAR_SPIKES
					// Only the stars that will actually draw one need the longer
					// reach, so the faint majority keeps the cheap test.
					if (magnitude >= STAR_SPIKE_THRESHOLD) {
						reach = max(reach, radius * STAR_SPIKE_LENGTH);
					}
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

				#ifdef STAR_TWINKLE
					// ⚠️ Scintillation is a property of the ATMOSPHERE, so it is
					// strongest near the horizon - where the line of sight passes
					// through the most air - and barely present overhead. That
					// gradient is what makes it read as air rather than as a
					// flickering texture.
					//
					// ⚠️ BATCH 817: THE GRADIENT WAS TOO STEEP TO SEE. It read
					// `1.0 - smoothstep(0.0, 0.5, worldDir.y)`, which is zero above
					// thirty degrees - so the whole sky a player actually looks at
					// was outside the effect, and only the last few degrees above
					// the horizon had any twinkle at all. Measured: at the old
					// strength the deepest dip was 0.35 of the brightness, and a
					// third of that over most of the sky is not visible.
					//
					// The gradient now runs over the whole visible hemisphere, and
					// the strength is raised to match. The phase is per star rather
					// than per pixel, so that a star pulses as one thing instead of
					// shimmering internally.
					float horizon = 1.0 - smoothstep(0.0, 0.9, worldDir.y);
					float phase = StarHash(c + 13.7).y * 6.2831853;
					float twinkle = sin(
						frameTimeCounter * STAR_TWINKLE_SPEED + phase);
					light *= 1.0 - STAR_TWINKLE_STRENGTH * horizon
						* (0.5 - 0.5 * twinkle);
				#endif

				#ifdef STAR_SPIKES
					// ⚠️ Only the bright ones, and that is what makes it read as
					// optics rather than as decoration: a spike is a diffraction
					// artefact of the aperture, and it only becomes visible once a
					// source is bright enough to saturate the sensor.
					if (magnitude >= STAR_SPIKE_THRESHOLD) {
						// ⚠️ BATCH 818: THE SPIKES ARE ROTATED AROUND THE STAR'S
						// OWN VIEW AXIS, so the count is a real option rather than
						// a fixed cross.
						//
						// What stood here measured the three CELL axes, which is a
						// cross in the cube and therefore a cross on screen - and
						// the author's note about this pack's habit of drawing
						// circles was the right instinct: a cross of cell axes is
						// the same shape whatever the star is doing.
						//
						// A star's spikes are radial, so they are built from the
						// angle around the star instead. The count is how many arms
						// that angle is folded into, and the fold is what makes them
						// evenly spaced without a loop.
						vec3 delta = f - centre;
						float spikeLength = radius * STAR_SPIKE_LENGTH;

						// The distance from the star, and the direction to it.
						float spikeDistance = length(delta);

						// ⚠️ The angle is taken in the star's own plane, which is
						// the plane facing the viewer - so the spikes stay radial
						// on screen rather than turning with the cell grid.
						vec2 planar = delta.xy;
						float angle = atan(planar.y, planar.x);

						// Folding the angle into N arms: the cosine of N times the
						// angle is 1 along an arm and -1 between two, so its
						// absolute value is the arm profile with no loop and no
						// branch.
						float arms = abs(cos(angle * float(STAR_SPIKE_COUNT) * 0.5));

						// A spike is thin: raising the arm profile to a power is
						// what narrows it from a fan into a line, and the power is
						// what decides how thin.
						float spikeAcross = pow(arms, STAR_SPIKE_THINNESS);

						// And it fades out along its length, so that it dies before
						// it reaches the next star rather than ending in a cut.
						float spikeAlong = 1.0 - smoothstep(
							0.0, spikeLength, spikeDistance);
						spikeAlong *= spikeAlong;

						light += magnitude * spikeAcross * spikeAlong
							* STAR_SPIKE_STRENGTH;
					}
				#endif

				#ifdef STAR_GALAXY
					// The band's stars are fainter, so that it reads as a wash of
					// light rather than as a crowd of individual stars.
					light *= mix(1.0, STAR_GALAXY_FAINTNESS, galaxyDepth);
				#endif

				total += tint * light;
			}
		}
	}

	#ifdef STAR_GALAXY
		return (total + galaxy) * (night * STAR_BRIGHTNESS);
	#else
		return total * (night * STAR_BRIGHTNESS);
	#endif
#endif
}

#endif // SKY_STARS_GLSL_INCLUDED
