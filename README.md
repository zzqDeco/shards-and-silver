# Shards & Silver

两人或三人连上同一个局域网，在酒馆里弹出家徽，争夺四枚银币。第一弹可以瞄准木堆，也可以把对手从银币旁边挤开。**银币停在哪里，才决定谁得分。**

## 试玩

- Apple Silicon Mac 请双击 `Play.command`，也可直接打开 `build/lan/Shards & Silver.app`。默认在主显示器全屏运行。
- iPhone 模拟器请双击 `Play Simulator.command`。真机安装使用 `Install iPhone.command` 或 Xcode 中的 Shards 工程，签名条件见下文。

进门后在吧台等菜单出现。**房主**点「开始匹配」，老板会收下零钱，把酒递到你手上。转过屏风坐下后，告诉好友桌上显示的九位桌号。买酒只是一段动画，不扣分。

**好友**点「加入好友」，接过酒后输入桌号，点「加入」。两人坐好后房主可点「双人开局」。三人到齐自动开局。只有你一人时会留在空桌等候，没人替空位出手。骑士在椅侧现身并放下酒杯，全员入座后有 10.5 秒布桌演出。等自己的家徽亮起再按下。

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

## 同一张桌，两种布局

- **门楼**。正前方的高门能穿，直穿可以争远处的三分币。稍往右对准门柱猛击，横梁会失去支点，近处的小银币也可能被木料撞走。左侧有通往一分币的宽外线。
- **双跨桥**。左右两洞共用中墩，左洞通往三分币。打中墩能改变两路地形。沿右边绕行去拿一分币时，注意桌侧的暮鸦。
- 切到俯视能看清外线和落桌风险。房主可点吧台菜单左下角的布局名切换。每种布局的杯位和木构件固定，三轮的银币位置各不相同。

## 判分

- 一局三轮，轮换先手。每轮每人最多三弹，轮到你时从上次停稳的位置继续。每次出手后要等桌上所有刚体停稳。
- 碎剑固定，可以借它反弹。酒杯、木堆、银币与家徽都能被撞动。桌子固定，碰杯不扣分。家徽出界就退出该轮，掉到桌外的银币无人得。
- 停稳后只剩一枚家徽时，剩下的银币全归它，直接结算。用完三弹仍在桌上的家徽也参与争币。无人留场或所有银币都掉下桌，这一轮无人得分。
- 三枚小银币各值一分，一枚大银币值三分。彩边预示当前归属。引线和虚线轮廓标出被挡的银币。轮末逐枚比较币与在场家徽中心在桌面平面上的距离，最近者获得面值，严格等距则无人得。浮出的加分只在结算时入账一次。三轮总分最高者获胜，允许并列。

## 和好友同桌

请使用同一版本并接入可信局域网，允许本地网络访问。设备需要使用前三段相同的私网 IPv4 地址，能通过 TCP 43672 相互连接。访客 Wi-Fi 隔离和防火墙可能阻止连接。第 7 版协议不兼容旧客户端，桌号仅在等候时有效。局域网数据未加密，没有公网服务器或账号。

- 房主执苍鹿，客席依次执赤隼、暮鸦。每个人都从自己面前看整张桌子，可以独立切换俯视。房主的设备统一模拟刚体、确认出手和计分。
- 候场时赤隼离开，暮鸦会自动换到赤隼席位，房主可与剩下的好友开双人局。开局后任何一方离桌，本局结束，其他人也回到酒馆。
- 房主点「下一轮」或「查看总成绩」。总成绩页点「再来一局」，留在原桌换另一种布局，重新布桌，无需再付钱。点「返回酒馆」会取杯离座，回到吧台。

## 构建

开发机需要 Apple Silicon、完整 Xcode、CMake、Ninja 和 Python 3。首次构建需要联网。脚本优先使用本机 Zig 0.17.1，版本不同会下载校验过的对应发行包到 `.deps`。依赖、编译缓存和签名配置不随源码提交。

| 入口 | 作用 |
| --- | --- |
| `scripts/build.sh` | 构建 Apple Silicon macOS 26+ 版，使用项目内的 Vulkan Loader 与 KosmicKrisp |
| `DRIVER=molten scripts/build.sh` | 明确选择 macOS 14+ 的 MoltenVK 路径，重新执行默认构建可切回 |
| `scripts/ios.sh sim` | 构建 arm64 iOS 模拟器应用 |
| `scripts/ios.sh unsigned` | 构建未签名 iPhone 应用，仅供检查 |
| `scripts/ios.sh phone` | 使用已有 Xcode 开发团队为真机签名 |
| `scripts/test.sh` | 无窗口运行三轮、96 次刚体压力测试、偏心冲量及音效检查 |
| `scripts/check.sh` | 运行 CI 使用的测试、Mac 打包校验及未签名 iOS 构建 |

首次构建会校验并解包指定版本的 LunarG SDK，默认 Mac 路径只使用本地加载器及 KosmicKrisp。不会安装全局 SDK。更换依赖版本时需要同时更新获取脚本中的来源和摘要，并使用新的构建目录。

### iPhone

