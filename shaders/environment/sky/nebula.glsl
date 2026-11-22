// Firmament: the nebula.
//
// Copyright (C) 2026 Remiiil1a. Part of Firmament, an edit of coderbot's
// Steadfast; see NOTICE.md for the licence this is distributed under.

// ⚠️ WHAT THIS IS AND WHY IT IS NOT A BAND. The galaxy band this replaced was a
// smooth gradient laid across the sky, and the author's criticism of it was
// exact: it looked like a gradient sitting on the skybox. A gradient has no
// structure, and structure is the whole of what makes a nebula read as gas.
//
// So this is built the way a nebula is built in every shader that does it well:
//
//   1. a coordinate on the sky sphere, so the nebula is a place rather than a
//      screen effect;
//   2. DOMAIN WARPING - the coordinate is displaced by two more noise fields
//      before the final sample, which is what turns smooth blobs into the
//      curling filaments that make it look like something is flowing;
//   3. LAYERED NOISE at several scales, so there is large soft structure and
//      fine detail on top of it rather than one scale of blob;
//   4. a COLOUR MAP rather than a single tint - the nebula's colour is a
//      function of its own density, so the dense core is one colour and the
//      thin edges are another, which is what gives it depth;
//   5. a MASK, so it occupies part of the sky rather than all of it.
//
// The noise itself is in /environment/sky/noise.glsl.
#ifndef SKY_NEBULA_GLSL_INCLUDED
#define SKY_NEBULA_GLSL_INCLUDED

#include "/environment/sky/noise.glsl"

// Draw a nebula at all.
#define NEBULA

#ifdef NEBULA
	// How much of the sky the nebula covers, as a threshold on its own mask.
	// Higher is a smaller nebula.
	#define NEBULA_COVERAGE 0.42 // [0.2 0.3 0.42 0.55 0.7]

	// How far the coordinate is displaced before the final sample. This is the
	// knob that decides whether the nebula is a cloud or a set of filaments.
	#define NEBULA_WARP 1.6 // [0.0 0.6 1.1 1.6 2.4 3.5]

	// How many octaves of noise. More is finer detail at a linear cost, and this
	// is the most expensive option here by a wide margin.
	#define NEBULA_OCTAVES 5 // [3 4 5 6]

	// The scale of the largest structure, in cells across the sky.
	#define NEBULA_SCALE 2.2 // [1.2 1.7 2.2 3.0 4.0]

	// How bright the nebula is, before the tonemapper.
	#define NEBULA_BRIGHTNESS 0.55 // [0.15 0.3 0.55 0.9 1.4]

	// How much of the nebula's light survives into the daylight. The nebula is a
	// night object, but unlike the stars it is allowed a trace of itself at dusk,
	// because a sky that is empty until the sun is fully down looks switched on.
	#define NEBULA_DAYLIGHT 0.0 // [0.0 0.05 0.12 0.25]

	// The three colours the nebula is mapped through, from its thin edge to its
	// dense core.
	//
	// ⚠️ THREE RATHER THAN TWO, and the middle one is the point. A two-colour
	// gradient reads as a tint; three gives the nebula a body, because the eye
	// reads the middle colour as the place where the gas is thickest and the two
	// ends as where it thins out. This is the same reason a photograph of one has
	// a bright rim, a coloured body and a dark interior.
	//
	// The defaults are a cold violet through magenta to a warm core, which is the
	// palette the author asked for by name.
	#define NEBULA_COLOUR_EDGE vec3(0.16, 0.10, 0.42)
	#define NEBULA_COLOUR_BODY vec3(0.52, 0.20, 0.62)
	#define NEBULA_COLOUR_CORE vec3(1.00, 0.62, 0.42)

	// How much the nebula's own density decides its colour, where 0.0 is a flat
	// tint and 1.0 is the full three-colour map.
	#define NEBULA_COLOUR_DEPTH 1.0 // [0.0 0.35 0.65 1.0]

	// Whether the nebula drifts. A nebula is gas and gas moves, but it moves over
	// geological time - so this is slow on purpose, and it is the difference
	// between a sky that is alive and one that is a photograph.
	#define NEBULA_DRIFT
	#ifdef NEBULA_DRIFT
		// How fast it moves. Deliberately far slower than anything else in the
		// pack: at 0.01 a feature crosses the sky in about ten minutes.
		#define NEBULA_DRIFT_SPEED 0.010 // [0.0 0.004 0.010 0.025 0.06]
	#endif
#endif

