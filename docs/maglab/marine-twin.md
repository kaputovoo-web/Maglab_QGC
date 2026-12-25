# Maglab 海域航磁数字孪生与联调记录

## 飞行仪表

「图层 → 场景」中的「速度与高度」统一控制左侧速度带和右侧高度带，默认开启，自动保存选择。中央姿态仪可单独开关。关闭两侧仪表后，顶部航向、底部遥测条和飞行告警仍然保留。图层面板展开时会临时避让右侧高度带，关闭面板后可看到两侧效果。

## 记录、对比和检测

- 在 3D View 开始绘图并记录，停止后保留本轮磁图。下一次有图可用时选择「保留上次」或「新建空图」。取消不启动记录。原始文件均保留。
- 「保留上次」最多保留一张半透明参考图，在「图层」切换显隐。参考图沿用当时着色，当前色棒仅对应新一轮。参考图不参与新一轮插值或检测。切换设备、切换系统或销毁场景后需从归档回看。
- 停止记录后点「YOLO 检测」，本地模型读取本轮标量或矢量文件。候选点仍需人工核对。迟到的检测结果不会写入下一轮。需要启用 LibTorch 并安装本地模型。为限制稠密插值的内存占用，3D 检测超过 1600 个点时先在 40 × 40 网格内压缩。原始记录和照片叠加的检测入口保留。
- 磁测曲线约每 30 ms 检查更新，地图约每 200 ms 更新。最近 2048 点内的连续测线以单调三次插值绘制，保留采样点，丢包及断流处不连线。只处理显示，不改变接收频率或存盘数值。

## 早期联调记录

2026-12-21，分支 `maglab/qgc-5.1.5`，macOS arm64、Qt 6.11.1、C++20、Three.js r142。本次使用已有构建目录。下文命令从 `/Users/kaput0/LIB/Code/QGC` 执行。

## 先看效果

- 需要查看模拟测线、船、异常点和连续幕帘时，断开实机、仿真和探杆输入，打开飞行页 3D View，选 **海域演示**。点 **总览** 观察多条测线，点 **俯视** 看热图。图层 → 场景 → 演示对象中可选观察船只或查看异常点。演示测线循环时会重置模拟缓存。
- 需要验证接收链路时，用 **海洋测绘** 配合下方 SITL 和标量或矢量仿真。仿真默认静止、未解锁。数值会变化，重复的定位点只覆盖局部像元。空间幕帘需要移动的有效测点。没有任何自动起飞、解锁或任务上传。
- Three.js 离线后端在任何位置均显示海域。它不再加载地形、瓦片或离线影像。参考海面和 −120 m 示意海底不代表实测海深、潮位或海图基准。不要将它们用于导航、避障或航高判断。

## 磁异常判读

点击磁异常点或 YOLO 候选点，左侧按水面船舶、水下目标、参考模型分组，可用中文名或 Blender 文件名搜索。右侧拖动模型旋转，滚轮或加减键缩放，双击复位。预览与主场景独立，只有点「应用判断」才写入人工标注。

| 选择 | 深度基准 | 深度留空时 |
|---|---|---|
| 近海工作船、渔船、集装箱货轮、驱逐舰 | 海面至船底 | 使用模型的示意水线 |
| 沉船 | 海面至残骸最低点 | 仅标点 |
| 潜艇 | 海面至艇心 | 仅标点 |
| 参考模型 | 海面至模型原点 | 仅标点 |

右上角方向球以红色 X 表示北、绿色 Y 表示东、蓝色 Z 表示下。实心为正轴，空心为反向。拖动进入自由观察，点轴端从该侧观察，保留观察点和距离。方向球获得焦点时，方向键可微调，Home 恢复北向上俯视。「跟飞」恢复载具跟随。

