# Shards & Silver · 碎剑与银币

在酒馆选一张长桌，弹出你的家徽。把对手顶远，借断剑反弹，或撞散木堆让银币换个落点。三轮后，银币总值最高的骑士获胜。

## 开局

1. 在 Apple Silicon Mac 上双击 `Play.command`。已经构建过也可以直接打开 `build/Shards & Silver.app`。默认在主显示器全屏运行。
2. 点「开始匹配」，直接点任一桌即可和两名电脑骑士开局。座位旁的三颗菱形表示剩余弹数。
3. 你执青绿色苍鹿。轮到自己时，在桌上任意位置按住鼠标或手指，向想去方向的反方向拖动。虚线和箭头表示发力方向，底部显示力度。松开发射，拖回起点取消。建议先试半力，直奔面值 3 的银币。
4. 每轮每人最多三弹，每次从上次停稳的位置继续。银币的 1、2、3 始终显示在桌面上。固定断剑可以反弹，酒杯和木块都可以撞翻。碰杯不扣钱。
5. 家徽掉落则本轮退场。银币跌落无人得分。所有银币跌落，或没人还能出手，都会在刚体停稳后提前结算。逐枚比较银币和在场家徽中心在桌面上的距离，最近者得对应面值，严格等距无人得。三轮轮换先手，允许并列。结算后可以继续、重玩或回酒馆。

右上角可查看玩法和切换声音。Mac 用 F 或 F11 切换全屏，Esc 取消瞄准、退回酒馆或退出，Q 退出，H 打开说明，M 静音。空格或回车可跳过入座演出。F12 保存当前 Vulkan 读回到 `~/Library/Application Support/Ember/Shards/snapshot.ppm`。

## 和好友同桌

两台设备连接同一可信局域网，IP 地址前 3 段相同。房主在选桌页点「局域网开桌」，好友点「加入好友」并输入九位桌号。需要时允许本地网络访问。连上后由房主选桌。房主执苍鹿，好友执赤隼，暮鸦由电脑控制。房主负责计分、继续和重玩。

这条连接使用私网 IPv4、TCP 43672，桌号只在等待时有效。没有公网匹配、服务器或账号。局域网传输未加密，不适用于公共网络。访客 Wi-Fi 隔离、防火墙或系统拒绝本地网络权限可能导致连接失败。退出牌局即断开。

## 构建

开发机需要 Apple Silicon、完整 Xcode、CMake、Ninja 和 Python 3。首次构建需要联网。脚本优先使用本机 Zig 0.17.1，版本不同会下载校验过的对应发行包到 `.deps`。依赖、编译缓存和签名配置不随源码提交。

| 入口 | 作用 |
| --- | --- |
| `scripts/build.sh` | 构建 Apple Silicon macOS 26+ 版，使用项目内的 Vulkan Loader 与 KosmicKrisp |
| `DRIVER=molten scripts/build.sh` | 明确选择 macOS 14+ 的 MoltenVK 路径，重新执行默认构建可切回 |
| `scripts/ios.sh sim` | 构建 arm64 iOS 模拟器应用 |
| `scripts/ios.sh unsigned` | 构建未签名 iPhone 应用，仅供检查 |
| `scripts/ios.sh phone` | 使用已有 Xcode 开发团队为真机签名 |
| `scripts/test.sh` | 无窗口运行完整三轮和 90 次刚体测试 |
| `scripts/check.sh` | 运行 CI 使用的测试、Mac 打包校验及未签名 iOS 构建 |

首次构建会校验并解包指定版本的 LunarG SDK，默认 Mac 路径只使用本地加载器及 KosmicKrisp。不会安装全局 SDK。更换依赖版本时需要同时更新获取脚本中的来源和摘要，并使用新的构建目录。

### iPhone

在这台 Mac 上双击 `Play Simulator.command` 可以直接玩模拟器版。脚本优先使用名为 Shards Demo 的模拟器，也可选择已经启动的 iPhone 模拟器。如果 Xcode 27 的 [Device Hub](https://developer.apple.com/documentation/xcode/managing-your-simulated-and-physical-devices-in-device-hub) 显示多台设备，点击侧栏的 Shards Demo。

打开 `Shards.xcodeproj`，选择 Shards 和目标 iPhone，使用已登录的开发团队及自动签名。可在本机 `ios/Local.xcconfig` 写一行 `DEVELOPMENT_TEAM = 你的团队编号`。该文件已被忽略。如果标识已被其他团队使用，请在本机设置独有的 Bundle Identifier 并从 Xcode 运行。

已配对且装有开发系统支持的 iPhone 18 Pro Max 也可双击 `Install iPhone.command`。脚本只对已配对的唯一该型号设备安装项目默认标识的应用。开发签名名额用完时会停止，不清理其他应用。未签名构建不能直接安装。

应用横屏运行，场景延伸到左右边缘，交互区位于中央。真机和模拟器分别链接 MoltenVK 对应架构的静态库。工程已入库，只有修改 `project.yml` 或增删原生源文件时才需运行 `xcodegen generate`。

### 验证与读回

Mac 构建完成后，在项目根目录运行以下命令。回放默认静音，使用 SDL 输入事件经过游戏实际状态机和 Jolt。测试退出时会在 `captures` 留下十个阶段的 PPM 图像。用 macOS 预览或 `sips` 打开。

```sh
build/macosx/Shards --window --tour
build/macosx/Shards --switch-test
scripts/lan-test.sh
```

模拟器需要先启动一台安装了 iOS 17 或更高运行时的设备。把其标识放入当前 shell 的 `SIMULATOR_ID` 变量后执行以下命令。

```sh
scripts/ios.sh sim
scripts/tour-sim.sh
scripts/lan-test.sh sim
```

模拟器回放使用合成的触摸事件。联机测试用回环地址启动独立的主客端，检查双方终分与双方完成状态。真实设备的触屏、无线网络与系统权限需要另行验证。

## 实现

- Zig 负责规则、电脑策略、镜头、模型、动作、界面、输入和同步。C++ 通过窄 C 接口接入 Jolt 5.7.0，固定 120 Hz，使用真实的三维圆柱和盒体，按刚体休眠换手。
- [Sokol 的平台支持表](https://github.com/floooh/sokol/blob/6658226af31cb10cc5857b188a10925a30409350/sokol_app.h#L128-L138)没有列出 macOS Vulkan 窗口支持。当前用 SDL 2.32.10 创建同一套窗口、输入与 Vulkan 表面，保留 sokol_audio 和 sokol_time。
- 所有场景都走 Vulkan。半分辨率场景和深度缓冲经最近邻放大，第二个通道合成中文、数字和瞄准线。Core Text 只生成本机字形覆盖率图集。Apple 框架由窗口层和 Vulkan 实现使用，游戏没有直接 Metal、GL 或网页渲染分支。
- 驱动选择遵循 [Khronos 平台说明](https://docs.vulkan.org/guide/latest/platforms.html)。Mac 默认使用 SDK 1.4.363.1 的 KosmicKrisp，iOS 使用 MoltenVK 1.4.2。若 Vulkan 不可用，初始化直接报错。其他平台尚未构建。
- 音效为运行时合成，内置像素徽章、图标和场景均由项目代码绘制。依赖致谢见 [ThirdPartyNotices.txt](ThirdPartyNotices.txt)。

开发和发版见 [CONTRIBUTING.md](CONTRIBUTING.md)。
