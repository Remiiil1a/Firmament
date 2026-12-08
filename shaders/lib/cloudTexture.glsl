// The cloud's noise volume, and the two reads the field is built from.
//
// Copyright (C) 2026 Remiiil1a. Part of Firmament, an edit of coderbot's
// Steadfast; see NOTICE.md for the licence this is distributed under.

// WHY A TEXTURE AND NOT A FUNCTION (batch 859).
//
// The pack used to build its cloud out of `smoothNoise2D` and `smoothNoise3D`, which
// read the shader mod's 64x64 `noisetex`. That image is four independent value-noise
// fields on a 64-cell lattice, and `smoothNoise3D` fakes a third dimension out of it
// by taking two of the channels as two "slices" and shifting the horizontal
// coordinate seventeen texels per vertical cell.
//
// It is cheap and it is not three-dimensional. Rendered on the CPU, the field it
// builds is a horizontal pattern extruded upwards: two planes forty blocks apart
// vertically correlate at 0.917, and a vertical section through the layer is plain
// columns. No threshold tuning fixes that, because the missing dimension is missing
// from the data, not from the arithmetic.
//
// So the pack ships its own volume. Sixty-four cells cubed, four channels:
//
//     R   Perlin-Worley   the cloud's body
//     G   Worley, low     the billows
//     B   Worley, mid
//     A   Worley, high    the fine erosion
//
// Worley rather than Perlin alone because the shapes are different. Perlin's level
// sets are smooth blobs that do not touch; a cloud's level set is a shell of lobes
// pressed together, and inverted Worley - one minus the distance to the nearest
// feature point - has exactly that shape. Using it to dilate Perlin gives a field
// that is both connected and lobed, which is what a cumulus is.
//
// NOTE: THE FILE IS DECLARED IN shaders.properties, three times, for the three
// stages the cloud is reachable from - `deferred` where the march runs, `gbuffers`
// where the surface programs include the cloud shadow, and `composite` where the
// screen-space shadow runs. Iris does not deduplicate custom textures, so the
// megabyte is held three times; that is the cost of the shadow reading the same
// field as the cloud it belongs to.
#ifndef CLOUD_TEXTURE_INCLUDED
#define CLOUD_TEXTURE_INCLUDED

// The 2D field, for the Voxy programs, which cannot be given the volume.
#include "/lib/valueNoise.glsl"

// ⚠️ THE DECLARATION IS GUARDED TWICE, and both guards are load-bearing.
//
// The marker is because a program can reach this file by more than one include
// chain - the marching programs reach it through volumetric.glsl, the surface
// programs through cloud_shadow.glsl - and a uniform may only be declared once per
// program. The form is `#if !defined(M)` rather than `#ifndef M` because
// _check_uniform_dups.ps1 only recognises that one.
//
// EXTERNALLY_DEFINED_UNIFORMS is the Voxy programs, AND THEY CANNOT HAVE THIS
// TEXTURE AT ALL. They are handed their samplers by the mod out of voxy.json, and
// Voxy binds only the samplers it knows how to supply - a custom texture declared in
// shaders.properties is not one of them. Listing `cloudNoise` in voxy.json makes
// Voxy ask for a sampler nothing can provide, and the whole Voxy pipeline falls back
// to the vanilla renderer. Measured, from the game log:
//
//     Did not find all requested samplers.
//     Found [colortex4, vxDepthTexOpaque, moonPhasesTex, sunTex, lightmap, noisetex]
//     expected [..., cloudNoise]
//     0(5877) : error C1503: undefined variable "cloudNoise"
//     Failed to compile shader patch, using normal pipeline to prevent errors
//
// So Voxy keeps the 2D field below, which is what it had before this batch, and the
// declaration is skipped there.
#if !defined(CLOUD_NOISE_TEXTURE_DECLARED) && !defined(EXTERNALLY_DEFINED_UNIFORMS)
	#define CLOUD_NOISE_TEXTURE_DECLARED
	uniform sampler3D cloudNoise;
#endif

// How many cells across the volume is. The declaration in shaders.properties says
// 64 64 64, and `_team_bfog` checks the two agree.
const float CLOUD_VOLUME_CELLS = 64.0;

