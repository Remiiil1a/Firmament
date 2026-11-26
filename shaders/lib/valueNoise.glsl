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

// Include guard to permit every file that requires this function to include it,
// independent of other files.
#if !defined(VALUE_NOISE_INCLUDED)
#define VALUE_NOISE_INCLUDED

// Simple 2D value noise

// How big the noise texture is. The sampler itself is noisetex, supplied by the
// shader mod rather than shipped in this pack, so the size is stated here and
// everything else in this file and in valueNoiseDerivatives.glsl derives its
// texel arithmetic from these two constants - there is no image in the pack to
// cross-check the 64 against.
//
// Recorded as the reason for the size, and not something the code shows: 64x64
// is what is needed at most and 32x32 or 48x48 would probably do, and smaller is
// better because it helps the texture stay in cache.
//
// BATCH 782: BOTH DECLARATIONS ARE BEHIND A MARKER NOW, because
// environment/lighting/reflections.glsl declares them too. That file is included
// by two programs that never reach this one (dh_terrain.fsh, gbuffers_weather.fsh)
// and it reads the texture for the reflection pair, so it cannot rely on this
// file being on its include chain. A uniform may only be declared once per
// program, so whichever of the two arrives first declares it and the other is
// skipped - which is what the marker is for. The guard is `#if !defined(M)`
// rather than `#ifndef M` because _check_uniform_dups.ps1 only recognises that
// form.
#if !defined(NOISE_TEXTURE_DECLARED_SIZE)
#define NOISE_TEXTURE_DECLARED_SIZE
const int noiseTextureResolution = 64;
#endif
const float noisePixel = 1.0 / noiseTextureResolution;

#if !defined(NOISE_TEXTURE_DECLARED) && !defined(EXTERNALLY_DEFINED_UNIFORMS)
	#define NOISE_TEXTURE_DECLARED
	uniform sampler2D noisetex;
#endif

// One texel of the noise texture, weighted by noiseChannel - which is not a
// channel selector but three weights, one per component of the fetched texel.
// Note that pos here is a raw texture coordinate, not the cell-space coordinate
// smoothNoise2Dx3 below takes; that function is the one that scales.
float noise(vec3 noiseChannel, in vec2 pos) {
	return dot(texture(noisetex, pos).xyz, noiseChannel);
}

// Helper function for the below smoothed noise function, this is taken from
// Perlin noise.
vec2 fade(vec2 t) {
	// 6t^5 - 15t^4 + 10t^3
	return t * t * t * (t * (t * 6 - 15) + 10);
}

// Very efficient value noise function taking full advantage of texture sampling
// hardware.
//
// Recorded as the reasoning behind the approach, and not as something this file
// can show: despite the memory bandwidth cost associated with texture sampling,
// the relatively small size of the texture we are sampling as well as the
// inherent nature of coherent noise (meaning that we usually are sampling
// similar broad areas of the texture) was taken to keep it in cache. And the
// bilinear filtering hardware in the GPU means that the normal process of
// sampling value noise - hashing the 4 cell corners and then interpolating
// between them - is entirely hardware-accelerated. Those two together were the
// argument that a texture-free version, even with a very fast hash function and
// optimized coordinate interpolation, ends up many more shader instructions and
// a fair bit slower; the measurement recorded at the time was 80 FPS to 90 FPS
// in a water-heavy scene. Neither the instruction count nor that FPS figure is
// verifiable from the code.
//
// Input: Coordinates scaled to the cell size - adding 1.0 to any coordinate
//        moves by the size of exactly 1 cell. The lower-left cell in the +X/+Y
//        quadrant covers the input coordinates (0.0, 0.0) to (1.0, 1.0).
//
// Output: 3 coherent noise values in the range [0.0, 1.0] - they are the three
//         components of the texel the bilinear filter produced, and that filter
//         cannot leave the range its inputs are in. Which component is which
//         noise field is a property of the texture, not of this code.
vec3 smoothNoise2Dx3(vec2 at) {
	// Determine the corner of the grid cell this coordinate lies in.
	vec2 corner = floor(at);

	// Per OpenGL reference pages, fract(x) is calculated by x - floor(x).
	// Since we have floor(x) anyways, we can skip the call to fract(x).
	vec2 offset = at - corner;

	// The critical component of value noise that makes it smooth (other than
	// the interpolation) is the smoothstep / fade function that we apply to the
	// cell-relative coordinates.
	//
	// In our case, as we will be computing the derivative of this noise
	// function, we MUST use fade() as it has a smooth derivative, whereas
	// smoothstep does not. If we used smoothstep, we would have
	// discontinuities.
	//
	// Note that the last operation in fade is a multiply. So this will compile
	// to a fused multiply-add.
	at = fade(offset) + corner;

	// Finally, we have our interpolation coordinates. However, we must change
	// coordinate systems into texel space before sampling. First, we must
	// obviously divide by the resolution of the value noise texture, as texture
	// coordinates are 0.0 to 1.0.
	//
	// However, less intuitively, we must also offset by half of a texel. Why?
	// Because in cell space, (0.5, 0.5) is the center of the lower-right cell.
	// However, in texture space (assuming a 64-pixel texture), (1/64, 1/64) is
	// the center of 4 texels (pixels) - in cell terms, the center of a cell,
	// and (0.5/64, 0.5/64) is actually dead-center on a single texel - in cell
	// terms, the lower-left corner of a cell.
	//
	// But, when we offset a cell coordinate we have scaled by 1/64 by half of a
	// texel, we then sync up these two spaces, such that a cell coordinate in
	// the center of a cell maps to a coordinate directly in the center of 4
	// texels, and such that a cell coordinate in the corner of a cell maps to a
	// coordinate in the dead center of a single texel.
	// 
	// We write out the coordinate system change like this to make it another
	// single-instruction fused multiply-add.
	at = at * (1.0 / noiseTextureResolution) + (0.5 / noiseTextureResolution);

	// Finally, sample the texture and choose our desired component.
	return texture(noisetex, at).xyz;
}

