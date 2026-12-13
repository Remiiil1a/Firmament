// The cloud layer's shape and coverage, on their own so that two files can agree
// about them.
//
// NOTE: WHY THIS IS A FILE OF ITS OWN (batch 840, extended in 844). These options
// used to live in /environment/clouds/volumetric.glsl, which is where the layer is
// drawn - and the cloud shadow needs the same numbers, because a shadow read
// against a layer in a different place is a shadow of nothing. The shadow cannot
// include that file: it declares `wetness`, `cloudFade`, `cloudLightAmbient` and
// `cloudLightDirect` for the march, and a surface program already has some of
// those from elsewhere, so the two declarations collide and
// _check_uniform_dups.ps1 reports it.
//
// NOTE: So the options moved here, and both files include this one. Batch 840 did
// this for the coverage alone; batch 844 moved the three shape options too, after
// finding that the shadow was still reading a hard-coded 192 for the layer's
// height while the layer itself read the option.
//
// NOTE: AND SINCE BATCH 853 IT ALSO ANSWERS "WHERE IS THE LAYER" FOR WHICHEVER
// STYLE IS SELECTED. The three styles do not share a height, a thickness, a fade
// distance or an extinction - a blocky layer is 192 blocks up and 12 thick, a
// realistic one is 2000 up and 3000 thick - so a single set of constants could
// only ever be right for one of them. The accessors at the bottom of this file are
// the one place that knows which style is which, and both the layer and the shadow
// ask them rather than reading an option directly.
//
// NOTE: Nothing else belongs in this file. It is included by programs that do not
// draw the layer, so anything added here is paid for by all of them. That is why
// the accessors are functions rather than constants: a program that never calls
// one does not compile it.
#ifndef CLOUD_SHAPE_INCLUDED
#define CLOUD_SHAPE_INCLUDED

// Which kind of cloud the layer is made of.
//
// NOTE: ONE CHOICE, NOT THREE SWITCHES (batch 850). The three styles all occupy
// the same layer of sky, so drawing more than one of them at once would draw them
// on top of each other, and the cost of each is paid per sky pixel - three at once
// is three times the most expensive thing in this pack's sky. A player asking for
// clouds is asking for one kind of cloud.
//
// NOTE: NUMBERS, NOT WORDS (batch 851). Iris's option list is a list of NUMBERS; a
// word list is not one, and the menu shows the raw word instead of a translated
// label. The labels are in lang/*.lang as value.VOLUMETRIC_CLOUD_STYLE.N.
//
// 0 = off, 1 = blocky, 2 = realistic, 3 = fantasy.
#define VOLUMETRIC_CLOUD_STYLE 2 // [0 1 2 3]

// How fast the layer drifts, as a multiplier on the same wind the planar clouds
// move with, so that the two agree if both are on.
//
// NOTE: SHARED BY ALL THREE STYLES (batch 852). It is a multiplier on a wind that
// is the same wind whatever the clouds are made of, so it means the same thing in
// each - unlike HEIGHT and THICKNESS, which are in blocks and differ by an order
// of magnitude between a 192-block blocky layer and a 2000-block realistic one.
#define VOLUMETRIC_CLOUD_SPEED 0.5 // [0.0 0.25 0.5 1.0 1.5 2.0]

// ---------------------------------------------------------------------------
// The blocky style: a deck of cube-shaped cells.
// ---------------------------------------------------------------------------

// How big one cloud is, in blocks: the size of a cell, and the size the noise
// pattern is stretched to, so it moves both how chunky the cubes are and how
// large the masses they form are.
//
// NOTE: This one only means anything for the BLOCKY style - the other two have no
// cells. Iris cannot hide an option depending on another option's value, so it
// stays on the shared page and the menu text says what it applies to.
#define VOLUMETRIC_CLOUD_BLOCKY_CELL_SIZE 24 // [8 12 16 20 24 32 48]

// The layer is CLOUD thickness blocks tall, and its bottom sits at the same
// height Minecraft's own clouds do in 1.18 and up, so that turning the vanilla
// clouds back on puts them in the same place.
#define VOLUMETRIC_CLOUD_BLOCKY_THICKNESS 12 // [4 6 8 12 16 20 24]
#define VOLUMETRIC_CLOUD_BLOCKY_HEIGHT 192 // [128 160 192 224 256]

// How cloudy the sky is, from a nearly empty sky at the bottom to an overcast
// one at the top. 0.5 is where the layer was tuned.
//
// The weather thickens the layer on its own whatever this is set to, but it
// does so slowly - see the note on wetness in volumetric.glsl - so a change of
// weather takes a while to show up in the clouds, which is what makes it read as
// weather rather than as a switch being flipped.
#define VOLUMETRIC_CLOUD_BLOCKY_COVERAGE 0.5 // [0.0 0.1 0.2 0.3 0.4 0.5 0.6 0.7 0.8 0.9 1.0]

// ---------------------------------------------------------------------------
// The realistic style: a deep layer of noise-built cumulus.
// ---------------------------------------------------------------------------

