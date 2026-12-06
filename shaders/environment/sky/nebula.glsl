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
//
// ⚠️ THIS IS NOT GATED ON EXTERNALLY_DEFINED_UNIFORMS, and batch 834 tried to
// gate it and was wrong. The option guards the whole of this file's second half -
// the constants, the noise, and the DEFINITION of SkyNebula - so turning it off
// removes the function while leaving its four callers, and the next log said
// `undefined variable "SkyNebula"` instead of the `worldTime` it had said before.
// The Voxy case is handled inside SkyNebula itself, where the function is
// defined; see the note there.
// Fantasy has a nebula; the other two do not. See environment/style_profile.glsl.
#if STYLE_PROFILE == 0
	#define NEBULA
#endif

#ifdef NEBULA
	// How much of the sky the nebula covers, as a threshold on its own mask.
	// Higher is a smaller nebula.
	#define NEBULA_COVERAGE 0.55 // [0.05 0.1 0.15 0.2 0.3 0.42 0.5 0.55 0.62 0.7 0.8 0.9]

	// How far the coordinate is displaced before the final sample. This is the
	// knob that decides whether the nebula is a cloud or a set of filaments.
	#define NEBULA_WARP 2.4 // [0.0 0.3 0.6 0.9 1.1 1.4 1.6 2.0 2.4 2.9 3.5 4.5 6.0 8.0]

	// How many octaves of noise. More is finer detail at a linear cost, and this
	// is the most expensive option here by a wide margin.
	#define NEBULA_OCTAVES 5 // [3 4 5 6]

	// The scale of the largest structure, in cells across the sky.
	#define NEBULA_SCALE 1.7 // [0.5 0.8 1.2 1.7 2.2 3.0 4.0 5.5 7.5 10.0]

	// How bright the nebula is, before the tonemapper.
	#define NEBULA_BRIGHTNESS 0.12 // [0.02 0.05 0.08 0.12 0.18 0.25 0.35 0.5 0.7 1.0 1.4 2.0 3.0]

	// How much of the nebula's light survives into the daylight. The nebula is a
	// night object, but unlike the stars it is allowed a trace of itself at dusk,
	// because a sky that is empty until the sun is fully down looks switched on.
	#define NEBULA_DAYLIGHT 0.0 // [0.0 0.05 0.12 0.25]

	// The three colours the nebula is mapped through, from its thin edge to its
	// dense core, each as three 0-255 channels (batch 820).
	//
	// ⚠️ WHY NINE SLIDERS RATHER THAN THREE COLOUR PICKERS. Iris has no colour
	// picker, so a colour is three numbers - and the pack already does this for
	// the custom water absorption, so a player who has used that page already
	// knows how to read this one.
	//
	// ⚠️ THE DEFAULTS ARE A NIGHT PALETTE, and the author asked for it in those
	// terms: the outer edge violet is right, but the middle should be DARK with
	// some deep blue in it rather than the bright magenta it was. A nebula that is
	// bright all the way through reads as a cloud lit from inside; a night sky
	// wants the middle to be the part that is nearly black, with the colour only
	// at its rim and in its core.
	//
	// The three parts, in the order the map uses them:
	//   edge  the thin outer falloff - the part that fades into the sky
	//   body  the middle - where the gas is thickest, and the part that decides
	//         whether the nebula reads as a night object or as a bright cloud
	//   core  the dense centre - the only part allowed to be warm
	#define NEBULA_EDGE_R 30 // [0 8 16 24 32 40 48 56 64 72 80 88 96 104 112 120 128 136 144 152 160 168 176 184 192 200 208 216 224 232 240 248 255]
	#define NEBULA_EDGE_G 144 // [0 8 16 24 32 40 48 56 64 72 80 88 96 104 112 120 128 136 144 152 160 168 176 184 192 200 208 216 224 232 240 248 255]
	#define NEBULA_EDGE_B 255 // [0 8 16 24 32 40 48 56 64 72 80 88 96 104 112 120 128 136 144 152 160 168 176 184 192 200 208 216 224 232 240 248 255]

	#define NEBULA_BODY_R 30 // [0 8 16 24 32 40 48 56 64 72 80 88 96 104 112 120 128 136 144 152 160 168 176 184 192 200 208 216 224 232 240 248 255]
	#define NEBULA_BODY_G 144 // [0 8 16 24 32 40 48 56 64 72 80 88 96 104 112 120 128 136 144 152 160 168 176 184 192 200 208 216 224 232 240 248 255]
	#define NEBULA_BODY_B 255 // [0 8 16 24 32 40 48 56 64 72 80 88 96 104 112 120 128 136 144 152 160 168 176 184 192 200 208 216 224 232 240 248 255]

	#define NEBULA_CORE_R 30 // [0 8 16 24 32 40 48 56 64 72 80 88 96 104 112 120 128 136 144 152 160 168 176 184 192 200 208 216 224 232 240 248 255]
	#define NEBULA_CORE_G 144 // [0 8 16 24 32 40 48 56 64 72 80 88 96 104 112 120 128 136 144 152 160 168 176 184 192 200 208 216 224 232 240 248 255]
	#define NEBULA_CORE_B 255 // [0 8 16 24 32 40 48 56 64 72 80 88 96 104 112 120 128 136 144 152 160 168 176 184 192 200 208 216 224 232 240 248 255]

	// ⚠️ The sliders are 0-255 because that is what a player reads a colour as,
	// and the shader works in linear light - so the conversion happens here rather
	// than asking the player to think in fractions.
	//
	// ⚠️ The decode is written out rather than taken from /lib/srgb.glsl, and that
	// is not laziness: that file has no include guard, so including it from here
	// would declare its constant twice in any program that also includes it for
	// the stained-glass tint - which is a redefinition error at the driver. The
	// exponent is the same 2.2 that file uses, so a colour typed here and a colour
	// sampled from a texture still mean the same thing.
	vec3 NebulaDecode(vec3 channels) {
		return pow(channels / 255.0, vec3(2.2));
	}

	vec3 NebulaEdgeColour() {
		return NebulaDecode(vec3(NEBULA_EDGE_R, NEBULA_EDGE_G, NEBULA_EDGE_B));
	}

	vec3 NebulaBodyColour() {
		return NebulaDecode(vec3(NEBULA_BODY_R, NEBULA_BODY_G, NEBULA_BODY_B));
	}

	vec3 NebulaCoreColour() {
		return NebulaDecode(vec3(NEBULA_CORE_R, NEBULA_CORE_G, NEBULA_CORE_B));
	}

	// How much the nebula's own density decides its colour, where 0.0 is a flat
	// tint and 1.0 is the full three-colour map.
	#define NEBULA_COLOUR_DEPTH 1.0 // [0.0 0.35 0.65 1.0]

	// Whether the nebula drifts. A nebula is gas and gas moves, but it moves over
	// geological time - so this is slow on purpose, and it is the difference
	// between a sky that is alive and one that is a photograph.
	#define NEBULA_DRIFT
	#ifdef NEBULA_DRIFT
		// How fast it moves, in game ticks rather than in seconds (batch 821).
		//
		// ⚠️ THE CLOCK IS THE WORLD'S, NOT THE FRAME'S, and that is the whole of
		// the fix for the author's report that the nebula always starts in the
		// south-east however the options are set. It used to run on
		// `frameTimeCounter`, which is the time since the game was launched - so
		// the nebula's position depended on how long the session had been running
		// rather than on anything in the world, and a reload put it back where it
		// started. `worldTime` is the tick within the day and `worldDay` the day
		// count, so the drift now advances with the world and survives a reload.
		//
		// ⚠️ BATCH 822 RESCALED THIS, and the first attempt was out by a factor of
		// twenty. There are 20 ticks to a second, so a speed in ticks is twenty
		// times smaller than the same speed in seconds - and batch 821 kept the
		// number and changed the unit, which made the nebula twenty times faster
		// than it had been. The author caught it: even the lowest value in that
		// range was still twice the old speed.
		//
		// The old default was 0.010 per SECOND, which is one crossing per 100 s.
		// The equivalent here is 0.0005 per tick, and the range is built around
		// it: the default is that value, and the ends are a crossing every eight
		// minutes and one every twenty-five seconds.
		//
		// Measured in _team_bfog/drift_units_822.py.
		#define NEBULA_DRIFT_SPEED 0.0005 // [0.0001 0.0002 0.00035 0.0005 0.0007 0.001 0.0015 0.002 0.003 0.005]
	#endif