模型源文件和生成脚本位于 `tools/maglab/Blender/Submarine`。在 Blender 5.1 后台运行 `build_submarine.py`，将生成的 `SubmarineData.js` 放入 `src/Viewer3D/Offline` 后重新构建即可替换本地资源。

1. 左上角选 **探测** 或 **分析**，进入 **总览** 或 **俯视**。**写实** 会隐藏测量叠加和网格。演示中可用 **图层 → 场景 → 演示对象 → 查看异常点** 对准单独的模拟点。
2. 进入 **图层 → 航磁** 选通道和基线，在「磁图参数」调节异常阈值。每段连续同号且有定位的超阈值数据取绝对偏差最大的测点，按偏差保留最多 16 个候选，屏幕上过近的点只显示一个。跳号、无定位、过零或回到阈值内时重新分段。偏差以当前通道色标中心为准，默认阈值为 10。噪声、航向干扰和漂移都可能触发提示。
3. 点击金色点核对位置、来源、通道和读数。演示预置点没有观测数据，界面单独说明来源。初始类别为未知，海面投影不代表目标位于零深度。
4. 手动选择目标类别，按上表填写深度，可附上磁矩模长（A·m²）与方位（从正北顺时针）。点 **应用判断** 近看模型。未知时保留点，可单独记录磁矩。模型及方位仅供示意，未做磁矩反演、深度反演或自动分类。
5. 再点标记可改判、近看或撤销。最多保留 32 条人工标注，仅在当前场景有效。清空、切换数据源或样本离开缓存时，相应标注释放。标注不会写入原始数据、任务或飞控。

### 更新船模资源

四个船型取自 Blender 同目录的 GLB 导出，保留三角面、顶点颜色、法线与米制比例。打包器将 GLB 的右、上、后转换为场景的右、前、上。仅更换源模型时才需要重新生成，部署端无需 Blender。源目录包含 `Fishing_Trawler`、`Container_Ship`、`Shipwreck`、`Destroyer` 四个子目录，每个目录内有同名 GLB 文件。

```sh
python3 tools/maglab/Blender/pack_vessels.py ~/Documents/Blender/Ship
node src/Viewer3D/Offline/tests/targets.cjs
node src/Viewer3D/Offline/tests/vehicle.cjs
```

## Q3000 复合翼与多旋翼切换

实时 3D View 使用当前活动载具。VTOL 类显示 Q3000，多旋翼显示 UAV_Upright。ArduPlane 若上报固定翼，界面读取已有的 `Q_ENABLE` Fact，参数未到时还可根据有效的 `EXTENDED_SYS_STATE.vtol_state` 识别。其他未匹配机型沿用原有模型。切换载具后需等待有效定位和姿态。不要为显示模型修改真机参数。

Q3000 使用本机导出的 3 m 翼展网格，右、前、上分别为局部 X、Y、Z 正方向。飞行阶段决定四组升力桨和尾推桨的示意动画，未接入实测 RPM。近水面时只调整网格离水间隙，位置、相对高度和相机视锥仍使用原始遥测。未标定复合翼的磁探头安装位置，三维磁图使用采样坐标，不套用多旋翼探杆偏移。

### 复合翼仿真

请先断开实机。两个终端都从 QGC 根目录运行。第一条命令启动 ArduPlane 的通用 QuadPlane 动力学、矢量模拟数据和本机控制台端口。第二条命令在另一终端打开 MAVProxy。启动过程不会主动解锁或起飞。

```zsh
../ardupilot/.venv/bin/python -uB tools/maglab/marine_sitl.py --airframe quadplane --mavproxy --protocol vector --rate 20
```

```zsh
../ardupilot/.venv/bin/python -uB tools/maglab/marine_sitl.py --airframe quadplane --console
```

