# Hardware_Course_Design

FPGA Minecraft-style voxel renderer for Nexys4 DDR / Xilinx Artix-7.

## Project

- Vivado project: `minecraft_mc.xpr`
- Top module: `src/vga_bram_dual.v`
- Constraints: `xdc/top.xdc`
- Main report: `PROJECT_REPORT.md`
- Bitstream: `vga_bram_dual.bit`

## Main Features

- 640x480 VGA output with 320x240 internal rendering
- Ping-pong frame buffers
- DDA voxel raycasting
- 64x64x32 block world stored in BRAM
- 16 block types with texture ROM
- Camera movement, view rotation, block placing and destroying

## Open

Open `minecraft_mc.xpr` with Vivado. The project was generated with Vivado 2022.2.