// ⚠️ THE DEFAULTS ARE NOT SUNDIAL'S ANY MORE (batch 857), and the reason is
// arithmetic rather than taste.
//
// Sundial's layer sits at 2000 blocks and is 3000 thick. A sixteen-step march
// through it takes steps of 188 blocks looking straight up and 2015 near the
// horizon, while the detail field's finest octave is 32.6 blocks across - so the
// detail was never sampled, only aliased. Measured: 0.016 to 0.174 steps per
// feature, against the 2.0 that resolving it needs.
//
// No step policy fixes that, because the layer's floor is 2000 blocks away: a
// distance-relative step is already 339 blocks at 20 degrees by the time the ray
// reaches the layer. What fixes it is the layer's SIZE. At 500 blocks up and 200
// thick the same sixteen steps are 11.7 blocks looking up and 34.3 at 20 degrees,
// which resolves the detail where the eye is and the base field everywhere.
//
// NOTE: THIS IS BLISS'S SCALE, NOT SUNDIAL'S. Bliss's layers are 250 and 500
// blocks up and 100 and 200 thick (settings.glsl:157-166), with ten to fifteen
// march steps. A low thin deck is what makes a short march affordable, and it is
// also what a player actually sees: a cumulus deck at 500 blocks is overhead,
// where one at 2000 is a distant ceiling.
//
// ⚠️ THE RANGES STILL REACH SUNDIAL'S NUMBERS, so a player who wants the old look
// can have it - the march will alias there, which is the trade the option makes.
#define VOLUMETRIC_CLOUD_REALISTIC_HEIGHT 800 // [200 250 300 400 500 600 700 800 900 1000 1200 1400 1800 2000 2400 2800 3000]
#define VOLUMETRIC_CLOUD_REALISTIC_THICKNESS 1000 // [80 100 120 150 200 250 300 400 500 600 800 1000 1500 2000 3000]
#define VOLUMETRIC_CLOUD_REALISTIC_COVERAGE 0.3 // [0.0 0.1 0.2 0.3 0.4 0.5 0.55 0.6 0.65 0.7 0.72 0.74 0.76 0.78 0.8 0.82 0.84 0.86 0.88 0.9 0.92 0.94 0.96 0.98 1.0]

// How far a full rain pushes this style's cloud threshold down, in the octave sum's units.
// Larger means the deck thickens more when it rains; 0.0 turns the weather off entirely.
//
// NOTE: ONE PER NOISE STYLE (2026-11-27), not one for both. A fantasy cloud is drawn rather
// than grown and its layer is 400 thick against the realistic one's 1,000, so the amount it
// should gain in rain is a separate judgement - and the author tunes the two by eye.
//
// NOTE: 0.10 IS MEASURED, not chosen: at coverage 0.4 on the shipped field this takes the
// cloud from 39.4% of the sky to 87.4% at full rain. The ladder and the method are in the
// note above CLOUD_RAIN in cloud_density.glsl. Values from 0.15 up already read as a solid
// lid, which is what the planar clouds' own 0.25 shift is for and is too much for a layer
// that also has a thickness.
#define VOLUMETRIC_CLOUD_REALISTIC_RAIN_SHIFT 0.15 // [0.0 0.02 0.04 0.06 0.08 0.10 0.12 0.15 0.20 0.25]

// How many layers of noise the cloud's SHAPE is built from, and how many more
// carve detail into it.
//
// NOTE: TWO NUMBERS, NOT ONE (batch 853), and the split is the whole of what makes
// a realistic cloud read as one. The base octaves decide where there is cloud at
// all - they are the masses, and they are sampled at the layer's own scale. The
// detail octaves are sampled several times finer and only ever REMOVE cloud, which
// is what gives an edge its raggedness without moving the mass. Summing five
// octaves at one scale instead gives a field that is equally detailed everywhere,
// which reads as fog rather than as a cloud.

// How many steps the view ray takes through the layer, and how many the light ray
// takes towards the sun.
//
// NOTE: The view count is the cost control and the light count is the shape of the
// shading: too few light steps and a cloud is lit the same all the way through,
// which is the difference between a cumulus and a grey blob.
//
// ⚠️ THE VIEW COUNT IS A CAP NOW, NOT A DIVISOR (batch 857). It used to be the
// number the segment was divided by, so every ray took exactly this many steps
// whatever it crossed. It is now the most steps a ray may take, and the step
// itself is walked in equal steps over the remaining segment (b1026) - see
// CLOUD_TARGET_STEP and volumetric.glsl. A ray
// that leaves the layer early stops early, so the shallow angles cost less than
// the cap rather than more.
#define VOLUMETRIC_CLOUD_REALISTIC_STEPS 24 // [4 5 6 7 8 9 10 12 14 16 18 20 22 24 26 28 30 34 38 42 46 50]
#define VOLUMETRIC_CLOUD_REALISTIC_LIGHT_STEPS 6 // [1 2 3 4 5 6 7 8 10 12]

