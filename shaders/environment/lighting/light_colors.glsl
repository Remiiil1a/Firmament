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

// Added 2026-09-13 by Remiiil1a for Firmament - v0.1 (edit of coderbot's Steadfast).

// The color of the light that each family of light-emitting blocks gives off.
//
// Recorded: Steadfast had one block light color for the whole world, a warm
// orange - a reasonable average, and completely wrong for a soul lantern or a
// redstone torch. The same history is written out at BlockLightTint in
// /environment/lighting/diffuse.glsl, which replaced that average for the light
// that falls on everything else. This file replaces it on the faces of the block
// that is doing the glowing, which is the only place where Minecraft tells us
// which light source we are looking at: its light map stores how much light
// arrived at a position, not what color it was or where it came from.
//
// The colors below are therefore not just the block's own texture tinted - a
// torch's texture is mostly a brown stick, and its light is not brown. They are
// chosen to match what the block actually lights its surroundings with.
//
// Where the light lands on everything else is carried by two routes that share
// this one palette. The main one since batch 696 is the flood fill in
// /environment/lighting/light_volume.glsl: the shadow program looks a block's
// color up here and writes it into a voxel grid, and the grid carries it through
// the air. The other is the light bleed in /program/post/light_bleed.fsh, which
// spreads the colors written here across nearby surfaces; its route is one call
// - LightSourceSurfaceColor is called once in the pack, in /program/world/
// lit.fsh, in the block self-emission section, and what it returns is written
// into the light source mask that pass reads. That pass holds no palette of its
// own and does not include this file, so these are the only colors in it.

// Whether light-emitting blocks take their real color, rather than being tinted
// by their own texture. Also what decides whether the light bleed pass is
// switched on: program.composite3.enabled in shaders.properties names this
// option, and composite3.fsh is the pass (formerly composite2 before the b1046
// composite pass shift). The pass's own code carries no guard
// of ours, so turning the option off is what stops it being compiled rather than
// a branch inside it, and what the mask holds when the option is off is the
// plain texture color, because that is what LightSourceSurfaceColor returns.
#define COLORED_LIGHTS

// How far the color of a light source replaces the color of its texture.
//
// At 1.0 the emitter is lit purely by its own light color, keeping only the
// texture's brightness. Lower values blend back towards the texture, which is
// what to use if a resource pack's textures carry detail you would rather not
// lose on the emissive parts.
#define COLORED_LIGHTS_STRENGTH 1.0 // [0.0 0.25 0.5 0.75 1.0]

