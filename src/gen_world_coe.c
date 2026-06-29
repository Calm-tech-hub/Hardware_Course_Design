//******************************************************************************
// gen_world_coe.c - Generate map_ram.coe for Minecraft FPGA
//
// World: 64x64x32 block grid, stored in map_ram (131072 x 4-bit True Dual Port BRAM)
//   Address = {z[4:0], y[5:0], x[5:0]}
//   Coordinate system: +z = sky, camera looks +y
//
// Build: gcc gen_world_coe.c -o gen_world_coe.exe -lm
// Run:   gen_world_coe.exe   -> map_ram.coe
//******************************************************************************

#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include <math.h>

#define MX 64
#define MY 64
#define MZ 32

// ---- Block type IDs ----
#define BLOCK_AIR                     0
#define BLOCK_DIRT                    1
#define BLOCK_GRASS                   2
#define BLOCK_OAK_LOG                 3
#define BLOCK_OAK_LEAVES              4
#define BLOCK_OAK_PLANKS              5
#define BLOCK_GLASS                   6
#define BLOCK_JUKEBOX                 7
#define BLOCK_STONE_BRICKS            8
#define BLOCK_COBBLESTONE             9
#define BLOCK_CRAFTINT_TABLE          10
#define BLOCK_IRON_BLOCK              11
#define BLOCK_GOLD_BLOCK              12
#define BLOCK_REDSTONE_BLOCK          13
#define BLOCK_DIAMOND_BLOCK           14
#define BLOCK_FURANCE                 15

// ---- World storage: world[z][y][x] ----
unsigned char world[MZ][MY][MX];

// ---- Terrain height map ----
int height[MX][MY];

//==========================================================================
// Helper functions
//==========================================================================
void set_block(int x, int y, int z, unsigned char t) {
    if (x >= 1 && x < MX - 1 && y >= 1 && y < MY - 1 && z >= 1 && z < MZ - 1)
        world[z][y][x] = t;
}

void set_layer(int z, unsigned char t) {
    for (int x = 1; x <= MX - 1; x++)
        for (int y = 1; y <= MY - 1; y++)
            set_block(x, y, z, t);
}

void set_rec(int x1, int y1, int z, int x2, int y2, unsigned char t) {
    for (int x = x1; x <= x2; x++)
        for (int y = y1; y <= y2; y++)
            set_block(x, y, z, t);
}

void set_cuboid(int x1, int y1, int z1, int x2, int y2, int z2, unsigned char t) {
    for (int z = z1; z <= z2; z++)
        set_rec(x1, y1, z, x2, y2, t);
}

void set_wall_x(int x, int y1, int y2, int z1, int z2, unsigned char t) {
    for (int y = y1; y <= y2; y++)
        for (int z = z1; z <= z2; z++)
            set_block(x, y, z, t);
}

void set_wall_y(int y, int x1, int x2, int z1, int z2, unsigned char t) {
    for (int x = x1; x <= x2; x++)
        for (int z = z1; z <= z2; z++)
            set_block(x, y, z, t);
}

//==========================================================================
// Place an oak tree at (tx, ty, tz)
//==========================================================================
void place_oak_tree(int tx, int ty, int tz) {
    // Trunk
    set_block(tx, ty, tz,     BLOCK_OAK_LOG);
    set_block(tx, ty, tz + 1, BLOCK_OAK_LOG);
    set_block(tx, ty, tz + 2, BLOCK_OAK_LOG);
    set_block(tx, ty, tz + 3, BLOCK_OAK_LOG);
    set_block(tx, ty, tz + 4, BLOCK_OAK_LOG);

    // Leaves layer z+2
    set_rec(tx - 2, ty - 2, tz + 2, tx + 2, ty + 2, BLOCK_OAK_LEAVES);
    set_block(tx - 2, ty - 2, tz + 2, BLOCK_AIR);
    set_block(tx - 2, ty + 2, tz + 2, BLOCK_AIR);
    set_block(tx + 2, ty - 2, tz + 2, BLOCK_AIR);
    set_block(tx + 2, ty + 2, tz + 2, BLOCK_AIR);

    // Leaves layer z+3
    set_rec(tx - 2, ty - 2, tz + 3, tx + 2, ty + 2, BLOCK_OAK_LEAVES);

    // Leaves layer z+4
    set_rec(tx - 1, ty - 1, tz + 4, tx + 1, ty + 1, BLOCK_OAK_LEAVES);

    // Leaves layer z+5 (top)
    set_rec(tx - 1, ty - 1, tz + 5, tx + 1, ty + 1, BLOCK_OAK_LEAVES);
    set_block(tx - 1, ty - 1, tz + 5, BLOCK_AIR);
    set_block(tx - 1, ty + 1, tz + 5, BLOCK_AIR);
    set_block(tx + 1, ty - 1, tz + 5, BLOCK_AIR);
    set_block(tx + 1, ty + 1, tz + 5, BLOCK_AIR);
}

