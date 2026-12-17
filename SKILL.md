---
name: igame-control
description: "在 Windows 上检查 NVIDIA GPU 状态，为七彩虹 iGame 显卡预演、降低或恢复功耗上限，给已验证的 RTX 2060 SUPER LCD2 小屏换图、播放 GIF 或视频片段、显示温度。Use for Colorful iGame LCD2 media, telemetry, or power caps without installing iGameCenter."
license: MIT
---

# iGame Control

先区分小屏内容、显卡监测、功耗调节。用户只问能力或要求预览时，不写硬件。用 Skill 目录中的脚本，每个脚本用独立的 64 位 Windows PowerShell 5.1 进程运行。下面命令从 Skill 根目录执行，用户素材、日志和临时文件用独立的本地路径。不要把本机 GPU 标识、个人文件或日志发到外部。

## 识别与采样

```powershell
powershell.exe -NoProfile -File .\scripts\Get-iGameGpu.ps1
```

每行 JSON 含时间和显卡列表。用 `Key` 区分设备。多卡时根据用户指定的目标选择，无法唯一确定再问。缺失值为 null。按需要用 `-Samples 10 -Interval 2` 在同一负载下对比温度、风扇、功耗和利用率，不从空闲采样推断游戏性能。只查询 NVIDIA 无需准备七彩虹组件。

## LCD2 小屏

1. 当前写入白名单为 RTX 2060 SUPER，PCI `1F0610DE`、子系统 `120B7377`、控制器 LCD2。只做离线素材转换时无需连接显卡。只在需要 LCD 或 GIF 转码时准备运行库，见 [运行库与安装说明](README.md#runtime)。优先复用已校验运行库。不要安装服务、旧版硬件监测驱动或关闭防护。
2. 运行 `powershell.exe -NoProfile -File .\scripts\Invoke-iGameLcd.ps1 -Action Status`。若组件缺失、签名异常、驱动不支持、设备不唯一或另一个控制器在运行，停止对应操作并说明原因。不要自行结束其他程序。
3. 切换模式可选 `Temp`、`CoreFre`、`FanSpeed`、`MemUsage`、`GPULoad`、`UserImage`。用 `-Action 模式名` 预演。只切模式不用重传文件。只有 UserImage 已实测模式码 7，其他模式请用户观察确认。
4. 上传时先生成素材。静态 PNG、JPEG、BMP 用 `New-iGameMedia.ps1 -Source 路径 -Destination 新路径.bmp -Preview 预览.png`，默认等比补黑，`-Fit Crop` 居中裁剪。动画输入为可信、定时、480×80 GIF，输出 `.savi`。视频先按 [视频转换](README.md#video) 提取短片。向用户提供正向预览。转换器会处理面板方向，不手动翻转。保留用户原件。只用本轮脚本生成和核验的文件，不接收未知 SAVI 直接写入。
5. `Invoke-iGameLcd.ps1 -Action Upload -Media 路径 -Sha256 转换结果的SHA256` 默认只核验和预演。写入会覆盖唯一的自定义内容，不能从面板下载原文件。执行前确认用户已授权该目标及替换，有明确的换图请求不必反复确认。若用户要求保留但没有原素材，先说明限制。
6. 仅对已授权的具体操作加 `-Apply`，一次执行，使用 `-Verbose` 跟踪进度，给调用留出至少 12 分钟。不要自动重试或中断传输。上传成功要求进度 100、结果 0、模式 7、Flash 为 0。再次启动独立的 Status 进程确认。回读模式不能证明实物画面正确。切回旧图需要重新上传保留的原件。

## 功耗调节

仅支持 NVIDIA 官方工具允许的七彩虹设备。先查状态，再根据降温或降噪目标给出具体瓦数和可能的性能影响。仅在确认目标显卡、瓦数和操作范围后写入。无授权只做计划。不要为演示改动用户机器。

```powershell
powershell.exe -NoProfile -File .\scripts\Set-iGamePower.ps1 -Key $key -Watts $target -StateFile $newJournal
powershell.exe -NoProfile -File .\scripts\Set-iGamePower.ps1 -Key $key -Restore -StateFile $savedJournal
```

`$key` 来自实时查询。新上限须低于当前值且不低于驱动最小值。新日志使用本地未占用的 .json 路径。调整和恢复均默认预演，仅正式执行时追加 `-Apply`，需要管理员权限。恢复使用同一设备最近一次成功调整前的日志。回读不符时报告当前值和日志位置，停止再次写入。不要猜测电压、频率、风扇曲线或访问未知寄存器。本版不支持刷固件、超频或自动开机应用。
