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
// EACH OCTAVE DOES FOUR THINGS TO THE COORDINATE, and each one is load-bearing:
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
//   turned again  a FULL three-axis rotation, one per octave (batch 944). The bullet
//                 above only turns x against z, so every octave kept its layers exactly
//                 horizontal and the three angles were one lattice family seen three
//                 ways. Collinear cell faces then line up across the whole tile, which
//                 is a band 19,232 blocks long at 45/135 degrees - measured, and in the
//                 normals rather than the density, which is why every density-based
//                 criterion missed it for so long. With the second turn the longest band
//                 is 13,152. It does not remove it: a field that is a pure function of
//                 position, sampled on a lattice that repeats, has collinear faces by
//                 construction. This is a third off, not a cure.
//
// NOTE: THE TWIST IS ADVANCED BY COMPLEX MULTIPLICATION, not by a sin and a cos per
// octave: two transcendentals per CALL rather than two per octave. The increments are
// `twist, 2*twist, 3*twist...` and multiplying by (cos twist, sin twist) walks them.
//
// ⚠️ THE TWIST IS NOW APPLIED TO THE COORDINATE RATHER THAN TO A COPY (batch 944), which
// the full rotation forces: two turns about one axis commute with each other and with the
// octave step's scalar `-scale`, but a turn about x does not commute with a turn about y,
// so the shipped "carry the cumulative angle and apply it to an untouched position" only
// worked while every turn shared an axis. The instrument
// (Firmament-Programs/cloudfield/pw.py::shape_octaves) has always compounded both turns
// into one running coordinate, and this loop now does the same thing in the same order,
// which is what makes the measured band length and the coverage table apply here.
//
// NOTE: THE SUM IS NORMALISED BY ITS WEIGHT SUM. Without it the field would span 0 to
// about 1.65 and every threshold downstream, including the coverage option, would mean
// something else. Sundial normalises for the same reason.
//
// ⚠️ THE READ IS THE CPU INSTRUMENT'S SINCE 2026-11-27, AND IT IS A PORT RATHER THAN A
// REWRITE. `Firmament-Programs/cloudfield/pw.py::shape_octaves` is what the four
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

// One full three-axis rotation per octave (batch 944).
//
// Each matrix is Rz(a) * Ry(b) * Rx(c) for the instrument's own angles
// ((0.41, 1.27, 0.93), (1.13, 0.37, 2.11), (0.77, 2.05, 0.29)), so a read turns x into y,
// then y into z, then x into y again - three DIFFERENT axes per octave, which is the whole
// point: the shipped loop only ever turned about the vertical, leaving y untouched.
//
// ⚠️ WRITTEN IN COLUMNS, because that is the order GLSL's mat3(...) constructor reads its
// arguments in. Transposing these three literals turns every octave by the INVERSE of what
// the instrument measures - still a proper rotation, still a shorter band, but a different
// field, and then the coverage table no longer describes what ships. If they are ever
// regenerated, regenerate them with the instrument's _rotate3 and keep the same order.
const mat3 CLOUD_OCTAVE_ROTATION[3] = mat3[3](
	// octave 0
	mat3( 0.177127,  0.237505, -0.955101,
	     -0.507580,  0.853472,  0.118100,
	      0.843202,  0.463871,  0.271725),
	// octave 1
	mat3(-0.478706,  0.800047, -0.361615,
	     -0.534049,  0.061577,  0.843208,
	      0.696873,  0.596769,  0.397787),
	// octave 2
	mat3(-0.441820, -0.131845, -0.887362,
	      0.386642,  0.864573, -0.320969,
	      0.809508, -0.484902, -0.331009)
);

float CloudShapeOctaves(vec3 worldPos, float cellSize, int octaves,
	float octaveScale, float octaveFade, float twist) {
	float total = 0.0;
	float weight = 1.0;
	float weightSum = 0.0;

	float twistCos = cos(twist);
	float twistSin = sin(twist);

	// ⚠️ THE INCREMENT GROWS, AND THAT IS THE SIXTH THING THE PORT CHANGED. The instrument
	// applies twist, then 2*twist, then 3*twist ON TOP OF WHAT IS ALREADY ROTATED. The whole
	// reason the twist breaks the repeat is that the three reads point in three unrelated
	// directions, and 0.61 / 1.22 / 1.83 are evenly spaced - a lattice rotated by a constant
	// step is still a lattice.
	//
	// NOTE: STILL TWO TRANSCENDENTALS PER CALL, not two per octave. The increment is rotated
	// by twist each iteration, so walking it is four multiplies and no sin or cos.
	//
	// The first octave is turned as well: it carries most of the weight, so leaving it axis
	// aligned would leave its own lattice repeating with the field behind it.
	float stepCos = twistCos;
	float stepSin = twistSin;

	// NOTE: THE OFFSET IS PART OF THE POSITION, not added to each read, so the octave
	// step negates and scales it with everything else. That is what the instrument does,
	// and it is what makes the second read sample a different part of the volume instead
	// of the same part again.
	vec3 position = vec3(worldPos.x, worldPos.z, worldPos.y + CLOUD_READ_Y_OFFSET);

	for (int octave = 0; octave < octaves; octave++) {
		// NOTE: THE TWIST MIXES THE FIRST TWO COMPONENTS because the vertical axis is the
		// third one here. It is still a rotation about the world's vertical axis.
		position = vec3(
			position.x * stepCos - position.y * stepSin,
			position.x * stepSin + position.y * stepCos,
			position.z);

		// ⚠️ AND THEN A FULL THREE-AXIS ROTATION, ONE PER OCTAVE (batch 944). See the note on
		// CLOUD_OCTAVE_ROTATION above: without it every octave's lattice kept its layers exactly
		// horizontal and the three twist angles were one lattice family turned three ways, so
		// collinear cell faces lined up into a 19,232-block band across the tile. The modulus is
		// the instrument's: it reuses the three matrices for any octave count rather than
		// indexing past the end.
		position = CLOUD_OCTAVE_ROTATION[octave % 3] * position;

		float sharp = (octave == 0) ? CLOUD_READ_FIRST_OCTAVE_Y : 1.0;
		vec3 sampled = vec3(position.x, position.y, position.z * sharp);

		total += CloudShapePixel(sampled, cellSize) * weight;
		weightSum += weight;

		position = -position * octaveScale;
		weight *= octaveFade;

		// The increment grows by one twist: rotating it by twist is the complex multiplication.
		float grewCos = stepCos * twistCos - stepSin * twistSin;
		stepSin = stepCos * twistSin + stepSin * twistCos;
		stepCos = grewCos;
	}

	// A zero count would otherwise divide by zero; the caller's option starts at 1.
	return total / max(weightSum, 1.0e-5);
}

#endif // CLOUD_TEXTURE_INCLUDED