// How fast the view ray's step grows with distance from the camera.
//
// NOTE: A FIXED STEP CANNOT WORK, and the reason is the layer's shape rather than
// its size. A ray looking straight up crosses the layer's thickness; one five
// degrees above the horizon crosses eleven times that. Dividing the segment by a
// fixed step count makes the step a function of the angle, so the samples are
// coarse exactly where the ray is long - which is where the eye is looking.
//
// Growing the step with distance puts the fine samples near the camera and the
// coarse ones far away, which is where the detail stops mattering.
//
// 0.02 is what resolves the detail field's finest octave looking up (2.78 steps
// per feature) and the base field's finest from ten degrees up. Measured in
// _chain/_team_bfog/cloud_sampling_857.py.
// b1026: STEP_GROWTH and MIN_STEP retired - the march is now equal-step over the
// remaining segment (see volumetric.glsl). Target step in blocks, tied to the
// shipped density-cell scale; the STEPS option remains the count cap.
#define CLOUD_TARGET_STEP 64.0

// The smallest step the view ray may take, in blocks.
//
// NOTE: THIS IS A FLOOR ON THE STEP, NOT A TARGET. It exists so that a ray that
// enters the layer very close to the camera - which happens when the player flies
// into the deck - does not take thousands of sub-block steps. At the shipped layer
// height it is never reached, because the layer's floor is 500 blocks away and
// `distance * growth` is already 10 blocks there.

// How much of the screen the cloud march covers.
//
// NOTE: THE PASS'S RESOLUTION (batch 1014, wired up in 1015). 0 is full, 1 is half
// in each axis and 2 is a third: the pass in /program/post/cloud_march.fsh runs at
// that scale and writes colortex15, and deferred2 upsamples it back to the frame
// with a depth-weighted filter. Half is a quarter of the march's pixels, a third is
// a ninth, and the price is a softer cloud edge.
//
// ⚠️ IT IS A LOAD-TIME DIRECTIVE. `size.buffer.colortex15` in shaders.properties
// is read when the pack loads, so changing this reloads the pack - the same
// behaviour VOLUMETRIC_FOG_FULL_RES has, for the same reason: a buffer's size is
// not something the loader re-reads between frames.
//
// NOTE: NUMBERS, NOT WORDS (the rule from batch 851), because shaders.properties
// tests the value with `#if`. 0 = full, 1 = half, 2 = a third.
#define VOLUMETRIC_CLOUD_RESOLUTION 1 // [0 1 2]

// Whether the march's first sample is offset per frame as well as per pixel.
//
// NOTE: THIS IS THE SWITCH THAT DECIDES WHETHER THE NOISE SETTLES (batch 857).
// With it off the dither is Bayer8 of the pixel alone, which is the same value at
// the same pixel every frame - so a temporal filter averages the same offset
// rather than a sequence of different ones, and the aliasing is permanent. With it
// on the offset walks with the frame, and the filter converges to the mean.
//
// ⚠️ IT IS AN OPTION RATHER THAN ALWAYS-ON because a player with the temporal
// resolve turned off would see the dither move as flicker. The pack cannot ask
// whether that resolve is on - the `TAA` macro is defined in lib/taa.glsl, which
// this program does not include - so the player is asked instead.
//
// ⚠️ A BOOLEAN SINCE 2026-11-27, not a 0/1 value list. The interface asked for a switch,
// and a boolean is the shape the loader actually has for one: `#define NAME` is on,
// `//#define NAME` is off. The reader at the march tests it with `#ifdef`, which is also
// what the loader requires before it will show the row at all.
#define VOLUMETRIC_CLOUD_DITHER

// Whether the cloud layer keeps a temporal history of its own.
//
// ⚠️ THIS IS THE CLOUD'S OWN ACCUMULATION, NOT THE SCENE'S (batch 1020).
// composite1 resolves the frame temporally anyway; what this adds is a second,
// private history for the layer, in colortex11, written and read by deferred2
// alone (its body is /program/post/cloud_composite.fsh). The two are decoupled on
// purpose, and the reason is a test that cannot see this content.
//
// WHY THEY HAVE TO BE. The scene resolve clamps its history against the 3x3
// neighbourhood of the current frame (TAA_CLAMP). b1015 moved the cloud's dither
// from one pixel to 2-3 pixel blocks, and the layer is marched at half or a third
// of the screen, so at a third ONE CLOUD TEXEL IS 3x3 SCREEN PIXELS: the resolve's
// whole window is one cloud sample, the deviation is zero, the clamp collapses to
// that sample and the layer's history is cut away every frame. Measured in b1017
// as clamp/noise 5.15 -> 3.31. Both reference packs keep the cloud out of the
// scene clamp; this is the same separation, on a buffer this pass can fill itself.
//
// ON, deferred2 accumulates the layer at CLOUD_HISTORY_STRENGTH with no variance
// clamp at all, because the clamp is the one thing that provably does not work
// here. The price is the trail: wind is not in the reprojection, so a moving edge
// is dragged for about those five frames, which is why the strength is short. OFF,
// the layer is composited from the current frame exactly as b1017 did - noisier,
// and no trail. The buffer is written either way: a target nothing writes holds
// driver memory, and that is what the accumulation would read back if the option
// came on.
//
// ⚠️ A BOOLEAN, so `#define NAME` is on and `//#define NAME` is off: the same
// form as VOLUMETRIC_CLOUD_DITHER above, and the reader in deferred2's program
// tests it with #ifdef, which is what the loader needs before it shows the row.
#define CLOUD_HISTORY

