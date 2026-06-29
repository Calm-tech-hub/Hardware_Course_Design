Add-Type -AssemblyName System.Drawing

$textureDir = "D:\Exercise_Program\FPGA\vivado\hardw_course\minecraft_mc\res\remapped_texture"
$outputCoe  = "D:\Exercise_Program\FPGA\vivado\hardw_course\minecraft_mc\src\texture_rom.coe"

# Scan for NN_*.png files, parse block_type from prefix
$textures = @{}  # block_type -> filename
Get-ChildItem $textureDir -Filter "*.png" | ForEach-Object {
    if ($_.Name -match '^(\d+)_') {
        $bt = [int]$matches[1]
        if (-not $textures.ContainsKey($bt)) {
            $textures[$bt] = $_.FullName
            Write-Host "block_type $bt <- $($_.Name)"
        } else {
            Write-Host "SKIP duplicate block_type $bt : $($_.Name) (already have $($textures[$bt]))"
        }
    }
}

$maxBT = ($textures.Keys | Measure-Object -Maximum).Maximum
$totalBT = $maxBT + 1
Write-Host "`nTotal unique block_types: $($textures.Count), max index: $maxBT, address space: 0..$maxBT"

# RGB888 -> RGB444: each channel 0-255 scaled to 0-15
function To-RGB444($r, $g, $b) {
    $r4 = [Math]::Round($r * 15.0 / 255.0)
    $g4 = [Math]::Round($g * 15.0 / 255.0)
    $b4 = [Math]::Round($b * 15.0 / 255.0)
    return ($r4 -shl 8) -bor ($g4 -shl 4) -bor $b4
}

# Default magenta for missing textures
$magenta = To-RGB444 255 0 255

# Build COE content
$coeLines = @()
$coeLines += ";================================================================="
$coeLines += "; texture_rom.coe - Block texture atlas (RGB444, 12-bit)"
$coeLines += "; Address = {block_type[4:0], y_pixel[3:0], x_pixel[3:0]}"
$coeLines += "; Format: each block_type occupies 16 lines (16 pixels per line, trailing comma)"
$coeLines += "; Two blank lines separate different block textures"
$coeLines += "; Generated from remapped_texture folder"
$coeLines += ";================================================================="
$coeLines += "memory_initialization_radix=16;"
$coeLines += "memory_initialization_vector="

$entryCount = 0
$totalEntries = ($maxBT + 1) * 16 * 16

# 遍历所有块类型
for ($bt = 0; $bt -le $maxBT; $bt++) {
    # 非第一个纹理，前面加两行空行分隔
    if ($bt -gt 0) {
        $coeLines += ""
        $coeLines += ""
    }

    Write-Host "Processing block_type $bt ..."
    $pixelRows = @()

    if ($textures.ContainsKey($bt)) {
        $img = [System.Drawing.Image]::FromFile($textures[$bt])
        $bmp = New-Object System.Drawing.Bitmap($img)
        if ($bmp.Width -ne 16 -or $bmp.Height -ne 16) {
            Write-Host "WARNING: block_type $bt image is $($bmp.Width)x$($bmp.Height), expected 16x16"
        }

        # 逐行读取16行像素
        for ($y = 0; $y -lt 16; $y++) {
            $rowHex = @()
            for ($x = 0; $x -lt 16; $x++) {
                $px = $bmp.GetPixel($x, $y)
                $rgb444 = To-RGB444 $px.R $px.G $px.B
                $hex = "{0:X3}" -f $rgb444
                $rowHex += $hex
                $entryCount++
            }
            # 每行16个数据末尾强制加逗号
            $pixelRows += ($rowHex -join ",") + ","
        }

        $img.Dispose()
        $bmp.Dispose()
        Write-Host "  bt=$bt : done"
    }
    else {
        # 缺失纹理，填充品红16行
        for ($y = 0; $y -lt 16; $y++) {
            $rowHex = @()
            for ($x = 0; $x -lt 16; $x++) {
                $hex = "{0:X3}" -f $magenta
                $rowHex += $hex
                $entryCount++
            }
            # 每行末尾加逗号
            $pixelRows += ($rowHex -join ",") + ","
        }
        Write-Host "  bt=$bt : MISSING (magenta fill)"
    }

    # 把当前纹理16行数据加入coe
    $coeLines += $pixelRows
}

# 只修改全文最后一行：去掉末尾逗号，替换为分号
$lastLineIdx = $coeLines.Count - 1
$lastLine = $coeLines[$lastLineIdx]
if ($lastLine.EndsWith(",")) {
    $coeLines[$lastLineIdx] = $lastLine.TrimEnd(',') + ";"
}

[System.IO.File]::WriteAllLines($outputCoe, $coeLines)
Write-Host "`nDone! $entryCount entries written to $outputCoe"