// Same as the function above, but only returns a single value noise result -
// the texel's x component, which the bilinear filter has already blended with
// the three texels around it, so this is still a coherent field and not a point
// sample of the texture.
float smoothNoise2D(vec2 at) {
	// TODO: This is the x component of an RGB/RGBA texel with the other
	// components thrown away, and the derivative variant below reads the same
	// component back with textureGather. A one-component texture would carry the
	// same field in a quarter of the memory, but nothing here can change which
	// texture the mod binds.
	return smoothNoise2Dx3(at).x;
}

// Same as the function above, but instead of returning the x component, it
// allows you to create your own noise channels dynamically - the noiseChannel
// parameter contains the weights of each noise channel, so this is the same dot
// product as noise() at the top of the file, applied to a filtered sample
// instead of a point sample.
float smoothNoise2D(vec3 noiseChannel, vec2 at) {
	return dot(smoothNoise2Dx3(at), noiseChannel);
}

// Three-dimensional value noise, from the same two-dimensional texture.
//
// NOTE: WHY THIS IS POSSIBLE AT ALL, and it is the whole trick. The texture is
// 2D, so a third axis has to come from somewhere - and it comes from the
// texture's own channels. Two of them are read at a coordinate that is offset by
// the third axis, and the two are mixed by that axis' fraction. The result is a
// field that is continuous in all three directions and costs ONE fetch, which is
// what makes a volumetric cloud affordable: a real 3D noise texture would be a
// second sampler and a second cache miss per sample.
//
// NOTE: The construction is Sundial's (libs/Common.glsl, smooth3DNoise), and the
// constants are its constants. The 17/64 offset per slice is what stops
// neighbouring slices from reading the same texels - without it the field would
// be a stack of identical 2D sheets and a cloud would have vertical stripes.
//
// NOTE: The fade curve is scaled by the texel size on x and y and not on z, and
// that asymmetry is deliberate rather than a mistake. On x and y the hardware's
// bilinear filter has already interpolated one texel, so the fade only has to
// cover the remaining fraction of a texel; on z there is no hardware filtering at
// all, so the fade has to be the full smoothstep.
//
// Input: coordinates in cell units, as smoothNoise2Dx3 takes them.
// Output: one coherent value in [0, 1].
float smoothNoise3D(vec3 at) {
	at *= float(noiseTextureResolution);

	vec3 corner = floor(at);
	vec3 offset = at - corner;

	// The fade, per axis, for the reason above.
	offset *= offset * (vec3(3.0 * noisePixel, 3.0 * noisePixel, 3.0)
		- vec3(2.0 * noisePixel, 2.0 * noisePixel, 2.0) * offset);

	// The two slices this sample sits between, and the coordinate that reads
	// them. 17 texels of offset per slice is coprime with the 64-texel width, so
	// consecutive slices do not line up.
	//
	// NOTE: textureLod rather than texture, and it is not a micro-optimisation.
	// This function is called from inside a march loop, where the control flow is
	// not uniform across the quad - and an implicit derivative taken there is
	// undefined, which on some drivers means a level of detail picked from a
	// neighbouring pixel's coordinates. Level zero is what is wanted anyway: the
	// texture is small enough to stay in cache, which is the whole reason the
	// pack samples it instead of computing noise.
	vec2 coord = vec2(17.0 * noisePixel * corner.z + 0.5 * noisePixel, 0.0)
		+ corner.xy * noisePixel + offset.xy;

	vec2 slices = textureLod(noisetex, coord, 0.0).yz;

	return mix(slices.x, slices.y, offset.z);
}

#endif /* VALUE_NOISE_INCLUDED */
