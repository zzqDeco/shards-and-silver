# Shards & Silver

在酒馆里弹出家徽，争夺三枚银币。第一弹可以瞄准木堆，也可以把对手从银币旁边挤开。**银币停在哪里，才决定谁得分。**

## 试玩

- Apple Silicon Mac 请双击 `Play.command`，也可直接打开 `build/Shards & Silver.app`。默认在主显示器全屏运行。
- iPhone 模拟器请双击 `Play Simulator.command`。真机安装使用 `Install iPhone.command` 或 Xcode 中的 Shards 工程，签名条件见下文。

点一次「开始匹配」后，等老板收下零钱，端杯穿过过道，在桌边坐下。杯子放好后开始本地匹配，赤隼和暮鸦会先后端酒入座。你执青绿色苍鹿。买酒是开场动作，不影响得分。每次从酒馆重新匹配会在两张桌之间轮换，结算时点「再来一局」则在原桌直接重开。

## 怎样弹出家徽

**先按中自己的家徽，往目标的反方向拉，再松开。** 例如要打向右前方，就往左下方回拉。按下的位置就是击点，点中心直推，点两侧会带旋转。轮到你时，视线从原座转向家徽的新落点。在桌边按住家徽不动，镜头也会停在原位。开始回拉，或在 Mac 上短按进入精调时，镜头才会俯身到家徽后方。俯视模式下瞄准始终保持俯视。拖动方向以按下时的画面为准。看桌面虚线和击点旁的力度条。起点附近的小幅移动没有力度，越靠屏幕边缘，达到满力所需的距离越短。红色箭头提示弹道通向桌外。

| 动作 | Mac 鼠标与键盘 | iPhone 横屏 |
| --- | --- | --- |
| 环顾 | 空处拖动，方向键或滚轮 | 在家徽之外划动 |
| 从上方看整桌或返回桌边 | V、Tab 或右上角按钮 | 点右上「俯视」或「桌边」 |
| 回拉击发 | 按住家徽拖动，松开左键 | 一根手指按住家徽回拉，抬起发射 |
| 精调 | 短按家徽选击点，左右键调方向，上下键或滚轮调力度，空格或回车发射 | 保持按住，微移手指，靠近屏边可先切俯视 |
| 取消回拉 | 拖进「取消」、拖回起点后松手，或按右键、Esc | 滑进「取消」或拖回起点，抬起手指 |
| 退出精调 | 点「取消」或点空处，也可按右键、Esc | 触屏没有精调模式 |
| 规则和声音 | H 查看规则，M 切换声音 | 点右上问号或扬声器 |

**拿不准这次弹射时，拖进红色「取消」区。** 出现「松手取消」后，即使又移出也不会发射。松开后可以马上重新选击点，不扣次数。Mac 长按后原地松手会取消，快速单击才进入精调。精调时也可在空处横拖来调向。已经弹出的家徽不能撤回。

Mac 用 F 或 F11 切换全屏，Q 退出。未瞄准时，Esc 可返回酒馆，在欢迎页按 Esc 会退出。F12 会把当前 Vulkan 画面保存到 `~/Library/Application Support/Ember/Shards/snapshot.ppm`。

## 两张桌的开局

- **门楼**。正前方的高门能穿，直穿可以争远处的三分币。稍往右对准门柱猛击，横梁会失去支点，近处的两分币也可能被木料撞走。左侧有通往一分币的宽外线。
- **双跨桥**。左右两洞共用中墩，左洞通往三分币。打中墩能改变两路地形。沿右边绕行去拿一分币时，注意桌侧的暮鸦。
- 切到俯视能看清外线和落桌风险。每桌的杯位和木构件固定，三轮的银币位置各不相同。

## 判分

- 一局三轮，轮换先手。每轮每人最多三弹，轮到你时从上次停稳的位置继续。每次出手后要等桌上所有刚体停稳。
- 碎剑固定，可以借它反弹。酒杯、木堆、银币与家徽都能被撞动。桌子固定，碰杯不扣分。家徽出界就退出该轮，掉到桌外的银币无人得。
- 停稳后只剩一枚家徽时，剩下的银币全归它，直接结算。用完三弹仍在桌上的家徽也参与争币。无人留场或所有银币都掉下桌，这一轮无人得分。
- 银币面值为 1、2、3，彩边预示当前归属。引线和虚线轮廓标出被挡的银币。轮末逐枚比较币与在场家徽中心在桌面平面上的距离，最近者获得面值，严格等距则无人得。浮出的加分只在结算时入账一次。三轮总分最高者获胜，允许并列。

## 和好友同桌

两台设备使用相同版本，连接同一可信局域网，私网 IPv4 地址前三段相同。双方在欢迎页点「好友同桌」。买酒后房主点「局域网开桌」，好友点「加入好友」输入九位桌号。需要时允许本地网络访问。连接成功后自动去同一张桌，房主执苍鹿，好友执赤隼，暮鸦由电脑控制。房主负责物理模拟、计分、继续和重玩。双方可以独立切换视角。

使用 TCP 43672 和协议第 6 版。桌号只在等待时有效，无公网服务和账号。局域网传输未加密，不适用于公共网络。访客 Wi-Fi 隔离、防火墙或本地网络权限可能导致连接失败。退出对局即断开。

## 构建

开发机需要 Apple Silicon、完整 Xcode、CMake、Ninja 和 Python 3。首次构建需要联网。脚本优先使用本机 Zig 0.17.1，版本不同会下载校验过的对应发行包到 `.deps`。依赖、编译缓存和签名配置不随源码提交。

