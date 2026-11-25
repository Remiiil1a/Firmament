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
#define VOLUMETRIC_CLOUD_STYLE 1 // [0 1 2 3]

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

// NOTE: THE DEFAULTS ARE SUNDIAL'S, which is the reference this style was built
// against (libs/Cloud.glsl, CLOUD_TYPE == 2). Its layer sits at 2000 blocks and is
// 3000 thick, which is why these cannot share the blocky style's options: the two
// differ by an order of magnitude in every dimension.
#define VOLUMETRIC_CLOUD_REALISTIC_HEIGHT 2000 // [500 600 700 800 900 1000 1200 1400 1800 2000 2200 2400 2800 3000 3400 3800 4200 4600 5000]
#define VOLUMETRIC_CLOUD_REALISTIC_THICKNESS 3000 // [500 600 700 800 900 1000 1200 1400 1800 2000 2200 2400 2800 3000 3400 3800 4200 4600 5000]
#define VOLUMETRIC_CLOUD_REALISTIC_COVERAGE 0.6 // [0.0 0.1 0.2 0.3 0.4 0.5 0.55 0.6 0.65 0.7 0.72 0.74 0.76 0.78 0.8 0.82 0.84 0.86 0.88 0.9 0.92 0.94 0.96 0.98 1.0]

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
#define VOLUMETRIC_CLOUD_REALISTIC_OCTAVES 3 // [0 1 2 3 4 5 6 7 8 9 10]
#define VOLUMETRIC_CLOUD_REALISTIC_DETAIL 2 // [0 1 2 3 4 5]

// How many steps the view ray takes through the layer, and how many the light ray
// takes towards the sun.
//
// NOTE: The view count is the cost control and the light count is the shape of the
// shading: too few light steps and a cloud is lit the same all the way through,
// which is the difference between a cumulus and a grey blob.
#define VOLUMETRIC_CLOUD_REALISTIC_STEPS 16 // [4 5 6 7 8 9 10 12 14 16 18 20 22 24 26 28 30 34 38 42 46 50]
#define VOLUMETRIC_CLOUD_REALISTIC_LIGHT_STEPS 4 // [1 2 3 4 5 6 7 8 10 12]

// How large the cloud masses are. This is a multiplier on the noise's frequency,
// so larger is bigger clouds and fewer of them.
#define VOLUMETRIC_CLOUD_REALISTIC_SCALE 1.0 // [0.25 0.4 0.5 0.6 0.7 0.8 0.9 1.0 1.1 1.2 1.4 1.7 2.0 2.4 3.0 4.0]

// How solid the cloud is, as a multiplier on how much light one block of it takes
// away. Higher is more opaque and less see-through.
#define VOLUMETRIC_CLOUD_REALISTIC_DENSITY 4.0 // [0.01 0.02 0.04 0.08 0.12 0.16 0.2 0.3 0.4 0.6 0.8 1.0 1.2 1.4 1.7 2.0 2.4 2.8 3.2 3.6 4.0 4.5 5.0 6.0 7.0 8.0 10.0 12.0 14.0 17.0 20.0 25.0 30.0 35.0 40.0 50.0 60.0 70.0 80.0 90.0 100.0]

// ---------------------------------------------------------------------------
// The fantasy style: the same construction, drawn rather than photographed.
// ---------------------------------------------------------------------------

// NOTE: THERE IS NO REFERENCE FOR THIS ONE, so these are chosen rather than
// copied. The layer sits between the other two so that the menu reads sensibly,
// and the numbers will be tuned against a picture rather than against a pack.
#define VOLUMETRIC_CLOUD_FANTASY_HEIGHT 600 // [200 300 400 500 600 700 800 1000 1200 1500 1800 2000]
#define VOLUMETRIC_CLOUD_FANTASY_THICKNESS 400 // [100 150 200 250 300 400 500 600 800 1000 1200 1500]
#define VOLUMETRIC_CLOUD_FANTASY_COVERAGE 0.55 // [0.0 0.1 0.2 0.3 0.4 0.5 0.55 0.6 0.65 0.7 0.75 0.8 0.85 0.9 0.95 1.0]

// NOTE: TWO BASE OCTAVES, NOT THREE, and the detail layer defaults to OFF. That is
// the difference between the two styles stated as numbers: a realistic cloud is
// built from enough noise to have its own weather, and a fantasy one is built from
// as little as will hold a silhouette together, because the silhouette is the
// point. Turning DETAIL up gives it the same raggedness the realistic style has,
// which is available but is not what the style is for.
#define VOLUMETRIC_CLOUD_FANTASY_OCTAVES 2 // [0 1 2 3 4 5]
#define VOLUMETRIC_CLOUD_FANTASY_DETAIL 0 // [0 1 2 3 4 5]