// How large the cloud masses are. This is a multiplier on the noise's frequency,
// so larger is bigger clouds and fewer of them.
#define VOLUMETRIC_CLOUD_REALISTIC_SCALE 1.0 // [0.25 0.4 0.5 0.6 0.7 0.8 0.9 1.0 1.1 1.2 1.4 1.7 2.0 2.4 3.0 4.0]

// ⚠️ THE OCTAVE OPTIONS ARE BACK (batch 861), AND THEY WERE DELETED ON A MISREADING.
// Batch 859 replaced the 2D noise with a 64-cubed volume and deleted the octave
// options on the theory that baking the octaves into the texture made them fixed.
// It does not: a volume fixes the FREQUENCIES INSIDE IT, not how many times the
// volume is read, and the read count is what these options are. Sundial's own loop
// reads the SAME texture every iteration and only changes the coordinate.
//
// NOTE: WHAT EACH ONE DOES, because they are not interchangeable:
//
//   OCTAVES   how many times the volume is read. 1 is a single read - the field
//             batch 860 shipped - and each extra read adds a finer scale.
//   SCALE     how much finer each read is than the last. X and Z scale together; the
//             first read's height is sharpened on its own, see CLOUD_READ_FIRST_OCTAVE_Y
//             in cloudTexture.glsl.
//   FADE      how much weight each read carries, relative to the one before it.
//   TWIST     how far each read is rotated about the vertical. ⚠️ THIS IS THE ONE
//             THAT BREAKS THE REPEAT: the volume tiles every 1600 blocks, and three
//             reads at different angles share no translation symmetry, so the sum
//             has no period there. Set it to 0 and the measured repeat goes back up.
//
// ⚠️ THE COST IS ONE VOLUME READ PER OCTAVE PER SAMPLE, so at the shipped sixteen-step
// march the octave reads alone are sixteen more per pixel per octave: 48 at 3, 80 at the
// default of 5, and 128 at the option's maximum of 8. The light march pays for 2 octaves
// only. Raise this and watch the frame time.
#define VOLUMETRIC_CLOUD_REALISTIC_OCTAVES 4 // [1 2 3 4 5 6 7 8]
// ⚠️ SCALE AND FADE WERE THE INSTRUMENT'S VALUES (2.35 / 0.85) WHEN THE READ WAS PORTED
// IN b885; the author re-tuned the fade to 0.65 and the scale to 2.6, and in b1013 set the
// scale back to 2.35 with five octaves - which is the pair they are shipped at now. The READ
// is still the instrument's and cannot be slid; these two can, and the four acceptance
// criteria are the instrument's own construction, so moving them moves the pack away from
// what the criteria measure. 2.35 was NOT in the value list and was added to it - a default
// that its own list does not offer is the failure the profile audit catches.
#define VOLUMETRIC_CLOUD_REALISTIC_OCTAVE_SCALE 2.35 // [2.0 2.2 2.35 2.4 2.6 2.8 3.0 3.2 3.4]
#define VOLUMETRIC_CLOUD_REALISTIC_OCTAVE_FADE 0.65 // [0.0 0.15 0.25 0.35 0.45 0.55 0.65 0.75 0.85 1.0]
#define VOLUMETRIC_CLOUD_REALISTIC_OCTAVE_TWIST 0.61 // [0.0 0.26 0.44 0.61 0.79 1.05 1.31 1.57]

// How solid the cloud is, as a multiplier on how much light one block of it takes
// away. Higher is more opaque and less see-through.
#define VOLUMETRIC_CLOUD_REALISTIC_DENSITY 20.0 // [0.01 0.02 0.04 0.08 0.12 0.16 0.2 0.3 0.4 0.6 0.8 1.0 1.2 1.4 1.7 2.0 2.4 2.8 3.2 3.6 4.0 4.5 5.0 6.0 7.0 8.0 10.0 12.0 14.0 17.0 20.0 25.0 30.0 35.0 40.0 50.0 60.0 70.0 80.0 90.0 100.0]

// How far out the layer stays at full strength, in blocks.
//
// NOTE: THIS IS A LENGTH, NOT A CUT (batch 855). A sample this far away is at 1/e
// of its brightness, and the march stops paying at about three times it. Before
// this batch the layer was truncated at a fixed distance and the whole column was
// dimmed by one number chosen from where the ray entered - which is what put a
// horizontal band across the sky at 3.7 to 9.3 degrees of elevation.
//
// ⚠️ THE BAND'S WIDTH IS THIS NUMBER. Raising it pushes the band towards the
// horizon and makes it narrower, at the cost of marching further; lowering it
// does the opposite. There is no value that removes the band, because the band is
// the fade itself - what batch 855 removed is the STEP at its edge, not the fade.
//
// ⚠️ AND IT SHRANK WITH THE LAYER (batch 857), from 30000 to 8000. The fade is
// measured from the camera, and the layer's floor moved from 2000 blocks to 500 -
// so the same 30000 would have left the deck at 96% brightness a degree above the
// horizon, which is not a fade at all. At 8000 the layer is at 0.54 of full
// brightness five degrees up and 0.06 at one degree, which is a horizon.
#define VOLUMETRIC_CLOUD_REALISTIC_FADE 8000 // [2000 3000 4000 5000 6000 8000 10000 12000 14000 16000 18000 20000 24000 28000 32000 40000 50000 60000]