//==========================================================================
// Terrain height function (natural rolling hills + mountains)
//==========================================================================
int terrain_height(int x, int y) {
    double hx = x * 0.12;
    double hy = y * 0.12;
    double h = 5.0;  // base grass level

    // Rolling hills (large, gentle)
    h += 2.5 * sin(hx * 1.3 + 0.7) * cos(hy * 1.1);

    // Medium undulations
    h += 1.8 * sin(hx * 2.1 + 2.0) * sin(hy * 1.8 + 1.0);

    // Mountain peaks (quadratic for steepness)
    double m1 = sin(hx * 0.4 + 0.5) * cos(hy * 0.5 + 1.2);
    h += 5.0 * m1 * m1 * (m1 > 0 ? 1.0 : 0.0);

    // Second mountain range
    double m2 = sin(hx * 0.35 - 1.0) * sin(hy * 0.45 + 2.5);
    h += 6.0 * m2 * m2 * (m2 > 0 ? 1.0 : 0.0);

    // Small bumps
    h += 1.0 * sin(hx * 4.0) * cos(hy * 3.5);

    // Sunken valley in one area (for building flat ground)
    if (x >= 18 && x <= 32 && y >= 28 && y <= 42)
        h = 5.0;  // flat plain for house

    // Another flat area
    if (x >= 44 && x <= 56 && y >= 8 && y <= 20)
        h = 5.0;  // flat plain for monument

    // Plateau area for treehouse
    if (x >= 48 && x <= 58 && y >= 44 && y <= 58)
        h = 5.0;

    // Cliff edge near sky tower
    if (x >= 54 && x <= 62 && y >= 54 && y <= 62)
        h = 6.0;

    // River-like depression
    double river = sin(x * 0.08) * cos(y * 0.06);
    if (river > 0.85 && x > 5 && x < 58)
        h -= 3.0;

    if (h < 5.0) h = 5.0;
    if (h > 28.0) h = 28.0;
    return (int)(h + 0.5);
}

//==========================================================================
// Generate terrain: stone base, dirt subsoil, grass surface
//==========================================================================
void generate_terrain(void) {
    for (int x = 1; x < MX - 1; x++) {
        for (int y = 1; y < MY - 1; y++) {
            int h = terrain_height(x, y);
            height[x][y] = h;

            // Fill from Z=1 up to surface
            for (int z = 1; z <= h; z++) {
                if (z == h)
                    set_block(x, y, z, BLOCK_GRASS);        // surface
                else if (z >= h - 3)
                    set_block(x, y, z, BLOCK_DIRT);         // subsoil
                else
                    set_block(x, y, z, BLOCK_COBBLESTONE);  // stone
            }
        }
    }
}