#endif

// ⚠️ UNCONDITIONAL, AND THAT IS THE FIX: five programs call SkyNebula, and a
// guard here removes the NAME while they stay. The option is tested inside the
// body below instead - see the note there. This is the file's own rule, which it
// states at :207 and then broke one level up.
#if 1
	// The clock the drift runs on.
	//
	// ⚠️ `worldTime` and `worldDay` rather than `frameTimeCounter`, and the
	// difference is the whole of batch 821's first fix. See the note on
	// NEBULA_DRIFT_SPEED.
	//
	// ⚠️ `worldDay` IS NOT DECLARED HERE. /environment/sky/bodies.glsl already
	// declares it - it is what picks the moon's phase - and sky.glsl includes that
	// file before this one, so a second declaration is a redefinition error at the
	// driver. Only `worldTime` is new, and it is guarded the way the rest of the
	// pack guards a uniform more than one included file might want.
	#if !defined(EXTERNALLY_DEFINED_UNIFORMS) && !defined(WORLD_TIME_DECLARED)
		#define WORLD_TIME_DECLARED
		uniform int worldTime;
	#endif

	// The light the nebula adds in the given direction.
	//
	// Takes a unit world direction, the same one SkyColor() is given, so that the
	// nebula and the sky agree about where the sky is.
	vec3 SkyNebula(vec3 worldDir) {
		// ⚠️ NOTHING IN A PROGRAM WHOSE UNIFORMS COME FROM OUTSIDE THE PACK
		// (batch 835). That is Voxy's translucent terrain, which reaches this
		// file through /environment/sky.glsl and is handed a fixed set of
		// uniforms by the mod that calls it - `worldTime` is not in that set, so
		// the declaration above is skipped there and the drift below would read
		// an undeclared name. That is the author's log:
		//
		//   0(10045) : error C1503: undefined variable "worldTime"
		//
		// and Voxy then falls back to its unpatched pipeline, which is the water
		// it draws itself.
		//
		// ⚠️ THE WHOLE BODY IS SPLIT, NOT EARLY-RETURNED, and that is the mistake
		// this batch was written to correct. A `return` at the top of the function
		// is a RUNTIME early out: the code below it is still in the translation
		// unit, so `worldTime` is still an undeclared name and the driver still
		// refuses the program. Only the preprocessor removes a name.
		//
		// ⚠️ And it is split HERE rather than around `#define NEBULA`, which is
		// batch 834's mistake: that option guards the whole of this file's second
		// half, including the DEFINITION of this function, so turning it off left
		// the four callers - two in /environment/lighting/translucent.glsl, one in
		// /program/post/copy_and_fog.fsh, one in /program/world/sky.fsh - calling
		// a name that no longer existed, and the next log said
		// `undefined variable "SkyNebula"` instead.
		//
		// An option that guards a function has to be tested where the function is
		// DEFINED, and it has to remove the body rather than skip it.
		#if !defined(NEBULA)
			// The nebula is switched off.
			//
			// ⚠️ `EXTERNALLY_DEFINED_UNIFORMS` USED TO BE IN THIS TEST AND IS GONE (batch 938).
			// It made the Voxy build return zero, and the reason was true when it was written: the
			// LOD patch was handed no uniforms, so everything here was undefined. b936-b937 gave
			// the patch the names it needs (worldSunVector, rainStrength, frameTimeCounter, worldDay
			// are all in voxy.json), and the author's report is what the stub looks like from
			// outside - Voxy water reflected an empty night sky while the near water had a nebula.
			// If a uniform is still missing, `_voxy_typecheck.py` fails at that name rather than
			// this file quietly painting nothing.
			return vec3(0.0);
		#else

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
			// ⚠️ THE CLOCK IS THE WORLD'S (batch 821). It used to be
			// `frameTimeCounter`, which is the time since the game was launched -
			// so the nebula's position depended on how long the session had been
			// running rather than on anything in the world, and a reload put it
			// back where it started. That is why it always began in the same
			// place however the options were set.
			//
			// `worldDay` is folded in so that the drift does not repeat every
			// in-game day: without it the nebula would return to exactly the same
			// shape at dawn, which is visible on a long session.
			//
			// The two directions differ so that it does not simply slide.
			//
			// ⚠️ AND THE TICK OF THE DAY IS NOT ALWAYS OURS TO READ (b942, undoing the half of
			// b938 that broke Voxy). b938 took the `EXTERNALLY_DEFINED_UNIFORMS` stub out of the
			// test above so that a Voxy build gets a real nebula instead of zero - correct - but
			// that also put this line back into Voxy's translation unit, and the patch is handed
			// the names in voxy.json, which lists `worldDay` and NOT `worldTime`. The author's log
			// is the name being refused, twice, once per Voxy program:
			//
			//   0(10558) : error C1503: undefined variable "worldTime"
			//
			// and Voxy then fell back to its own pipeline. The DAY is enough on its own: the drift
			// is a slow wander, so losing the intra-day part costs a nebula that moves between one
			// in-game day and the next rather than smoothly within a night - which is what the
			// clouds already accept on the same path (environment/clouds/cloud_density.glsl).
			#if defined(EXTERNALLY_DEFINED_UNIFORMS)
				float nebulaClock = float(worldDay) * 24000.0;
			#else
				float nebulaClock = float(worldTime) + float(worldDay) * 24000.0;
			#endif
			p += vec2(
				nebulaClock * NEBULA_DRIFT_SPEED,
				nebulaClock * NEBULA_DRIFT_SPEED * 0.6);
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
		//
		// ⚠️ BATCH 820: THE THREE COLOURS ARE SLIDERS NOW, and the defaults are a
		// night palette rather than the bright one this shipped with. The author's
		// reading of the first version was exact - the outer violet was right, but
		// the middle was too bright to sit in a night sky. A nebula that is bright
		// all the way through reads as a cloud lit from inside; a night sky wants
		// the middle to be the part that is nearly black, with the colour only at
		// its rim and in its core.
		float depth = clamp(density * 1.6, 0.0, 1.0);
		vec3 colour = mix(NebulaEdgeColour(), NebulaBodyColour(),
			smoothstep(0.0, 0.6, depth));
		colour = mix(colour, NebulaCoreColour(),
			smoothstep(0.55, 1.0, depth));
		colour = mix(vec3(1.0), colour, NEBULA_COLOUR_DEPTH);

		// ⚠️ The falloff is squared, so that the nebula's own edge is soft. A
		// linear falloff leaves a visible rim where the mask reaches zero.
		float falloff = density * density;

		return colour * (falloff * night * NEBULA_BRIGHTNESS);

		#endif // EXTERNALLY_DEFINED_UNIFORMS
	}
#endif

#endif // SKY_NEBULA_GLSL_INCLUDED