#ifdef NEBULA
	// The clock the drift runs on.
	//
	// ⚠️ Guarded with the SAME marker and the SAME condition as
	// /environment/clouds/cirrus.glsl, because both files want this uniform and
	// both can be reached from one program. A different marker, or the same marker
	// under a different condition, is what the duplicate check reports as a risk.
	#if !defined(EXTERNALLY_DEFINED_UNIFORMS) && !defined(FRAME_TIME_COUNTER_DECLARED)
		#define FRAME_TIME_COUNTER_DECLARED
		uniform float frameTimeCounter;
	#endif

	// The light the nebula adds in the given direction.
	//
	// Takes a unit world direction, the same one SkyColor() is given, so that the
	// nebula and the sky agree about where the sky is.
	vec3 SkyNebula(vec3 worldDir) {
		// ⚠️ The nebula is a night object, but it is allowed a trace of itself at
		// dusk - see NEBULA_DAYLIGHT. It is also covered by rain, the same way the
		// stars are.
		float night = smoothstep(0.15, -0.05, worldSunVector.y);
		night = mix(NEBULA_DAYLIGHT, 1.0, night);
		night *= 1.0 - rainStrength;

		// And nothing below the horizon: that part of the sky quad is the plane
		// the game draws under the world, not sky.
		night *= smoothstep(-0.02, 0.12, worldDir.y);

		if (night <= 0.0) {
			return vec3(0.0);
		}

		// ⚠️ THE COORDINATE IS THE DIRECTION ITSELF, projected onto a plane, rather
		// than the direction's angles. Angles would put a seam where the azimuth
		// wraps, and a nebula that crosses that seam would tear. A projection has
		// no seam, and the distortion it introduces at the edges is invisible
		// because the nebula is masked away from them anyway.
		vec2 p = worldDir.xz / max(worldDir.y + 0.6, 0.15);
		p *= NEBULA_SCALE;

		#ifdef NEBULA_DRIFT
			// A slow drift, in two directions so that it does not simply slide.
			p += vec2(
				frameTimeCounter * NEBULA_DRIFT_SPEED,
				frameTimeCounter * NEBULA_DRIFT_SPEED * 0.6);
		#endif

		// ⚠️ THE MASK IS SAMPLED AT A COARSER SCALE THAN THE BODY, and that is
		// deliberate: the nebula's outline should be a large soft shape, while its
		// interior carries the fine detail. Sampling both at the same scale gives
		// a nebula whose edge is as noisy as its middle, which reads as fog rather
		// than as gas.
		float mask = WarpedFbm(p * 0.45, NEBULA_OCTAVES - 1, NEBULA_WARP);
		mask = smoothstep(NEBULA_COVERAGE, NEBULA_COVERAGE + 0.35, mask);

		if (mask <= 0.0) {
			return vec3(0.0);
		}

		// The body: the warped fractal noise, which is where the filaments are.
		float density = WarpedFbm(p, NEBULA_OCTAVES, NEBULA_WARP);

		// ⚠️ A SECOND, FINER LAYER, multiplied in rather than added. Adding two
		// noises gives a field that is the sum of two clouds; multiplying gives one
		// cloud with structure inside it, because the fine layer can only darken
		// where the coarse one is already bright. That is what makes the filaments
		// read as being inside the gas rather than in front of it.
		float detail = WarpedFbm(p * 3.7, NEBULA_OCTAVES - 2, NEBULA_WARP * 0.6);
		density *= mix(0.45, 1.0, detail);

		// The coverage, so that the nebula fades out at its own edge rather than
		// ending on a line.
		density *= mask;

		// ⚠️ THE COLOUR IS A FUNCTION OF THE DENSITY, which is the whole of why
		// this reads as a volume rather than as a tinted shape. The thin edge is
		// one colour, the body another and the dense core a third - so the eye can
		// see into it.
		float depth = clamp(density * 1.6, 0.0, 1.0);
		vec3 colour = mix(NEBULA_COLOUR_EDGE, NEBULA_COLOUR_BODY,
			smoothstep(0.0, 0.6, depth));
		colour = mix(colour, NEBULA_COLOUR_CORE,
			smoothstep(0.55, 1.0, depth));
		colour = mix(vec3(1.0), colour, NEBULA_COLOUR_DEPTH);

		// ⚠️ The falloff is squared, so that the nebula's own edge is soft. A
		// linear falloff leaves a visible rim where the mask reaches zero.
		float falloff = density * density;

		return colour * (falloff * night * NEBULA_BRIGHTNESS);
	}
#endif

#endif // SKY_NEBULA_GLSL_INCLUDED