//==========================================================================
// Build a cozy oak house at (bx, by) on flat ground
//==========================================================================
void build_house(int bx, int by, int ground_z) {
    int fx = bx, fy = by;  // front-left corner
    int sx = fx + 7;       // size X
    int sy = fy + 9;       // size Y
    int gz = ground_z + 1; // ground floor Z

    // Foundation (stone bricks)
    set_rec(fx, fy, gz, sx, sy, BLOCK_STONE_BRICKS);

    // Walls: oak planks
    set_wall_x(fx, fy, sy, gz + 1, gz + 4, BLOCK_OAK_PLANKS);
    set_wall_x(sx, fy, sy, gz + 1, gz + 4, BLOCK_OAK_PLANKS);
    set_wall_y(fy, fx, sx, gz + 1, gz + 4, BLOCK_OAK_PLANKS);
    set_wall_y(sy, fx, sx, gz + 1, gz + 4, BLOCK_OAK_PLANKS);

    // Log corners
    set_block(fx, fy, gz + 1, BLOCK_OAK_LOG); set_block(fx, fy, gz + 2, BLOCK_OAK_LOG);
    set_block(fx, fy, gz + 3, BLOCK_OAK_LOG); set_block(fx, fy, gz + 4, BLOCK_OAK_LOG);
    set_block(sx, fy, gz + 1, BLOCK_OAK_LOG); set_block(sx, fy, gz + 2, BLOCK_OAK_LOG);
    set_block(sx, fy, gz + 3, BLOCK_OAK_LOG); set_block(sx, fy, gz + 4, BLOCK_OAK_LOG);
    set_block(fx, sy, gz + 1, BLOCK_OAK_LOG); set_block(fx, sy, gz + 2, BLOCK_OAK_LOG);
    set_block(fx, sy, gz + 3, BLOCK_OAK_LOG); set_block(fx, sy, gz + 4, BLOCK_OAK_LOG);
    set_block(sx, sy, gz + 1, BLOCK_OAK_LOG); set_block(sx, sy, gz + 2, BLOCK_OAK_LOG);
    set_block(sx, sy, gz + 3, BLOCK_OAK_LOG); set_block(sx, sy, gz + 4, BLOCK_OAK_LOG);

    // Door (front wall = fy, center-ish)
    set_block(fx + 3, fy, gz + 1, BLOCK_AIR);
    set_block(fx + 3, fy, gz + 2, BLOCK_AIR);

    // Windows (glass) - front
    set_block(fx + 1, fy, gz + 2, BLOCK_GLASS);
    set_block(fx + 5, fy, gz + 2, BLOCK_GLASS);

    // Windows - back
    set_block(fx + 1, sy, gz + 2, BLOCK_GLASS);
    set_block(fx + 5, sy, gz + 2, BLOCK_GLASS);

    // Windows - sides
    set_block(fx, fy + 3, gz + 2, BLOCK_GLASS);
    set_block(fx, fy + 6, gz + 2, BLOCK_GLASS);
    set_block(sx, fy + 3, gz + 2, BLOCK_GLASS);
    set_block(sx, fy + 6, gz + 2, BLOCK_GLASS);

    // Roof (oak planks, gable)
    set_rec(fx - 1, fy - 1, gz + 5, sx + 1, sy + 1, BLOCK_OAK_PLANKS);
    set_block(fx - 1, fy - 1, gz + 5, BLOCK_AIR);
    set_block(fx - 1, sy + 1, gz + 5, BLOCK_AIR);
    set_block(sx + 1, fy - 1, gz + 5, BLOCK_AIR);
    set_block(sx + 1, sy + 1, gz + 5, BLOCK_AIR);

    // Roof peak
    set_rec(fx, fy, gz + 6, sx, sy, BLOCK_OAK_PLANKS);
    set_block(fx, fy, gz + 6, BLOCK_AIR); set_block(fx, sy, gz + 6, BLOCK_AIR);
    set_block(sx, fy, gz + 6, BLOCK_AIR); set_block(sx, sy, gz + 6, BLOCK_AIR);

    // Interior furniture
    set_block(fx + 1, fy + 2, gz + 1, BLOCK_CRAFTINT_TABLE);  // crafting table
    set_block(fx + 1, fy + 4, gz + 1, BLOCK_FURANCE);         // furnace
    set_block(fx + 3, fy + 7, gz + 1, BLOCK_JUKEBOX);         // jukebox
    set_block(fx + 5, fy + 2, gz + 1, BLOCK_GLASS);           // glass table-ish

    // Torch (redstone block as light)
    set_block(fx + 3, fy + 4, gz + 2, BLOCK_REDSTONE_BLOCK);
}

