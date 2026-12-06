// Firmament: the sun and the moon, as lights in the sky.
//
// Copyright (C) 2026 Remiiil1a. Part of Firmament, an edit of coderbot's
// Steadfast; see NOTICE.md for the licence this is distributed under.

// The generated sky - SkyColor() - is atmosphere only. It has no disc of either
// body in it, because in the sky above the discs are sprites the game draws, and
// they reach the screen through the program that draws textured things in the
// sky rather than through this.
//
// That is fine for the sky itself. It is not fine for a reflection of the sky,
// which is asked for through SkyColor() alone: water reflecting the sky was
// reflecting the air and nothing standing in it, so there was no sun on the
// water and no path of moonlight across it, however clear the night.
//
// So the two bodies are added here, and they are pictures of them: img/real_sun.png
// and img/real_moonPhases.png, bound with customTexture in shaders.properties. See
// the note on the two samplers below for why the pack needs its own copies at all -
// which since batch 964 is also why they are photographs of the bodies rather than
// the game's sprites of them: the game's images are the game's to hand out, and a
// pack that carries copies of them is a pack that hands them out.
//
// They are deliberately not drawn into the sky itself - what is up there is
// still the game's own sun and moon, drawn by the game's own program, and a
// second pair drawn by the pack would sit next to them.

#ifndef SKY_BODIES_GLSL_INCLUDED
#define SKY_BODIES_GLSL_INCLUDED

// Declared here, once, for sky.glsl's whole chain: this file and stars.glsl are
// both included from it and both read rainStrength, and sunPosition is read by
// the reflections through the function below.
//
// Behind the guard because the Voxy patch declares all of these for us - see the
// note in program/world/lit_voxy.fsh. Its own declarations come from the
// "uniforms" and "samplers" arrays in voxy.json, and a name those arrays carry
// must not be declared again here, or the patch fails to compile with a
// redeclaration and Voxy falls back to drawing its terrain with no shader at
// all.
//
// sunPosition stays listed for the guard's sake rather than for the patch: the
// patch's branch of the reflection deliberately uses worldSunVector instead, so
// it never reads this one - but the declaration is a pair with rainStrength's,
// and this file is the only place either is declared.
#if !defined(EXTERNALLY_DEFINED_UNIFORMS)
	// ⚠️ THE MARKER IS NO LONGER SHARED (2026-11-28). The volumetric cloud's rain term used
	// to declare this same uniform and hand over through `RAIN_STRENGTH_DECLARED`; that
	// term now reads `weatherStrength`, so this is the only declaration left. The marker
	// stays as a guard for the next file that needs the name - an unguarded second
	// declaration is a compile error, and the duplicate gate counts one.
	#if !defined(RAIN_STRENGTH_DECLARED)
		#define RAIN_STRENGTH_DECLARED
		uniform float rainStrength;
	#endif
	uniform vec3 sunPosition;

	// Which of the moon's eight phases it is showing, which the game takes from
	// the day count: see the function below.
	//
	// NOTE: THE MARKER IS WHAT LETS THE CLOUD FIELD DECLARE IT TOO (batch 853).
	// /environment/clouds/cloud_density.glsl folds the day count into the cloud
	// layer's clock, and it is reached from programs that do not include the sky -
	// so it declares the uniform itself, behind this marker. Whichever file
	// arrives first declares it and the other is skipped; without the marker the
	// two would collide in every program that has both.
	#if !defined(WORLD_DAY_DECLARED)
		#define WORLD_DAY_DECLARED
		uniform int worldDay;
	#endif

	uniform sampler2D sunTex;
	uniform sampler2D moonPhasesTex;
#endif

// Whether the reflections see the sun and the moon.
#define WATER_SKY_BODIES

// Whether the sun and the moon go out at the horizon, rather than being cut
// off in one frame the way the game does it.
//
// The option lives here, in the file both readings of the bodies share,
// rather than in gbuffers_skytextured.fsh where the sky's own copy of the
// fade is: the sky in the water and the sky above it are the same body, and
// batch 671 is what it looked like when only one of them faded.
#define HORIZON_OCCLUDES_SUN_AND_MOON

