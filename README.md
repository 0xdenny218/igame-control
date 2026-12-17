# iGame Control

让 AI 给七彩虹显卡小屏换图、播放短片，或在同一负载下比较显卡功耗。适用于 Windows 10/11 x64 的社区 Skill，使用 64 位 Windows PowerShell 5.1。无需安装 iGameCenter 或常驻服务。

> **先看兼容性。** 小屏写入只在一款 RTX 2060 SUPER 上验证过。运行库来自用户在本地准备的官方安装包，未包含在仓库里。项目与七彩虹、NVIDIA 无隶属关系。

| 能力 | 支持范围 | 验证情况 |
|---|---|---|
| 读取温度、显存、利用率、时钟、风扇、功耗 | 驱动自带 System32 版 `nvidia-smi.exe` 的 NVIDIA GPU | RTX 2060 SUPER 实测。驱动无数据时显示 null |
| 图片与动画 | 七彩虹 RTX 2060 SUPER，PCI `1F0610DE`，子系统 `120B7377`，LCD2 | 实机看到了 480×80 图片和 4.8 秒动画。封装脚本复测了转换结果和硬件状态 |
| 切换小屏内容 | 上述同款设备，支持图片、温度、核心频率、风扇、显存、负载 | 已验证自定义图片模式，其余模式待实机确认 |
| 降低、恢复 GPU 功耗上限 | 仅限驱动允许写入且能识别为七彩虹的 NVIDIA 卡 | 只读采样和离线测试。实际调功耗尚未在真机验证 |

## 安装 Skill

在 Codex 中输入下面这句话，也可将仓库解压为 `$HOME\.agents\skills\igame-control`，确保该目录下直接包含 `SKILL.md`。若列表未刷新，重新启动 Codex。

> 请使用 $skill-installer 从 GitHub 仓库 0xdenny218/igame-control 的根目录安装名为 igame-control 的 Skill，使用 `--path . --name igame-control`。

首次运行建议先用只读请求。使用其他 AI 助手时，可让它阅读本仓库 `SKILL.md`，前提是它有本地 Windows 命令执行能力。以下命令在项目根目录的 PowerShell 中执行。

- “用 $igame-control 看看我的显卡支持哪些功能，先不改设置。”
- “把这张图片等比放进小屏，先给我预览，保留原件。”
- “把视频第 7 到 11 秒做成小屏循环动画并替换当前图片。”
- “比较同一局游戏里两次采样的功耗和温度，只给我一个降噪计划。”

```powershell
powershell.exe -NoProfile -File .\scripts\Get-iGameGpu.ps1 -Samples 3 -Interval 2
```

<a id="runtime"></a>
## 准备小屏运行库

只做 NVIDIA 监测、功耗调整或转换静态图不需要本步骤。首次访问小屏或转换 GIF 时，先审阅脚本。默认缓存目录为 `%LOCALAPPDATA%\igame-control\2.0.0.85`，可用 `-Runtime` 指定尚未创建的新目录或已经通过校验的完整运行库目录，并在后续相关命令中传入同一路径。可用 `-Download` 从两个发布方下载固定版本，或提供自行下载的原件。选择一种方式即可。

```powershell
powershell.exe -NoProfile -File .\scripts\Initialize-iGame.ps1 -Download

# 或提供 iGameCenter 2.0.0.85 与 innounp 2.72.0 的原始文件
powershell.exe -NoProfile -File .\scripts\Initialize-iGame.ps1 -Installer $installer -UnpackerZip $zip
powershell.exe -NoProfile -File .\scripts\Invoke-iGameLcd.ps1 -Action Status
```

