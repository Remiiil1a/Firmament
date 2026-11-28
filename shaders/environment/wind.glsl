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

// Straightforward & fast but visually appealing displacement implementation.
// Utilizes custom uniforms defined in shaders.properties.
//
// worldPos is genuinely world space, not camera-relative: the one caller adds
// cameraPosition to its camera-relative position before calling this (lit.vsh,
// in WaveFoliage). That is load-bearing - the phases below are taken from the
// position, so a camera-relative argument would drag the patches along with the
// camera instead of leaving them fixed in the world.
uniform float windStrengthHalf;
uniform vec4 windTheta;

vec3 WindDisplacement(vec3 worldPos) {
	// Wind magnitude is given by a sine wave with a positional phase shift.
	// In other words, it cycles between 0 and twice windStrengthHalf - which is
	// what the name says, the uniform being half the peak - and varies with the
	// block position, but in a continuous manner such that wind appears to move
	// in patches.
	//
	// The phase it varies with is worldPos.y + worldPos.z, so it does not vary
	// with x at all: two blocks at the same height and the same z move together
	// however far apart they are along x.
	float magnitude = sin(windTheta.w + worldPos.y + worldPos.z)
		* windStrengthHalf + windStrengthHalf;

	// Wind direction is given by a sine wave for each axis. Similarly, we shift
	// the phase based on position. In the vertical direction (y), we halve the
	// phase shift, as wind is horizontal, and making columns of leaves appear
	// to move as a more continuous unit makes the wind more convincing.
	//
	// The phase is the same (worldPos.x + worldPos.z) for all three axes; the
	// vec2 below is (scale for x and z, scale for y), and it is read as
	// windPhaseShift.xyx.
	vec2 windPhaseShift = (worldPos.x + worldPos.z) * vec2(1.5, 0.75);

	// Finally, compute the displacement vector as magnitude times direction.
	// The direction is given by 3 sine waves with a position-dependent phase
	// shift.
	//
	// To similarly make wind appear horizontal, the vertical magnitude is
	// halved.
	vec3 direction = sin(windTheta.xyz + windPhaseShift.xyx);
	return vec3(magnitude, magnitude * 0.5, magnitude) * direction;
}


// ---------------------------------------------------------------------------
// The rain drops lean into this wind (batch 904)
// ---------------------------------------------------------------------------
//
// ⚠️ THE DROPS DO NOT HAVE A WIND OF THEIR OWN. The mist drifts on a literal direction,
// `vec3(1.0, 0.0, 0.6)`, in two places in volumetric_fog.glsl (the ground mist and the medium
// it sits in) - there is no wind vector in this pack to ask for, because `windTheta.xyz` are
// three independent phases rather than direction cosines. So the drops use the same literal,
// and that is the whole point of the option: what a viewer sees falling should move the way the
// mist they can see moves.
//
// ⚠️ THE ANGLE IS NOMINAL, AND THE CONSTANT BEHIND IT IS THE HONEST PART. A shear of
// `tan(angle) * H` is a real angle only if H is the column's own height, and the weather quads
// are the game's: nothing in this program knows how tall they are. H is therefore a constant
// calibrated by eye against a vertical reference (a fence post is the obvious one), and the
// slider reads as "how far towards 45 degrees" rather than as a protractor. Raising H leans
// further at the same slider value.
//
// The jitter is multiplicative rather than angular for the same reason: `tan` is nearly linear
// over the range the slider covers, so scaling the lean by +-10% is the same as adding +-0.1 of
// the angle, and it costs one multiply.
#define RAIN_DROP_DEFLECTION 0.5 // [0.0 0.1 0.2 0.3 0.4 0.5 0.6 0.7 0.8 0.9 1.0]

// Each drop leans a little differently from the rest, by 0.1 of the deflection angle either way.
//
// ⚠️ THE VARIATION IS HASHED FROM THE DROP'S OWN FOOTPRINT, not from a per-frame random: a drop
// that changes its angle every frame reads as flicker, and this pass goes through TAA.
//#define RAIN_DROP_DEFLECTION_JITTER

// How tall the column is taken to be, in blocks, for the shear above. See its note.
const float RAIN_DROP_LEAN_HEIGHT = 4.0;

// The mist's drift direction, as a flat unit vector. The two places in volumetric_fog.glsl that
// carry the literal are the ground mist and the medium; this is the same one.
const vec2 RAIN_DROP_WIND = vec2(0.85749293, 0.51449576); // normalize(vec2(1.0, 0.6))

// The rain-only weight, so that a blizzard's quads stay vertical.
//
// NOTE: a THIRD reader of the uniform, guarded by the same marker the other two use - the pack
// declares a uniform once per program, and `RAIN_ONLY_DECLARED` is how three files agree on
// which one does it.
#if defined(EXTERNALLY_DEFINED_UNIFORMS)
	#define RAIN_DROP_RAIN_ONLY 0.0
#else
	#if !defined(RAIN_ONLY_DECLARED)
		#define RAIN_ONLY_DECLARED
		uniform float rainOnlyStrength;
	#endif
	#define RAIN_DROP_RAIN_ONLY rainOnlyStrength
#endif

// How far the head of a drop is pushed along the wind. `cameraRelativePos` is the quad's corner
// in camera-relative world space (the footprint used by the jitter hash) and `spriteV` is the
// sprite's own vertical coordinate, so the foot of the column does not move and the head leans.
vec3 RainDropLean(vec3 cameraRelativePos, float spriteV) {
	float deflection = clamp(RAIN_DROP_DEFLECTION, 0.0, 1.0)
		* clamp(RAIN_DROP_RAIN_ONLY, 0.0, 1.0);

	if (deflection <= 0.0) {
		return vec3(0.0);
	}

	float lean = tan(radians(45.0) * deflection) * RAIN_DROP_LEAN_HEIGHT;

	#ifdef RAIN_DROP_DEFLECTION_JITTER
		float h = fract(sin(dot(floor(cameraRelativePos.xz), vec2(12.9898, 78.233)))
			* 43758.5453);

		lean *= 1.0 + (h - 0.5) * 0.2;
	#endif

	return vec3(RAIN_DROP_WIND.x, 0.0, RAIN_DROP_WIND.y) * (lean * spriteV);
}