// The cosine of the half-angle the game draws a body's quad at.
//
// The game draws the sun and the moon as quads sixty wide at a distance of a
// hundred, which puts the edge of one at atan(30/100) from its centre: sixteen
// and a half degrees, a cosine of 0.96.
//
// What changed in batch 964 is what is drawn into it. Until then the pack sampled
// the game's own sprites, in which the body covers a quarter of the cell and a dim
// corona fills the rest, so the quad and the picture inside it were the same
// rectangle and one set of coordinates addressed both.
//
// The pictures are now cropped to the body: the disc fills 96% of the sprite, with
// two percent of margin all round, which is where the antialiased rim lives. So the
// quad's coordinates no longer address the sprite directly - they address a box 3.84
// times wider - and CELESTIAL_SPRITE_ZOOM below is the factor that reconciles the two.
//
// The SIZE of either body in the water does not move with any of this: the sun still
// covers 0.96 * 1.075 of the quad's half width and the moon 0.96 * 0.730, which are
// the numbers b963 measured, because those scale the quad and 964 only changed how
// many pixels describe the picture inside it. The sun's disc used to be drawn from
// an 8x8 patch of texels; it is now drawn from 492x492, which is the point of the
// batch.
//
// This is the coarse control. The two below it trim each body on their own, and
// whether the quad really is sixty at a hundred is not something this pack can
// check, so the last of it is settled by eye.
//
// This used to be 0.995, the edge of a disc drawn by this file with a wide glow
// painted around it, because there was no image to sample. Both of those are
// gone with the reason for them; BATCH_LOG.md 179 and 180 have the history.
const float WATER_BODY_SIZE = 0.96;

// How many times wider the quad is than the picture drawn inside it.
//
// The sprite is cropped close to the body, so the picture covers 26% of the quad's
// width and the quad is 3.84 times wider than the picture. The quad's coordinates
// therefore have to be magnified before they address the sprite:
//
//     sprite uv = quad * (0.5 * CELESTIAL_SPRITE_ZOOM) + 0.5
//
// which puts the body's rim, at quad = 0.25 out of 1, at sprite uv 0.98 - exactly the
// margin, and exactly where the body filled the cell before batch 964. The quad's own
// edge lands at uv 2.42, far outside the picture, and the sample is masked rather than
// clamped for that reason.
//
// 3.84 = 0.96 / 0.25: this pack's body fills 96% of a sprite, the game's fills a quarter
// of a cell (8 px of 32, measured off its celestial sun and moon sprites, not assumed).
//
// ⚠️ THIS NUMBER AND THE GENERATOR'S `--disc-fraction` ARE ONE DECISION IN TWO
// PLACES, and a wrong direction here is silent: dividing instead of multiplying draws a
// sun ten percent of a percent wide, with no error anywhere. Firmament-Programs/
// celestial_sprites.py reads this exact line back out and fails if the two disagree, and
// the generator's own previews show the body at the size it will have in the water.
#define CELESTIAL_SPRITE_ZOOM 3.84

// Whether the pack's own photographs of the sun and the moon are used.
//
// On: the sky and the water both show the pack's pictures. Off: the game's own sprites in the
// sky, and in the water a square sun and a round moon drawn by this file with the phase worked
// out from the day count - the game's shapes, no image read.
//
// ⚠️ THIS IS A BOOLEAN AND NOT A TWO-VALUE LIST, AND BATCH 967 IS WHY. It was written as
// `// [0 1]` and before that as `// [VANILLA REAL]`, and in both forms the option appeared in
// the menu and did nothing: the branch that ran was the same whichever way the menu was set.
// A name comparison is the worst of the two (two undefined names are both zero, so it is
// always true), but even the numeric form arrived as zero in every program here. `#ifdef` asks
// the one question a loader cannot answer ambiguously, so it is what this uses until someone
// can show that a numeric option is really arriving.
// Semi-Natural uses the photographed sun and moon; the other two keep the game's
// own sprites. See environment/style_profile.glsl.
#if STYLE_PROFILE == 1
	#define CELESTIAL_REAL
#endif

// The radius of a body, as a fraction of the quad's half width.
//
// ⚠️ THIS IS THE NUMBER BOTH BRANCHES BELOW ARE BUILT ON, and it is the game's own: 8 px of a
// 32 px cell, measured in batch 964. The textured branch reaches it through the sprite's fit
// and the zoom above; the drawn branch divides the quad by it directly. Written out twice they
// would drift, and the symptom would be that switching style resizes the sun - so it is one
// constant here, and Firmament-Programs/celestial_sprites.py reads it back and compares.
#define CELESTIAL_BODY_RADIUS 0.25