| 入口 | 作用 |
| --- | --- |
| `scripts/build.sh` | 构建 Apple Silicon macOS 26+ 版，使用项目内的 Vulkan Loader 与 KosmicKrisp |
| `DRIVER=molten scripts/build.sh` | 明确选择 macOS 14+ 的 MoltenVK 路径，重新执行默认构建可切回 |
| `scripts/ios.sh sim` | 构建 arm64 iOS 模拟器应用 |
| `scripts/ios.sh unsigned` | 构建未签名 iPhone 应用，仅供检查 |
| `scripts/ios.sh phone` | 使用已有 Xcode 开发团队为真机签名 |
| `scripts/test.sh` | 无窗口运行三轮、90 次刚体测试、偏心冲量及音效检查 |
| `scripts/check.sh` | 运行 CI 使用的测试、Mac 打包校验及未签名 iOS 构建 |

首次构建会校验并解包指定版本的 LunarG SDK，默认 Mac 路径只使用本地加载器及 KosmicKrisp。不会安装全局 SDK。更换依赖版本时需要同时更新获取脚本中的来源和摘要，并使用新的构建目录。

### iPhone

在这台 Mac 上双击 `Play Simulator.command` 可以直接玩模拟器版。脚本优先使用名为 Shards Demo 的模拟器，也可选择已经启动的 iPhone 模拟器。如果 Xcode 27 的 [Device Hub](https://developer.apple.com/documentation/xcode/managing-your-simulated-and-physical-devices-in-device-hub) 显示多台设备，点击侧栏的 Shards Demo。模拟器外框若仍竖直，可在 Device Hub 中点「Rotate Left」将设备转为横屏。

打开 `Shards.xcodeproj`，选择 Shards 和目标 iPhone，使用已登录的开发团队及自动签名。可在本机 `ios/Local.xcconfig` 写一行 `DEVELOPMENT_TEAM = 你的团队编号`。该文件已被忽略。如果标识已被其他团队使用，请在本机设置独有的 Bundle Identifier 并从 Xcode 运行。

已配对且装有开发系统支持的 iPhone 18 Pro Max 也可双击 `Install iPhone.command`。脚本只对已配对的唯一该型号设备安装项目默认标识的应用。开发签名名额用完时会停止，不清理其他应用。未签名构建不能直接安装。

应用横屏运行，场景延伸到左右边缘，交互区位于中央。真机和模拟器分别链接 MoltenVK 对应架构的静态库。工程已入库，只有修改 `project.yml` 或增删原生源文件时才需运行 `xcodegen generate`。

### 验证与读回

Mac 构建完成后，在项目根目录运行以下命令。回放默认静音，使用 SDL 输入事件经过游戏实际状态机和 Jolt。读回存到 `captures/v3/`。第二张桌在 `left/`，反向出界在 `reverse/`。

```sh
build/macosx/Shards --window --tour
build/macosx/Shards --window --tour --second --touch
build/macosx/Shards --window --reverse
scripts/lan-test.sh
scripts/lan-test.sh mac second
```

如需逐帧复查，安装带 H.264 编码器的 FFmpeg 后运行 `scripts/film.sh`，可单独加 `--second` 或 `--reverse`。按每秒 60 帧推进，保存实际 Vulkan 画面和游戏内的 48 kHz 混音，输出 `gameplay.mp4`、`timeline.csv` 和 PNG。默认录到首轮结算，反向测试录到出界换手。每次约需 4 至 10 GB 存放 `sequence/` 下的中间文件，确认成片后可移除该目录。

模拟器需要先启动一台安装了 iOS 17 或更高运行时的设备。把其标识放入当前 shell 的 `SIMULATOR_ID` 变量后执行以下命令。

```sh
scripts/ios.sh sim
scripts/tour-sim.sh
scripts/lan-test.sh sim second
```

模拟器回放使用合成的触摸事件。第二桌联机回放首轮让房主与好友依次出界，验证电脑无需出手便结算。联机测试用回环地址启动独立的主客端，逐次比较客席的偏心击点、旋转、弹数与终分，并验证帮助和取消不会发射。真实设备的触屏、无线网络与系统权限需要另行验证。

## 实现

- Zig 负责规则、电脑策略、镜头、模型、动作、界面、输入和同步。C++ 通过窄 C 接口接入 Jolt 5.7.0，固定 120 Hz，使用三维圆柱、盒体和复合碰撞体，按刚体休眠换手。
- [Sokol 的平台支持表](https://github.com/floooh/sokol/blob/6658226af31cb10cc5857b188a10925a30409350/sokol_app.h#L128-L138)没有列出 macOS Vulkan 窗口支持。当前用 SDL 2.32.10 创建同一套窗口、输入与 Vulkan 表面，保留 sokol_audio 和 sokol_time。
- 所有场景都走 Vulkan。固定光源深度图提供动态投影，低分辨率场景按最近邻放大，结合场景深度计算接触阴影，再合成中文、数字和瞄准提示。Core Text 只生成本机字形覆盖率图集。Apple 框架由窗口层和 Vulkan 实现使用，游戏没有直接 Metal、GL 或网页渲染分支。
- 驱动选择遵循 [Khronos 平台说明](https://docs.vulkan.org/guide/latest/platforms.html)。Mac 默认使用 SDK 1.4.363.1 的 KosmicKrisp，iOS 使用 MoltenVK 1.4.2。若 Vulkan 不可用，初始化直接报错。其他平台尚未构建。
- 音效为运行时合成，内置像素徽章、图标和场景均由项目代码绘制。依赖致谢见 [ThirdPartyNotices.txt](ThirdPartyNotices.txt)。

开发和发版见 [CONTRIBUTING.md](CONTRIBUTING.md)。
