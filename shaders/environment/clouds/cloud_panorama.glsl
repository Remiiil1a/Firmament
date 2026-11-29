// The cloud reflection panorama (batch 909).
//
// ⚠️ WHY THIS EXISTS AT ALL. The pack has reflections on water, ice and glass, and every one of
// them is a sky term plus a trace into colortex4 (environment/lighting/translucent.glsl:881-885 and
// :1369-1372). The sky term is SkyColor, which is atmosphere and has no clouds in it; and the trace
// cannot supply them either, because the cloud layer is composited in the deferred pass
// (program/post/copy_and_fog.fsh:503) AFTER that pass has written the copy of the frame the trace
// reads. So a mirror in this pack shows a cloudless sky, by construction rather than by accident.
//
// ⚠️ WHY A PANORAMA AND NOT A MARCH. VolumetricClouds is behind CLOUD_MARCH_AVAILABLE
// (environment/clouds/volumetric.glsl:124), which only the deferred program defines - the
// translucent pass that owns the reflection cannot reach the march without compiling it into every
// surface program and running it per reflective pixel. This is the shape Bliss uses instead
// (dimensions/deferred.fsh:329-364): the pass that already owns the march rasterises the sky into a
// small direction map, and a reflection is one lookup by direction
// (lib/specular.glsl:403, lib/sky_gradient.glsl:132). Sundial's opposite choice - marching the real
// cloud field along every reflected ray (programs/composite/Composite0.frag:261-264) - is the one
// that costs the most, and this pack has just made its other marches cheaper.
//
// ⚠️ THE MAPPING IS THE CONTRACT. The writer (copy_and_fog.fsh) turns a texel into a world
// direction through CloudPanoramaDirection, and the reader (translucent.glsl) turns a world
// direction back into a texel through CloudPanoramaUV. The two have to be the same function
// written twice, which is exactly the kind of pair that drifts, so both live here and nothing else
// may spell the arithmetic out.
//
// The layout is equirectangular: u is the azimuth, v is the elevation, which stretches the poles.
// That is fine for a lookup of a soft, low-frequency thing; it would not be fine for stars.
#ifndef CLOUD_PANORAMA_INCLUDED
#define CLOUD_PANORAMA_INCLUDED

// The tile, in texels of colortex9, and its size. The origin is the bottom-left corner, the same
// way gl_FragCoord counts, because the writer compares against gl_FragCoord and the reader only
// ever uses texelFetch - so the two agree without either having to flip anything.
#define CLOUD_PANORAMA_SIZE 256
#define CLOUD_PANORAMA_ORIGIN ivec2(0, 0)

// texel -> world direction: the inverse of CloudPanoramaUV below, and the file's reason for being
// one function over two copies.
vec3 CloudPanoramaDirection(vec2 uv) {
	float azimuth = (uv.x - 0.5) * 6.28318530718;
	float elevation = (uv.y - 0.5) * 3.14159265359;
	float radius = cos(elevation);

	return vec3(radius * cos(azimuth), sin(elevation), radius * sin(azimuth));
}

// world direction -> texel coordinate in [0, 1]^2.
//
// atan's range is [-pi, pi] and is folded into [0, 1] by the 0.5 offset rather than by a wrap, so
// the seam sits at the middle of the azimuth axis and the two sides of it sample neighbouring
// texels. A lookup never needs the seam to be continuous; it needs both sides to hold a cloud.
vec2 CloudPanoramaUV(vec3 worldDir) {
	vec3 direction = normalize(worldDir);
	float azimuth = atan(direction.z, direction.x);
	float elevation = asin(clamp(direction.y, -1.0, 1.0));

	return vec2(azimuth * 0.15915494309 + 0.5, elevation * 0.31830988618 + 0.5);
}

// ⚠️ ONLY THE READER DECLARES THE SAMPLER. The writer has colortex9 as a RENDER TARGET, and a
// program that both samples and writes one buffer makes the loader pick a side - so the definition
// below is behind `CLOUD_PANORAMA_READ`, which only the reader raises. Everyone else, including a
// Voxy build that is handed no samplers at all, gets the stub and pays nothing.
#if !defined(EXTERNALLY_DEFINED_UNIFORMS) && defined(CLOUD_PANORAMA_READ)
	// The panorama. Written by the deferred pass, one frame earlier than it is read - the
	// translucent pass runs before it - which is why the buffer is not cleared between frames
	// (`colortex9Clear` is false, declared in program/post/copy_and_fog.fsh and in
	// shaders.properties).
	uniform sampler2D colortex9;

	// What the cloud layer looks like along `worldDir`, as (radiance, opacity) - the same pair
	// VolumetricClouds returns, in the same order, so the caller mixes exactly as the visible sky
	// does.
	//
	// A zero opacity is the panorama saying "no clouds this way", which is also what an unwritten
	// or freshly cleared buffer reads as, so the feature failing is a sky with no clouds in it
	// rather than a sky with a black hole in it.
	vec4 CloudReflectionSample(vec3 worldDir) {
		vec2 uv = clamp(CloudPanoramaUV(worldDir), 0.0, 1.0);
		ivec2 texel = CLOUD_PANORAMA_ORIGIN
			+ ivec2(uv * float(CLOUD_PANORAMA_SIZE - 1));

		return texelFetch(colortex9, texel, 0);
	}
#else
	#define CloudReflectionSample(dir) vec4(0.0)
#endif

#endif /* CLOUD_PANORAMA_INCLUDED */