// The sun's colour, in linear light.
//
// ⚠️ THIS IS THE SAME COLOUR THE SPRITE HAS BAKED INTO ITS PIXELS. The drawn branch cannot bake
// anything, so it reads this; the generator bakes whatever its --sun-tint says and then reads
// this line back and fails if the two have drifted. (1.0, 0.86, 0.68) is a warm white - on a
// display about (255, 240, 214), which is a good deal less saturated than the game's own
// (255, 237, 140) and a good deal warmer than a bare white. A real solar spectrum is close to
// this: 5772 K sits just warm of the white a display assumes.
const vec3 CELESTIAL_SUN_TINT = vec3(1.0, 0.86, 0.68);

// The sun's colour as the atmosphere has coloured it: white overhead, red as it sets.
//
// NOT SkyColor(sunDirection), WHICH IS WHAT BATCH 973 USED AND WHY 974 EXISTS. The author
// photographed three faults in one build and they are one mistake seen three times: the sky
// around the sun is blue at midday, so normalising it turned the disc, its halo and the water's
// reflection cold; it is already pink at sunrise, so multiplying the warm sprite by it gave pink;
// and the gate `y / 0.01` is zero at the horizon, so a sun whose centre had not yet cleared the
// line stayed white while the sky behind it was orange.
//
// What a sun's colour is, is a TRANSMITTANCE: how much of each wavelength survives the air between
// it and the eye. White at the zenith, red at the horizon, never blue - the blue in the sky is
// light that took the long way round, not light arriving from the disc.
//
// The dusk anchor is this pack's own: at the horizon the atmosphere's sunlight is
// (1.600, 0.320, 0.0038), which normalised is (1.00, 0.20, 0.0024). Stopping well short of that
// keeps the disc a sun rather than a coal, and the square makes the change happen over the last
// few degrees rather than across the whole sky.
vec3 CelestialSunTint(float sunY) {
	float low = 1.0 - clamp(sunY / 0.22, 0.0, 1.0);
	return mix(vec3(1.0), vec3(1.0, 0.55, 0.22), low * low);
}

// How much light the glare around a body adds, as a fraction of the body itself.
//
// A disc on water is not only a disc: the surface scatters a halo around it, and without one
// the reflection reads as a sticker floating on a mirror. Batch 179 drew a bright core inside a
// wide soft glow for exactly this reason, and the glow went away when there was an image to
// sample instead. Batch 966 puts it back on top of the image.
#define CELESTIAL_HALO 0.12

// How far the halo reaches, in body radii.
#define CELESTIAL_HALO_REACH 2.6

// How much larger or smaller than the sky's own quad each body is drawn in the
// water, one control each.
//
// Separate because the two are not the same picture up there: the sun nearly
// fills its own square, and the moon is a disc painted inside one, so the two do
// not need the same factor to come out the same size on the water - and the
// values below, which were arrived at by eye against the sky, differ by about a
// third.
//
// The steps are half a percent, which is what a size has to be matched to, and
// the range is wide enough to hold both of the tuned values with room either
// side of them.
const float WATER_SUN_SIZE = 1.075;
const float WATER_MOON_SIZE = 0.730;

// ⚠️ THE THREE ABOVE ARE CONSTANTS SINCE BATCH 963, and the author's numbers are why:
// the two bodies were re-measured against the sky, and the results are 0.96 * 1.075 = 1.032 for
// the sun and 0.96 * 0.730 = 0.700 for the moon. They are products of the body's cosine and the
// trim - not tangents - so all three keep their own value and the formula below is untouched.
// The moon moved from 0.740 to the 0.730 the author measured.
//
// WHAT REPLACED THEM AS A CONTROL is these two, one per body, and they are the only size options
// now: they scale the quads drawn here AND the quads the game draws in the sky (see
// program/world/unlit.vsh, behind SKY_BODY_SIZE), so the body above and the body in the water
// stay the same size as each other. That is why they are no longer called WATER_* - they are
// not about the water any more.
//
// 1.0 is the size the pack shipped, so the defaults change nothing.
#include "/environment/sky/body_size.glsl"
// Where the sun and the moon turn about, as the game itself tilts it: the celestial axis, in degrees.
//
// ⚠️ DECLARED HERE RATHER THAN IN environment/lighting/diffuse.glsl, WHERE IT LIVED UNTIL BATCH
// 962. This is the file that reads it, and it is included by five programs that never reach diffuse.glsl
// - composite1, the sky, the clouds, the copy-and-fog pass and gbuffers_skytextured - so a const read
// from here would have been a C1503 in exactly those five. The include graph, not taste, decided it.
//
// The value list is the menu's; the loader reads the default and the range out of this line.
const float	sunPathRotation	= -40.0; // [-45.0 -40.0 -35.0 -30.0 -25.0 -20.0 -15.0 -10.0 -5.0 0.0 5.0 10.0 15.0 20.0 25.0 30.0 35.0 40.0 45.0]

