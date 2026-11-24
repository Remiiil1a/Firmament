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
#define VOLUMETRIC_CLOUD_STYLE BLOCKY // [BLOCKY REALISTIC FANTASY]

// How big one cloud is, in blocks: the size of a cell, and the size the noise
// pattern is stretched to, so it moves both how chunky the cubes are and how
// large the masses they form are.
//
// NOTE: This one only means anything for the BLOCKY style - the other two have no
// cells. Iris cannot hide an option depending on another option's value, so it
// stays on the shared page and the menu text says what it applies to.
#define VOLUMETRIC_CLOUD_CELL_SIZE 24 // [8 12 16 20 24 32 48]

// The layer is CLOUD thickness blocks tall, and its bottom sits at the same
// height Minecraft's own clouds do in 1.18 and up, so that turning the vanilla
// clouds back on puts them in the same place.
#define VOLUMETRIC_CLOUD_THICKNESS 12 // [4 6 8 12 16 20 24]
#define VOLUMETRIC_CLOUD_HEIGHT 192 // [128 160 192 224 256]

// How cloudy the sky is, from a nearly empty sky at the bottom to an overcast
// one at the top. 0.5 is where the layer was tuned.
//
// The weather thickens the layer on its own whatever this is set to, but it
// does so slowly - see the note on wetness in volumetric.glsl - so a change of
// weather takes a while to show up in the clouds, which is what makes it read as
// weather rather than as a switch being flipped.
#define VOLUMETRIC_CLOUD_COVERAGE 0.5 // [0.0 0.1 0.2 0.3 0.4 0.5 0.6 0.7 0.8 0.9 1.0]

#endif // CLOUD_SHAPE_INCLUDED