// The color of the light a block gives off, or black if it is not a light
// source.
//
// The range check comes first so that the overwhelming majority of surfaces -
// everything without an ID of its own - pay two comparisons and nothing else.
vec3 BlockLightColor(uint materialID) {
	// An early out rather than a range test. The light IDs used to be one band,
	// LIGHT_WARM through LIGHT_AMETHYST; the families added in batch 697 sit at
	// 40 to 43, above the geometry selector's field so that their numbers survive
	// to the shadow program intact. A band test would have to span 7 to 43, and
	// the IDs between those two sets - STAINED_GLASS, the geometry-selected
	// campfire, the portal - would be admitted only to fall through the chain
	// below. The early out is instead the comparison that was always there for
	// GENERIC, which is what nearly every fragment in the frame carries, and the
	// handful of other non-light IDs pay the chain and nothing more.
	if (materialID < LIGHT_WARM) {
		return vec3(0.0);
	}

	if (materialID == LIGHT_WARM) {
		// Torch flame, and the same warm glow from glowstone and lanterns.
		return vec3(1.0, 0.52, 0.20);
	} else if (materialID == LIGHT_SOUL) {
		// Soul fire burns cyan, and soul lanterns match it.
		return vec3(0.25, 0.72, 1.0);
	} else if (materialID == LIGHT_REDSTONE) {
		return vec3(1.0, 0.13, 0.08);
	} else if (materialID == LIGHT_LAVA) {
		// Deeper and redder than a torch, closer to blackbody glow.
		return vec3(1.0, 0.32, 0.06);
	} else if (materialID == LIGHT_SEA) {
		// Sea lanterns are very slightly cool rather than pure white.
		return vec3(0.72, 0.94, 1.0);
	} else if (materialID == LIGHT_END_ROD) {
		return vec3(0.88, 0.82, 1.0);
	} else if (materialID == LIGHT_CRYING) {
		return vec3(0.35, 0.55, 0.95);
	} else if (materialID == LIGHT_AMETHYST) {
		return vec3(0.72, 0.42, 1.0);
	} else if (materialID == NETHER_PORTAL) {
		// The nether portal, which is a light source and was one before batch 739
		// as well - see the note on NETHER_PORTAL_TINT in
		// /environment/materialIDs.glsl for why its colour is authored rather than
		// sampled from its texture.
		//
		// BATCH 740 PUT IT BACK. Batch 738 stored NETHER_PORTAL_TINT directly in
		// shadow.vsh's LightVolumeWriteTerrain, as a special case beside the
		// palette. Batch 739 replaced that function with one that writes the block's
		// ID and lets this file answer for it - and never added the portal to the
		// palette, so the ID fell through the whole chain to the black below and the
		// portal emitted nothing at all. The author's report is exactly that: the
		// portal stopped lighting the ground under it.
		//
		// This does NOT colour the portal's own face, which is the thing the old
		// special case was avoiding. The fragment stage never sees 38: FetchMaterialID
		// in lit.vsh answers GLASS for it in the translucent path, and EncodePerFace
		// keeps four bits, so 38 arrives as 6 - GLASS - on every path. The surface is
		// drawn by PORTAL_NETHER in /program/world/lit.fsh and keeps its own tint.
		return NETHER_PORTAL_TINT;
	} else if (materialID == LIGHT_FROGLIGHT_OCHRE) {
		// The froglight colors are the blocks' own glow - their textures carry
		// them - and the fill needs the family so that a froglight is an emitter
		// rather than a wall. These are the colors their textures glow in.
		return vec3(1.0, 0.78, 0.42);
	} else if (materialID == LIGHT_FROGLIGHT_VERDANT) {
		return vec3(0.50, 1.0, 0.52);
	} else if (materialID == LIGHT_FROGLIGHT_PEARLESCENT) {
		return vec3(1.0, 0.70, 0.92);
	} else if (materialID == LIGHT_COPPER) {
		// Copper fire burns green - that is what tells a copper torch from every
		// other torch in the game, and it is the whole reason this family exists.
		return vec3(0.40, 1.0, 0.78);
	} else if (materialID == LIGHT_REDSTONE_LAMP) {
		// A lit redstone lamp is a full-strength source and shares nothing with a
		// redstone torch but its hue. See LIGHT_REDSTONE_LAMP in
		// /environment/materialIDs.glsl for why it is a family of its own.
		return vec3(1.0, 0.13, 0.08);
	} else if (materialID == LIGHT_MAGMA) {
		// BATCH 745: Eclipse's ratio, not the pack's own.
		//
		// This was vec3(1.0, 0.32, 0.06), which normalises to (1.0, 0.32, 0.06) -
		// a very saturated orange. Eclipse's BLOCK_MAGMA is
		// vec3(0.747, 0.323, 0.110) (dimensions/setup.csh:630-634), which
		// normalises to (1.0, 0.432, 0.147).
		//
		// The absolute scale does not matter and is not what was compared: the
		// field stores a colour normalised to its brightest channel with the level
		// in alpha (see LightVolumeEncode), so only the RATIO survives to the
		// picture. What changes is the green and blue: 0.32 -> 0.432 and
		// 0.06 -> 0.147, which is a less saturated, slightly paler orange. The
		// author's report is that ours reads too saturated next to Eclipse's.
		//
		// The value is written in Eclipse's own scale rather than pre-normalised,
		// so that it can be compared against the reference line for line. Nothing
		// downstream cares: BlockLightColor's output is normalised by the fill.
		return vec3(0.747, 0.323, 0.110);
	} else if (materialID == LIGHT_AMETHYST_CLUSTER) {
		return vec3(0.72, 0.42, 1.0);
	} else if (materialID == LIGHT_COPPER_BULB) {
		// BATCH 747. Eclipse's LightColor_CopperBulb (dimensions/setup.csh), used
		// for every oxidation state. The bulb dims as it oxidises - 15, 12, 8, 4 -
		// which is a RANGE difference rather than a colour one, so the two ids
		// below share this colour and differ only in BlockLightRange.
		return vec3(1.0, 0.7, 0.6);
	} else if (materialID == LIGHT_COPPER_BULB_DIM) {
		return vec3(1.0, 0.7, 0.6);
	} else if (materialID == LIGHT_REDSTONE_ORE) {
		// Eclipse's LightColor_RedstoneTorch, which is what it gives redstone ore.
		return vec3(0.939, 0.305, 0.164);
	} else if (materialID == LIGHT_LIGHT_BLOCK) {
		// Eclipse's LightColor_LightBlock is vec3(0.7) - a neutral grey, which is
		// right for a block whose whole purpose is to be a light with no colour.
		return vec3(0.7);
	} else if (materialID == LIGHT_SCULK_SENSOR) {
		return vec3(0.1, 0.4, 1.0);
	} else if (materialID == LIGHT_BREWING_STAND) {
		return vec3(0.636, 0.509, 0.179);
	} else if (materialID == LIGHT_AMETHYST_BUD) {
		// Eclipse's LightColor_Amethyst, the same colour the cluster uses.
		return vec3(0.464, 0.227, 0.788);
	} else if (materialID == LIGHT_LAVA_CAULDRON) {
		// Eclipse gives a lava cauldron BLOCK_LAVA's colour and range, which is
		// what a cauldron full of lava is.
		return vec3(0.959, 0.302, 0.106);
	} else if (materialID == FIRE) {
		// BATCH 747. Eclipse's BLOCK_FIRE (dimensions/setup.csh): a warm orange,
		// range 15. Fire was in block.10006 with glass, so it was transparent and
		// emitted nothing - the author's report is that its light is too dim, and
		// the truth is that there was none.
		return vec3(0.864, 0.598, 0.348);
	}

	return vec3(0.0);
}

