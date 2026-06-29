# FPGA Minecraft Voxel Renderer — 项目技术报告

> **平台:** Nexys4 DDR (Xilinx Artix-7)  
> **VGA:** 640×480 @25MHz, 双缓冲帧  
> **世界:** 64×64×32 方块, 16 种方块类型  
> **渲染:** 时间驱动 DDA 光线投射, 16×16 纹理映射  

---

## 一、文件清单与功能

### 1.1 Verilog 源文件 (src/)

| 文件 | 功能 |
|------|------|
|vga_bram_dual.v | 顶层模块: VGA 时序、DDA 光线投射、纹理查询、帧缓冲管理、相机控制、用户交互 |
|viewport_params.v | 视口参数计算: 由相机朝向 + 屏幕像素偏移计算每条光线的方向向量、符号、步进增量 |
| 
om_sin_256.v | 正弦查找表: theta(0~255) → sin(theta×2π/256)×256, 10-bit 有符号 |
| 
om_cos_256.v | 余弦查找表: theta(0~255) → cos(theta×2π/256)×256, 10-bit 有符号 |
| 
om_q16_div_di.v | 除法查找表: delta_i(0~511) → 65535/delta_i, 16-bit |
| key.v | 按键消抖: 20ms 滤波状态机, 输出 pos 脉冲 + out 保持 |
| sw.v | 拨码开关消抖: 20ms 滤波, 输出 pos/neg 边沿 + sta 状态 |
| seg.v | 8 位 7 段数码管驱动: 1ms 时分复用扫描, 十六进制译码 |

### 1.2 约束文件 (xdc/)

| 文件 | 功能 |
|------|------|
| 	op.xdc | 引脚约束: 100MHz 时钟、VGA RGB/Sync、7 段管、LED、按键、拨码开关 |

### 1.3 软件工具 (src/)

| 文件 | 功能 |
|------|------|
| gen_world_coe.c | C 程序: 生成 64×64×32 世界地图 COE 文件 (含地形、树木、建筑) |
| gen_texture_coe.ps1 | PowerShell 脚本: 从 
es/remapped_texture/ 的 PNG 图片生成 13-bit 纹理 COE 文件 |

### 1.4 测试文件 (src/)

| 文件 | 功能 |
|------|------|
| 	b_vga_bram_dual.v | 顶层模块仿真 testbench: 100MHz 时钟激励, 按键/开关初始化为 0 |

### 1.5 数据文件 (src/)

| 文件 | 说明 |
|------|------|
| map_ram.coe | 131072×4-bit 世界方块数据 (Vivado BMG map_ram 初始化) |
| exture_rom.coe | 6144×12-bit 纹理图集 (24 种纹理 × 16×16 像素, RGB444) |

---

## 二、系统架构

`
                  ┌──────────────────────────────────────────────────┐
  100MHz  ──────► │  MMCM (clk_wiz_0)                               │
  晶振            │   ├─ clk_vga  = 25MHz  (VGA 像素时钟)           │
                  │   └─ clk_ppl  = 100MHz (渲染像素时钟)           │
                  └──────────────────────────────────────────────────┘
                  
  ┌──────────────────────────────────────────────────────────────────┐
  │  clk_vga 域 (25MHz)              clk_ppl 域 (100MHz)            │
  │                                                                  │
  │  VGA 时序生成                    按键/开关消抖 (key/sw)          │
  │    hc, vc 计数器                 视角旋转 (theta_xy, theta_z)   │
  │    hsync, vsync, ha, va          sin/cos LUT 查表               │
  │                                  相机位置移动                    │
  │  ┌─────────────────┐             ┌─────────────────┐            │
  │  │ disp_bram_0     │◄── 读 ───│ DDA 光线投射   │            │
  │  │ (76800×12-bit)  │           │   状态机        │            │
  │  └─────────────────┘           │   map_ram 查询  │            │
  │                                │   texture_rom   │            │
  │  ┌─────────────────┐           │   命中判定      │            │
  │  │ disp_bram_1     │◄── 读 ───│   颜色输出      │            │
  │  │ (76800×12-bit)  │           └────────┬────────┘            │
  │  └─────────────────┘                    │ 写                   │
  │       ▲                                ▼                      │
  │       │           ┌─────────────────┐                         │
  │  读   └───────────│  ping-pong      │── 写                    │
  │  选择             │  write_sel 翻转 │   选择                   │
  │                   └─────────────────┘                         │
  └──────────────────────────────────────────────────────────────────┘
`

### 双缓冲机制

- disp_bram_0 和 disp_bram_1 各 76800×12-bit（320×240 像素，因为分辨率减半渲染）
- **写帧** (clk_ppl): DDA 渲染完成一帧后 write_sel 翻转，下一帧写入另一块 BRAM
- **读帧** (clk_vga): 
ead_sel 在 VGA 帧结束时翻转，读取已完成渲染的那块 BRAM
- **同步条件**: 写完一帧才能开始读 (
ead_frame_done & w_frame_idle)