初始化会校验下载文件 SHA-256、厂商签名及组件清单，运行已固定哈希的免安装解压工具，提取 19 个文件。它不运行安装程序，不安装驱动，不加载 WinRing0。小屏控制仍依赖厂商的用户态组件。哈希固定的 [Inno Setup Unpacker](https://www.rathlev-home.de/tools/prog-e.html) 可执行程序本身未签名。发布方更新下载内容后脚本会拒绝不匹配的版本，请等待兼容性验证或使用已核对的原件。不要跳过校验、禁用防护或加入排除项。[七彩虹官方软件](https://www.colorful.cn/igamecenter/) 与解压器各自的许可仍适用。

## 小屏图片

```powershell
$media = powershell.exe -NoProfile -File .\scripts\New-iGameMedia.ps1 -Source .\art.png -Destination .\panel.bmp -Preview .\preview.png | ConvertFrom-Json
powershell.exe -NoProfile -File .\scripts\Invoke-iGameLcd.ps1 -Action Upload -Media $media.Path -Sha256 $media.SHA256
```

先看 `preview.png`，它来自实际转换后的 RGB565 数据。上面最后一条命令只检查文件和设备。确认替换后，在同一条命令末尾添加 `-Apply -Verbose`。写入会覆盖小屏上的自定义内容，先保留原素材。短片可能要传几分钟，期间不要重启、断电或运行第二个小屏控制器。写入后用 `-Action Status` 核对模式 7、Flash 0 并实际查看小屏。其他模式名见 [Skill 操作说明](SKILL.md)。

<a id="video"></a>
## 视频转换

现成的 480×80 动图可直接使用第二条命令。普通视频用自己已安装的 FFmpeg 裁成短片。这里截取 4 秒，等比缩放补黑，音频被移除。正式转换建议使用可信的本地素材，厂商附带的转码器版本较旧。

```powershell
ffmpeg -n -ss 7 -i .\video.mp4 -t 4 -an -filter_complex "fps=25,scale=480:80:force_original_aspect_ratio=decrease,pad=480:80:(ow-iw)/2:(oh-ih)/2,split[a][b];[a]palettegen=max_colors=160[p];[b][p]paletteuse=dither=none" -loop 0 .\clip.gif
$media = powershell.exe -NoProfile -File .\scripts\New-iGameMedia.ps1 -Source .\clip.gif -Destination .\panel.savi | ConvertFrom-Json
powershell.exe -NoProfile -File .\scripts\Invoke-iGameLcd.ps1 -Action Upload -Media $media.Path -Sha256 $media.SHA256
```

本版接受 2 至 600 帧、每帧至少 20 毫秒、最长 10 秒的 GIF。输入动图和转码结果分别限制在 2,000,000 字节以内。首选 3 至 5 秒、25 帧/秒的素材，超限就缩短片段。SAVI 的时间基准为 60 帧/秒，其中会有重复帧。部分环境中旧版工具可能无法运行，请使用简短的本地英文临时路径，不要关闭 Windows 防护。

## 功耗和恢复

读取每个设备的 `Key`、`LimitW`、`MinW`、`DefaultW`。选择目标设备与具体瓦数，先预演。功耗上限限制负载下的功率，可能降低帧率，不能保证空闲功耗或噪声下降。每次降低上限都需新的日志路径。

```powershell
powershell.exe -NoProfile -File .\scripts\Set-iGamePower.ps1 -Key $key -Watts $watts -StateFile .\before.json
# 实际调整后，可用原日志预演恢复
powershell.exe -NoProfile -File .\scripts\Set-iGamePower.ps1 -Key $key -Restore -StateFile .\before.json
```

两种操作都需在管理员 PowerShell 中额外加 `-Apply` 才执行。先写本地日志，再按设备请求 [NVIDIA 功耗上限](https://docs.nvidia.com/deploy/nvidia-smi/index.html)，最后核对回读。功耗写入支持取决于驱动与显卡。恢复时设备、当前设置和日志必须一致。遇到错误先重新读取状态，不循环尝试。不调电压、不超频、不改 BIOS。

## 测试与反馈

`powershell.exe -NoProfile -File .\tests\Offline.ps1` 可离线验证格式和功耗计划，不调用真实硬件。反馈兼容性时提供显卡型号、PCI 型号和子系统编号、驱动版本和已脱敏的错误信息。请勿贴设备 UUID、个人路径、日志原件或厂商二进制文件。

删除 Skill 不会自动恢复显卡状态。需要恢复时先使用上面的日志或原始素材。退出相关进程后可移除 Skill 目录和仅供本项目使用的运行库缓存。

原创代码使用 [MIT 许可](LICENSE)。第三方程序和用户素材不在该授权范围内。
