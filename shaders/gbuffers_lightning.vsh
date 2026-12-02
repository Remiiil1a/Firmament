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

#version 150 compatibility

// ⚠️ THE LIGHTNING BOLT'S OWN VERTEX PASS (batch 948). See plan/README below in the fragment file.
//
// Iris compiles this program with DefaultVertexFormat.POSITION_COLOR (ShaderKey.LIGHTNING), so the
// vertex buffer carries a position and a colour and NOTHING ELSE: there is no texture coordinate,
// no lightmap and no normal to read here. gl_Color is the whole of what the game tells us about the
// bolt's shape, which is why the fragment pass paints with it rather than sampling anything.
//
// The game still decides the geometry: four concentric tubes with a per-segment colour, generated
// in LightningBoltRenderer from the bolt's seed. We take the drawing over, not the shape.

out vec4 boltColour;

void main() {
	boltColour = gl_Color;
	gl_Position = ftransform();
}
