# Hardware_Course_Design

FPGA Minecraft-style voxel renderer for Nexys4 DDR / Xilinx Artix-7.

This project implements a small Minecraft-like voxel world directly on FPGA. It uses VGA output, BRAM-based frame buffers, a COE-initialized block map, texture ROM, and a DDA raycasting pipeline to render a 3D block scene in real time.

## Preview

### System Framework

![System framework](figs/framework/6AB3B04A62217937C67D586E94FADB59.png)

### On-board Rendering

| Tree house | Wooden house | Monument |
|---|---|---|
| ![Tree house](figs/buildings/%E5%BE%AE%E4%BF%A1%E5%9B%BE%E7%89%87_20260629193510_895_3.jpg) | ![Wooden house](figs/buildings/%E5%BE%AE%E4%BF%A1%E5%9B%BE%E7%89%87_20260629194148_900_3.jpg) | ![Monument](figs/buildings/%E5%BE%AE%E4%BF%A1%E5%9B%BE%E7%89%87_20260629194552_901_3.jpg) |

### Simulation and Resource Report

| Vivado simulation | Resource report |
|---|---|
| ![Vivado simulation](figs/simulation/%E5%BE%AE%E4%BF%A1%E5%9B%BE%E7%89%87_20260629195020_902_3.png) | ![Resource report](figs/resource/F46D932F0000B7C2BEC88DDCBACCA229.png) |

## Technical Highlights

- 640x480 VGA output with 320x240 internal rendering for smoother dynamic refresh.
- Hardware DDA voxel raycasting over a 64x64x32 block world.
- Ping-pong frame buffers to decouple rendering writes from VGA scan-out reads.
- COE-initialized map RAM and texture ROM for terrain, buildings, and block textures.
- RGB444 texture mapping with per-face texture remapping for grass, wood, furnace, worktable, jukebox, and other blocks.
- Button and switch input for camera movement, view rotation, block selection, placing, and destroying.

## Project Structure

- Vivado project: `minecraft_mc.xpr`
- Top module: `src/vga_bram_dual.v`
- Constraints: `xdc/top.xdc`
- Bitstream: `vga_bram_dual.bit`
- Map generator: `src/gen_world_coe.c`
- Texture generator: `src/gen_texture_coe.ps1`
- Map and texture initialization: `src/map_ram.coe`, `src/texture_rom.coe`
- Texture assets: `res/remapped_texture/`
- Project screenshots: `figs/`

## Open

Open `minecraft_mc.xpr` with Vivado. The project was generated with Vivado 2022.2.

To run on hardware, program `vga_bram_dual.bit` to a Nexys4 DDR board and connect the VGA output to a display. If a VGA-to-HDMI adapter is used, make sure the adapter is powered when required.