//==========================================================================
// Build a fancy monument with precious blocks
//==========================================================================
void build_monument(int cx, int cy, int ground_z) {
    int gz = ground_z + 1;

    // Base platform (iron)
    set_rec(cx - 2, cy - 2, gz, cx + 2, cy + 2, BLOCK_IRON_BLOCK);

    // Pillars (gold)
    for (int i = 0; i < 4; i++) {
        int px = (i & 1) ? cx + 1 : cx - 1;
        int py = (i & 2) ? cy + 1 : cy - 1;
        set_block(px, py, gz + 1, BLOCK_GOLD_BLOCK);
        set_block(px, py, gz + 2, BLOCK_GOLD_BLOCK);
        set_block(px, py, gz + 3, BLOCK_GOLD_BLOCK);
    }

    // Arch connecting pillars (diamond)
    set_block(cx - 1, cy - 1, gz + 4, BLOCK_DIAMOND_BLOCK);
    set_block(cx + 1, cy - 1, gz + 4, BLOCK_DIAMOND_BLOCK);
    set_block(cx - 1, cy + 1, gz + 4, BLOCK_DIAMOND_BLOCK);
    set_block(cx + 1, cy + 1, gz + 4, BLOCK_DIAMOND_BLOCK);

    // Center spire (redstone)
    set_block(cx, cy, gz + 1, BLOCK_REDSTONE_BLOCK);
    set_block(cx, cy, gz + 2, BLOCK_REDSTONE_BLOCK);
    set_block(cx, cy, gz + 3, BLOCK_REDSTONE_BLOCK);
    set_block(cx, cy, gz + 4, BLOCK_REDSTONE_BLOCK);
    set_block(cx, cy, gz + 5, BLOCK_GOLD_BLOCK);    // golden tip

    // Corner accents
    set_block(cx - 2, cy - 2, gz + 1, BLOCK_DIAMOND_BLOCK);
    set_block(cx + 2, cy - 2, gz + 1, BLOCK_DIAMOND_BLOCK);
    set_block(cx - 2, cy + 2, gz + 1, BLOCK_DIAMOND_BLOCK);
    set_block(cx + 2, cy + 2, gz + 1, BLOCK_DIAMOND_BLOCK);
}

//==========================================================================
// Treehouse: giant tree with platform and rooms
//==========================================================================
void build_treehouse(int tx, int ty, int ground_z) {
    int gz = ground_z + 1;

    // Giant trunk (3x3 oak logs)
    for (int z = gz; z <= gz + 10; z++)
        set_rec(tx - 1, ty - 1, z, tx + 1, ty + 1, BLOCK_OAK_LOG);

    // Floor platform at z = gz + 7
    set_rec(tx - 3, ty - 3, gz + 7, tx + 3, ty + 3, BLOCK_OAK_PLANKS);

    // Walls (planks)
    set_wall_x(tx - 3, ty - 3, ty + 3, gz + 8, gz + 10, BLOCK_OAK_PLANKS);
    set_wall_x(tx + 3, ty - 3, ty + 3, gz + 8, gz + 10, BLOCK_OAK_PLANKS);
    set_wall_y(ty - 3, tx - 3, tx + 3, gz + 8, gz + 10, BLOCK_OAK_PLANKS);
    set_wall_y(ty + 3, tx - 3, tx + 3, gz + 8, gz + 10, BLOCK_OAK_PLANKS);

    // Glass windows
    set_block(tx - 3, ty, gz + 8, BLOCK_GLASS);
    set_block(tx + 3, ty, gz + 8, BLOCK_GLASS);
    set_block(tx, ty - 3, gz + 8, BLOCK_GLASS);
    set_block(tx, ty + 3, gz + 8, BLOCK_GLASS);

    // Door (south side)
    set_block(tx, ty + 3, gz + 8, BLOCK_AIR);
    set_block(tx, ty + 3, gz + 9, BLOCK_AIR);

    // Roof
    set_rec(tx - 3, ty - 3, gz + 11, tx + 3, ty + 3, BLOCK_OAK_PLANKS);

    // Leaves around the top
    set_rec(tx - 4, ty - 4, gz + 11, tx + 4, ty + 4, BLOCK_OAK_LEAVES);
    set_block(tx - 4, ty - 4, gz + 11, BLOCK_AIR);
    set_block(tx - 4, ty + 4, gz + 11, BLOCK_AIR);
    set_block(tx + 4, ty - 4, gz + 11, BLOCK_AIR);
    set_block(tx + 4, ty + 4, gz + 11, BLOCK_AIR);

    // Interior: crafting table and furnace
    set_block(tx - 1, ty - 1, gz + 8, BLOCK_CRAFTINT_TABLE);
    set_block(tx + 1, ty - 1, gz + 8, BLOCK_FURANCE);

    // Ladder (glass blocks as ladder proxy inside trunk)
    for (int z = gz; z <= gz + 6; z++)
        set_block(tx, ty, z, BLOCK_AIR);  // hollow trunk for climbing
}