// ---------------------------------------------------------------------------
// The fantasy style: the same construction, drawn rather than photographed.
// ---------------------------------------------------------------------------

// NOTE: THERE IS NO REFERENCE FOR THIS ONE, so these are chosen rather than
// copied. The layer sits between the other two so that the menu reads sensibly,
// and the numbers will be tuned against a picture rather than against a pack.
#define VOLUMETRIC_CLOUD_FANTASY_HEIGHT 800 // [200 300 400 500 600 700 800 1000 1200 1500 1800 2000]
#define VOLUMETRIC_CLOUD_FANTASY_THICKNESS 1000 // [100 150 200 250 300 400 500 600 800 1000 1200 1500]
#define VOLUMETRIC_CLOUD_FANTASY_COVERAGE 0.2 // [0.0 0.1 0.2 0.3 0.4 0.5 0.55 0.6 0.65 0.7 0.75 0.8 0.85 0.9 0.95 1.0]

// The fantasy style's rain increment - see the realistic one for what it is and how the
// default was measured. Separate because the two styles are tuned by eye against different
// pictures, not because the mechanism differs.
#define VOLUMETRIC_CLOUD_FANTASY_RAIN_SHIFT 0.20 // [0.0 0.02 0.04 0.06 0.08 0.10 0.12 0.15 0.20 0.25]

// NOTE: ONE BASE OCTAVE, NOT FIVE, and the detail layer defaults to OFF. That is
// the difference between the two styles stated as numbers: a realistic cloud is
// built from enough noise to have its own weather - five octaves since b1013 - and a
// fantasy one is built from as little as will hold a silhouette together, because the
// silhouette is the point. Turning DETAIL up gives it the same raggedness the realistic style has,
// which is available but is not what the style is for.

#define VOLUMETRIC_CLOUD_FANTASY_STEPS 24 // [4 6 8 10 12 14 16 18 20 24 28 32 40 48 56 64]
#define VOLUMETRIC_CLOUD_FANTASY_LIGHT_STEPS 4 // [1 2 3 4 5 6 7 8 10 12]

#define VOLUMETRIC_CLOUD_FANTASY_SCALE 1.0 // [0.25 0.4 0.5 0.6 0.7 0.8 0.9 1.0 1.1 1.2 1.4 1.7 2.0 2.4 3.0 4.0]

// The same four numbers as the realistic style's, and they mean the same thing - see
// the note there. Only the defaults differ: a fantasy cloud is built from fewer
// octaves because its silhouette is drawn rather than grown.
#define VOLUMETRIC_CLOUD_FANTASY_OCTAVES 2 // [1 2 3 4 5 6 7 8]
#define VOLUMETRIC_CLOUD_FANTASY_OCTAVE_SCALE 2.2 // [2.0 2.2 2.4 2.6 2.8 3.0 3.2 3.4]
#define VOLUMETRIC_CLOUD_FANTASY_OCTAVE_FADE 0.65 // [0.0 0.15 0.25 0.35 0.45 0.55 0.65 0.75 0.85 1.0]
#define VOLUMETRIC_CLOUD_FANTASY_OCTAVE_TWIST 0.61 // [0.0 0.26 0.44 0.61 0.79 1.05 1.31 1.57]
#define VOLUMETRIC_CLOUD_FANTASY_DENSITY 20.0 // [0.01 0.02 0.04 0.08 0.12 0.16 0.2 0.3 0.4 0.6 0.8 1.0 1.2 1.4 1.7 2.0 2.4 2.8 3.2 3.6 4.0 4.5 5.0 6.0 7.0 8.0 10.0 12.0 14.0 17.0 20.0 25.0 30.0 35.0 40.0 50.0 60.0 70.0 80.0 90.0 100.0]

// The same length as the realistic style's, for the same reason - see the note on
// VOLUMETRIC_CLOUD_REALISTIC_FADE. It is a separate option rather than a shared one
// because the two layers sit at different heights, and a fade measured from the
// camera means something different for a layer 600 blocks up than for one at 2000.
#define VOLUMETRIC_CLOUD_FANTASY_FADE 12000 // [2000 3000 4000 5000 6000 8000 10000 12000 14000 16000 18000 20000 24000 28000 32000 40000 50000 60000]

// How hard the edge between sky and cloud is.
//
// NOTE: THIS IS THE "HARD CUT" THE STYLE IS FOR. At 0.0 the edge is spread over the
// same width the realistic style uses, which gives a soft cumulus; at 1.0 it is a
// step, and the cloud is a shape with a drawn boundary rather than a body of gas.
// It is a fraction of the realistic edge width rather than a width of its own, so
// that the two styles' edges start from the same place.
#define VOLUMETRIC_CLOUD_FANTASY_HARDNESS 1.0 // [0.0 0.1 0.2 0.3 0.4 0.5 0.6 0.7 0.8 0.9 1.0]