---

## 三、DDA 光线投射算法

### 3.1 坐标系统

- **方块坐标**: (x_blk, y_blk, z_blk), x∈[0,63], y∈[0,63], z∈[0,31]
- **子单位坐标**: cam_x = blk×256 + frac, frac∈[0,255], 12-bit 精度
- **坐标轴**: +z = 天空, 相机默认朝向 +y

### 3.2 视角旋转

`
theta_xy = 0..255  →  水平旋转角 (X-Y 平面)
theta_z  = 0..255  →  俯仰角 (Z 分量)

sin_xy = sin(theta_xy × 2π/256) × 256    // -256..256
cos_xy = cos(theta_xy × 2π/256) × 256
sin_z  = sin(theta_z  × 2π/256) × 256
cos_z  = cos(theta_z  × 2π/256) × 256

lookat_x = (cos_z × sin_xy) >> 8    // -256..256
lookat_y = (cos_z × cos_xy) >> 8
lookat_z = (sin_z × 256) >> 8 = sin_z
`

### 3.3 视口参数计算 (viewport_params.v)

屏幕坐标 (u,v), u∈[-160,159], v∈[-120,119]:

`
// 右向量 v = lookat × (0,0,1) = (lookat_y, -lookat_x, 0)
// 上向量 u = v × lookat

dir_s = lookat × PROXY_FRAC + (v × u)>>8 × PROXY_V + (u × u)>>8 × PROXY_U
dir   = |dir_s|
sign  = dir_s >= 0

dir_delta = 65535 / |dir|       // 通过 rom_q16_div_di 查表
`

### 3.4 DDA 状态机 (5 状态)

`
DDA0_IDLE ──► DDA1_INIT ──► DDA2_MARCH ──► DDA3_CHECK
                │                ▲              │
                │                │    (步进)     │
                │                └───────────────┘ (非空气继续)
                │                                │
                │                          (命中/越界)
                ▼                                ▼
            DDA4_FILL ◄──────────── DDA4_HIT / SKY
`

**各状态详解：**

**DDA0_IDLE** — 新像素开始，准备下一像素

**DDA1_INIT** — 初始化：
`
dda_x/y/z     = cam_x/y/z          // 光线起点 = 相机位置
dda_tmax_x/y/z = dda_tmax_init     // 到第一个边界的"时间"
cur_time      = 0
`

**DDA2_MARCH** — 过渡状态，给 map_ram 一个周期准备数据

**DDA3_CHECK** — 检查当前方块：
`
if (dout_read_map != AIR)   → DDA4_HIT   (命中非空气)
elif (dda_oob | ~within_dist) → DDA5_FILL (越界/超出距离 = 天空)
else → 步进到相邻方块:
   选择 dda_tmax 最小的轴 A, 步进:
     dda_tmax_A += dir_delta_A
     dda_A       += 256 × sign_A
     cur_time    = dda_tmax_A (旧值)
     hit_surface = SURFACE_{A,N/P}
   → DDA2_MARCH
`

**DDA4_HIT** — 命中方块：记录十字准星方块坐标 (仅中心像素)

**DDA5_FILL (DDA4_FILL)** — 输出像素颜色到帧缓冲：
`
if (命中且十字准星)  → 高亮纹理 (RGB 每个通道 +2)
else if (命中非准星) → 普通纹理
else                 → 天空颜色
`

### 3.5 光线-方块交点计算

`
ray_forward_A = (cur_time × dir_A + 128) >> 8    // 带四舍五入
cur_pos_A = sign_A ? cam_A + ray_forward_A : cam_A - ray_forward_A
`

cur_pos_A 是光线命中方块面的精确位置 (12-bit 子单位坐标)。

### 3.6 纹理坐标

根据 hit_surface 从 cur_pos 提取 4-bit 纹理像素坐标：

| 面 | texture_pixel_x | texture_pixel_y |
|----|----------------|-----------------|
| XN | 15 - cur_pos_y[7:4] | 15 - cur_pos_z[7:4] |
| XP | cur_pos_y[7:4] | 15 - cur_pos_z[7:4] |
| YN | cur_pos_x[7:4] | 15 - cur_pos_z[7:4] |
| YP | 15 - cur_pos_x[7:4] | 15 - cur_pos_z[7:4] |
| ZN | cur_pos_x[7:4] | cur_pos_y[7:4] |
| ZP | cur_pos_x[7:4] | 15 - cur_pos_y[7:4] |

**纹理地址**: {remapped_blk_type[4:0], texture_pixel_y[3:0], texture_pixel_x[3:0]} = 13-bit

### 3.7 方块 → 纹理重映射

不同方块的 6 个面可能使用不同纹理：