// How far the light a block gives off reaches, in blocks.
//
// This is the other half of the palette, and since batch 739 it is what sets a
// source's reach in the flood fill. Before this batch the fill emitted one fixed
// value and a single decay constant decided every source's reach, so a magma
// block lit as far as a glowstone and the only thing that differed between them
// was the colour. Eclipse carries a range per block
// (dimensions/setup.csh:103-121, `lightRange`), and the author asked for that
// shape.
//
// The numbers are the game's own light levels, which is the only defensible
// source for them: a torch is 14, glowstone 15, a soul torch 10, a magma block 3.
// Where a family lumps blocks with different levels the family is split instead of
// averaged - see LIGHT_REDSTONE_LAMP, LIGHT_MAGMA and LIGHT_AMETHYST_CLUSTER in
// /environment/materialIDs.glsl - because a lamp that reaches seven blocks is a
// lamp that looks broken.
//
// A block that is not a source answers zero, which is the same answer
// BlockLightColor gives, and the two are read together by the propagation: a
// voxel with a colour and no range emits nothing, and a voxel with a range and no
// colour emits black.
float BlockLightRange(uint materialID) {
	if (materialID < LIGHT_WARM) {
		return 0.0;
	}

	if (materialID == LIGHT_WARM) {
		// Torch, lantern, glowstone, jack o'lantern, shroomlight, furnace. The
		// torch is 14 and the glowstone 15; the family takes the torch's number
		// because a torch is what the player places most of, and one level of
		// reach is not visible at this scale.
		return 14.0;
	} else if (materialID == LIGHT_SOUL) {
		return 10.0;
	} else if (materialID == LIGHT_REDSTONE) {
		// Redstone torches. The lamp is 15 and has its own family below.
		return 7.0;
	} else if (materialID == LIGHT_LAVA) {
		return 15.0;
	} else if (materialID == LIGHT_SEA) {
		return 15.0;
	} else if (materialID == LIGHT_END_ROD) {
		return 14.0;
	} else if (materialID == LIGHT_CRYING) {
		// Crying obsidian is 10 and a sculk catalyst 6. The obsidian is the one
		// that is placed on purpose.
		return 10.0;
	} else if (materialID == LIGHT_AMETHYST) {
		// Respawn anchor, enchanting table, large amethyst bud. The anchor is 15
		// and has its own family below; this one is the table's 7.
		return 7.0;
	} else if (materialID == NETHER_PORTAL) {
		// Eleven, which is Eclipse's number for the same block
		// (dimensions/setup.csh:957-962, BLOCK_NETHER_PORTAL). The game itself does
		// not give the portal a light level - it is not a light source in vanilla at
		// all - so there is no "the game's own number" to take here, and the
		// reference implementation is the only defensible source. Eleven is also
		// what makes the portal read as a source rather than as a lamp: it lights
		// the floor under it and stops well short of a glowstone.
		//
		// This branch is what makes the portal emit at all. See the note on the
		// matching branch in BlockLightColor above for what batch 739 dropped.
		return 11.0;
	} else if (materialID == LIGHT_FROGLIGHT_OCHRE
		|| materialID == LIGHT_FROGLIGHT_VERDANT
		|| materialID == LIGHT_FROGLIGHT_PEARLESCENT) {
		return 15.0;
	} else if (materialID == LIGHT_COPPER) {
		return 14.0;
	} else if (materialID == LIGHT_REDSTONE_LAMP) {
		return 15.0;
	} else if (materialID == LIGHT_MAGMA) {
		return 3.0;
	} else if (materialID == LIGHT_AMETHYST_CLUSTER) {
		return 5.0;
	} else if (materialID == LIGHT_COPPER_BULB) {
		// BATCH 747. A copper bulb is level 15 and dims as it oxidises: exposed 12,
		// weathered 8, oxidised 4. Eclipse carries the same four numbers
		// (dimensions/setup.csh, block.180-183), and they are the game's own.
		return 15.0;
	} else if (materialID == LIGHT_COPPER_BULB_DIM) {
		// The three oxidised states share one id, so they share one range. The
		// average of 12, 8 and 4 is 8, and that is what this takes: the fill
		// carries one number per material, so the three cannot be told apart.
		// Recorded rather than silently picked - a weathered bulb reaches exactly
		// as far as the game says, and an exposed or oxidised one is off by four.
		return 8.0;
	} else if (materialID == LIGHT_REDSTONE_ORE) {
		return 7.0;
	} else if (materialID == LIGHT_LIGHT_BLOCK) {
		return 1.0;
	} else if (materialID == LIGHT_SCULK_SENSOR) {
		return 1.0;
	} else if (materialID == LIGHT_BREWING_STAND) {
		return 1.0;
	} else if (materialID == LIGHT_AMETHYST_BUD) {
		return 2.0;
	} else if (materialID == LIGHT_LAVA_CAULDRON) {
		return 15.0;
	} else if (materialID == FIRE) {
		// BATCH 747. Fire is level 15 in the game, and Eclipse carries the same
		// number (dimensions/setup.csh, BLOCK_FIRE).
		return 15.0;
	}

	return 0.0;
}