在这台 Mac 上双击 `Play Simulator.command` 可以直接玩模拟器版。脚本优先使用名为 Shards Demo 的模拟器，也可选择已经启动的 iPhone 模拟器。如果 Xcode 27 的 [Device Hub](https://developer.apple.com/documentation/xcode/managing-your-simulated-and-physical-devices-in-device-hub) 显示多台设备，点击侧栏的 Shards Demo。模拟器外框若仍竖直，可在 Device Hub 中点「Rotate Left」将设备转为横屏。

打开 `Shards.xcodeproj`，选择 Shards 和目标 iPhone，使用已登录的开发团队及自动签名。可在本机 `ios/Local.xcconfig` 写一行 `DEVELOPMENT_TEAM = 你的团队编号`。该文件已被忽略。如果标识已被其他团队使用，请在本机设置独有的 Bundle Identifier 并从 Xcode 运行。

已配对且装有开发系统支持的 iPhone 18 Pro Max 也可双击 `Install iPhone.command`。脚本只对已配对的唯一该型号设备安装项目默认标识的应用。开发签名名额用完时会停止，不清理其他应用。未签名构建不能直接安装。

应用横屏运行，场景延伸到左右边缘，交互区位于中央。真机和模拟器分别链接 MoltenVK 对应架构的静态库。工程已入库，只有修改 `project.yml` 或增删原生源文件时才需运行 `xcodegen generate`。

### 验证与读回

以下命令在项目根目录运行。测试客户端在 Mac 上使用隐藏窗口，按固定手势向自己的 SDL 队列投递鼠标或触摸事件。房主和每个客席分别运行，回放经 TCP 回环传输。每次在 `captures/v4/` 新建目录，保存各端 Vulkan PNG、日志与逐轮核对结果。正式应用不包含回放工具。

```sh
scripts/build.sh test
python3 scripts/replay.py --rematch
python3 scripts/replay.py --second --duo --rematch --leave
```

`--second` 选择双跨桥，`--duo` 使用两人局，`--rematch` 测到重开布桌完成，`--leave` 让赤隼在重开后离席。安装带 H.264 编码器的 FFmpeg 后加 `--film`，以 30 帧每秒录制房主全程和各客席从入馆到首次出手的画面，带 48 kHz 游戏混音和时间轴。建议保留 30 GB 临时空间。编码后逐帧核对帧数，再移除本次的临时序列。

要让最后一位客席在 iOS 模拟器上运行，先启动专用测试设备，把它的标识放入 `SIMULATOR_ID`，执行下列命令。测试会在指定模拟器安装本项目的测试构建。结束后如需正常试玩，重新安装正式模拟器版。

```sh
scripts/ios.sh sim-test
python3 scripts/replay.py --sim --second
```

### 逐席手动联调

用 `scripts/build.sh test` 构建后，可以让两位操作者各自控制一个后台普通客户端。分别选一个本机目录名，如 `red` 和 `blue`。目录名不指定游戏角色。该方式使用真实局域网桌号，只读当前画面，只通过鼠标或键盘操作，命令不会规划出手。每条命令返回一个 1280 × 720 的 PNG 文件路径，坐标从左上角算起。

```sh
scripts/seat.py red start
scripts/seat.py red view
scripts/seat.py red click 442 614
scripts/seat.py red keypad "$ROOM_NUMBER"
scripts/seat.py red view
scripts/seat.py red quit
```

先等欢迎菜单，再点击加入。取酒后在输入页使用 `keypad`，把 `ROOM_NUMBER` 设为房主刚分享的九位桌号，保留开头的零。轮到自己时按截图确定家徽坐标，用 `down X Y`、`move X Y`、`up X Y` 完成一次回拉，或按 `cancel` 取消。另有 `overhead` 切俯视，`fire` 在精调时发射。联调完请各自执行 `quit`。

## 实现

- Zig 负责规则、镜头、模型、动作、界面、输入和同步。C++ 通过窄 C 接口接入 Jolt 5.7.0，固定 120 Hz，使用三维圆柱、盒体和复合碰撞体，按刚体休眠换手。
- [Sokol 的平台支持表](https://github.com/floooh/sokol/blob/6658226af31cb10cc5857b188a10925a30409350/sokol_app.h#L128-L138)没有列出 macOS Vulkan 窗口支持。当前用 SDL 2.32.10 创建同一套窗口、输入与 Vulkan 表面，保留 sokol_audio 和 sokol_time。
- 所有场景都走 Vulkan。固定光源深度图提供动态投影，低分辨率场景按最近邻放大，结合场景深度计算接触阴影，再合成中文、数字和瞄准提示。Core Text 只生成本机字形覆盖率图集。Apple 框架由窗口层和 Vulkan 实现使用，游戏没有直接 Metal、GL 或网页渲染分支。
- 驱动选择遵循 [Khronos 平台说明](https://docs.vulkan.org/guide/latest/platforms.html)。Mac 默认使用 SDK 1.4.363.1 的 KosmicKrisp，iOS 使用 MoltenVK 1.4.2。若 Vulkan 不可用，初始化直接报错。其他平台尚未构建。
- 音效为运行时合成，内置像素徽章、图标和场景均由项目代码绘制。依赖致谢见 [ThirdPartyNotices.txt](ThirdPartyNotices.txt)。

开发和发版见 [CONTRIBUTING.md](CONTRIBUTING.md)。