// How bright a body is in a reflection. A reflection is not a surface being lit,
// so this is not the scene's exposure: it is the body's own light, and it is
// meant to be the brightest thing on the water.
#define WATER_BODY_BRIGHTNESS 16.0 // [1.0 2.0 4.0 8.0 16.0 32.0 64.0]

// What the moon is worth against the sun. It is the same sun's light, bounced
// off a rock, and the game draws it far dimmer up in the sky - so it is far
// dimmer here too, which is what keeps it a moon rather than a second sun.
#define MOON_TO_SUN 0.02

// What the same two bodies weigh when they are drawn into the SKY rather than reflected.
//
// MOON_TO_SUN is a ratio of LIGHT - the moon is a rock bouncing the sun - and 0.02 is right for
// a reflection, which is a physical quantity. The sky is a picture: the game draws its moon at
// about three quarters of the brightness of its sun, and a moon two stops down would read as a
// dead grey disc. So the sky gets its own two numbers.
#define SKY_BODY_BRIGHTNESS 30.0
#define SKY_MOON_WEIGHT 0.25

// How much smaller the photographed bodies are than the game's own.
//
// The game draws its sun and moon 8.3 degrees across - sixteen times the real half degree -
// because it always has. Eclipse draws its sun at about 3.4 and its moon at about 4, so this
// lands between the two: the game's 8.3 divided by 2.2 is 3.8.
//
// ⚠️ It is a ZOOM on the quad coordinate, so SUN_SIZE and MOON_SIZE still scale the body: those
// divide into halfSize upstream of both branches. Turn either up and the photographed body
// grows, which is what the menu says it does and what batch 963 meant before the sky had a
// body of its own to scale.
//
// The drawn (vanilla) style does not use it: that style is the game's own shapes at the game's
// own size, and shrinking a square sun would stop it being that.
#define CELESTIAL_REAL_ZOOM 2.2

// The two axes one body's quad is drawn in, in whichever space the directions
// handed to SkyBodies are in.
//
// Both axes are perpendicular to the body's own direction, and they are
// perpendicular to each other. That is not a detail: the quad is a picture on a
// plane, and the only way to read a picture off a plane without distorting it is
// to measure along two perpendicular axes that lie in it. An earlier version of
// this mirrored one of the two as a direction in space, which took it out of the
// plane, and the result was not a rotated sun but a stretched one - a
// parallelogram, because the two measuring directions no longer met at a right
// angle.
//
// Nothing else happens here, and in particular the picture is not turned over.
// That is worth writing down because turning it over is the obvious thing to do
// and it is wrong. A reflection is not a picture of the sky with a flip applied
// to it; it is the sky read along a mirrored direction, and the mirroring is
// already complete in that direction - a direction shows a body the same way
// round whichever pixel it was reached from. Applying a flip as well flips it
// twice, and the water then shows the moon upside down against the sky, which is
// what was reported and what no amount of turning the axis could repair, because
// the axis and the flip are different axes.
void SkyBodyAxes(vec3 bodyDir, vec3 skyUp, vec3 celestialAxis, out vec3 right, out vec3 up) {
	// The axis the bodies turn about, taken perpendicular to the body. It
	// already is, for any sky where they rise in the east: that is what makes
	// the arc an arc. The subtraction is here for the dimension that has no such
	// sky, where it costs one instruction and saves a NaN.
	vec3 axis = celestialAxis;
	if (abs(dot(axis, bodyDir)) > 0.999) {
		axis = skyUp;
	}

	right = normalize(axis - bodyDir * dot(axis, bodyDir));
	up = cross(right, bodyDir);
}

// Where along that quad a direction looks, in the quad's own coordinates: the
// centre of the texture is the origin and its edge is one, so a component
// outside -1..1 means the direction misses the quad altogether.
//
// The division is by the cosine of the angle off the body's centre as well as by
// the half-size, because the quad is a flat thing at a distance and not a patch
// of a sphere: the game projects onto the plane, so the offset across it grows
// with the tangent of the angle, not with its sine.
vec2 SkyBodyQuad(vec3 viewDir, vec3 bodyDir, vec3 right, vec3 up, float halfSize) {
	float mu = dot(viewDir, bodyDir);
	vec3 rel = viewDir - bodyDir * mu;

	return vec2(dot(rel, right), dot(rel, up)) / (max(mu, 1.0e-4) * halfSize);
}

