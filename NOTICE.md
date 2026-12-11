# Notices and licensing

**Firmament (edit of coderbot's Steadfast)**, for Minecraft: Java Edition.

This file is the short version of where this pack comes from and what its
licences allow. Read it before redistributing the pack or anything built from
it. The full licence texts are in the files listed at the bottom.

---

## 1. Steadfast, by coderbot (the original work)

This pack is a **modified version** of Steadfast 0.8.0. The modifications were
made by Remiiil1a, dated 2026-09-13 and 2026-09-14; what they consist of is
listed in section 4 and documented in `BATCH_LOG.md` in the project this was
built in. The per-file notices in the source name the version each file was
**first** modified for - further changes to those files are recorded in
`RELEASE_NOTES-v0.3.md` rather than being written back into the notices.

Steadfast's additional terms (permitted by section 7 of the GPLv3) require the
following notice to appear prominently, and as early as possible, on any page or
message that conveys Steadfast or a modified version of it - before any download
link:

> Steadfast is free and open-source software developed by coderbot, and can be downloaded from https://modrinth.com/shader/steadfast-shaders (Modrinth), https://www.curseforge.com/minecraft/shaders/steadfast (CurseForge), or https://github.com/coderbot16/Steadfast (GitHub). Anyone can modify and distribute it under the terms of the GNU General Public License, version 3.

Those same terms also require, for any modified version:

* that its **human readable name end with `(edit of coderbot's Steadfast)`** -
  hence `Firmament (edit of coderbot's Steadfast)`, and hence the
  `(edit of coderbot's Steadfast)` in the string `FIRMAMENT` in
  `shaders/lang/*.lang` and `shaders/environment/lighting/diffuse.glsl`. Do not
  shorten it: the name "Steadfast" may not appear in the name or branding of a
  modified version anywhere else;
* that the **file name include the same thing**, for which the terms suggest the
  suffix `-edit-of-coderbot-Steadfast` - hence
  `Firmament-<version>-edit-of-coderbot-Steadfast.zip`;
* that the GPL and those terms are kept, and that nothing suggests this is an
  official Steadfast release. **It is not.** coderbot does not support it, and
  bug reports about it do not belong in Steadfast's issue tracker.

Steadfast itself is Copyright (C) 2026 coderbot, licensed under the GNU General
Public License version 3 or later, with the additional terms above. There is
**no warranty**, as set out in the GPL.

## 2. Other shaders this pack references

Besides Steadfast, four projects are referenced or quoted from in the code. All
four are credited in the pack's own menu, on a **Special thanks** page under
`Credits & licence` (the `SPECIAL_THANKS` page in `shaders/lang/*.lang`, one
entry per project). That credit is deliberately
**not split up by feature**: it states plainly that this pack references or
quotes code from the projects named in it.

* **Bliss Shader, by X0nk** - an edit of **Chocapic13's** shaders, and credited
  as both for that reason: its own `LICENSE.md` is a single line, `© 2020
  Chocapic13. All rights reserved.`, inherited from the base it edits, so naming
  the edit alone would leave the holder of that notice unnamed. The pack uses
  none of its assets, logos or screenshots. What it follows in code is the Nether
  plumes and the cloud function ported onto this file's own noise and clock, both
  in `shaders/environment/effects/volumetric_fog.glsl`. Whether that use is
  permitted by the base's terms is its author's to say: if you are Chocapic13 or
  X0nk and would like it handled differently, it will be rewritten or removed.

* **Mellow Shader v3.4, by TheCMK** - the temporal antialiasing follows that
  pack's implementation, both its weighting of the history by how far the pixel
  moved and its Catmull-Rom fetch of the history, and the material model follows
  its approach. The material mathematics is from published specifications - the
  GGX distribution, the Smith correlated visibility term, Schlick Fresnel, the
  Henyey-Greenstein phase function, and the labPBR 1.3 channel layout (see the
  shaderLABS LabPBR Material Standard) - but the approach is theirs. Mellow
  Shader is Copyright (c) 2026 TheCMK, licensed under the **MIT License**; a
  verbatim copy is included as `LICENSE-MELLOW-MIT.txt`, and
  `LICENSE-MELLOW-APACHE.txt` from that pack is included as well, because its
  own files ask for the whole licence set to be kept together.
* **Sundial Lite, by geforcelegend** - the metal response follows that pack: its
  table of reflectance values at 82 degrees is copied verbatim, including which
  byte means which metal, and the reflectance curve comes from its Composite0,
  with the threshold generalised into `PBR_REFLECTION_SMOOTHNESS_MIN` so that at
  that option's default the two are the same expression. The PBR diffuse weight
  curve is Sundial's as well, and so are several smaller things named where they
  are used: the thickness window the reflection march accepts an occlusion
  within, its ray-tracing bias, the way a beacon beam's translucent half is
  dropped, the rain fog, and the closest-to-camera tap pattern. **This entry used
  to credit Sundial for the screen-space shadows past the shadow map's reach, and
  that effect was removed in an earlier release** - what is listed here is what is
  actually still in the tree. Sundial Lite is licensed under the **GNU General
  Public License, version 3** - the same licence as this pack, whose copy is
  `LICENSE.md` - so no separate licence file is included for it.
* **Eclipse Shader, by Merlin1809** - an edit of **Bliss Shader**, which is
  itself an edit of **Chocapic13's** shaders, and credited with both for the same
  reason Bliss is: its own `LICENSE.md` is the single line `© 2020 Chocapic13.
  All rights reserved.`, inherited from the base it edits, so naming the edit
  alone would leave the holder of that notice unnamed. The water interaction -
  the waves a player or a boat leaves behind - is ported from it, both the wave
  simulation and the arrangement of the two compute steps that integrate it
  (`shaders/environment/water/`, `shaders/program/water_interaction/`). The shape
  of the coloured-light volume is Eclipse's LPV as well: a voxel grid snapped to
  whole blocks around the player, written by the shadow pass, propagated one step
  per frame by a compute program, and read back with a filter. What is
  deliberately not taken is its treatment of brightness - Eclipse lets the voxel
  field decide how bright a surface is, and this pack keeps that on the lightmap.
  The pack uses none of its assets, logos or screenshots. Whether that use is
  permitted by the base's terms is its author's to say: if you are Chocapic13,
  X0nk or Merlin1809 and would like it handled differently, it will be rewritten
  or removed.
* **No assets are reused from any of them.** No textures, no logos, no
  screenshots, and no project's name is part of this pack's name or branding.

## 3. What this means in practice

* You may modify and redistribute this pack under the **GPLv3**, as long as you
  keep the notices, keep the required name ending, and do not present it as an
  official Steadfast release.
* If you build on any of this, the credits have to travel with it: the Steadfast
  notice quoted in section 1, and the **Special thanks** entries described in
  section 2.
* If you convey this pack anywhere public - a page, a download, a video with a
  download link - the paragraph quoted in section 1 has to appear early on that
  page, before the download link.

## 4. What this edit changes, relative to Steadfast 0.8.0

Versions are counted as: **v0.1** is the material work, **v0.2** is everything
from the cloud layer onward, and **v0.3** is the distant-terrain, temporal
antialiasing and water work after it, **v0.4** is the sky, the reflected sun
and moon, and the settings work after it, **v0.5** is the work after that, and
**v0.6** is bloom, volumetric fog, the rain and snow particles and the sun and
moon's own images, **v0.7** is the End's own sky - the body, the gravitational
lensing behind it and the nebula band it sits in - with the Nether's smoke
plumes and the four styles for the block selection outline, **v0.8** is motion
vectors and the temporal filter rebuilt on them, with the parallax occlusion
mapping and its self-shadowing beside it, and **v1.0.0** is the four
performance tiers, with the water reflection, the option labels and the
profile handling corrected alongside them, and **v1.0.1** is the Nether's
smoke rebuilt - the columns churn, they fade what is behind them and thin out
as they rise, and their light sits in the core of a column rather than spread
evenly across its width - with the End's sky steadied, Voxy's distant terrain
in the End and the Nether lit by the dimension it stands in, and the volumetric
fog's edges and its full-resolution path corrected alongside them. What each release changed is
listed in `CHANGELOG.md` in the short form, and in the `RELEASE_NOTES-*.md`
files in full.

**Added in v0.1**

* labPBR 1.3 material support: normal maps, specular/metal maps, material
  ambient occlusion, subsurface scattering, porosity/wetness, and emissive
  maps, with a debug view for each channel.
* Reflections: a sky term per material, plus optional screen-space reflections
  of the world, computed in the deferred pass.
* The End: its own light, void glow and haze, and a debug view for the checks
  that detect the dimension.
* Tangent frames taken from the geometry's own tangents (`at_tangent`) rather
  than reconstructed from depth, which fixes normal maps flipping at distance.

**Added in v0.2**

* A cloud layer of cube-shaped cells, drawn in place of Minecraft's flat cloud
  boxes, following the pack's weather slowly and drifting with the same wind the
  planar clouds use. Overworld only; it does not cast a shadow on the ground.
* Motion blur along the camera's own travel, with the walk bob left out of it on
  purpose and a blur amount and sample count to tune. Off by default.
* Sun and moon size: their highlights carry the sun's real angular size rather
  than being a single pixel.
* The settings menu's effects page split into sub-pages, with the unfinished
  temporal anti-aliasing marked as experimental.

**Fixed in v0.2**

* The cloud layer stays out of the Nether, and a cloud's own shading is
  hard-edged again.
* Reflections on glass and calm water no longer shiver with the walk bob.
* A held item no longer shows the world through itself, because the hand is no
  longer given an environment reflection at all.
* The sun's highlight was widened in the wrong units and barely changed; it now
  spreads the way half a degree of sunlight should.

**Added in v0.3**

* Screen-space shadows for terrain past the shadow map's reach, handed over at
  the smaller of the shadow distance and the view distance.
* Temporal antialiasing on by default, its history weighted by motion and
  filtered with Catmull-Rom; the pack's own noise moves every frame so that
  there is something for it to average.
* Water that is not lying flat - the sides of waterfalls - drawn as water, with
  its own surface, colour and roughness-filtered reflection.
* The Voxy shader patch fixed: `voxy.json` was written in an older format.

**Added in v0.4**

* The water surface is laid out in the frame the face actually has, taken from
  the geometry's own tangent, instead of one assumed from the world's axes.
  Nothing about the water's colour, absorption, scattering or reflection
  changed; on faces lined up with the world there is no visible difference, and
  the difference is on the ones that are not.
* Water scattering, as three options on the water page. All off by default.
* A star field the pack generates for itself, with its brightness, resolution,
  density and star size to set. It fades in with the night and is covered by
  rain. The game's own star field is still drawn and is unchanged.
* The sun and the moon reflected in water: sized to match the game's own, the
  moon worth a fiftieth of the sun, and water only - glass and ice keep the sky
  reflection and their own Fresnel term.
* Screen-space shadow strength, and a handover between the sun and the moon that
  fades over two degrees either side of the horizon rather than switching.
* The cloud layer's phase, transmittance and height falloff as options.
* A settings menu reorganised into two levels, with every option reachable and
  the shipped profile named the same in both languages.

**Fixed in v0.4**

* A sky that turned solid white for a few seconds in a thunderstorm. The test
  that recognizes the game's star quads also matched the game's own sky colour
  quad whenever all three of its channels came out equal, which is what rain
  drives the sky colour to.
* Screen-space shadows counted a surface behind the ray as an occluder, which is
  the opposite of a shadow; they also changed with the step count.
* Parallax mapping on water now stops at the edge of the vanilla render
  distance, so it no longer steps where this pack's water meets a distant
  terrain renderer's.
* The cloud layer no longer jumps when the sun and the moon change hands, which
  it used to do through the phase and the transmittance.
* The shipped profile no longer shows Chinese in an English menu.
* Options that had several values but rendered as click-to-cycle are sliders
  again.

**Added in v0.5**

* A screen vignette, **on by default**: the corners of the frame lose a little
  of their light. It is applied to the linear light and before the tonemap,
  rather than to the finished image, so that the corners go dark instead of flat.
  Its strength, and where the falloff starts and where it completes, are options.
* Colored shadows: sunlight that has come through stained glass lands on the
  ground in the colour of the pane rather than as a hole in the light, and a
  nether portal tints the light around it with its own glow. How much colour the
  light takes on is an option, and the portal's glow can be switched off on its
  own.
* Volumetric light: the light shafts are drawn **under water** as well as in air,
  along the same light axis, and their strength is a setting - with a multiplier
  of its own for the underwater ones - where before there was no strength setting
  at all.
* Enchantment glint brightness: how bright the sparkle on an enchanted item or a
  piece of armour is drawn.
* Scattering inside the cloud layer, with the number of passes and how much each
  one attenuates as options.
* Reflection settings: a metal reflection strength, the smoothness a surface
  needs before it reflects at all, how far a rough surface's reflection is
  gathered, and a debug view that shows the reflection on its own.
* Smooth parallax: whether the height channel is interpolated across a texel
  rather than sampled at its centre.
* The star field is reflected in water, alongside the sun and the moon.

**Removed in v0.5**

* Water scattering, which v0.4 added: its options and the code behind them are
  gone. The water's absorption, colour and reflection are unchanged.

**Added in v0.6**

* Bloom, with its strength, the brightness it starts at and the radius of the
  spill as options, and the specular highlight of a surface left out of it by
  default.
* Volumetric fog: the air marched through as a medium rather than tinted over the
  frame, at a quarter of the frame's resolution and lit by the shadow map, with a
  world-locked noise medium that drifts with the wind. Density, height, base,
  distance, march steps, the noise and a full-resolution switch are options, and
  rain thickens it.
* Rain and snow particle options: how many times the texture is tiled across a
  rain column, how much of each drop's width is kept, and the particle's colour
  saturation.
* The sun and the moon are reflected from the game's own images - `sun.png` and
  the eight lunar phases, carried by the pack - with a size trim for each body
  and the tilt of their orbit as options.

**Changed in v0.6**

* Temporal antialiasing is off by default and marked experimental.
* The shipped defaults were retuned.

**Added in v0.7**

* The End's own body: a dark core, an Einstein ring produced by gravitational
  lensing, and a halo, with no visible disc behind them - the photosphere, the
  chromosphere and the surface detail of the old three-tier body are gone. The
  ring's size is a setting.
* Gravitational lensing, from the closed-form point-mass solution, so that the
  ring holds the sky behind the body piled up; its contents stream as the sky
  turns.
* A nebula band across the End's sky, which is also what makes the lensing
  visible - against an even starfield there is nothing to see bend.
* Motion for the End's sky, stars and nebula turning together about the band's own
  axis, with a speed setting whose range now reaches twice as high.
* A violet tint for the End's star field, moving both ends of its range of colours
  together so the field keeps its variety.
* Smoke plumes in the Nether: columns rising through the air, with a layer
  gathered under the ceiling, each with a setting of its own.
* Four styles for the block selection outline - vanilla, none, glow and RGB - with
  the glow's colour set per channel from 0 to 255 and a cycle speed for the RGB
  style.

**Changed in v0.7**

* The shipped defaults are the tuned set this release was cut from; ten settings
  moved, including the End's own light to the top of its range, the End's body
  tint to fully violet, and the Nether's plumes to a thicker setting.
* The End's own light is on by default and is now properly saturated violet, with
  the colour compensated for brightness so that raising it does not darken the
  dimension.
* The End's volumetric fog follows the body's own colour, except underwater, which
  stays with the water's fog.
* The End's old three-tier body - off, star and black hole - is gone.
* Three End options that never had any effect are gone: the void glow, the End
  fog, and the switch for the flash suppression, which is now unconditional.

**Fixed in v0.7**

* The End's stars were sliced off with a straight edge by the cell walls. A star
  is now inset by its own radius, which also lifts the ceiling on its size.
* The Overworld's sun and moon are no longer drawn in the End's water; the End's
  own body is reflected there, and the body brightness setting applies in it.

**Added in v0.8**

* Motion vectors, and the temporal filter rebuilt on them: the reprojection of
  the previous frame now lives in one place rather than three, and the filter
  anchors on the nearest depth in a pixel's own neighbourhood, which is what
  stops a silhouette from dragging the history of whatever stands behind it.
  The held item is left out of the camera's translation, because it does not
  move with the world.
* Parallax occlusion mapping, with the height taken from the material the pack
  already reads: a surface whose normal map carries a height in its alpha
  channel is displaced along the view ray, so the albedo and the material maps
  are read where the surface appears to be rather than where the geometry is.
  How deep the surface is, how far it may be displaced on screen, the step
  count and how many of them are refined are settings, with a switch and a
  distance of its own, on a page under **Materials (PBR)**.
* Two ways to read the height field: filtered the way the other material maps
  are, which reads as a surface with a rounded profile, or the height's own
  texel, which shows the field at the resolution it actually has. Which one a
  surface wants depends on what it is, so it is a setting. The height field
  also shadows itself, with a strength of its own, darkening the parts of a
  displaced surface that stand behind the parts in front of them where the
  light arrives at a glancing angle.

**Fixed in v0.8**

* A black blot the temporal filter used to grow and drag across the terrain: a
  history that could not be stored came back as an ordinary black pixel, and
  once a pixel's whole neighbourhood was black the filter held it there. What
  stopped it was not another threshold - those had all been tried - but the
  history's format, changed, with a flag on every pixel for whether its
  history may be believed at all.
* Parallax on surfaces seen nearly edge-on, where the displacement was
  measured in the wrong units at a glancing angle; the sample spiral now
  starts from a jittered point and gathers towards the near end of the height
  range, which is where the detail is.
* Two bands across water: the faint one the beacon beam left, drawn as it was
  into the buffer the water refracts before the beam was finished, and the
  black one on level-of-detail water at the edge of what the level-of-detail
  mod draws, where the water took its refraction from the position the
  refracted ray left the water at; a ray that left the water into the sky is
  now given the sky of the direction it left in.
* Rain drops no longer redraw snow: the three weather settings that shape a
  rain drop were being applied to snow as well, which is drawn by the same
  program, so which of the two a particle is is now read from the particle
  texture, and a flake is left as the resource pack draws it.
* The haze no longer begins at a boundary around the player in rain: haze
  below a hundredth of a unit was culled outright, and in light or moderate
  rain the whole rain term is under that out to about fifteen blocks, so the
  rain had a ring of clear air around the player. The cull is gone, and the
  haze fades in from nothing.

**Added in v1.0.0**

* Four performance tiers - **Low**, **Medium**, **High** and **Toaster** - one
  of them the factory setting. **Medium** is the pack's own look: the temporal
  resolve on, SMAA off, everything else as it was, and what a fresh install
  gets. **High** adds the volumetric fog at full resolution and PBR parallax
  on top of Medium. **Low** gives up the screen-space shadows and the
  screen-space reflections and softens the metal diffuse. **Toaster** turns
  almost everything off - shadows, volumetric clouds, light shafts, bloom,
  SMAA, the temporal resolve, coloured light, the water's and glass's
  reflections, caustics, PBR materials and their reflections - for a machine
  that would not otherwise run the pack at all. A tier is one click rather
  than thirty.

**Changed in v1.0.0**

* The temporal resolve is on by default and was retuned: strength 0.85, jitter
  radius 1.0, history clamp 1.0. SMAA is off by default.
* A tier now sets every option it should and gives every one of them back:
  Iris applies the options a profile names and leaves the others where they
  are, so the default tier now names sixteen more of them - the screen-space
  shadows, bloom, coloured shadows, glass reflections, the sun and moon on
  water, the PBR sub-options, motion blur and full-resolution volumetric fog
  among them - and each tier is a complete configuration again.
* The shipped profile is the Medium tier and is named as one, and the shared
  tier tooltip was rewritten to say, tier by tier, what each one gives up. A
  profile chosen by an older version no longer matches a name, so the list
  reads Custom once until a tier is picked.
* Nine options that had a Chinese label and no English one now have both -
  among them the physical lighting model, underwater darkening, tonemapping,
  the two entity-shadow settings, the caustics distance and the sun and moon
  on water.

**Fixed in v1.0.0**

* Water reflects again when you look along the surface: a band just under the
  horizon lost its reflection where the water was seen level, because of a
  guard the pack had added to the reflection marcher's depth tolerance that
  Steadfast does not have. The guard was deliberate - it is what keeps a
  reflection from being stretched away from the point it came from - and the
  trade is now made Steadfast's way.
* Two profile faults: one value outside its option's allowed list made the
  loader reject a whole profile of Steadfast's own family, everything
  inheriting it included, and the water reflection strength in the shipped
  profile read 1.0 where the pack's own default is 0.5, so the current state
  could never match the default profile and resetting the options showed
  Custom instead of a tier. They agree now, and a reset lands on Medium.
* Two broken lines in the options' language files: the Chinese tier tooltip
  had lost the backslash that continued it, so the rest of its description and
  the whole performance ladder after it became text nothing read, and the
  pack's own entry had a stray line written into its first line, on the same
  line as its key, which left the key unmatchable. Both first lines are
  restored from Steadfast verbatim.

**Added in v1.0.1**

* The Nether's smoke columns churn, each at its own rate, riding the wind the
  leaves and the clouds move on: where the churn is read is offset by the
  column's own density, so a thick column rolls out of step with the gap beside
  it. Two options set how fast the smoke moves and how far apart the columns are.
* A bed of smoke at the foot of the columns, carved by the same moving noise as
  the smoke above it, which is what they rise out of rather than standing in
  mid-air. How far up it reaches and how thick it is are options.
* A thin haze that fills the Nether's air, the same everywhere in the dimension
  and tinted by the game's own fog colour; it only ever adds light.
* A column's light is brightest in its middle and falls away towards its thin
  edge, with the core taking a deeper, hotter colour. It cannot brighten
  anything, and 0.0 gives back the old flat colour.

**Changed in v1.0.1**

* The columns fade what is behind them instead of only adding glow, and their
  own glow is shaded: the dimming is charged for every block of column a sight
  line crosses, so it builds up along the view, and the shading leaves the near
  face lit and the far side dark. 0.0 on either is the old flat, add-only look.
* The columns thin out as they rise: how far one keeps its density is an option,
  and over that height it falls to about a third of what it is at the lava.
* The smoke close to the player is no longer cleared away so widely: the radius
  was 24 and is 8, which still fades the smoke right at the eye.
* The Nether page went from three options to seventeen, and four of its labels
  now say what the option does: **Plume rise** is **Plume churn offset**,
  **Ceiling smoke** is **Ceiling smoke density**, **Plume churn** is **Plume
  churn speed** and **Plume clearing around the eye** is **Plume clearing
  radius**. The first two rename the setting itself, so a value saved under the
  old name goes back to its default once, and the page's defaults are the
  author's own tuning in game.

**Fixed in v1.0.1**

* The End's sky no longer shakes as the player moves. The End body, the
  gravitational lensing behind it and the starfield it bends used to creep with
  every step of the camera: the direction they are placed at was taken from a
  quantity that still carried the camera's own position, and that part was never
  cancelled out, so it turned a little further with each step. It is computed
  whole now, and the sky holds still.
* Voxy's distant terrain is lit by the dimension it stands in. Terrain drawn by
  Voxy in the End and the Nether was shaded as if it stood in the Overworld, so
  the far terrain and the chunks beside it disagreed. Each of the two dimensions
  has a set of programs of its own now, and the two are lit alike.
* The volumetric fog's edges are resolved against the geometry. The fog is
  marched at a quarter of the frame and put back on the full frame with the
  depth taken into account, so an edge lands where the surface behind it is
  instead of being smeared across it.
* Full-resolution fog works again. With it on, the fog was read from the
  quarter-resolution grid and drawn shrunken into a corner of the screen,
  because the size the buffer had been given and the size the reader assumed
  had drifted apart; the reader asks the fog's own image for its size now,
  whichever of the two it is. The option had also dropped out of the menu and
  out of the High tier along the way, and both are back.
* A cause of black speckles at silhouettes is gone. A fog sample taken from
  outside the fog's own image, or a distance that came back as not-a-number,
  could leave a black dot on an edge. The reads are held inside the image, a
  non-finite distance is refused, and an empty sum falls back to the smoothed
  read rather than to a hole.

**Changed in v1.0.2**

* The volumetric fog's master switch carries the fog's own name now, and the
  light-shaft options moved onto that page with it; the page's layout is tidied.
* Three user-visible wording corrections from the comment audit: volumetric cloud
  cells are 24 blocks (not 12), the reflection blur costs five sky samples (not
  eight), and `END_GIANT_SIZE`'s "real sun" is 0.0046 (not 0.0045).

**Fixed in v1.0.2**

* The duplicated `skyAmbientLuminance` definition is gone, so Iris no longer logs
  `Ignoring duplicated custom uniform name`.
* The `deferred` pass's `==` clause that never took effect is not written at all
  now; the pass was always on, so nothing changed on screen.

**Changed in v1.0.3**

* The volumetric fog's density is four settings, one per part of the day, walked as
  an arc around the sun's clock; the End has one density rather than four, the
  Nether's air has its own, and water has one that follows neither the clock nor the
  rain. The layer's height, the rain multiplier and the shafts' strength are
  settings too, and the shafts' range now reaches 10.0.
* The shipped defaults are a curve: 0.010 at dawn, 0.0 at noon, 0.004 at dusk,
  0.008 at night, a 32-block layer, rain doubling the medium, shafts at 5.0 and a
  minimum ambient brightness of 0.02. **An existing picture changes.** Four equal
  densities of 0.004 and a strength of 2.0 restore what v1.0.2 drew.
* The medium is lit rather than painted: it takes an ambient term, so air the sun
  does not reach is no longer black, and a scattering phase, so its brightness
  depends on the angle between the view and the sun.
* The march stops at the first opaque surface rather than the first surface, so
  glass, ice and Nether portals no longer swallow the fog behind them; it ends with
  a fade rather than a cut; it is temporally denoised; and its upscale rejects taps
  belonging to a different surface. The shadow filter is an irregular sixteen-point
  kernel spanning a whole step, with no per-frame rotation.
* Water and caves: the medium ends at the water's surface when seen from above, is
  tinted by the water and attenuates its own light underwater, fades out where the
  sky cannot reach it, and no longer draws the sun or the moon into a water surface
  with no sky above it.

**Fixed in v1.0.3**

* The light shafts no longer sway as the player walks: the march placed its ray from
  the camera's position, where the depth buffer's rays start from the eye the world
  was drawn from, and view bobbing moves that eye away from it.
* The fog no longer swims when the camera is turned: the denoise's fast path for a
  camera that has not moved tested only its position, which a rotation does not
  change.
* Noon's density setting now applies: `sunAngle` is the day split into quarters
  rather than an angle in radians, and dividing it by 2π confined the whole day to
  the first quarter, out of reach of the evening and night values.
* Looking down at water no longer accumulates fog inside it.
* Several builds did not compile, each reported by the driver rather than by this
  project's own checks: a variable declared in a branch and read outside it, an
  include inside a branch the build compiles away, a form feed in a comment, a
  four-component constructor given two components, and a float assigned from a
  function returning a vector.

**Changed in v1.0.4**

* The nether portal, the end portal and the end gateway are drawn by the pack: three
  surfaces, three switches, each with real parallax. The nether gate ships off.
* The two end surfaces' stars are drawn by the same four settings that draw the End
  sky's stars (`END_STAR_DENSITY`, `END_STAR_SIZE`, `END_STAR_BRIGHTNESS`,
  `END_STAR_TINT`), with a gain on the pack's side so they read as light rather than
  as dust.

