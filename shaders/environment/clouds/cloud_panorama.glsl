// The cloud reflection panorama (batch 909; filtering and a horizon-weighted layout in 910).
//
// ⚠️ WHY THIS EXISTS AT ALL. The pack has reflections on water, ice and glass, and every one of
// them is a sky term plus a trace into colortex4 (environment/lighting/translucent.glsl:888-892 and
// :1420-1425). The sky term is SkyColor, which is atmosphere and has no clouds in it; and the trace
// cannot supply them either, because the cloud layer is composited in the deferred pass
// (program/post/copy_and_fog.fsh:503) AFTER that pass has written the copy of the frame the trace
// reads. So a mirror in this pack showed a cloudless sky, by construction rather than by accident.
//
// ⚠️ WHY A PANORAMA AND NOT A MARCH. VolumetricClouds is behind CLOUD_MARCH_AVAILABLE
// (environment/clouds/volumetric.glsl:124), which only the deferred program defines - the
// translucent pass that owns the reflection cannot reach the march without compiling it into every
// surface program and running it per reflective pixel. This is the shape Bliss uses instead
// (dimensions/deferred.fsh:329-364): the pass that already owns the march rasterises the sky into a
// small direction map, and a reflection is one lookup by direction
// (lib/specular.glsl:403, lib/sky_gradient.glsl:132).
//
// ⚠️ THE MAPPING IS THE CONTRACT. The writer (copy_and_fog.fsh) turns a texel into a world
// direction through CloudPanoramaDirection, and the reader (translucent.glsl) turns a world
// direction back into a texel through CloudPanoramaUV. The two have to be the same function
// written twice, which is exactly the kind of pair that drifts, so both live here and nothing else
// may spell the arithmetic out. _chain\_checks\_cloudpanorama.py drives them against each other.
//
// ⚠️ THE VERTICAL LAYOUT IS NOT LINEAR IN ANGLE (batch 910), AND THAT IS DELIBERATE. With v linear
// in elevation every texel covers the same slice of sky, which spends the same resolution on the
// zenith as on the horizon - and the horizon is where a reflection spends its texels: a water
// surface seen from above reflects mostly near-horizontal directions, compressed into a few degrees
// by perspective, while the zenith appears only directly under the player. So v is warped by
// |sin(elevation)| ^ CLOUD_PANORAMA_WARP, which packs the map into the horizon band and spends
// little on what is overhead. The author asked for exactly this after seeing the first version.
#ifndef CLOUD_PANORAMA_INCLUDED
#define CLOUD_PANORAMA_INCLUDED

// Whether the reflection includes the cloud layer, one switch per surface class (batch 909).
//
// ⚠️ THESE LIVE HERE, NOT IN translucent.glsl, AND THAT IS A BUG FIX (batch 911). b909 declared
// them in environment/lighting/translucent.glsl, which is the reader for water, ice and glass -
// but the LAB-PBR reader is environment/lighting/environment_reflection.glsl, included by
// composite1, and composite1 does not include translucent.glsl at all. So in that program the
// three names were undefined, the `#if defined(...)` around the mix was false, and the whole block
// compiled away: the pack was green and the switch did nothing. Both readers include this file, so
// this is the one place the names reach both of them.
//
// ⚠️ AND EACH GETS A PLAIN `#ifdef` (batch 910). Iris registers a bare boolean through an `#ifdef`
// of its own name; a compound `#if defined(A) || defined(B)` is not a reference its scanner reads,
// which is why the menu showed none of them at first. The blocks below are deliberately empty.
//
// ⚠️ WHY THREE AND NOT ONE. The two reference packs have one switch each, because in both of them
// ice and glass are the same material and the same program: Bliss puts block.301 (glass) and
// block.319 (ice) in one MATERIALS value (`block.properties:655,708`, `all_translucent.vsh:203`),
// and Sundial has a single translucent gbuffer (`programs/gbuffers/Water.frag`). This pack tells
// them apart already - ICE is 5 and GLASS is 6 in /environment/materialIDs.glsl - and the author
// asked for a switch per surface, so here they are.
//
// The third one is not a surface but a path: the screen-space trace's miss, where the reflected ray
// leaves the frame or finds nothing and falls back to the sky. Water is the surface that lives
// there, which is why it is the class the third switch governs.
//
// All three are on by default: the feature was asked for, and a switch that starts off is a switch
// that has to be found before the pack can be judged.
//
// ⚠️ The cloud comes from a low-resolution direction map, not from a march along each reflected
// ray - see /environment/clouds/cloud_panorama.glsl. It is a soft, slowly varying thing, so a
// 256x256 map of it is enough, and it is one fetch per reflective fragment instead of sixteen
// steps.

