// The cloud layer's coverage, on its own so that two files can agree about it.
//
// NOTE: WHY THIS IS A FILE OF ITS OWN (batch 840). The option used to live in
// /environment/clouds/volumetric.glsl, which is where the layer is drawn - and
// the cloud shadow needs the same number, because a sky that fills in while the
// shadow does not is a sky that does not agree with itself. The shadow cannot
// include that file: it declares `wetness`, `cloudFade`, `cloudLightAmbient` and
// `cloudLightDirect` for the march, and a surface program already has some of
// those from elsewhere, so the two declarations collide and
// _check_uniform_dups.ps1 reports it.
//
// NOTE: So the option moved here, and both files include this one. That is the
// fix the note in cloud_shadow.glsl asked for - move the option rather than keep
// a second copy of its value - and it is why the shadow now follows the slider.
//
// NOTE: Nothing else belongs in this file. It is included by programs that do
// not draw the layer, so anything added here is paid for by all of them.
#ifndef CLOUD_COVERAGE_INCLUDED
#define CLOUD_COVERAGE_INCLUDED

// How cloudy the sky is, from a nearly empty sky at the bottom to an overcast
// one at the top. 0.5 is where the layer was tuned.
//
// The weather thickens the layer on its own whatever this is set to, but it
// does so slowly - see the note on wetness in volumetric.glsl - so a change of
// weather takes a while to show up in the clouds, which is what makes it read as
// weather rather than as a switch being flipped.
#define VOLUMETRIC_CLOUD_COVERAGE 0.5 // [0.0 0.1 0.2 0.3 0.4 0.5 0.6 0.7 0.8 0.9 1.0]

#endif // CLOUD_COVERAGE_INCLUDED
