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
// NOTE: Nothing else belongs in this file. It is included by programs that do not
// draw the layer, so anything added here is paid for by all of them.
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
// NOTE: REALISTIC and FANTASY are not implemented yet. They currently fall
// through to the blocky path, which is deliberate: the menu can be checked
// against a picture that must not change, and the styles land one at a time.
#define VOLUMETRIC_CLOUD_STYLE 1 // [0 1 2 3]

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

// How fast the layer drifts, as a multiplier on the same wind the planar clouds
// move with, so that the two agree if both are on.
//
// NOTE: SHARED BY ALL THREE STYLES (batch 852). It is a multiplier on a wind that
// is the same wind whatever the clouds are made of, so it means the same thing in
// each - unlike HEIGHT and THICKNESS, which are in blocks and differ by an order
// of magnitude between a 192-block blocky layer and a 2000-block realistic one.
#define VOLUMETRIC_CLOUD_SPEED 0.5 // [0.0 0.25 0.5 1.0 1.5 2.0]

// The realistic style's shape.
//
// NOTE: NOT IMPLEMENTED YET (batch 852). The options exist so that the menu can be
// laid out and checked before the style lands, and so that the numbers have a
// place to be tuned from. The defaults are Sundial's, which is the reference this
// style is being built against: its realistic layer sits at 2000 blocks and is
// 3000 thick, which is why these cannot share the blocky style's options.
#define VOLUMETRIC_CLOUD_REALISTIC_HEIGHT 2000 // [500 600 700 800 900 1000 1200 1400 1800 2000 2200 2400 2800 3000 3400 3800 4200 4600 5000]
#define VOLUMETRIC_CLOUD_REALISTIC_THICKNESS 3000 // [500 600 700 800 900 1000 1200 1400 1800 2000 2200 2400 2800 3000 3400 3800 4200 4600 5000]
#define VOLUMETRIC_CLOUD_REALISTIC_COVERAGE 0.6 // [0.0 0.1 0.2 0.3 0.4 0.5 0.55 0.6 0.65 0.7 0.72 0.74 0.76 0.78 0.8 0.82 0.84 0.86 0.88 0.9 0.92 0.94 0.96 0.98 1.0]
#define VOLUMETRIC_CLOUD_REALISTIC_STEPS 16 // [4 5 6 7 8 9 10 12 14 16 18 20 22 24 26 28 30 34 38 42 46 50]
#define VOLUMETRIC_CLOUD_REALISTIC_OCTAVES 3 // [0 1 2 3 4 5 6 7 8 9 10]
#define VOLUMETRIC_CLOUD_REALISTIC_DENSITY 4.0 // [0.01 0.02 0.04 0.08 0.12 0.16 0.2 0.3 0.4 0.6 0.8 1.0 1.2 1.4 1.7 2.0 2.4 2.8 3.2 3.6 4.0 4.5 5.0 6.0 7.0 8.0 10.0 12.0 14.0 17.0 20.0 25.0 30.0 35.0 40.0 50.0 60.0 70.0 80.0 90.0 100.0]

// The fantasy style's shape.
//
// NOTE: NOT IMPLEMENTED YET, and its defaults are placeholders rather than a
// reference's numbers - there is no reference for this one. They are chosen to be
// between the other two so that the menu reads sensibly; they will be tuned when
// the style is written.
#define VOLUMETRIC_CLOUD_FANTASY_HEIGHT 600 // [200 300 400 500 600 700 800 1000 1200 1500 1800 2000]
#define VOLUMETRIC_CLOUD_FANTASY_THICKNESS 400 // [100 150 200 250 300 400 500 600 800 1000 1200 1500]
#define VOLUMETRIC_CLOUD_FANTASY_COVERAGE 0.55 // [0.0 0.1 0.2 0.3 0.4 0.5 0.55 0.6 0.65 0.7 0.75 0.8 0.85 0.9 0.95 1.0]
#define VOLUMETRIC_CLOUD_FANTASY_STEPS 20 // [4 6 8 10 12 14 16 18 20 24 28 32 40 48 56 64]

#endif // CLOUD_SHAPE_INCLUDED