// One trilinear read of the whole volume.
//
// NOTE: `textureLod` WITH A LEVEL OF ZERO, not `texture`. This is called from inside
// a march loop whose control flow is not uniform across a quad, and an implicit
// derivative taken there is undefined - on some drivers that means a level of detail
// chosen from a neighbouring pixel's coordinate. There are no mips to pick from
// anyway; the volume is small enough to stay in cache, which is the whole reason the
// pack samples a texture instead of computing noise.
//
// ⚠️ THE WRAP MODE IS REPEAT AND IT HAS TO BE, which is why img/cloudNoise.bin.mcmeta
// exists. Iris defaults a RAW (`.bin`) texture to `clamp = true` -- see
// ShaderPack.java:505, `boolean clamp = definition instanceof RawDefinition` -- so
// without the mcmeta the volume is clamped to its edge texels. The symptom is
// unmistakable once it has been seen: inside one volume's width the cloud has its
// shape, and beyond it the density stops varying along that axis and the cloud
// stretches into an endless horizontal band. The mcmeta sets `clamp: false`.
vec4 CloudNoiseRead(vec3 worldPos, float cellSize) {
#if defined(EXTERNALLY_DEFINED_UNIFORMS)
	// NOTE: VOXY KEEPS THE 2D FIELD. It cannot be given this volume - see the note on
	// the declaration - and it only reads the shadow, which is a soft patch tens of
	// blocks across that does not need a body. One 2D read at the same world scale
	// gives it the cover and the edges, and all four channels get it so that the shape
	// and the detail agree with each other.
	// NOTE: THE NAME IS `cover` AND NOT `flat`, because `flat` is a GLSL keyword -
	// the interpolation qualifier. It compiled in the front end check because that
	// only looks at the root programs, and failed only in the Voxy programs, which
	// are compiled separately: `syntax error, unexpected FLAT`.
	float cover = smoothNoise2D(vec3(0.75, 0.25, 0.0), worldPos.xz / (cellSize * 8.0));

	return vec4(cover);
#else
	return textureLod(cloudNoise, worldPos / (CLOUD_VOLUME_CELLS * cellSize), 0.0);
#endif
}

// The shape: Perlin-Worley, dilated by the low-frequency Worley sum.
//
// NOTE: THE DILATION IS A REMAP OF THE PERLIN, NOT AN ADDITION. `remap(perlin,
// -(1 - fbm), 1)` stretches the Perlin so that where the Worley sum is high the
// Perlin's low end is pushed up - which fills in the gaps between the Perlin's
// blobs in exactly the places the Worley has lobes. Adding the two would give a
// field that is lumpy everywhere instead of lobed where the cloud is.
//
// `cellSize` is the world size of one cell of the volume. Larger is a bigger cloud.
float CloudShapePixel(vec3 worldPos, float cellSize) {
	vec4 noise = CloudNoiseRead(worldPos, cellSize);

	float fbm = noise.g * 0.625 + noise.b * 0.25 + noise.a * 0.125;

	return clamp((noise.r - -(1.0 - fbm)) / (1.0 - (-(1.0 - fbm))), 0.0, 1.0);
}

// The detail: the three Worley octaves recombined, for carving the edge.
//
// NOTE: IT IS READ AT A FINER CELL SIZE THAN THE SHAPE, from the same volume. That
// is the usual construction and it is worth saying why rather than having two
// textures: one 64-cube read twice costs one megabyte and two samplers' worth of
// cache, where two volumes cost two megabytes and only ever get used at one scale
// each.
float CloudDetailPixel(vec3 worldPos, float cellSize) {
	vec4 noise = CloudNoiseRead(worldPos, cellSize);

	return noise.g * 0.625 + noise.b * 0.25 + noise.a * 0.125;
}