// How strongly the cloud is outlined where it is thin.
//
// NOTE: AN OUTLINE IS A PROPERTY OF THE SILHOUETTE, NOT OF THE LIGHTING, which is
// why it is here with the shape rather than with the lighting options. What it
// darkens is the shell of the cloud - the part where the density is on its way up
// from nothing - so the boundary reads as a line drawn round the shape. 0.0 turns
// it off and leaves the style as a hard-edged cumulus.
#define VOLUMETRIC_CLOUD_FANTASY_OUTLINE 1.0 // [0.0 0.1 0.2 0.3 0.4 0.5 0.6 0.7 0.8 0.9 1.0]

// ---------------------------------------------------------------------------
// Lighting, shared by all three styles.
// ---------------------------------------------------------------------------

// The Henyey-Greenstein anisotropy the realistic and fantasy styles scatter with.
//
// NOTE: THE BLOCKY STYLE DOES NOT USE THIS, and that is deliberate rather than an
// oversight. Its direct light is a flat value (CLOUD_BLOCKY_PHASE_FLAT in
// volumetric.glsl) because a phase function there made the light jump by a factor
// of forty when the sun handed over to the moon - the two sit in different parts
// of the sky, so the angle reverses rather than drifting. The two newer styles
// have a light march that already varies with the sun's position, so a phase
// function adds to them instead of fighting them.
//
// 0.0 is isotropic, which is the "no phase function" case; positive values
// forward-scatter, so the cloud is brighter when the sun is behind it.
#define CLOUD_PHASE_G 0.6 // [0.0 0.1 0.2 0.3 0.4 0.5 0.6 0.7 0.8 0.9]

// NOTE: `VOLUMETRIC_CLOUD_DETAIL_WEIGHT` WAS DELETED HERE (2026-11-27), not by accident
// and not because it was harmless: nothing has read it since the detail moved into
// `CLOUD_DETAIL_STRENGTH` (a constant in cloud_density.glsl), so it was a slider that
// moved no pixel. It sat on the menu for several batches looking like the control for
// the cloud's eroded edge. The erosion is now `CLOUD_DETAIL_STRENGTH` and is not an
// option, which is the honest state - a knob that cannot change anything is worse than
// no knob, because it teaches the player that the menu does not work.

// ---------------------------------------------------------------------------
// Where the layer is, for whichever style is selected.
// ---------------------------------------------------------------------------
//
// NOTE: THESE ARE THE ONE PLACE THAT KNOWS WHICH STYLE IS WHICH. Everything that
// needs the layer's geometry - the sky march, the light march inside it, the
// screen-space shadow pass and the surface programs' shadow - asks these rather
// than reading an option, because reading an option directly is how the shadow
// came to be cast by a layer 192 blocks up while the clouds were somewhere else
// (batch 844).
//
// NOTE: They are functions rather than constants so that a program which never
// calls one does not compile it, and so that the style test happens once per call
// rather than once per option.

// The bottom of the layer, in world Y.
float CloudLayerBottom() {
	#if VOLUMETRIC_CLOUD_STYLE == 2
		return float(VOLUMETRIC_CLOUD_REALISTIC_HEIGHT);
	#elif VOLUMETRIC_CLOUD_STYLE == 3
		return float(VOLUMETRIC_CLOUD_FANTASY_HEIGHT);
	#else
		return float(VOLUMETRIC_CLOUD_BLOCKY_HEIGHT);
	#endif
}

// How deep the layer is, in blocks.
float CloudLayerThickness() {
	#if VOLUMETRIC_CLOUD_STYLE == 2
		return float(VOLUMETRIC_CLOUD_REALISTIC_THICKNESS);
	#elif VOLUMETRIC_CLOUD_STYLE == 3
		return float(VOLUMETRIC_CLOUD_FANTASY_THICKNESS);
	#else
		return float(VOLUMETRIC_CLOUD_BLOCKY_THICKNESS);
	#endif
}

// The top of the layer, in world Y.
float CloudLayerTop() {
	return CloudLayerBottom() + CloudLayerThickness();
}

// Where the layer starts fading out towards the horizon, and where it is gone.
//
// NOTE: THE DISTANCES SCALE WITH THE LAYER, and they have to. A fade that starts at
// 3000 blocks is right for a deck 192 blocks up, because that is where the sight
// line has crossed enough of it to be worth fading; the same number on a layer
// 2000 blocks up would fade the clouds out while they were still overhead. Sundial
// fades its realistic layer at 30000, which is the same ratio.
//
// ⚠️ THE TWO NOISE STYLES NO LONGER USE THESE AS A CUT (batch 855). They are the
// scale of the per-sample fade now - see CloudFadeDistance - and the blocky style
// still uses them the old way, because a twelve-block deck has no depth to fade
// through and one number for the whole column is the right answer there.
float CloudFadeStart() {
	#if VOLUMETRIC_CLOUD_STYLE == 2
		return 12000.0;
	#elif VOLUMETRIC_CLOUD_STYLE == 3
		return 4000.0;
	#else
		return 3000.0;
	#endif
}

float CloudFadeEnd() {
	#if VOLUMETRIC_CLOUD_STYLE == 2
		return 30000.0;
	#elif VOLUMETRIC_CLOUD_STYLE == 3
		return 12000.0;
	#else
		return 7000.0;
	#endif
}