// The light the sun and the moon add in the given direction.
//
// viewDir and bodyDir are in view space in the normal program, and both in world
// space in the Voxy patch's - see the call site. worldToSpace is the rotation
// that takes a world direction into that same space, so that the two spaces stay
// one decision made in one place rather than two that have to agree.
//
// Why view space in the normal program: the game draws the sun and the moon into
// the sky from the position it holds for them, and that position is a view space
// one - so a body placed from a world space direction is a body that sits
// somewhere the real one is not, and the two drift apart as the camera's view bob
// changes. That mismatch is what a reflection of the sun swinging about the water
// as you walk is.
//
// The fades at the end of the function still read the world space direction,
// because how high a body is does not depend on which frame it is measured in,
// up to the bob; how they are shaped is told where they are computed.
vec3 SkyBodies(vec3 viewDir, vec3 bodyDir, mat3 worldToSpace, float bodyBrightness,
	float moonWeight, vec3 sunTint) {
#ifndef WATER_SKY_BODIES
	return vec3(0.0);
#else
	// The two bodies are exactly opposite each other, so one dot product gives
	// both and the one below the horizon is simply never looked at.
	float muSun = dot(viewDir, bodyDir);

	vec3 skyUp = worldToSpace * vec3(0.0, 1.0, 0.0);

	// North, which in this game's coordinates is minus Z - Z is south. Getting
	// that sign the other way round leans the axis the wrong way, which is a
	// quarter of a turn of the reflected body, so it is worth naming rather than
	// writing.
	vec3 skyNorth = worldToSpace * vec3(0.0, 0.0, -1.0);

	// The axis the bodies turn about: up, leaned towards the north, normalised back to a direction.
	//
	// ⚠️ THE LEAN IS THE GAME'S OWN `sunPathRotation` PLUS A QUARTER TURN (batch 962). The quad
	// the game draws for a body carries its right axis on the celestial pole, and the pole an Iris `ZP`
	// rotation by sunPathRotation produces is (0, sin phi, cos phi) in this file's terms - so the angle
	// from up towards north is phi + 90. The option this replaces shipped as 48.4, which is 1.6 degrees
	// from the 50 the formula gives at phi = -40; what is still a choice is the 180 degree one, which is
	// a line and not a roll, and 48.4 says the pack has always drawn the +90 side of it. See PLAN_body_tilt_962.md.
	float tilt = radians(sunPathRotation + 90.0);
	vec3 celestialAxis = normalize(skyUp * cos(tilt) + skyNorth * sin(tilt));

	// The half-angle of the quad, as a tangent, from the cosine the option
	// holds: the side of a right triangle whose hypotenuse is one.
	float halfSize = sqrt(max(0.0, 1.0 - WATER_BODY_SIZE * WATER_BODY_SIZE));

	// The frames the two quads are drawn in.
	//
	// These must not be called sunUp and moonUp: those are the two floats the
	// horizon fades at the end of this function are held in, and GLSL has no
	// inner scope to hide one in. Naming them so is a redeclaration, and the
	// compiler says "declaration conflicts with previous declaration" twelve
	// lines later rather than at either of them.
	vec3 sunAxisRight, sunAxisUp;
	vec3 moonAxisRight, moonAxisUp;
	SkyBodyAxes(bodyDir, skyUp, celestialAxis, sunAxisRight, sunAxisUp);
	SkyBodyAxes(-bodyDir, skyUp, celestialAxis, moonAxisRight, moonAxisUp);

	// In front of the camera, or nothing at all.
	//
	// The two bodies are exactly opposite each other, so a direction that points
	// at one of them has a negative dot product with the other. The quad of the
	// one behind is behind the camera as well, and the offset across it is
	// measured from a point on the far side of the camera, where it collapses
	// towards nothing - which the test further down reads as the *centre* of
	// that quad. That is how the sun comes to be drawn inside the moon when the
	// moon is rising and the sun is setting: the two are opposite, the direction
	// being looked at is the anti-solar one, and the sun's offset there is zero.
	float sunFront = float(muSun > 0.0);
	float moonFront = float(-muSun > 0.0);

	vec2 quadSun = SkyBodyQuad(viewDir, bodyDir, sunAxisRight, sunAxisUp, halfSize * WATER_SUN_SIZE * SUN_SIZE);
	vec2 quadMoon = SkyBodyQuad(viewDir, -bodyDir, moonAxisRight, moonAxisUp, halfSize * WATER_MOON_SIZE * MOON_SIZE);

	// How far below the horizon each gate stays on, DERIVED rather than written down (batch
	// 974). Two units meet here and they are not the same one. Every extent in this file is a
	// TANGENT - SkyBodyQuad divides by the tangent half-width - while worldSunVector.y is the
	// SINE of the sun's altitude. So the tangent reach is converted with sin(atan(r)), which is
	// r / sqrt(1 + r*r), and what the gate is given is a depth it can compare against y directly.
	//
	// The reason it is computed and not a constant: sunQuad is the quad unit, and SUN_SIZE
	// scales it, so every extent below grows with that option while a literal would not. A
	// written-down 0.09 covers the square's corner at SUN_SIZE 1.0 and loses it at 1.25; the
	// halo at 0.21 covers the default and is nine degrees short at 2.00. Derived, both hold
	// across the whole 0.30 .. 2.00 range.
	float sunQuad = halfSize * WATER_SUN_SIZE * SUN_SIZE;
	
	// The furthest point of each thing that can be drawn, in quad units, times the quad unit:
	//
	//   drawn body   CELESTIAL_BODY_RADIUS * sqrt(2) = 0.3536 - the CORNER of the square, not
	//                its 0.25 half-width. The shape test is max(abs(qSun.x), abs(qSun.y)), so
	//                the corner is the last part of it to leave the sky, and a gate sized to
	//                the edge leaves 0.91 degrees of untinted corner above the line.
	//   halo         CELESTIAL_HALO_REACH * CELESTIAL_BODY_RADIUS = 0.65. It is built from
	//                quadSun and CELESTIAL_BODY_RADIUS alone, so it is the same in both
	//                styles and does not depend on the body's size.
	//
	// The photographed body needs nothing of its own: 0.25 / CELESTIAL_REAL_ZOOM = 0.1136 quad
	// units, which is inside the drawn square's corner and so inside the same gate.
	float bodyReach = CELESTIAL_BODY_RADIUS * sqrt(2.0) * sunQuad;
	float haloReach = CELESTIAL_HALO_REACH * CELESTIAL_BODY_RADIUS * sunQuad;
	float bodyDepth = bodyReach / sqrt(1.0 + bodyReach * bodyReach);
	float haloDepth = haloReach / sqrt(1.0 + haloReach * haloReach);

#ifdef CELESTIAL_REAL
	// Where in each sprite a direction looks: the quad mapped onto the picture that
	// sits inside it. See CELESTIAL_SPRITE_ZOOM for the factor.
	vec2 sunSprite = quadSun * (0.5 * CELESTIAL_SPRITE_ZOOM * CELESTIAL_REAL_ZOOM) + 0.5;
	vec2 moonSprite = quadMoon * (0.5 * CELESTIAL_SPRITE_ZOOM * CELESTIAL_REAL_ZOOM) + 0.5;

	// A direction that misses the sprite contributes nothing, and the test is against the
	// SPRITE's box rather than the quad's - which matters twice. The image is read with
	// clamping on, so a coordinate past its edge repeats the edge texel, and the edge of
	// this picture is a rim: letting the quad address the whole texture would smear that
	// rim outwards across three times its width. And the sprites are transparent outside
	// the body rather than black, so a body drawn as if it filled the quad would be drawn
	// 3.84 times too wide.
	float sunOn = sunFront * float(all(lessThan(abs(sunSprite - 0.5), vec2(0.5))));
	float moonOn = moonFront * float(all(lessThan(abs(moonSprite - 0.5), vec2(0.5))));

	// Mip level zero, explicitly - the argument changed in batch 964 and the answer did
	// not. The eight phases share one row of the moon sheet, so any averaging across u
	// blends a phase into the one beside it, and it does it most at the rim, where a
	// crescent is thinnest. The .mcmeta files beside the images ask for no mipmaps as
	// well, and this does not depend on whether they are honoured.
	vec3 sunColor = textureLod(sunTex, sunSprite, 0.0).rgb * sunOn * mix(vec3(1.0), sunTint, clamp((worldSunVector.y + bodyDepth) / 0.02, 0.0, 1.0));

	// The moon's phase, the same way the game takes it: the day count modulo
	// eight, counting from a full moon on day zero.
	int moonPhase = worldDay % 8;

	// The eight phases are one image laid out in a row, so a cell's own coordinate has to
	// be squeezed into an eighth of the sheet's width.
	vec2 moonPixel = vec2(
		(float(moonPhase) + moonSprite.x) / 8.0,
		moonSprite.y);

	vec3 moonColor = textureLod(moonPhasesTex, moonPixel, 0.0).rgb * moonOn * moonWeight;
#else
	// The vanilla style's water, drawn here rather than read from a file. Batch 964's
	// sprites are photographs, and the point of this branch is the game's own look: a
	// SQUARE sun and a round moon, flat shaded, with the phase worked out from the day.
	//
	// No image is read at all, so nothing here depends on what the pack carries. The shape
	// is not a guess either - batch 964 measured the game's own sprites, and the sun there
	// is an 8x8 block, not a circle.
	//
	// The radius is CELESTIAL_BODY_RADIUS of the quad, which is the fraction the textured
	// branch covers too, so switching style does not resize either body.
	vec2 qSun = quadSun / CELESTIAL_BODY_RADIUS;
	vec2 qMoon = quadMoon / CELESTIAL_BODY_RADIUS;

	// One soft edge, as a fraction of the body's radius. The sprites get theirs from the
	// coverage ramp in the generator; a hard edge on a body this bright crawls as the
	// camera moves, and a square drawn with a hard edge crawls worst of all.
	const float BODY_EDGE = 0.03;

	// Both bodies are SQUARES, which is the game's own sun and Mellow's draw for the moon.
	// The moon was a circle here until batch 967, matching the game's own moon sprite; the
	// author asked for the drawn look Mellow has, and the square is what that look is.
	float sunShape = 1.0 - smoothstep(1.0 - BODY_EDGE, 1.0, max(abs(qSun.x), abs(qSun.y)));
	float moonShape = 1.0 - smoothstep(1.0 - BODY_EDGE, 1.0, max(abs(qMoon.x), abs(qMoon.y)));

	// The phase, computed the way the generator computes it: forty-five degrees per step
	// away from full, and cells 1..3 wane (lit on the left) while 5..7 wax (lit on the
	// right). Both styles therefore show the same phase, from the same day count.
	int moonPhase = worldDay % 8;
	float phaseAngle = radians(45.0 * float(min(moonPhase, 8 - moonPhase)));
	// ⚠️ NO `sqrt(1 - y*y)` HERE (batch 968). The terminator of a SPHERE is an ellipse,
	// x = cos(g) * sqrt(1 - y^2), and that formula is what makes the lit part a DISC. The
	// silhouette is a square now, so putting the ellipse on it gives a circle of light inside a
	// dim square - which is exactly the half-round, half-square moon the author photographed.
	// A flat square body has a flat terminator: a vertical cut at cos(g), and the lit fraction
	// across it is still (1 + cos g)/2, the same number the sprites have.
	float terminator = cos(phaseAngle);
	float lean = (moonPhase >= 1 && moonPhase <= 3) ? -1.0 : 1.0;
	float lit = clamp(0.5 + (terminator + lean * qMoon.x) / BODY_EDGE, 0.0, 1.0);

	float sunOn = sunFront * sunShape;
	float moonOn = moonFront * moonShape;
	// The gate reaches BELOW the horizon (batch 974), and how far below is DERIVED from the
	// body rather than picked by eye - see `bodyDepth` above. Two units meet here and they are
	// not the same one: the altitude arrives as worldSunVector.y, a SINE, while every extent
	// in this file is a TANGENT, because SkyBodyQuad divides by the tangent half-width.
	//
	// The depth is the SQUARE'S CORNER, not its edge. The shape test is
	// max(abs(qSun.x), abs(qSun.y)), so the last part of the body to leave the sky is a corner,
	// at CELESTIAL_BODY_RADIUS * sqrt(2) = 0.3536 quad units - 6.07 deg of altitude at
	// SUN_SIZE 1.0 - against the edge's 0.25 quad units and 4.30 deg. A gate sized to the edge
	// leaves 0.91 deg of untinted corner above the line, which is batch 973's fault (its gate
	// was zero AT the line) preserved at the corners.
	//
	// At SUN_SIZE 1.0 the tint is full to 4.92 deg below the line and zero at 6.07 deg. The
	// photographed body needs nothing of its own: 0.25 / CELESTIAL_REAL_ZOOM = 0.1136 quad
	// units, 1.96 deg, well inside the corner.
	vec3 sunColor = CELESTIAL_SUN_TINT * sunOn * mix(vec3(1.0), sunTint, clamp((worldSunVector.y + bodyDepth) / 0.02, 0.0, 1.0));
	// A flat 3% of the full moon on the dark side, which is what the game's own new moon
	// shows as well: a grey disc rather than a hole in the sky.
	vec3 moonColor = vec3(lit + 0.03) * moonOn * moonWeight;
#endif

	// Each body fades as it sets and rises rather than switching at the horizon,
	// and rain covers both - the same rain that greys the sky and hides the
	// stars, so that the water and the sky above it agree about the weather.
	//
	// Batch 671: these are the sky's own curves, taken from
	// gbuffers_skytextured.fsh, and that is the point of the batch. Until then
	// the reflection used a slow smoothstep either side of the horizon, so the
	// sun in the water was still at about nine tenths of its brightness when the
	// sun in the sky had already gone - the author saw exactly that.
	//
	// Two terms, as in the sky. The body's centre altitude drives the fade, and
	// the part of the image below the horizon is dropped per pixel: the
	// direction behind this pixel *is* the reflected ray, so its world space Y
	// is the height of the piece of the body being drawn, and the lower half of
	// the disc goes into the horizon first.
	#ifdef HORIZON_OCCLUDES_SUN_AND_MOON
		// THE HORIZON IS CLIPPED PER PIXEL, NOT FADED PER BODY (batch 971).
		//
		// Bliss and Eclipse have no whole-disc fade at all - grep their trees for a sun-up
		// term and there is none. The body is simply not drawn where the direction it is being
		// looked at is below the horizon, which is what a horizon does to a disc: the lower part
		// goes under and the rest stays. This pack used to multiply the whole body by
		// `clamp(5 * worldSunVector.y)` and then again by a per-pixel term, so the disc dimmed
		// and then blinked, and no amount of widening the fade made it read as sinking.
		//
		// So the whole-body terms are gone and only the clip is left. The sun is above the
		// horizon when its direction is, and the moon likewise, so no day/night weighting is
		// needed to keep either out of the wrong half of the sky - the clip already does that.
		//
		// The band is narrow on purpose: one pixel of ramp at the horizon, not the twenty
		// degrees this used to smear over.
		float sunUp = 1.0;
		float moonUp = 1.0;

		// worldToSpace takes a world direction into the space the bodies are drawn in (view
		// space in this program, world space in the sky program and the Voxy patch - see the
		// note at the top of the function), so its transpose takes the pixel's direction back to
		// world space, where the horizon is.
		float bodyAltitude = (transpose(worldToSpace) * viewDir).y;
		float bodyHorizon = smoothstep(-0.002, 0.002, bodyAltitude);
	#else
		// The option's off state: the game's own cut, so that the body in the water
		// goes at the same moment as the body in the sky. (Before batch 671 the
		// reflection had a slow smoothstep of its own either side of the horizon;
		// that is what made the two disagree, so it is not the fallback.)
		float sunUp = step(0.0, worldSunVector.y);
		float moonUp = step(0.0, -worldSunVector.y);
		float bodyHorizon = 1.0;
	#endif

	float clear = 1.0 - rainStrength;

	// The glare around each body, in the same units the bodies are measured in.
	//
	// A cube of the falloff rather than a smoothstep, because a glow around a bright source is
	// steep near the middle and long in the tail: the first power is too broad and the fourth
	// is a disc again.
	float sunHalo = pow(max(0.0, 1.0 - length(quadSun) / (CELESTIAL_HALO_REACH * CELESTIAL_BODY_RADIUS)), 3.0);
	// !! THE HALO HAS ITS OWN GATE (batch 974), and it is DEEPER than the body's, not
	// shallower, because the halo is a bigger thing on screen:
	// CELESTIAL_HALO_REACH * CELESTIAL_BODY_RADIUS = 0.65 quad units, which is 11.07 deg of
	// altitude at SUN_SIZE 1.0 against the square's 6.07 deg corner. It reaches further, so it
	// holds its tint longer.
	//
	// That is a FIXED angular radius, not a foreshortened one - the earlier note here had the
	// right answer by the wrong cause. The test is length(quadSun), and length() makes the
	// boundary a CIRCLE in the quad plane; a circle there subtends one angle whatever way the
	// body is turned. (The square, defined by max(|x|, |y|), is the shape that foreshortens its
	// corner. A length() test does not.) `haloDepth` is that angle as a sine, so the halo does
	// not turn white while any lit part of it is above the line.
	vec3 haloColor = CELESTIAL_SUN_TINT * mix(vec3(1.0), sunTint, clamp((worldSunVector.y + haloDepth) / 0.02, 0.0, 1.0)) * (sunHalo * sunUp) * CELESTIAL_HALO;

	return (sunColor * sunUp + moonColor * moonUp + haloColor)
		* (bodyHorizon * bodyBrightness * clear);
#endif
}

#endif // SKY_BODIES_GLSL_INCLUDED
