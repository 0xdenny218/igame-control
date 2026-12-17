# iGame Control

让 AI 识别七彩虹 iGame 显卡和小屏，按实际控制器选择换图、播放短片、切换监测模式或只做预览。也可以比较显卡温度和功耗。适用于 Windows 10/11 x64 和 64 位 Windows PowerShell 5.1，无需安装 iGameCenter 或常驻服务。

> **先运行只读识别。** 同一颗 GPU 可能有多种板卡。商品名、控制器是否响应、能否写入是三件不同的事。小屏功能需要从官方安装包提取运行库。本社区项目不附带厂商二进制文件，与七彩虹、NVIDIA 无隶属关系。

## 小屏兼容性

| 型号或识别结果 | 当前能力 | 验证情况 |
|---|---|---|
| iGame RTX 2060 SUPER Vulcan，PCI `1F0610DE/120B7377` 且为 LCD2 | 480×80 图片和动画、切换监测模式 | **实机**识别、状态和接口已核对。此前实机显示过图片和 4.8 秒动画。本次未重写屏幕，其他模式待验证 |
| [RTX 2070 SUPER Vulcan OC](https://www.colorful.cn/home/Product?id=1687&mid=102)、[RTX 2080 SUPER Vulcan](https://www.colorful.cn/home/product?id=1714&mid=102) 等其他 iGame | 确认返回 LCD2 且判定为 `Experimental` 时，可试用图片、动画与监测模式 | 官方确认有屏。控制器类型及写入均待实机验证 |
| 确认返回 LCD1 的 iGame，例如可先检查 [RTX 2070 Vulcan X OC](https://www.colorful.cn/home/product?id=1575&mid=102) | 仅实验性切换温度、核心频率、风扇转速，无图片上传 | 只验证了模拟分流与接口定义，未确认示例卡的实际控制器 |
| [RTX 3090 Ti Vulcan OC](https://test.colorful.cn/kr/home/new?id=210) 等 30 系 Vulcan | 尝试读取板载屏状态，480×128 静态预览。识别到 LCD3 还可预览 240×128 半屏 | 尺寸来自厂商资料与 LCD3 转换配置。预览已离线测试，未实机写入 |
| [RTX 4090 Vulcan OC](https://www.colorful.cn/home/product?id=1960&mid=102)、[4080 SUPER Vulcan](https://www.colorful.cn/home/new?id=0b3c408b-3aea-4a3a-b35f-eaff5a04167e)、[50 系 Vulcan](https://www.colorful.cn/home/new?id=578e9d51-5b62-4afc-b565-6fd360e22f3a) | 尝试读取板载屏状态，可准备 800×216 静态预览。暂不控制 USB 底座或可拆屏 | 厂商公布了屏幕规格。仅做了离线测试，未实机验证 |
| LCD3、LCD4、LCD5A、LCD5B、未知类型或无响应 | 报告识别结果，禁止写入 | 各代模拟响应已测试。不会套用 LCD2 上传格式 |

型号示例不保证识别出特定控制器。只读取显卡句柄上的厂商接口，不扫描串口。可拆屏通过 USB 底座连接时，显卡可能没有应答。此时 `NoReply` 不能用来判断有没有小屏。只有实际检测返回的 `Actions` 列表才表示此版可请求的操作。

NVIDIA 监测使用驱动的 `nvidia-smi.exe`，在 RTX 2060 SUPER 上实测。降低和恢复功耗上限仍仅限驱动支持的七彩虹卡，已做离线测试，未实机改功耗。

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
# 两种准备方式任选其一，然后执行只读识别
powershell.exe -NoProfile -File .\scripts\Get-iGameLcd.ps1
```

初始化会校验下载文件 SHA-256、厂商签名及组件清单，运行已固定哈希的免安装解压工具，提取 19 个文件。它不运行安装程序，不安装驱动，不加载 WinRing0。小屏控制仍依赖厂商的用户态组件。哈希固定的 [Inno Setup Unpacker](https://www.rathlev-home.de/tools/prog-e.html) 可执行程序本身未签名。发布方更新下载内容后脚本会拒绝不匹配的版本，请等待兼容性验证或使用已核对的原件。不要跳过校验、禁用防护或加入排除项。[七彩虹官方软件](https://www.colorful.cn/igamecenter/) 与解压器各自的许可仍适用。

## 自动识别和选卡

`Get-iGameGpu.ps1` 无需七彩虹运行库，可先查看 GPU 核心型号、PCI 位置和 `IsColorful`。准备好运行库后，`Get-iGameLcd.ps1` 读取厂商商品名、系列以及板载控制器状态。它不会切换模式或上传素材。

```powershell
$scan = powershell.exe -NoProfile -File .\scripts\Get-iGameLcd.ps1 | ConvertFrom-Json
$scan.GPUs | Format-Table Key,PciBusId,Product,Controller,Probe,Support,Flash
$scan.GPUs | Format-List Key,Model,Actions,PreviewSizes,Reason
```

- `Tested` 表示已在同一组 PCI 编号和控制器上看过自定义画面。
- `Experimental` 表示识别到 iGame 产品和可尝试的同类接口。设备可能不接受该模式或媒体格式。先预演并保留原图。只有明确接受未验证机型的写入风险后，才能同时使用 `-Key`、`-Experimental` 和 `-Apply`。
- `ReadOnly` 只提供识别结果和可用的预览尺寸。即使指定实验参数也不能写入。`Skipped` 表示跳过非七彩虹设备，`ProbeFailed` 表示查询失败。

多张七彩虹卡时，按商品名、PCI 位置与本机 `Key` 确定目标。在每次查询或操作时传同一个 `-Key`。程序不会按列表顺序选择，匹配不唯一就停止。以下示例在输入对应 Key 后只预演温度模式。

```powershell
$key = Read-Host 'Key'
powershell.exe -NoProfile -File .\scripts\Invoke-iGameLcd.ps1 -Action Temp -Key $key
```

当 `Probe` 不是 `OK`、`Flash` 非零或目标不在 `Actions` 中时，停止小屏操作。实际切换模式会关闭自动轮播。操作后重新运行只读识别并观察实物。实验机型上请先验证监测模式，再考虑替换媒体。

### 其他屏幕的离线预览

从 `PreviewSizes` 选择与实物相符的尺寸。以下命令只输出 PNG，支持 `480x80`、`480x128`、`240x128` 和 `800x216`。默认等比补黑，`-Fit Crop` 居中裁剪。预览尺寸只是建议，不能据此判断已连接小屏，也不能把预览 PNG 当作上传文件。

```powershell
powershell.exe -NoProfile -File .\scripts\New-iGameMedia.ps1 -Source .\art.png -Canvas 800x216 -Destination .\preview-wide.png
```

## LCD2 小屏图片

```powershell
$media = powershell.exe -NoProfile -File .\scripts\New-iGameMedia.ps1 -Source .\art.png -Destination .\panel.bmp -Preview .\preview.png | ConvertFrom-Json
powershell.exe -NoProfile -File .\scripts\Invoke-iGameLcd.ps1 -Action Upload -Media $media.Path -Sha256 $media.SHA256
```

先看 `preview.png`，它来自实际转换后的 RGB565 数据。上面最后一条命令只检查文件和设备。确认替换后，在同一条命令末尾添加 `-Apply -Verbose`。写入会覆盖小屏上的自定义内容，先保留原素材。短片可能要传几分钟，期间不要重启、断电或运行第二个小屏控制器。写入后用 `-Action Status` 核对模式 7、Flash 0 并实际查看小屏。其他模式名见 [Skill 操作说明](SKILL.md)。

<a id="video"></a>
## LCD2 视频转换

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

`powershell.exe -NoProfile -File .\tests\Offline.ps1` 可离线验证多卡选择、控制器分流、写入限制、预览尺寸、格式和功耗计划，不调用真实硬件。欢迎通过 [Issues](https://github.com/0xdenny218/igame-control/issues) 反馈型号。只需提供 `Product`、`Model`、`Device`、`Subsystem`、`Controller`、`Probe`、`Support`、连接方式和实物观察结果。请勿贴 Key、设备 UUID、个人路径、日志原件或厂商二进制文件。

删除 Skill 不会自动恢复显卡状态。需要恢复时先使用上面的日志或原始素材。退出相关进程后可移除 Skill 目录和仅供本项目使用的运行库缓存。

原创代码使用 [MIT 许可](LICENSE)。第三方程序和用户素材不在该授权范围内。
