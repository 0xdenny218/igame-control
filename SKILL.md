---
name: igame-control
description: "在 Windows 上自动识别七彩虹 iGame 显卡商品名与小屏控制器，多卡选卡，按兼容性预览图片、切换监测模式或为 LCD2 上传图片和短动画。支持 NVIDIA 状态采样及七彩虹功耗上限预演、降低和恢复。Use for Colorful iGame Vulcan LCD detection, media, telemetry and power caps without installing iGameCenter."
license: MIT
---

# iGame Control

先区分小屏内容、显卡监测、功耗调节。用户只问能力或要求预览时，不写硬件。用 Skill 目录中的脚本，每个脚本用独立的 64 位 Windows PowerShell 5.1 进程运行。下面命令从 Skill 根目录执行，用户素材、日志和临时文件用独立的本地路径。不要把本机 GPU 标识、个人文件或日志发到外部。

## 识别与采样

```powershell
powershell.exe -NoProfile -File .\scripts\Get-iGameGpu.ps1
```

每行 JSON 含时间和显卡列表。用 `Key` 区分设备。多卡时根据用户指定的目标选择，无法唯一确定再问。缺失值为 null。按需要用 `-Samples 10 -Interval 2` 在同一负载下对比温度、风扇、功耗和利用率，不从空闲采样推断游戏性能。只查询 NVIDIA 无需准备七彩虹组件。

## 识别小屏和选择操作

1. 通用 GPU 采样只提供核心型号、PCI 位置和 `IsColorful` 等信息。用户要查小屏时，复用已核验的运行库或按 [准备步骤](README.md#runtime) 提取。不要安装服务、旧版监测驱动或关闭防护。仅离线做静态图时无需运行库。
2. 运行只读命令 `powershell.exe -NoProfile -File .\scripts\Get-iGameLcd.ps1`。从 `GPUs` 逐卡报告 `Product`（缺失时用 `Model`）、`Controller`、`Probe`、`Support` 和 `Actions`。用本机 Key 关联两次查询，多卡时不要按排列顺序猜测，在操作和复查中带上相同的 `-Key`。签名异常或其他控制程序占用就停止，不自行结束进程。
3. `ReadOnly`、`Probe` 非 `OK`、`Flash` 非零、无法唯一选卡或动作不在 `Actions` 时不要写入。USB 底座和可拆屏可能没有板载应答，不能断言没有小屏。只需预览时可按 `PreviewSizes` 选择实际尺寸，使用 `New-iGameMedia.ps1 -Source 原图 -Canvas 800x216 -Destination 新文件.png` 等。画布尺寸不代表已经识别到该屏幕，预览 PNG 不用于写入。
4. `Tested` 仅表示 RTX 2060 SUPER Vulcan 的特定 PCI 组合和 LCD2 实测过自定义画面。`Experimental` 只表示接口相符。实验型号写入前先预演，告知该机型未经实测、会关闭自动轮播及具体替换风险。用户明确同意试用后才能加 `-Experimental -Key 实际值 -Apply`。没有通用强制写入选项。
5. 切换模式用 `Invoke-iGameLcd.ps1 -Action 模式名` 预演，不必上传。LCD1 支持试用 `Temp`、`CoreFre`、`FanSpeed`，LCD2 还可用 `MemUsage`、`GPULoad`、`UserImage`。只有 UserImage 实测模式码 7，其他模式需观察实物。已获授权后加 `-Apply` 执行一次。失败先查状态，不自动重试。

## LCD2 媒体

1. 仅当控制器为 LCD2 且 Actions 包含 Upload 时才向屏幕传输。上传时先生成素材。静态 PNG、JPEG、BMP 用 `New-iGameMedia.ps1 -Source 路径 -Destination 新路径.bmp -Preview 预览.png`，默认等比补黑，`-Fit Crop` 居中裁剪。动画输入为可信、定时、480×80 GIF，输出 `.savi`。视频先按 [视频转换](README.md#video) 提取短片。向用户提供正向预览。转换器会处理面板方向，不手动翻转。保留用户原件。只用本轮脚本生成和核验的文件，不接收未知 SAVI 直接写入。
2. `Invoke-iGameLcd.ps1 -Action Upload -Media 路径 -Sha256 转换结果的SHA256` 默认只核验和预演。写入会覆盖唯一的自定义内容，不能从面板下载原文件。执行前确认用户已授权该目标及替换，有明确的换图请求不必反复确认。若用户要求保留但没有原素材，先说明限制。
3. 仅对已授权的具体操作加 `-Apply`，一次执行，使用 `-Verbose` 跟踪进度，给调用留出至少 12 分钟。不要自动重试或中断传输。上传成功要求进度 100、结果 0、模式 7、Flash 为 0。再次运行 Get-iGameLcd.ps1 确认。回读模式不能证明实物画面正确。切回旧图需要重新上传保留的原件。

## 功耗调节

仅支持 NVIDIA 官方工具允许的七彩虹设备。先查状态，再根据降温或降噪目标给出具体瓦数和可能的性能影响。仅在确认目标显卡、瓦数和操作范围后写入。无授权只做计划。不要为演示改动用户机器。

```powershell
powershell.exe -NoProfile -File .\scripts\Set-iGamePower.ps1 -Key $key -Watts $target -StateFile $newJournal
powershell.exe -NoProfile -File .\scripts\Set-iGamePower.ps1 -Key $key -Restore -StateFile $savedJournal
```

`$key` 来自实时查询。新上限须低于当前值且不低于驱动最小值。新日志使用本地未占用的 .json 路径。调整和恢复均默认预演，仅正式执行时追加 `-Apply`，需要管理员权限。恢复使用同一设备最近一次成功调整前的日志。回读不符时报告当前值和日志位置，停止再次写入。不要猜测电压、频率、风扇曲线或访问未知寄存器。本版不支持刷固件、超频或自动开机应用。