// The distance over which a sample of the noise styles fades out, in blocks.
//
// NOTE: THIS IS THE OPTION, AND IT IS THE SAME NUMBER CloudFadeEnd RETURNS FOR THE
// REALISTIC STYLE (batch 855). The two are not merged into one function because
// they answer different questions: CloudFadeEnd is where the blocky layer stops
// being drawn, and this is the e-folding distance of the noise styles' fade. They
// happen to share a default, and the option is what the player moves.
//
// ⚠️ IT IS A LENGTH, NOT A CUT. A sample at this distance is at 1/e of its
// brightness; a sample at three times it is at 5%, which is where the march stops
// paying. Nothing is truncated at a fixed distance any more, which is what put a
// horizontal band across the sky - see the note on NoiseClouds in volumetric.glsl.
float CloudFadeDistance() {
	#if VOLUMETRIC_CLOUD_STYLE == 2
		return float(VOLUMETRIC_CLOUD_REALISTIC_FADE);
	#elif VOLUMETRIC_CLOUD_STYLE == 3
		return float(VOLUMETRIC_CLOUD_FANTASY_FADE);
	#else
		return 7000.0;
	#endif
}

// The radius of the planet the layer is wrapped around, in blocks.
//
// NOTE: THIS PACK HAS NO ATMOSPHERE MODEL AND SO NO EARTH RADIUS OF ITS OWN, and
// the number is Sundial's (libs/Atmosphere.glsl:9). It is not a physical claim
// about the world - it is the curvature the layer is drawn with, and the only
// thing it decides is how far away the horizon is. At 6371 km the layer's own
// horizon sits about 176 km out, which is past any render distance, so what the
// player sees is the fade rather than the curve. A smaller radius would bend the
// deck visibly and is not what this style is for.
//
// ⚠️ IT IS A CONSTANT RATHER THAN AN OPTION ON PURPOSE. A player who could move it
// would be moving the horizon, and every distance in the layer is measured against
// it. Sundial does the same.
const float CLOUD_PLANET_RADIUS = 6371000.0;

// The radius of the layer's floor and of its ceiling, in blocks from the planet's
// centre.
//
// NOTE: THE LAYER IS A SHELL BETWEEN THESE TWO, not a slab between two heights
// (batch 855). The difference is not cosmetic: a slab's far edge is a straight
// line across the sky, and the only way to end it is to cut it, which is what the
// old tExit clamp did. A shell ends by itself, because a ray that leaves the
// planet's surface at a shallow angle meets the shell at a finite distance and
// then leaves it again.
float CloudShellInner() {
	return CLOUD_PLANET_RADIUS + CloudLayerBottom();
}

float CloudShellOuter() {
	return CLOUD_PLANET_RADIUS + CloudLayerTop();
}

// How much light one block of full-density cloud takes away.
//
// NOTE: THE THREE NUMBERS ARE NOT COMPARABLE, and that is the point of putting them
// behind one accessor. The blocky layer is twelve blocks thick, so 0.55 per block
// is what makes a solid cell read as a solid cloud. The realistic layer is three
// thousand blocks thick, so the same number would make it opaque within two blocks
// and the whole deck would be a wall. Its value is derived from Sundial's
// CLOUD_REALISTIC_SAMPLE_DENSITY - 0.001 per block per unit of density, times the
// same 1.44269502 that converts between base 2 and base e - so that the DENSITY
// option means the same thing here as it does there.
float CloudExtinction() {
	#if VOLUMETRIC_CLOUD_STYLE == 2
		return 0.001 * VOLUMETRIC_CLOUD_REALISTIC_DENSITY * 1.44269502;
	#elif VOLUMETRIC_CLOUD_STYLE == 3
		return 0.001 * VOLUMETRIC_CLOUD_FANTASY_DENSITY * 1.44269502;
	#else
		return 0.55;
	#endif
}

// The size of one blocky cell, in blocks. Only the blocky style has cells; the
// other two return the same number so that a caller which does not branch on the
// style still gets something finite.
float CloudCellSize() {
	return float(VOLUMETRIC_CLOUD_BLOCKY_CELL_SIZE);
}

// Whether the selected style is the blocky one, which is the only one whose field
// is quantised to a grid.
bool CloudStyleIsBlocky() {
	#if VOLUMETRIC_CLOUD_STYLE == 2 || VOLUMETRIC_CLOUD_STYLE == 3
		return false;
	#else
		return true;
	#endif
}

// Which of the two marches to compile.
//
// NOTE: THIS IS NOT THE SAME QUESTION AS CloudStyleIsBlocky ABOVE, and the
// difference is the whole reason it exists (batch 853). That function answers at
// RUNTIME, which is right for a caller that has to branch on the style anyway.
// These two macros answer at COMPILE TIME, which is what the march needs: the
// blocky march and the noise march are different code, and compiling both into
// the one program that draws the sky would cost every player three times the most
// expensive thing in the pack's sky whatever style they picked.
//
// NOTE: The test is `== 2 || == 3` rather than `== 1` on purpose. An undefined
// style means the player chose OFF, and OFF has to fall into the blocky branch -
// not into neither - because the dispatcher's `#else` is the blocky one and a
// function that is called but never defined does not compile.
#if VOLUMETRIC_CLOUD_STYLE == 2 || VOLUMETRIC_CLOUD_STYLE == 3
	#define CLOUD_STYLE_NOISE