// The color of the light a BLOCK ENTITY gives off, by the number it arrives as.
//
// The palette above is written in material IDs because that is what the block
// path has: terrain arrives through mc_Entity and is decoded into a material. A
// block entity is drawn by its own renderer and has no mc_Entity at all - the
// only thing the game tells the shader about it is the number block.properties
// gave it, in the blockEntityId uniform - so the two portal surfaces, which are
// block entities, cannot name a material and are answered here by the raw number
// instead. This is the same question BlockLightColor answers, asked in the other
// space, which is why it lives beside the palette rather than in the shadow
// program that is its only caller today.
//
// The other half of their arrival is not in this file. A colour answer is worth
// nothing unless the geometry carrying it is drawn in the pass that writes the
// fill, and block entities are drawn there only because shaders.properties submits
// them (batch 719; the note on REAL_TIME_BLOCK_ENTITY_SHADOWS in
// /environment/materialIDs.glsl explains why that submission is tied to the fill
// rather than to their shadows). Between batch 697, which wrote the two answers
// below, and batch 719, they were answered and never asked: the shadow pass never
// drew a block entity, so the end portal's cold violet never entered the fill and
// the room it stands in was lit by the pack's warm block light tint instead.
//
// THE END PORTAL IS NOT A LIGHT SOURCE, AND THAT IS THE WHOLE OF BATCH 730.
//
// Batches 697 to 729 treated it as one: it was given a cold violet here, the
// shadow pass was made to draw block entities so that the colour could reach the
// fill (719), and the voxel it landed in was argued over for three batches (727,
// 729). Every one of those batches was fixing a symptom of the same wrong
// premise, and the author's own screenshots are what settled it: the light
// strobed as the camera moved, it spilled a block east and south, and it
// disappeared whenever the portal left the view.
//
// Eclipse-Shader-Unstable, which the author pointed at, does not have any of
// those problems because it does not do this at all. Its voxel mask admits a
// block entity only when `blockEntityId > 0 && blockEntityId < 500`
// (lib/voxel_write.glsl:134), and its own BLOCK_END_PORTAL is 500
// (lib/blocks.glsl:331) - so the portal is excluded by construction. What the
// portal gets instead is an emissive surface: endPortalEmission, written to
// OutSpecular.a in dimensions/all_solid.fsh. It glows; it does not light the
// room.
//
// That is the trade this pack now makes too, on the author's instruction. The
// portal's own surface is still drawn by PORTAL_END in /program/world/lit.fsh,
// which is where its look actually comes from and which this file does not
// touch. What is gone is the coloured light it used to cast on the ground.
//
// The gateway is kept, and the difference is not arbitrary: it is an end rod.
// block.10012 gives it the end rod's own light number, so its colour is asked of
// that family rather than written out a second time, and a gateway really is a
// light source in the game. Eclipse keeps it for the same reason - its
// BLOCK_END_GATEWAY is 187, comfortably inside the same `< 500` gate that
// excludes the portal.
//
// Every other block entity is not a light source and gets black, which is the
// answer BlockLightColor gives for a number that is not in the palette. A block
// entity that answers black writes no voxel at all rather than a solid one; see
// LightVolumeWriteBlockEntity in /program/shadow/shadow.vsh.
vec3 BlockEntityLightColor(float blockEntityId) {
	if (blockEntityId == END_GATEWAY_BLOCK_ID) {
		return BlockLightColor(LIGHT_END_ROD);
	}

	return vec3(0.0);
}

// The color a light source's own surface should be lit with, given the color of
// its texture.
//
// Only the texture's brightness survives: the color is the light's own, taken
// from BlockLightColor above, and the texture contributes nothing but its
// luminance (so its saturation goes too, not only its hue). Glowing the whole
// face in a flat color instead would turn a torch into an orange rectangle,
// losing the shape of the flame that makes it read as a torch at all.
//
// The caller is what makes this the emitter's own face rather than every
// surface: lit.fsh uses the result only where the light map says the block is
// emitting, and only the emitter's own color is carried into the light source
// mask.
vec3 LightSourceSurfaceColor(uint materialID, vec3 surfaceColor) {
	#ifndef COLORED_LIGHTS
		return surfaceColor;
	#else
		vec3 lightColor = BlockLightColor(materialID);

		if (lightColor == vec3(0.0)) {
			return surfaceColor;
		}

		// Rec709 luminance, since the surface color is linear here.
		float brightness = dot(surfaceColor, vec3(0.2126, 0.7152, 0.0722));
		vec3 colored = lightColor * brightness;

		return mix(surfaceColor, colored, COLORED_LIGHTS_STRENGTH);
	#endif
}