// The shape, summed over octaves: each read finer, lighter in weight, and rotated.
//
// ⚠️ THIS IS BATCH 861'S SHAPE CHANGE, AND THE VOLUME IS UNCHANGED BY IT. A baked
// volume fixes the Worley frequencies inside it; it does not fix how many times the
// volume is READ, and the octave count is the read count. That distinction is what
// batch 859 got wrong when it deleted the octave options - see the note in
// environment/clouds/cloud_shape.glsl.
//
// EACH OCTAVE DOES THREE THINGS TO THE COORDINATE, and each one is load-bearing:
//
//   scaled up     `position = -position * scale` - finer along all THREE axes. Finer
//                 along y is what fixed the vertical structure: the reads differ
//                 between two heights, so the field stops being an extrusion.
//   negated       the same line. It reflects the read through the origin, so the next
//                 octave enters the volume from the opposite corner instead of growing
//                 out of the same lattice points.
//   rotated       about the vertical, by an angle that differs per octave. THIS is
//                 what breaks the volume's repeat: a lattice only decorrelates once it
//                 has been shifted a quarter of its own period, but any rotation that
//                 is not a multiple of 90 degrees maps it onto a different one. Three
//                 lattices at different angles share no translation symmetry at all.
//
// NOTE: THE ROTATION IS ADVANCED BY COMPLEX MULTIPLICATION, not by a sin and a cos per
// octave: two transcendentals per CALL rather than two per octave. The angles are
// `twist, 2*twist, 3*twist...`, and multiplying by (cos twist, sin twist) walks them.
//
// NOTE: THE SUM IS NORMALISED BY ITS WEIGHT SUM. Without it the field would span 0 to
// about 1.65 and every threshold downstream, including the coverage option, would mean
// something else. Sundial normalises for the same reason.
//
// ⚠️ THE READ IS THE CPU INSTRUMENT'S SINCE 2026-11-27, AND IT IS A PORT RATHER THAN A
// REWRITE. `Firmament-Programs/volumetric_clouds/cloudfield/pw.py::shape_octaves` is what the four
// acceptance criteria measure, and until this was ported the pack rendered a different
// construction: measured on the shipped bake, the two fields correlate 0.19 pointwise,
// and the same cloud-share metric reads 46.2% on the instrument against 53.4% here.
// Three things move with the port, and each has its reason in the instrument:
//
//   * THE VOLUME'S THIRD AXIS CARRIES HEIGHT. The position enters as (x, z, y), so the
//     horizontal pair is the first two components and the rotation below mixes those.
//     It used to be the second component.
//   * THE LAYER IS PUSHED 300 BLOCKS UP the volume's own vertical structure. The
//     vocabulary of the cloud is vertical, so without this the deck sits wherever the
//     volume's origin happens to fall; the volume tiles every 16,000 blocks vertically,
//     so that is not a small shift.
//   * THE FIRST OCTAVE IS TWICE AS FINE ALONG HEIGHT. At 32,000 blocks across, one cell
//     is 500 blocks tall, and a deck 1,000 thick is two cells of vertical structure.
//     Sharpening only the first octave leaves the finer reads as they were.
const float CLOUD_READ_Y_OFFSET = 300.0;
const float CLOUD_READ_FIRST_OCTAVE_Y = 2.0;

float CloudShapeOctaves(vec3 worldPos, float cellSize, int octaves,
	float octaveScale, float octaveFade, float twist) {
	float total = 0.0;
	float weight = 1.0;
	float weightSum = 0.0;

	float twistCos = cos(twist);
	float twistSin = sin(twist);

	// The first octave is rotated as well: it carries most of the weight, so leaving
	// it axis aligned would leave its own lattice repeating with the field behind it.
	float cosA = twistCos;
	float sinA = twistSin;

	// ⚠️ THE ANGLE INCREMENT GROWS, AND THAT IS THE SIXTH THING THE PORT CHANGED. The
	// instrument applies twist, then 2*twist, then 3*twist ON TOP OF WHAT IS ALREADY
	// ROTATED, so its cumulative angles are 0.61, 1.83 and 3.66 radians at the shipped
	// twist. This loop used to rotate by twist every time, giving 0.61, 1.22 and 1.83.
	// The difference matters: the whole reason the twist breaks the repeat is that the
	// three reads point in three unrelated directions, and 0.61 / 1.22 / 1.83 are evenly
	// spaced - a lattice rotated by a constant step is still a lattice.
	//
	// NOTE: STILL TWO TRANSCENDENTALS PER CALL, not two per octave. `step` is rotated by
	// twist each iteration and `cosA/sinA` accumulate it, so the exponentiation is four
	// multiplies and no sin or cos.
	float stepCos = twistCos;
	float stepSin = twistSin;

	// NOTE: THE OFFSET IS PART OF THE POSITION, not added to each read, so the octave
	// step negates and scales it with everything else. That is what the instrument does,
	// and it is what makes the second read sample a different part of the volume instead
	// of the same part again.
	vec3 position = vec3(worldPos.x, worldPos.z, worldPos.y + CLOUD_READ_Y_OFFSET);

	for (int octave = 0; octave < octaves; octave++) {
		// NOTE: THE ROTATION MIXES THE FIRST TWO COMPONENTS because the vertical axis is
		// the third one here. It is still a rotation about the world's vertical axis.
		vec3 turned = vec3(position.x * cosA - position.y * sinA,
			position.x * sinA + position.y * cosA,
			position.z);

		float sharp = (octave == 0) ? CLOUD_READ_FIRST_OCTAVE_Y : 1.0;
		vec3 sampled = vec3(turned.x, turned.y, turned.z * sharp);

		total += CloudShapePixel(sampled, cellSize) * weight;
		weightSum += weight;

		position = -position * octaveScale;
		weight *= octaveFade;

		// The increment grows by one twist, then the angle accumulates it.
		float grewCos = stepCos * twistCos - stepSin * twistSin;
		stepSin = stepCos * twistSin + stepSin * twistCos;
		stepCos = grewCos;

		float nextCos = cosA * stepCos - sinA * stepSin;
		sinA = cosA * stepSin + sinA * stepCos;
		cosA = nextCos;
	}

	// A zero count would otherwise divide by zero; the caller's option starts at 1.
	return total / max(weightSum, 1.0e-5);
}