#else
	#define CLOUD_STYLE_BLOCKY
#endif

// Where a ray meets the layer's shell, as two distances along it.
//
// NOTE: THIS IS THE ONE PIECE OF GEOMETRY THE NOISE STYLES NEED AND THE BLOCKY ONE
// DOES NOT (batch 855). A blocky cell is a cube in a slab, and a slab's entry and
// exit are two divisions. A shell's are the roots of a quadratic, and the reason
// to pay for them is that a shell has a far edge of its own - see the note in
// NoiseClouds.
//
// `origin` is the camera's position measured from the planet's centre, `direction`
// is the ray as a unit vector, and the two radii are CloudShellInner/Outer. The
// result is written through the out parameters and the return value says whether
// the ray meets the shell at all.
//
// ⚠️ THERE ARE THREE CASES AND THE FIRST VERSION OF THIS FUNCTION HANDLED ONE.
// Where the camera is decides which roots bound the span, and the three answers
// are not the same expression:
//
//   camera below the floor   the span is [farInner, farOuter] - the ray has to
//                            climb to the floor before it is in the layer.
//   camera inside the shell  the span starts at the camera and ends at whichever
//                            comes first, the floor's near root or the ceiling's
//                            far root.
//   camera above the ceiling the span is [nearOuter, nearInner] when the ray
//                            reaches the floor, and [nearOuter, farOuter] when it
//                            does not.
//
// The first version used `max(nearInner, nearOuter)` to `farInner` for all three.
// That is right for a camera below the layer and wrong for the other two: above
// the layer it returned a span entirely BEHIND the camera, so the deck vanished
// when the player flew over it. The three branches below are the correction, and
// they were checked against a brute-force walk of the same ray at four camera
// heights and ten elevations each - see _chain/_team_bfog/cloud_shell_855.py.
//
// NOTE: THE QUADRATIC IS SOLVED IN THE FORM THAT DOES NOT LOSE PRECISION. `b` is
// the dot product of two vectors of length ~6.4e6, so it is ~4e13 and its square
// is ~1.6e27 - past the 2^24 where a float stops counting in ones, but the
// subtraction `b*b - c` is between two numbers of the same magnitude, which is the
// case where the naive form is fine. The form that loses precision is the one that
// subtracts two nearly equal roots, and that is not what happens here: the roots
// are the near and far sides of a shell, which are far apart.
bool CloudShellSpan(vec3 origin, vec3 direction, out float enter, out float exit) {
	enter = 0.0;
	exit = 0.0;

	float b = dot(origin, direction);
	float originSquared = dot(origin, origin);

	float innerRadius = CloudShellInner();
	float outerRadius = CloudShellOuter();

	// The ceiling. A ray that misses it cannot see the layer at all.
	float discriminantOuter = b * b - (originSquared - outerRadius * outerRadius);

	if (discriminantOuter < 0.0) {
		return false;
	}

	float rootOuter = sqrt(discriminantOuter);
	float nearOuter = -b - rootOuter;
	float farOuter = -b + rootOuter;

	// The floor. A ray that misses it is either below the layer and never reaching
	// it, or above it and never coming down to it.
	float discriminantInner = b * b - (originSquared - innerRadius * innerRadius);

	float nearInner = 0.0;
	float farInner = 0.0;
	bool meetsFloor = discriminantInner >= 0.0;

	if (meetsFloor) {
		float rootInner = sqrt(discriminantInner);
		nearInner = -b - rootInner;
		farInner = -b + rootInner;
	}

	if (originSquared < innerRadius * innerRadius) {
		// Below the floor: the layer starts where the ray climbs out of the floor's
		// sphere.
		if (!meetsFloor) {
			return false;
		}

		enter = farInner;
		exit = farOuter;
	} else if (originSquared <= outerRadius * outerRadius) {
		// Inside the shell: it starts at the camera.
		enter = 0.0;
		exit = farOuter;

		// NOTE: THE FLOOR'S NEAR ROOT IS AHEAD ONLY WHEN THE RAY IS GOING DOWN, and
		// that is the case where the layer ends at the floor rather than at the
		// ceiling.
		if (meetsFloor && nearInner > 0.0) {
			exit = min(exit, nearInner);
		}
	} else {
		// Above the ceiling: the layer starts where the ray enters the ceiling.
		enter = nearOuter;
		exit = farOuter;

		if (meetsFloor && nearInner > nearOuter) {
			exit = min(exit, nearInner);
		}
	}

	// NOTE: THE EXIT MUST BE IN FRONT OF THE CAMERA, and that is not implied by
	// `exit > enter` when the entry is clamped to zero - a ray pointing away from
	// the layer has both roots behind it.
	if (exit <= enter || exit <= 0.0) {
		return false;
	}

	return true;
}

#endif // CLOUD_SHAPE_INCLUDED