#define ICE_CLOUD_REFLECTION
#define GLASS_CLOUD_REFLECTION
#define SSR_CLOUD_REFLECTION

#ifdef ICE_CLOUD_REFLECTION
#endif
#ifdef GLASS_CLOUD_REFLECTION
#endif
#ifdef SSR_CLOUD_REFLECTION
#endif

// The tile, in texels of colortex9, and its size. The origin is the bottom-left corner, the same
// way gl_FragCoord counts, because the writer compares against gl_FragCoord and the reader only
// ever uses texelFetch - so the two agree without either having to flip anything.
// ⚠️ WIDER THAN IT IS TALL (batch 910). The azimuth axis is where the texels are short: 360 degrees
// across a full frame is 1.4 degrees a column at 256, and a reflection spends its long dimension
// along the horizon, so the width is the one worth doubling. The elevation axis is already the one
// the warp concentrates.
#define CLOUD_PANORAMA_WIDTH 512
#define CLOUD_PANORAMA_HEIGHT 256
#define CLOUD_PANORAMA_ORIGIN ivec2(0, 0)

// How hard the vertical layout leans towards the horizon. 1.0 would be linear in sin(elevation)
// (already horizon-heavy compared to linear in angle), and smaller numbers lean harder. 0.75 keeps
// the top tenth of the sky in the top few per cent of the map.
#define CLOUD_PANORAMA_WARP 0.75

// The widest the reader's blur may get, in texels per pixel. A reflection magnified past this is
// asking for a gradient rather than for structure, and the taps stop growing so that a grazing
// surface does not turn into a dozen fetches spread across the whole map.
#define CLOUD_PANORAMA_MAX_SPREAD 16.0

// ⚠️ THE FLOOR, AND WHY THERE HAS TO BE ONE (batch 912). The map is world-anchored and equirectangular,
// so its u axis wraps at one fixed meridian - due west, because u is atan(z, x) - and the cloud march
// that fills it dithers on gl_FragCoord, so the columns either side of that meridian have unrelated
// dither phases. Their content therefore differs by more than neighbouring directions should, and
// with a blur that shrinks to nothing when the map is read one texel to one pixel, that difference
// is a line. The author found it at the compass point the arithmetic predicts. Two texels of floor
// is what turns a one-texel discontinuity into a three-texel gradient, which is what a map this
// coarse can hide; the honest cure - making the march's dither a function of the direction rather
// than of the pixel - is not available from outside the march.
#define CLOUD_PANORAMA_MIN_SPREAD 2.0

// texel -> world direction: the inverse of CloudPanoramaUV below, and the file's reason for being
// one function over two copies.
vec3 CloudPanoramaDirection(vec2 uv) {
	float azimuth = (uv.x - 0.5) * 6.28318530718;
	float warped = clamp((uv.y - 0.5) * 2.0, -1.0, 1.0);
	float sine = sign(warped) * pow(abs(warped), 1.0 / CLOUD_PANORAMA_WARP);
	float elevation = asin(clamp(sine, -1.0, 1.0));
	float radius = cos(elevation);

	return vec3(radius * cos(azimuth), sin(elevation), radius * sin(azimuth));
}

