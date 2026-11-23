// Firmament: the End's light flash, as the shadow programs need it.
//
// Copyright (C) 2026 Remiiil1a. Part of Firmament, an edit of coderbot's
// Steadfast; see NOTICE.md for the licence this is distributed under.

// ⚠️ WHY THIS IS A FILE OF ITS OWN rather than part of /environment/sky/end.glsl,
// where the rest of the flash lives. The shadow direction is needed by the vertex
// stage that builds the shadow map, and that stage has no reason to include the
// whole End sky - the body, the lens, the nebula and the starfield - to get one
// mix of two directions. This is the part of the feature the shadow programs
// share, and nothing else.
//
// ⚠️ AND WHY THE PACK DRIVES THE SHADOWS ITSELF. Iris has an `endFlashShadows`
// directive that looks like it does this, and it cannot be used: with it on, the
// loader builds the shadow matrix from the flash's yaw and pitch UNCONDITIONALLY,
// on the dimension alone, with no test on the intensity
// (ShadowMatrices.java:44, CelestialUniforms.java:131). So every shadow in the
// End would be cast from the flash whether one was happening or not, from the
// NEXT flash's position, which the game decides about six seconds before it
// starts. That is the author's four reports exactly: shadows that swing when
// nothing is happening, that swing six seconds early, that stay where the last
// flash left them, and that switch instantly because there is no ramp.
//
// ⚠️ The schedule is the author's, in their own words:
//   (1) the flash is detected, the shadow stays on the body
//   (2) six seconds later the flash begins, and the shadow crosses to it
//   (3) two seconds after that it crosses back
//
// Step (1) is what the loader cannot do and this can: the intensity is zero until
// the flash actually starts, so a weight driven by it does not move during the
// six-second warning. Steps (2) and (3) are the two ramps, and they are
// asymmetric on purpose - a flash arrives as an event and leaves as a fade.
#ifndef END_FLASH_SHADOW_GLSL_INCLUDED
#define END_FLASH_SHADOW_GLSL_INCLUDED

#if !defined(MC_VERSION) || MC_VERSION >= 12109
	#define END_FLASH_SHADOW

	#if !defined(EXTERNALLY_DEFINED_UNIFORMS) && !defined(END_FLASH_DECLARED)
		#define END_FLASH_DECLARED
		uniform float endFlashIntensity;
		uniform vec3 endFlashPosition;
	#endif

	// How far the shadow has crossed from the End's body to the flash, 0.0 to 1.0.
	//
	// ⚠️ The curve is a smoothstep of the intensity rather than the intensity
	// itself, and that is what turns the game's own linear ramp into one that
	// starts and ends at rest. Without it the crossing has a visible corner at
	// both ends - which is the "instant switch" the author reported, moved from
	// the switch to its corners.
	float EndFlashShadowWeight() {
		return smoothstep(0.0, 1.0, clamp(endFlashIntensity, 0.0, 1.0));
	}

	// The direction the End's shadows are cast from.
	//
	// ⚠️ At weight 0.0 this is the body's own direction, at 1.0 the flash's, and
	// in between the mix of the two - which is what a light moving across the sky
	// does. The result is normalised because a linear mix of two unit vectors is
	// shorter than either of them, and a direction that is not of unit length is
	// not a direction.
	vec3 EndFlashShadowDirection(vec3 bodyDirection) {
		float weight = EndFlashShadowWeight();

		if (weight <= 0.0) {
			return bodyDirection;
		}

		return normalize(mix(bodyDirection, normalize(endFlashPosition), weight));
	}
#endif

#endif // END_FLASH_SHADOW_GLSL_INCLUDED