| 方块 | 顶面(ZP) | 底面(ZN) | 侧面 |
|------|---------|---------|------|
| 泥土 | tex0 | tex0 | tex0 |
| 草方块 | tex2(草顶) | tex0(泥土) | tex1(草侧面) |
| 橡木 | tex4(年轮) | tex4 | tex3(树皮) |
| 树叶 | tex6 | tex6 | tex6 |
| 工作台 | tex13 | tex13 | tex11(前面)/tex12(侧面) |
| 熔炉 | tex20 | tex20 | tex18(前面)/tex19(侧面) |

---

## 四、用户交互

### 4.1 按键

| 按键 | 功能 |
|------|------|
| UP/DOWN/LEFT/RIGHT | 相对视角方向前后左右移动 |
| MID | 放置/破坏方块 (由开关控制模式) |

按键消抖 (key.v): 20ms 连续采样确认, 输出单周期脉冲 key_pos + 持续信号 key_out

### 4.2 拨码开关

| 开关 | 功能 |
|------|------|
| sw_mov_up/down | Z 轴升降 (按住连续移动) |
| sw_look_left/right | 水平旋转视角 (20Hz 扫描) |
| sw_look_up/down | 俯仰旋转视角 |
| sw_reset_look | 视角复位为 (0,0) = 朝向 +y |
| sw_prev/next_item | 切换手中物品 (方块类型 0~15) |
| sw_sel_des_put_blk | 模式切换: OFF=放置 / ON=破坏 |

开关消抖 (sw.v): 20ms 滤波, 输出上升沿 pos、下降沿 
eg、持续状态 sta

### 4.3 放置/破坏方块

- **放置**: put_blk_addr = hit_blk_addr + face_normal → map_ram Port A 写入 put_blk_sel
- **破坏**: addr_wirte_map = hit_blk_addr → map_ram Port A 写入 0(AIR)

### 4.4 十字准星高亮

屏幕中心 5×5 像素十字标记。中心像素命中的方块储存到 crosshair_hit_blk_*, 后续渲染中若 dda_*_blk 匹配则纹理颜色提亮 (RGB 各 +2)。

### 4.5 数码管显示

`
disp_val = {0, cam_x_blk[5:0], cam_y_blk[5:0], cam_z_blk[4:0], 0, hit_x[3:0], hit_y[3:0], hit_z[3:0]}
`

显示: 相机方块坐标 + 准星方块坐标 (分段扫描, 1ms 刷新)。

---

## 五、VGA 时序

| 参数 | 值 |
|------|-----|
| 像素时钟 | 25MHz (clk_vga) |
| 分辨率 | 640×480 |
| 行时序 | HT=800 (HS=96, HB=48, HA=640, HF=16) |
| 场时序 | VT=525 (VS=2, VB=33, VA=480, VF=10) |
| 渲染分辨率 | 320×240 (像素倍增, 减少 BRAM 消耗和渲染时间) |

---

## 六、IP 核

| IP | 类型 | 规格 |
|----|------|------|
| clk_wiz_0 | MMCM | 100MHz → 25MHz + 100MHz |
| disp_bram_0 | True Dual Port BRAM | 76800×12-bit (ping) |
| disp_bram_1 | True Dual Port BRAM | 76800×12-bit (pong) |
| map_ram | True Dual Port BRAM | 131072×4-bit, COE 初始化, Port A 写+读, Port B 只读 |
| 	exture_rom | Single Port ROM | 6144×12-bit, COE 初始化, 13-bit 地址 |

---

## 七、关键技术参数

| 参数 | 值 | 说明 |
|------|-----|------|
| 子单位精度 | 1/256 方块 | 8-bit 小数部分 |
| 方块坐标位宽 | X/Y:6-bit, Z:5-bit | 64×64×32 |
| 光线距离限制 | TRACE_DIST_RAD_SQUARED = 400 | 方块距离² ≈ 20² |
| 视角角分辨率 | 256 等分 / 360° | ~1.4°/步 |
| 纹理像素 | 16×16 | 4-bit 坐标 |
| 颜色深度 | RGB444 | 12-bit, 4096 色 |
| 纹理图集 | 24 种纹理 | 5-bit blk_type + 4-bit y + 4-bit x |
| 按键消抖 | 20ms | 2M 周期 @100MHz |
| 视角扫描频率 | 20Hz | 5M 周期脉冲 |
| 移动速度 | 32 子单位/步 | ~0.125 方块/步 |
| VGA读帧率 | ~60 FPS | 16.7ms/帧 |
| BRAM读1帧时间 | 16.7ms  | 仿真结果 |
| VGA写帧率 | ~30FPS  | 33.3ms/帧 |
| BRAM写1帧时间 | 23.4ms  | 仿真初始结果，极端不超过30ms，不小于18ms |
| 实际动态刷新帧率 | 稳定30帧 | 写一阵结束后该帧才能读 |