//==========================================================================
// Sky tower: spiral stairway to Z=30
//==========================================================================
void build_sky_tower(int sx, int sy, int ground_z) {
    int gz = ground_z + 1;

    // Base platform
    set_rec(sx - 2, sy - 2, gz, sx + 2, sy + 2, BLOCK_STONE_BRICKS);
    set_rec(sx - 1, sy - 1, gz, sx + 1, sy + 1, BLOCK_REDSTONE_BLOCK);

    // Corner pillars
    for (int z = gz + 1; z <= 30; z++) {
        set_block(sx - 2, sy - 2, z, BLOCK_STONE_BRICKS);
        set_block(sx + 2, sy - 2, z, BLOCK_STONE_BRICKS);
        set_block(sx - 2, sy + 2, z, BLOCK_STONE_BRICKS);
        set_block(sx + 2, sy + 2, z, BLOCK_STONE_BRICKS);
    }

    // Spiral staircase: spiral landing every 3 levels
    for (int z = gz; z <= 29; z++) {
        int dir = (z / 3) % 4;
        if (dir == 0) {
            set_rec(sx - 1, sy - 1, z, sx + 1, sy + 1, BLOCK_OAK_PLANKS);
            set_block(sx, sy - 2, z, BLOCK_AIR);  // opening
        } else if (dir == 1) {
            set_rec(sx - 1, sy - 1, z, sx + 1, sy + 1, BLOCK_OAK_PLANKS);
            set_block(sx + 2, sy, z, BLOCK_AIR);
        } else if (dir == 2) {
            set_rec(sx - 1, sy - 1, z, sx + 1, sy + 1, BLOCK_OAK_PLANKS);
            set_block(sx, sy + 2, z, BLOCK_AIR);
        } else {
            set_rec(sx - 1, sy - 1, z, sx + 1, sy + 1, BLOCK_OAK_PLANKS);
            set_block(sx - 2, sy, z, BLOCK_AIR);
        }
    }

    // Top platform
    set_rec(sx - 2, sy - 2, 30, sx + 2, sy + 2, BLOCK_GOLD_BLOCK);
    set_block(sx - 2, sy - 2, 30, BLOCK_DIAMOND_BLOCK);
    set_block(sx + 2, sy - 2, 30, BLOCK_DIAMOND_BLOCK);
    set_block(sx - 2, sy + 2, 30, BLOCK_DIAMOND_BLOCK);
    set_block(sx + 2, sy + 2, 30, BLOCK_DIAMOND_BLOCK);
    set_block(sx, sy, 30, BLOCK_REDSTONE_BLOCK);  // center beacon

    // Glass walls at top (viewing platform)
    set_wall_x(sx - 2, sy - 2, sy + 2, 29, 29, BLOCK_GLASS);
    set_wall_x(sx + 2, sy - 2, sy + 2, 29, 29, BLOCK_GLASS);
    set_wall_y(sy - 2, sx - 2, sx + 2, 29, 29, BLOCK_GLASS);
    set_wall_y(sy + 2, sx - 2, sx + 2, 29, 29, BLOCK_GLASS);
    set_block(sx, sy - 2, 29, BLOCK_AIR);  // entrance
    set_block(sx, sy + 2, 29, BLOCK_GLASS);
    set_block(sx - 2, sy, 29, BLOCK_GLASS);
    set_block(sx + 2, sy, 29, BLOCK_GLASS);
}

