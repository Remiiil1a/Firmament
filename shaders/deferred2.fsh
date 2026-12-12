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

// Added 2026-12-12 by Remiiil1a for Firmament - batch 1022.
//
// THE THIRD ENTRY OF THE DEFERRED ARRAY, and the whole of what it is for is the
// order Iris runs in. The deferred programs run before the translucent geometry
// (IrisRenderingPipeline.beginTranslucents copies the pre-translucent depth and then
// calls DeferredRenderer.renderAll), and the composite passes run at the end of
// renderLevel, after it. That is why the cloud layer's composite lives here and not
// in composite1: written in composite1 it was painted OVER glass, ice and water;
// written here, those surfaces are drawn after it and blend over it with their own
// alpha, so they dim and tint the cloud instead.
//
// It runs after deferred1, which is the pass that marches the layer into colortex15,
// so the buffer it upsamples is this frame's. It must not move back into `deferred`
// itself: colortex15 is written by deferred1, and a deferred program that read it
// would be reading last frame's.
//
// The body is /program/post/cloud_composite.fsh, a library rather than a program, so
// that the reasoning above sits with the code it explains and this file stays what
// deferred1.fsh is: a header, a #version and one include.
#version 150 compatibility
#include "/program/post/cloud_composite.fsh"