#define VOLUMETRIC_CLOUD_FANTASY_STEPS 20 // [4 6 8 10 12 14 16 18 20 24 28 32 40 48 56 64]
#define VOLUMETRIC_CLOUD_FANTASY_LIGHT_STEPS 4 // [1 2 3 4 5 6 7 8 10 12]

#define VOLUMETRIC_CLOUD_FANTASY_SCALE 1.0 // [0.25 0.4 0.5 0.6 0.7 0.8 0.9 1.0 1.1 1.2 1.4 1.7 2.0 2.4 3.0 4.0]
#define VOLUMETRIC_CLOUD_FANTASY_DENSITY 4.0 // [0.01 0.02 0.04 0.08 0.12 0.16 0.2 0.3 0.4 0.6 0.8 1.0 1.2 1.4 1.7 2.0 2.4 2.8 3.2 3.6 4.0 4.5 5.0 6.0 7.0 8.0 10.0 12.0 14.0 17.0 20.0 25.0 30.0 35.0 40.0 50.0 60.0 70.0 80.0 90.0 100.0]

// How hard the edge between sky and cloud is.
//
// NOTE: THIS IS THE "HARD CUT" THE STYLE IS FOR. At 0.0 the edge is spread over the
// same width the realistic style uses, which gives a soft cumulus; at 1.0 it is a
// step, and the cloud is a shape with a drawn boundary rather than a body of gas.
// It is a fraction of the realistic edge width rather than a width of its own, so
// that the two styles' edges start from the same place.
#define VOLUMETRIC_CLOUD_FANTASY_HARDNESS 0.6 // [0.0 0.1 0.2 0.3 0.4 0.5 0.6 0.7 0.8 0.9 1.0]

// How strongly the cloud is outlined where it is thin.
//
// NOTE: AN OUTLINE IS A PROPERTY OF THE SILHOUETTE, NOT OF THE LIGHTING, which is
// why it is here with the shape rather than with the lighting options. What it
// darkens is the shell of the cloud - the part where the density is on its way up
// from nothing - so the boundary reads as a line drawn round the shape. 0.0 turns
// it off and leaves the style as a hard-edged cumulus.
#define VOLUMETRIC_CLOUD_FANTASY_OUTLINE 0.5 // [0.0 0.1 0.2 0.3 0.4 0.5 0.6 0.7 0.8 0.9 1.0]

// ---------------------------------------------------------------------------
// Lighting, shared by all three styles.
// ---------------------------------------------------------------------------

// The Henyey-Greenstein anisotropy the realistic and fantasy styles scatter with.
//
// NOTE: THE BLOCKY STYLE DOES NOT USE THIS, and that is deliberate rather than an
// oversight. Its direct light is a flat value (CLOUD_PHASE_FLAT in
// volumetric.glsl) because a phase function there made the light jump by a factor
// of forty when the sun handed over to the moon - the two sit in different parts
// of the sky, so the angle reverses rather than drifting. The two newer styles
// have a light march that already varies with the sun's position, so a phase
// function adds to them instead of fighting them.
//
// 0.0 is isotropic, which is the "no phase function" case; positive values
// forward-scatter, so the cloud is brighter when the sun is behind it.
#define CLOUD_PHASE_G 0.6 // [0.0 0.1 0.2 0.3 0.4 0.5 0.6 0.7 0.8 0.9]

// How hard the detail noise eats into the cloud's edge.
//
// NOTE: THIS IS THE OPTION THAT DECIDES WHETHER A CLOUD HAS AN EDGE AT ALL, and
// batch 854 is why it exists as a number rather than being folded into the detail
// octave count. The octave count says how FINE the erosion is; this says how MUCH
// of the cloud it takes away. They are different questions, and the first version
// of this style had only the first one - which is why raising the octaves made the
// cloud busier without making it read as a cloud.
//
// 0.0 turns erosion off and leaves a smooth blob. Around 0.5 is a cumulus with
// ragged edges. Past 1.0 the cloud starts to break up into fragments.
#define CLOUD_EROSION 0.55 // [0.0 0.1 0.2 0.3 0.4 0.5 0.55 0.6 0.65 0.7 0.8 0.9 1.0 1.2 1.4]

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

#endif // CLOUD_SHAPE_INCLUDED