**Fixed in v1.0.4**

* Turning a portal surface off no longer fails to compile: the include a surface
  needed was removed with the option while the code that used it stayed.
* The nether portal no longer shows the terrain and the volumetric fog behind it: it
  marks itself as a boundary of the medium, the mark water already writes.
* The end gate no longer renders black away from the world origin: its star field is
  sampled in the surface's own world position rather than in a coordinate a distant
  gate barely varies across.

**Removed in v1.1.0**

* SMAA is gone: its three programs and the copy of each in both dimension
  folders, `lib/smaa.glsl`, the four options that drove it (`SMAA`,
  `SMAA_THRESHOLD`, `SMAA_SEARCH_DISTANCE`, `SMAA_DEBUG`) and the two textures
  it sampled under `img/`. It shipped switched off, so no default configuration
  changes; with the temporal resolve off there is no anti-aliasing now.

## 5. Files

| File | What it is |
|---|---|
| `LICENSE.md` | GNU GPL version 3 - Steadfast's licence, unchanged |
| `LICENSE-ADDITIONAL-TERMS.md` | Steadfast's additional terms under GPLv3 section 7, unchanged. **Read this one.** |
| `LICENSE-MELLOW-MIT.txt` | MIT License, Copyright (c) 2026 TheCMK - verbatim copy from Mellow Shader v3.4 |
| `LICENSE-MELLOW-APACHE.txt` | Apache License 2.0 - verbatim copy from Mellow Shader v3.4 |
| `README.md` | What the pack is, what it adds, what it costs |
| `README.zh-CN.md` | The same, in Simplified Chinese |
| `CHANGELOG.md` | What changed in each release, in the short form |
| `CHANGELOG.zh-CN.md` | The same, in Simplified Chinese |
Two further things are **not shipped inside the pack**. They are kept with the
project the pack is built in:

* `RELEASE_NOTES-*.md` - what changed in each release, one file per version.
* `BATCH_LOG.md` (formerly `PBR_PORTING.md`) - the working notes behind every
  change this edit makes: options, verification checklist, known limits, and the
  changes that were tried and then reverted, with the reason.

The comments in the shaders that point at one of `BATCH_LOG.md`'s sections are
pointing at that copy.

If a distributor removes any of the files in this list, the result is not
distributable.