//==========================================================================
// Build a stone henge / ruin circle
//==========================================================================
void build_stone_henge(int cx, int cy, int ground_z) {
    int gz = ground_z + 1;
    int radius = 5;

    // Approximate circle with stone pillars
    for (int angle = 0; angle < 256; angle += 16) {
        double rad = angle * 3.14159265 / 128.0;
        int px = cx + (int)(radius * cos(rad));
        int py = cy + (int)(radius * sin(rad));
        if (px >= 1 && px < MX - 1 && py >= 1 && py < MY - 1) {
            set_block(px, py, gz,     BLOCK_COBBLESTONE);
            set_block(px, py, gz + 1, BLOCK_COBBLESTONE);
            set_block(px, py, gz + 2, BLOCK_STONE_BRICKS);
        }
    }

    // Center altar
    set_block(cx, cy, gz, BLOCK_STONE_BRICKS);
    set_block(cx, cy, gz + 1, BLOCK_REDSTONE_BLOCK);
}

//==========================================================================
// Build glass-and-oak sky bridge between two points
//==========================================================================
void build_sky_bridge(int x1, int y1, int x2, int y2, int z) {
    int dx = (x2 > x1) ? 1 : -1;
    int dy = (y2 > y1) ? 1 : -1;
    int steps = (abs(x2 - x1) > abs(y2 - y1)) ? abs(x2 - x1) : abs(y2 - y1);

    int cx = x1, cy = y1;
    for (int i = 0; i <= steps; i++) {
        // Floor
        set_block(cx, cy, z, BLOCK_OAK_PLANKS);

        // Glass railings
        set_block(cx - 1, cy, z + 1, BLOCK_GLASS);
        set_block(cx + 1, cy, z + 1, BLOCK_GLASS);
        set_block(cx, cy - 1, z + 1, BLOCK_GLASS);
        set_block(cx, cy + 1, z + 1, BLOCK_GLASS);

        // Pillar supports every 4 blocks
        if (i % 4 == 0 && z > 5) {
            for (int dz = 1; dz <= z - 5; dz++)
                set_block(cx, cy, z - dz, BLOCK_OAK_LOG);
        }

        // Move toward target
        if (abs(cx - x2) >= abs(cy - y2)) cx += dx;
        else cy += dy;
    }
}

//==========================================================================
// Scatter trees across the world
//==========================================================================
void scatter_trees(void) {
    // Trees at various positions (avoiding building zones)
    int tree_positions[][2] = {
        {5, 20}, {8, 24}, {12, 28}, {16, 10}, {22, 8},
        {30, 16}, {35, 22}, {40, 8}, {45, 28}, {50, 18},
        {55, 8}, {58, 28}, {60, 40}, {15, 45}, {8, 40},
        {22, 50}, {28, 55}, {35, 48}, {40, 55}, {10, 55},
        {18, 35}, {25, 38}, {32, 35}, {38, 38}, {48, 35},
    };
    int n_trees = sizeof(tree_positions) / sizeof(tree_positions[0]);

    for (int i = 0; i < n_trees; i++) {
        int tx = tree_positions[i][0];
        int ty = tree_positions[i][1];
        int tz = height[tx][ty] + 1;
        if (tz + 6 < MZ - 1)
            place_oak_tree(tx, ty, tz);
    }
}