- 默认起点为北纬 35.765556°、东经 119.951111°，海拔 1 m，航向 0°。UDP 14550 连接 QGC，14552 给航磁脚本，14553 供可选的本地控制台使用。多旋翼 ID 41，复合翼 ID 42。机型切换前退出当前仿真。
- 复合翼临时配置使用 `Q_MAV_TYPE 22`。控制台在临时用户目录中加载 ArduPlane 模式映射。输入 `mode` 查看模式，输入 `exit` 退出控制台。第一终端用 Ctrl+C 结束仿真。
- 仅在本地仿真中，先确认 ID 42、GPS 和预检，选 QLOITER 垂直起飞和悬停。切入 FBWA 前留出前飞空间，切换后关注空速和高度。返悬停前预留减速距离，切回 QLOITER，稳定后用 QLAND 原地降落。自动任务可使用 VTOL_TAKEOFF、普通航点、VTOL_LAND。参考 [ArduPilot 过渡说明](https://ardupilot.org/plane/docs/quadplane-transitions.html) 和 [QuadPlane 自动任务](https://ardupilot.org/plane/docs/quadplane-auto-mode.html)。
- 选标量时把 `vector` 改为 `scalar`，同时调整应用航磁设置。只启动飞控可将 `--protocol vector --rate 20` 换成 `--sitl-only`。另起航磁脚本时要在 `--stream-only` 后指定相同的 `--airframe`。

## 编译、启动和端口

```zsh
cd /Users/kaput0/LIB/Code/QGC
export PATH="$PWD/.cache/Qt/6.11.1/macos/bin:$PATH"
export CCACHE_DIR="$PWD/build/macos-qt6111/magtwin-upgrade/ccache"
export CCACHE_MAXSIZE=400M
cmake --build build/macos-qt6111 --config Release --parallel 5
open "$PWD/build/macos-qt6111/Release/Maglab.app"
```

最后一行用于 Mac 桌面正常启动。实际执行的离屏启动检查如下，环境变量只用于这条命令。日常启动不要设置软件渲染变量。

```zsh
QT_QPA_PLATFORM=offscreen QT_QUICK_BACKEND=software \
  QTWEBENGINE_CHROMIUM_FLAGS="--single-process --disable-gpu-compositing" \
  QML_IMPORT_PATH="$PWD/build/macos-qt6111/qml" \
  build/macos-qt6111/Release/Maglab.app/Contents/MacOS/Maglab --simple-boot-test
```

使用已编译的相邻 ArduPilot 工程及其带 pymavlink 的 Python。先检查 14550、14551、13551、14552 的占用，避免重复运行。脚本使用临时目录放置 SITL 参数及日志，不读写真机参数。

```zsh
cd /Users/kaput0/LIB/Code/QGC
lsof -nP -iUDP:14550 -iUDP:14551 -iUDP:13551 -iUDP:14552
# 选择一种模式。切换前用 Ctrl+C 停止当前仿真。
../ardupilot/.venv/bin/python -uB tools/maglab/marine_sitl.py --protocol scalar --rate 20
# 或
../ardupilot/.venv/bin/python -uB tools/maglab/marine_sitl.py --protocol vector --rate 20
```

如需保留同一个 SITL 会话，改用两个终端。第二个终端用 Ctrl+C 停止推送后，可将 scalar 换成 vector 再次启动。

```zsh
../ardupilot/.venv/bin/python -uB tools/maglab/marine_sitl.py --sitl-only
../ardupilot/.venv/bin/python -uB tools/maglab/marine_sitl.py --stream-only --protocol scalar --rate 20
```

按 Ctrl+C 结束前台命令，或在工程根目录执行下列命令。这会通知该仓库先前启动的 marine_sitl 脚本退出，脚本仅终止自己创建的 SITL 子进程。

```zsh
../ardupilot/.venv/bin/python -B tools/maglab/marine_sitl.py --stop
```

实际 Copter 启动参数如下。`streams.parm` 由脚本在临时目录生成，包含 MAV1/MAV2 的 POSITION、EXTRA1、EXT_STAT、EXTRA2 速率。下方用于核对参数，运行上面的脚本即可。

```zsh
/Users/kaput0/LIB/Code/ardupilot/build/sitl/bin/arducopter --model quad \
  --home 35.765556,119.951111,1,0 --defaults "${SITL_TMP}/streams.parm" \
  --serial0=udpclient:127.0.0.1:14550 --serial1=udpclient:127.0.0.1:14552 \
  --serial2=none --sysid 41
```

| 发送端 | 接收端 | 内容 |
|---|---|---|
| Copter SERIAL0 | Maglab UDP 14550 | MAVLink 41，位置 5 Hz，姿态流配置 10 Hz |
| Copter SERIAL1 | 航磁脚本 127.0.0.1 UDP 14552 | GPS、位置及姿态，位置和姿态流配置 5 Hz |
| 标量脚本 | Maglab 航磁接收器 127.0.0.1 UDP 14551 | 标量 UU 24 字段，默认 5 Hz，支持 1 至 20 Hz |
| 矢量脚本 | Maglab 航磁接收器 127.0.0.1 UDP 13551 | 矢量 UU 25 字段，默认 5 Hz，支持 1 至 20 Hz |

默认起点可通过 `--home 纬度,经度,海拔米,航向度` 覆盖。起点海拔 1 m 和航向 0° 是仿真值。

## 离线航磁补偿

通过 `--record 路径.csv` 同时保存 MagLab 原始记录，时间列为 UTC HHMMSS.ms。可附加 `--samples 1200` 在收到 1200 个有效样本后自动退出。每次使用新文件名。也可以选用 MagLab 录制的原始 CSV。下面的独立工具直接编译两个桌面补偿控制器，不改变 QGC 或 Android 构建。

```zsh
cd /Users/kaput0/LIB/Code/QGC
cmake -S tools/maglab/compensation -B build/maglab-cli -G Ninja -DCMAKE_BUILD_TYPE=Release -DCMAKE_PREFIX_PATH="$PWD/.cache/Qt/6.11.1/macos"
cmake --build build/maglab-cli --parallel 3
build/maglab-cli/maglab-compensate scalar scalar_train.csv scalar_target.csv --rate 20 --pump 1
build/maglab-cli/maglab-compensate vector vector_train.csv vector_target.csv --rate 20 --epochs 50
```

将示例文件名替换为同模式下的训练记录和目标记录，采样率按实际记录设置。标量 AMC 可选光泵 1 或 2，矢量 ITL-ACNN 使用第一组磁通门 XYZ 计算总场。结果保存在目标文件旁，后缀为 `_AMC.csv` 或 `_ITLACNN.csv`，已有同名文件时停止。静止仿真只适合验证收包和绘图等流程。评价补偿性能需要有姿态变化的校准数据和独立验证数据。

## Maglab 设置步骤

1. 断开真机电台、实机 UDP 和实际探杆，使用独立仿真会话。脚本只向回环地址发包。普通 QGC UDP 自动连接可能监听所有网卡，故应核对活动载具和数据来源。
2. QGC 通信里打开 UDP 自动连接，或单建监听 14550 的 UDP 链路。已有可用监听时不要重复建链。确认 41 号载具、约 35.765556° N、119.951111° E、未解锁。SITL 标记依赖 SIMSTATE 或 SIM_STATE 报文，收到前可能短暂显示 LIVE。
3. 在 Application → 航磁设置选择标量（14551）或矢量（13551），通信方式选 UDP，本地 IP 填 `127.0.0.1`，关闭 F8 心跳，点击“保存并连接”。这些端口仅用于航磁数据，飞控通信使用 14550。
4. 在航磁设置查看接收频率、S1、S2、差值和最近数据。等待 GPS 至少 3D 定位。仿真脚本检查三个报文的系统号与 2 秒时效，失效停止推送。发包速率高于定位更新率时会复用最新位置。
5. 设置 → 3D View → 启用 3D 查看器，后端选 **Three.js Offline 3D**。返回飞行页点击 **3D View**。在海洋测绘中确认 SITL、S1/S2、Hz 和空间读数。实测输入接入会退出独立 DEMO 与文件回放。无载具但有接收器数据时显示 PROBE。图层的清空按钮仅清可视化，接收仍会继续。
6. 图层 → 航磁，选 D 或单探头、去基线、磁图、幕帘、等值线。仿真 S1 约 50,000 nT、S2 约 49,500 nT，直接差值约 500 nT。默认 ΔD = S1 − S2 − D₀，D₀ 取首个接收的有效数值，也可以选当前值。默认固定半量程 35 nT。这里的差值没有除以杆长，不表示梯度，也没有执行航磁补偿。
7. 回放前退出仿真并断开活动载具，待接收超时。在图层 → 回放选择 HHMMSS.ms 或累计秒，导入 Maglab 原始记录 CSV/TXT。支持暂停、0.5/1/2/5/10 倍速、拖动、重播和退出。回退会清除后续图层并按时间重建。记录需含中文表头，标量 25 列、矢量 23 列，最多 40 MB 和 15 万条有效记录。模拟器经 UDP 发送的是 24 字段协议，不能直接当成记录文件。
8. 停止后确认接收频率归零。使用真实系统前恢复实际硬件的端口、心跳、记录选项，并确认模拟数据已停止。此次测试没有替用户持久化修改日常 QGC 配置。

## 工程结构与改动清单

原工程 FlyView 加载 Viewer3DModel，后端 3 走 OfflineView 和 Qt WebEngine。原截图中地形背景、视频等待画面、重复的底栏以及独立曲线占据了中央观察区域。新 HUD 只在后端 3 显示。原生工具栏、引导动作、告警、相机控制和其他后端仍走原有逻辑。

| 本轮修改的已有文件（相对仓库根目录） | 用途 |
|---|---|
| src/FlyView/FlyView.qml | 选择 HUD、视频和层级 |
| src/FlyView/FlyViewWidgetLayer.qml | 离线 3D 隐藏重复仪表、独立曲线及重复比例尺 |
| src/Viewer3D/Viewer3DQml/Models3D/Viewer3DModel.qml | 互斥加载 Three.js 和 NativeViewer3D，保留顶栏安全距离与视频状态 |
| src/Viewer3D/Viewer3DQml/Models3D/OfflineView.qml | 遥测、航线、接收数据、批处理和状态返回 |
| src/Viewer3D/Offline/index.html | 纯海域场景、相机、任务、坐标投影与释放 |
| src/Viewer3D/CMakeLists.txt | 本地 QML、C++ 和 WebEngine 资源注册 |
| src/Maglab/Survey/SimpleTest/SimpleTest.h | 增加只读 sampleFix、sensorTime 并初始化字段，没有修改协议解析和记录逻辑 |

下列文件按进入本轮时的状态区分。已有的未跟踪文件在 Git 中仍显示为新增，工作区还有其他先前变动，本次没有提交或清理它们。

- 接续修改的文件有 `src/Viewer3D/OfflineVehicleTelemetry.cc`、`src/Viewer3D/OfflineVehicleTelemetry.h`，以及 `src/Viewer3D/Offline/` 下的 `MagTwinModels.js`、`MagTwinMarine.js`、`MagTwinSurvey.js`、`tests/vehicle.cjs`。
- 新增 `src/Viewer3D/Viewer3DQml/Models3D/MagTwinHUD.qml` 和 `MagTwinTheme.qml`，负责姿态、航向、速度、高度、数据条和主题。
- 新增 `src/Viewer3D/Offline/` 下的 `OceanRenderer.js`、`MagTwinScene.js`、`MagTwinMap.js`、`MagTwinCharts.js`、`MagTwinReplay.js`、`MagTwinReview.js` 和 `MagTwin.css`。
- 新增 `tools/maglab/marine_sitl.py` 与本文档 `docs/maglab/marine-twin.md`。
- 原样使用本地 `MagTwinUAVData.js`、`MagTwinSceneData.js`、`three.min.js`。从 Offline 资源包移除 DEM 和两张离线影像，保留其他后端自己的资源。保留常规 Viewer3DHUD.qml 的既有工作区版本。打包时须把这些未跟踪依赖一起纳入版本管理。

## 场景、计算与数据可靠性

- 一个 Three.js 渲染器和动画循环。海天层、真实航线与载具组、独立演示或回放组、测量图层及屏幕投影共用一台相机。QML 绘制中央 HUD，两侧读数对称。局部图显示东、北网格、航迹、测量点、Home 和任务，可加载 WGS84 GeoJSON 边界。仅视频可用时提供视频切换。常规飞控指令仍由 QGC 原有功能处理。
- 天空球程序化云层、太阳与雾，海面使用相机附近密集的非均匀网格，96/192/320 分段。顶点叠加世界坐标波浪，片元按法线、菲涅耳、天空颜色及高光近似反射。写实、探测、分析三档，支持海雾、浪幅及透明度。未实现真实海岸、水深或船体镜面反射。大范围底面关闭深度写入，防止遮挡热图。演示船或人工选择 450 mm 参考体时按需加载本地模型脚本。
- 地理输入为 WGS84 经度、纬度。通过 WGS84 ECEF 在首个有效原点处投影东、北分量，Z 直接使用载具相对高度，海拔和离地高度单独保留遥测。相对航点用任务原值，绝对航点用 AMSL 减 Home 海拔，Home 高度缺失时采用首个有效的海拔与相对高度差。绝对高度基准无法确定时只在海面标记水平位置。独立探头和 CSV 回放没有起飞点时，首个有效定位高度为显示零点。海面 0 m、投影面 −6 m 只作参照。相对高度使用 Vehicle Fact，AGL 无可靠值时显示缺测。视锥是参考几何，未做海底求交。
- 原始 UAV_Upright 导出含机身和四组独立轮毂，共 154,674 个三角形。模型原始机头沿 −Y 轴，显示时将机身和轮毂整体绕局部 Z 轴旋转 180°，对齐机体前向 +Y。实时、演示及回放共用此修正，载具姿态、测量坐标和相机视锥保持原坐标系。模型右、前、上对应局部 ENU，姿态用 ZXY 欧拉角构造四元数，偏航取负，SLERP 处理跨 360°。轮毂中心在约 (±0.385848, ±0.385848, 0.08457) m。解锁与飞行只决定示意转速，断链隐藏模型。测量杆两端取网格估计 (±0.57, 0, −0.283) m，缺少实测 GNSS 杆臂和安装角。相机平滑过渡约 480 ms，跟飞时通过投影偏移把机体放在屏幕高度 64% 处。
- C++ 旁听活动载具的定位和姿态报文，超时阈值 2.5 秒。QML 每 50 ms 合并读取 Vehicle Facts，SimpleTest.dataUpdated 同步快照，每 100 ms 最多转交 128 帧，缓冲上限 512。JS 给主机接收时间保留短时姿态序列，间隔大于 500 ms 拒绝插值，等待匹配约 150 ms。空间定位来自探杆同帧，缺少有效定位不拿飞机位置代填。保留传感器时间，记录重复、倒退与序号缺口。上屏序号为接收器计数，不能代表全部链路丢包率。未完成 PPS/GNSS 同步，未做实测时延标定。
- 标量直接读 S1/S2，矢量读各自三轴模长。幕帘在探头轨迹上增加可调偏移和有符号幅值，跨零点分割三角形，超过 2 秒、跳号、无有效定位或单段大于 50 m 不连线。支持 10/30/60 秒、连续段、缓存全段。轨迹与历史有界。点选样本可查看读数。阈值提示和人工标注的操作见上文。
- 磁图采用局部紧支撑 IDW，默认 6 m 邻域、1 m 像元，最多 16 块 128×128 纹理。静止点仅显示本格，不同测量格相互覆盖后才扩展插值。以约 5 Hz 更新脏瓦片，用 Marching Squares 从有效相邻格提取等值线。高度偏离当前参考带超过 5 m 切换瓦片。海底显示为航空测值直投影，未做向下延拓。瓦片淘汰、缺测和高度分带会影响显示范围，不适合导出为定量成果。
- QML 通过 runJavaScript 下发批次和模式。JS 以受限前缀的消息返回 HUD、比例尺、跟随、AGL 和视频请求。图层偏好使用浏览器本地存储，私有配置下可能只保留当次会话。CMake 沿用 QGC_ENABLE_CESIUM_3D 条件和 qrc:/amap/offline/ 路径，无新增外部 CDN 或 Android WebEngine 依赖。

## 纯海域改版文件范围

本轮代码调整限于 src/Viewer3D。下列路径均相对于该目录。前文工程结构表包含前期改动。

| 文件 | 用途 |
|---|---|
| CMakeLists.txt | 资源打包，保留原有平台条件 |
| OfflineVehicleTelemetry.h、OfflineVehicleTelemetry.cc | 飞行时间仅传递字符串，避免垃圾回收误删内嵌对象 |
| Viewer3DQml/Models3D/Viewer3DModel.qml、NativeViewer3D.qml | 分离离线海域和原生后端，后者按需实例化 |
| Viewer3DQml/Models3D/OfflineView.qml | 移除共享缩放与地形参数，页面隐藏时暂停 |
| Viewer3DQml/Models3D/MagTwinHUD.qml、MagTwinTheme.qml | 仪表间距、字体、颜色和判读面板避让 |
| Offline/index.html、OceanRenderer.js、MagTwin.css | 纯海域、局部坐标、高度与相机、判读表单和样式 |
| Offline/MagTwinMarine.js、MagTwinSurvey.js | 演示点及测量位置与相对高度 |
| Offline/MagTwinMap.js、MagTwinReview.js、MagTwinScene.js | 分段峰值、拾取、人工记录、模型和图层 |
| Offline/tests/vehicle.cjs | 交互、坐标、回放与资源回收测试 |

## 纯海域改版验证

- 复现并修复了 HUD 对 Vehicle 内嵌 flightTime Fact 的错误回收。OfflineVehicleTelemetry 仅向 QML 暴露格式化时间，原有 Vehicle 和 Fact 实现保持不变。
- 载具 41 的本地 SITL 下，用离屏 QGC 独立测试入口比较只开二维和 20 次切换。两次二维自动居中后均为 35.801540298、120.40111033，缩放 17。测试覆盖保留及销毁场景，切换时触发 QML 垃圾回收。另外完成了 20 次从 3D 飞行页到任务规划页的往返。
- 测试覆盖 4 处 WGS84 原点、跨日界线、180 m 海拔和 30 m 相对高度、探头峰值判读、无深度保护、改判撤销、写实模式隐藏叠加和暂停恢复。MAVLink 回放 12,595 帧和 9,000 帧虚拟采样均通过。
- 本地 WebGL 软件渲染验证金色点、判读表单和手动应用参考体。Qt 离屏测试单独检查 HUD 和接收链路，不能代替物理屏幕上的整窗验证。

- 本轮离线 HUD、主题、加载入口与 OfflineView 的 qmllint 无诊断。单独检查拆出的原生 NativeViewer3D.qml 时，原先的 CityMapGeometry、Viewer3DTerrainGeometry 等类型解析警告仍存在。当前构建关闭 CTest 单元测试，未实测 Android。
- 本次预览为构建目录 magtwin-upgrade 下的 hud-overview.png、hud-follow.png、hud-review.png 和 hud-model.png。Qt 仪表和 WebGL 画面分层合成。示意模型采用手动输入的 4.35 m 深度与 12.5 A·m² 磁矩。

## 早期版本验收记录及环境限制

| 项目 | 结果 |
|---|---|
| macOS 增量 Release、正式程序 --simple-boot-test | 均退出 0。系统离屏平台有地图缓存、图形后端等警告 |
| QGC 隔离测试 | 用当前构建对象和独立测试入口运行。仅回环接收 MAVLink，转入隔离链路。活动载具 41、SITL、定位 35.8/120.4、海拔约 1.1 m、姿态新鲜、未解锁。最后一轮约 4.1 s 收到 21 帧，链路切换清缓存后 QML 队列有 15 帧，fix 6 |
| QRC 页面 | 两种窗口下成功加载打包的 JS 与模型。Qt 离屏环境无法创建 WebGL 上下文，资源测试替换了绘制调用 |
| 布局 | QML 仪表中心 X/Y 偏差均为 0 像素。测试尺寸 1280×720、1366×768、1440×900、1920×1080、2048×1330、2560×1440、2560×1600、3840×2160 |
| 姿态与历史 | Node 测试使用真实几何和 Three.js 数学。方位、正负俯仰横滚、跨零航向、轮毂、掉线、重连、资源回收、六种相机、20 次演示进出、标量回放跨午夜、后退清理都通过。MAVLink 1 测试日志 12,595 帧，包含 3,565 帧解锁记录 |
| 长序列 | 虚拟 1,800 秒、5 Hz、9,000 帧，最多 16 块图，含切换通道重算和等值线的最后一轮墙钟约 16.9 秒。没有运行 30 分钟桌面 GPU 稳定性测试 |
| WebGL 软件渲染 | 1280×720，SwiftShader、中画质、演示总览、同步读回，预热 3 帧后采 24 帧。平均 7.50 FPS，最低 6.57 FPS，P95 151.1 ms。末帧 27 次绘制、455,184 三角形、28 个几何体、4 张纹理。该环境未达到 30/60 FPS 目标，不能外推 Apple GPU 性能 |
| 静态检查 | git diff --check 通过。MagTwinHUD、MagTwinTheme、OfflineView 三个文件 qmllint 无诊断。包含旧 FlyView 和 Viewer3DModel 的检查仍有类型解析等警告。just 和 pre-commit 不可用，现有构建 QGC_BUILD_TESTING=OFF，CTest Unit 未发现用例 |

回归命令如下。

```zsh
node src/Viewer3D/Offline/tests/vehicle.cjs \
  .cache/CPM/mavlink/*/pymavlink/generator/swift/Tests/MAVLinkTests/Testdata/flight.tlog
ctest --test-dir build/macos-qt6111 -C Release --output-on-failure -L Unit
git diff --check
```

截图与日志在 `build/macos-qt6111/magtwin-upgrade/`。磁图总览取演示时间约 68 s，跟飞取开始段。follow.png、overview.png、top.png、target.png 和 under.png 是本地 WebGL 页面测试截图。hud- 前缀的 PNG 将同帧状态传给实际 Qt Quick HUD 并合成两层。没有用图像生成服务，也不包含完整 QGC 顶栏和侧边控件。尚未取得 macOS 桌面整窗联调截图。清理 build 会删除这些测试产物。

下一步优先在实际 Mac 窗口验证 Retina、缩放、视频、控制区点击和告警层级，运行 30 分钟监测 RHI、内存及显存，并做 20 次完整 FlyView 销毁与重建。再按性能数据增加船体和远距机体 LOD、异步瓦片计算。测量侧需要真实海图和高程基准、探头杆臂标定、设备时钟校准、外场文件验证、定量异常聚类以及带来源核验的真实海上对象输入。Android 原构建分支保留，本轮没有 Android 编译及真机结果。