// ---------------------------------------------------------------------------
// The single-body cloud's two fields (C1 of v1.1.0).
// ---------------------------------------------------------------------------
//
// The 64-cube above answers "is there cloud here" from a three-dimensional field
// read several times. The pair below answers it differently: a baked 2D
// distribution says WHERE clouds may grow and the small 3D field distorts their
// edges. Both are baked by Firmament-Programs/cloud_field/, both tile, and both are
// raw bytes bound through the long form of `customTexture`.
//
// ⚠️ THE WORLD SCALE IS NOT IN THE TEXTURES, and that is the whole point of
// CLOUD_FIELD_TILE. A baked field can only promise "16 cells across this tile"; how
// many blocks that is, is this constant. Moving it re-sizes every cloud without
// re-baking - b863 raised the span and b875 had to rebuild the whole volume because
// that number lived in the bake.
//
// 32,000 blocks over 1024 texels is 31.25 blocks per texel, and one layer thickness
// (1,000 blocks) over 32 voxels is also 31.25 - the pair is isotropic by
// construction. See Firmament_ABOUT/PLAN_cloud_field_size.md for why 32,000 and not
// the reference pack's 70,000.
const float CLOUD_FIELD_TILE = 32000.0;

// ⚠️ THE DECLARATIONS ARE GUARDED AND SKIP VOXY, for the same two reasons the
// volume's are (see the note above): a program can reach this file twice, and the
// Voxy programs are handed their samplers by the mod and cannot have a custom
// texture at all.
#if !defined(CLOUD_FIELD_TEXTURES_DECLARED) && !defined(EXTERNALLY_DEFINED_UNIFORMS)
	#define CLOUD_FIELD_TEXTURES_DECLARED
	uniform sampler2D cloudDistribution;
	uniform sampler3D cloudVoronoi;
#endif

// The coverage map: where a cloud may grow, in [0,1]. Sampled in the horizontal
// plane only, so a column of sky reads one value - the layer's vertical shape comes
// from the height gradient in cloud_density.glsl, not from this field.
//
// NOTE: `textureLod` for the same reason as CloudNoiseRead: this is called from a
// march with non-uniform control flow, and there are no mips to choose from anyway.
float CloudDistributionRead(vec3 worldPos) {
#ifdef EXTERNALLY_DEFINED_UNIFORMS
	// Voxy cannot have it. It only reads the shadow, which is a soft patch tens of
	// blocks across - a flat mid-grey is honest about having nothing better.
	return 0.5;
#else
	return textureLod(cloudDistribution, worldPos.xz / CLOUD_FIELD_TILE, 0.0).r;
#endif
}

// The distortion field, read in three dimensions: `coords` is built by the caller as
// (x / CLOUD_FIELD_TILE, height fraction through the layer, z / CLOUD_FIELD_TILE), so
// one voxel is one texel of the distribution at the shipped layer.
float CloudVoronoiRead(vec3 coords) {
#ifdef EXTERNALLY_DEFINED_UNIFORMS
	return 0.5;
#else
	return textureLod(cloudVoronoi, coords, 0.0).r;
#endif
}

#endif // CLOUD_TEXTURE_INCLUDED