//==========================================================================
// Add surface decorations (flowers = colored blocks on grass)
//==========================================================================
void add_decorations(void) {
    for (int x = 1; x < MX - 1; x++) {
        for (int y = 1; y < MY - 1; y++) {
            int h = height[x][y];
            if (h + 1 < MZ - 1) {
                // Flowers: redstone/diamond blocks scattered sparsely
                int seed = (x * 7 + y * 13) % 100;
                if (seed < 3 && world[h][y][x] == BLOCK_GRASS) {
                    if (seed == 0) set_block(x, y, h + 1, BLOCK_REDSTONE_BLOCK);
                    else if (seed == 1) set_block(x, y, h + 1, BLOCK_GOLD_BLOCK);
                    else set_block(x, y, h + 1, BLOCK_DIAMOND_BLOCK);
                }
            }
        }
    }
}

//==========================================================================
// Build the complete world
//==========================================================================
void build_world(void) {
    memset(world, BLOCK_AIR, sizeof(world));

    // ---- Step 1: Generate terrain everywhere ----
    generate_terrain();

    // ---- Step 2: Preserve original 1-15 zone structures ----
    // (These overwrite terrain in the protected zone)

    set_layer(1, BLOCK_DIRT);
    set_layer(5, BLOCK_GRASS);

    

    // ---- Step 3: Buildings & structures (outside 1-15 zone) ----

    // House on flat plain
    build_house(21, 30, 5);

    // Monument
    build_monument(50, 14, 5);

    // Treehouse
    build_treehouse(53, 51, 5);

    // Sky tower
    build_sky_tower(59, 59, 6);

    // Stone henge (southwest)
    build_stone_henge(18, 54, 5);

    // Sky bridge connecting treehouse and sky tower
    build_sky_bridge(53, 51, 59, 55, 18);

    // Secondary mini sky bridge
    build_sky_bridge(30, 52, 44, 18, 12);

    // Scatter trees
    scatter_trees();

    // Surface decorations (flowers)
    add_decorations();

    for (int z = 1;z <= 15;z ++){
        for (int y = 1;y <= 15;y ++){
            for (int x = 1;x <= 15;x ++){
                if (z == 1 || z == 2)
                    set_block(x, y, z, BLOCK_COBBLESTONE);
                else if (z == 3 || z == 4)
                    set_block(x, y, z, BLOCK_DIRT);
                else if (z == 5)
                    set_block(x, y, z, BLOCK_GRASS); 
                else
                    set_block(x, y, z, BLOCK_AIR);
            }
        }
    }

    // l1
    set_block(2, 5, 6, BLOCK_COBBLESTONE);
    set_block(2, 5, 7, BLOCK_REDSTONE_BLOCK);
    set_block(2, 5, 8, BLOCK_JUKEBOX);
    set_block(4, 5, 6, BLOCK_FURANCE);
    set_block(5, 5, 6, BLOCK_CRAFTINT_TABLE);

    // r1
    set_block(10, 5, 6, BLOCK_GRASS);
    set_block(11, 5, 6, BLOCK_DIRT);
    set_block(12, 5, 6, BLOCK_DIRT);
    set_block(13, 5, 6, BLOCK_GRASS);
    set_block(11, 4, 6, BLOCK_GOLD_BLOCK);
    set_block(12, 4, 6, BLOCK_GRASS);
    set_block(13, 4, 6, BLOCK_DIAMOND_BLOCK);
    set_block(12, 6, 6, BLOCK_GRASS);
    set_block(11, 5, 7, BLOCK_IRON_BLOCK);
    set_block(12, 5, 7, BLOCK_GRASS);

    // l2
    set_rec(2, 11, 6, 4, 13, BLOCK_DIRT);
    set_rec(2, 11, 7, 4, 13, BLOCK_DIRT);
    set_block(2, 11, 7, BLOCK_AIR);
    set_block(2, 13, 7, BLOCK_AIR);
    set_block(4, 11, 7, BLOCK_AIR);
    set_block(4, 13, 7, BLOCK_AIR);
    set_rec(2, 11, 8, 4, 13, BLOCK_GRASS);
    set_block(2, 11, 8, BLOCK_AIR);
    set_block(2, 13, 8, BLOCK_AIR);
    set_block(4, 11, 8, BLOCK_AIR);
    set_block(4, 13, 8, BLOCK_AIR);
    set_block(3, 12, 9, BLOCK_GRASS);

    // r2
    set_block(9, 11, 6, BLOCK_GRASS);
    set_block(10, 11, 6, BLOCK_DIRT);
    set_block(11, 11, 6, BLOCK_DIRT);
    set_block(12, 11, 6, BLOCK_DIRT);
    set_block(13, 11, 6, BLOCK_GRASS);
    set_block(11, 10, 6, BLOCK_GRASS);
    set_block(11, 12, 6, BLOCK_GRASS);
    set_block(10, 11, 7, BLOCK_GRASS);
    set_block(11, 11, 7, BLOCK_DIRT);
    set_block(12, 11, 7, BLOCK_GRASS);
    set_block(11, 11, 8, BLOCK_GRASS);

    place_oak_tree(7, 7, 6);

    // ---- Step 4: Clear border to AIR ----
    for (int i = 0; i < MX; i++) {
        for (int j = 0; j < MY; j++) {
            set_block(0,  i, j, BLOCK_AIR);
            set_block(63, i, j, BLOCK_AIR);
            set_block(i,  0, j, BLOCK_AIR);
            set_block(i, 63, j, BLOCK_AIR);
        }
    }
    for (int i = 0; i < MX; i++)
        for (int j = 0; j < MY; j++) {
            set_block(i, j, 0,  BLOCK_AIR);
            set_block(i, j, 31, BLOCK_AIR);
        }
}