// world direction -> texel coordinate in [0, 1]^2.
//
// atan's range is [-pi, pi] and is folded into [0, 1] by the 0.5 offset rather than by a wrap, so
// the seam sits at the middle of the azimuth axis and the two sides of it sample neighbouring
// texels. The lookup wraps u across that seam by hand (see the sampler), so both sides hold a
// cloud rather than a clamp.
vec2 CloudPanoramaUV(vec3 worldDir) {
	vec3 direction = normalize(worldDir);
	float azimuth = atan(direction.z, direction.x);
	float sine = clamp(direction.y, -1.0, 1.0);
	float warped = sign(sine) * pow(abs(sine), CLOUD_PANORAMA_WARP);

	return vec2(azimuth * 0.15915494309 + 0.5, warped * 0.5 + 0.5);
}

// ⚠️ ONLY THE READER DECLARES THE SAMPLER. The writer has colortex9 as a RENDER TARGET, and a
// program that both samples and writes one buffer makes the loader pick a side - so the definition
// below is behind `CLOUD_PANORAMA_READ`, which only the reader raises. Everyone else, including a
// Voxy build that is handed no samplers at all, gets the stub and pays nothing.
#if defined(CLOUD_PANORAMA_READ)
	// The panorama. Written by the deferred pass, one frame earlier than it is read - the
	// translucent pass runs before it - which is why the buffer is not cleared between frames
	// (`colortex9Clear` is false, declared in program/post/copy_and_fog.fsh and in
	// shaders.properties).
	// ⚠️ UNDER THE VOXY PATCH THIS DECLARATION IS THE MOD'S JOB (batch 938). Voxy prepends the
	// samplers named in voxy.json - colortex9 is one of them since b936 - so declaring it here as
	// well is a C1038 duplicate, the same shape b935 fixed for rainReflectionFade. The READER below
	// is compiled for both builds now; only this declaration is conditional. That is the actual
	// difference of b938: b936 raised CLOUD_PANORAMA_READ and added the sampler name, but the whole
	// reader was still behind `!defined(EXTERNALLY_DEFINED_UNIFORMS)`, so the stub won and the LOD
	// water went on reflecting a cloudless sky.
	#if !defined(EXTERNALLY_DEFINED_UNIFORMS)
		uniform sampler2D colortex9;
	#endif

	// ⚠️ THE FETCH IS FILTERED BY HAND (batch 910). `texelFetch` is nearest-neighbour, and a
	// 256-texel map of the sky read with it produced exactly what the author saw: hard staircases
	// where a cloud edge should be a gradient, and a texture that visibly crawled as the clouds
	// moved, because a texel boundary crossing is a step rather than a slide. The buffer cannot be
	// sampled with `texture()` - the tile is a corner of a full-screen attachment, so hardware
	// filtering would reach outside it and blend with the zeros written elsewhere - so the taps are
	// taken and mixed here.
	//
	// A bilinear tap plus four neighbours a texel out, which is a cheap 3x3 and, more to the point,
	// twice the width of a lone bilinear. The march that fills the map dithers its ray, so a cloud
	// silhouette moves slightly from one frame to the next; covering two texels of angle is what
	// turns that from a flicker into a soft edge. It is not temporal accumulation - that would need
	// the map written by a pass that can read its own output, which the deferred pass cannot do
	// safely - but it is the part of the same job that can be done here.
	//
	// u wraps around the seam and v clamps at the poles, which is what the mapping means: the
	// azimuth axis is a circle and the elevation axis is not.
	vec4 CloudReflectionTap(ivec2 texel) {
		return texelFetch(colortex9, CLOUD_PANORAMA_ORIGIN + texel, 0);
	}

	// One texel offset along an axis, wrapped in u and clamped in v.
	ivec2 CloudReflectionNeighbour(ivec2 texel, ivec2 step) {
		return ivec2(
			(texel.x + step.x + CLOUD_PANORAMA_WIDTH) % CLOUD_PANORAMA_WIDTH,
			clamp(texel.y + step.y, 0, CLOUD_PANORAMA_HEIGHT - 1));
	}

	// What the cloud layer looks like along `worldDir`, as (radiance, opacity) - the same pair
	// VolumetricClouds returns, in the same order, so the caller mixes exactly as the visible sky
	// does. A zero opacity is the panorama saying "no clouds this way", which is also what an
	// unwritten buffer reads as, so the feature failing is a sky without clouds rather than a sky
	// with a black hole in it.
	vec4 CloudReflectionSample(vec3 worldDir) {
		vec2 uv = clamp(CloudPanoramaUV(worldDir), 0.0, 1.0);
		vec2 position = uv * vec2(CLOUD_PANORAMA_WIDTH - 1, CLOUD_PANORAMA_HEIGHT - 1);

		// ⚠️ THE FOOTPRINT IS MEASURED FROM THE DIRECTION, NOT FROM THE MAP COORDINATE (batch 913).
		//
		// b911 took `fwidth` of the map coordinate, which is the obvious thing and is wrong exactly
		// where the map wraps. `CloudPanoramaUV` folds atan's range into [0, 1] by an offset rather
		// than by a wrap, so across the meridian due west - where atan's branch cut sits - u steps
		// from 1.0 to 0.0 in one pixel and `fwidth(u)` reads a whole period: 511 texels against the
		// 0.16 a pixel actually covers there. The blur then maxed out along that one column and
		// painted a blurred band down the meridian, which is the seam the author kept seeing after
		// two batches of making the blur bigger. Those two batches were enlarging a blur that was
		// already at its ceiling on the offending pixels.
		//
		// The direction vector has no branch cut - it is the thing the map is a picture of - so the
		// angle a pixel covers, and from it the number of texels, is continuous everywhere,
		// including the seam and the poles.
		float angularPerPixel = length(fwidth(normalize(worldDir)));
		float texelsPerPixel = angularPerPixel
			* (float(CLOUD_PANORAMA_WIDTH) / 6.28318530718);
		float spread = clamp(texelsPerPixel,
			CLOUD_PANORAMA_MIN_SPREAD, CLOUD_PANORAMA_MAX_SPREAD);

		ivec2 base = ivec2(floor(position));
		vec2 fraction = position - vec2(base);
		ivec2 low = CloudReflectionNeighbour(base, ivec2(0, 0));
		ivec2 high = CloudReflectionNeighbour(base, ivec2(1, 1));

		// The bilinear tap at the pixel's own position.
		vec4 sum = mix(
			mix(CloudReflectionTap(ivec2(low.x, low.y)),
				CloudReflectionTap(ivec2(high.x, low.y)), fraction.x),
			mix(CloudReflectionTap(ivec2(low.x, high.y)),
				CloudReflectionTap(high), fraction.x),
			fraction.y) * 0.36;

		// Eight taps around it at the radius this pixel covers: a texel apart when the map is
		// magnified one to one, `spread` texels apart when it is magnified thirty to one.
		int near = max(1, int(round(spread)));
		int far = max(1, int(round(spread * 0.7071)));

		sum += CloudReflectionTap(CloudReflectionNeighbour(base, ivec2(near, 0))) * 0.08;
		sum += CloudReflectionTap(CloudReflectionNeighbour(base, ivec2(-near, 0))) * 0.08;
		sum += CloudReflectionTap(CloudReflectionNeighbour(base, ivec2(0, near))) * 0.08;
		sum += CloudReflectionTap(CloudReflectionNeighbour(base, ivec2(0, -near))) * 0.08;
		sum += CloudReflectionTap(CloudReflectionNeighbour(base, ivec2(far, far))) * 0.08;
		sum += CloudReflectionTap(CloudReflectionNeighbour(base, ivec2(far, -far))) * 0.08;
		sum += CloudReflectionTap(CloudReflectionNeighbour(base, ivec2(-far, far))) * 0.08;
		sum += CloudReflectionTap(CloudReflectionNeighbour(base, ivec2(-far, -far))) * 0.08;

		return sum;
	}
#else
	#define CloudReflectionSample(dir) vec4(0.0)
#endif

#endif /* CLOUD_PANORAMA_INCLUDED */