//==========================================================================
// Output map_ram.coe
//==========================================================================
void output_map_coe(const char *filename) {
    int x, y, z, count;
    int total = MZ * MY * MX;

    FILE *fp = fopen(filename, "w");
    if (!fp) {
        fprintf(stderr, "ERROR: Cannot open %s for writing\n", filename);
        return;
    }

    fprintf(fp, ";=================================================================\n");
    fprintf(fp, "; map_ram.coe - %dx%dx%d Minecraft World for Nexys4 DDR\n", MX, MY, MZ);
    fprintf(fp, "; Block IDs: 0=AIR 1=DIRT 2=GRASS 3=OAK_LOG 4=OAK_LEAVES ...\n");
    fprintf(fp, "; Address mapping: {z[?], y[?], x[?]}  (MSB..LSB)\n");
    fprintf(fp, "; Use with Vivado Block Memory Generator (map_ram)\n");
    fprintf(fp, ";=================================================================\n");
    fprintf(fp, "memory_initialization_radix=16;\n");
    fprintf(fp, "memory_initialization_vector=\n");

    count = 0;
    for (z = 0; z < MZ; z++) {
        fprintf(fp, ";Layer: %d\n", z);
        for (y = 0; y < MY; y++) {
            for (x = 0; x < MX; x++) {
                fprintf(fp, "%01X", world[z][y][x] & 0xF);
                count++;
                if (count < total) fprintf(fp, ",");
            }
            fprintf(fp, "\n");
        }
        fprintf(fp, "\n\n");
    }
    fprintf(fp, ";\n");
    fclose(fp);
    printf("Generated: %s (%d entries)\n", filename, total);
}

//==========================================================================
// Print world preview as ASCII art
//==========================================================================
void print_preview(void) {
    int x, y, z;

    printf("\n; === World Preview: Top-Down (surface block) ===\n");
    for (y = 0; y < MY; y++) {
        printf("; ");
        for (x = 0; x < MX; x++) {
            int h = height[x][y];
            unsigned char blk = world[h][y][x];
            char c = " 123456789ABCDEF0"[blk];
            printf("%c ", c ? c : '.');
        }
        printf("\n");
    }
}

/*
gcc gen_world_coe.c -o gen_world_coe.exe -lm
.\gen_world_coe.exe      # ¡ú map_ram.coe
*/

//==========================================================================
// Main
//==========================================================================
int main(void) {
    build_world();
    print_preview();
    output_map_coe("map_ram.coe");
    return 0;
}
