# MagLab Windows x64 构建

使用 Windows 10/11 x64、Visual Studio 2022 的 x64 Developer PowerShell 和 Release 配置。以下命令以 `E:\Code\Maglab_QGC` 为例。建议选择较短的英文路径。

## 1. 准备环境

- Git、Python 3.12 x64（带 py 启动器）、CMake 3.25+、Ninja。
- Visual Studio 2022 或 Build Tools，勾选「使用 C++ 的桌面开发」、MSVC v143 x64、Windows SDK、C++ CMake 工具。
- Qt 6.11.1 的 **MSVC 2022 64-bit**，包含 Qt WebEngine、WebChannel、Quick 3D、Positioning、Location、Multimedia。完整模块列表如下。

```text
qtgraphs qtlocation qtpositioning qtspeech qtmultimedia qtserialport qtimageformats
qtshadertools qtconnectivity qtquick3d qtsensors qtscxml qtwebsockets qthttpserver
qtwebchannel qtwebengine
```

在 VS 终端里用 `$env:VSCMD_ARG_TGT_ARCH` 核对输出为 `x64`。若使用 x64 Native Tools Command Prompt，可以从里面运行 `powershell`，继承 MSVC 环境。

## 2. 拉取代码

首次克隆。

```powershell
git clone --branch maglab/qgc-5.1.5 --single-branch https://github.com/kaputovoo-web/Maglab_QGC.git E:\Code\Maglab_QGC
Set-Location E:\Code\Maglab_QGC
```

已有独立的 Maglab_QGC 工作副本时，先检查本地修改和远端地址。若 `origin` 指向上游 mavlink/qgroundcontrol，将下面的 `origin` 换为实际指向 kaputovoo-web/Maglab_QGC 的远端名。不要覆盖未提交的编辑。

```powershell
Set-Location E:\Code\Maglab_QGC
git status --short
git remote -v
git switch maglab/qgc-5.1.5
git pull --ff-only origin maglab/qgc-5.1.5
git log -1 --oneline
```

## 3. 首次安装视频依赖

在仓库根目录执行。脚本安装项目指定的 Windows MSVC 版 GStreamer。需要 NSIS 安装包时加 `--nsis`，完成后重新打开 x64 开发终端，以便读取更新的环境变量。

```powershell
py -3.12 tools\setup\install_dependencies --platform windows --nsis
```

## 4. 构建与启动

已有环境时从这一步开始。将 Qt 根目录改为本机安装位置，路径末尾为 `msvc2022_64`。初次设置会联网下载 SDK、导出工具、语音源码及模型。

```powershell
Set-Location E:\Code\Maglab_QGC
$Qt = 'C:\Qt\6.11.1\msvc2022_64'
py -3.12 tools\maglab\build_windows.py --qt $Qt --yolo --voice --jobs 4
if ($LASTEXITCODE -ne 0) { throw 'MagLab build failed' }
$env:Path = "$Qt\bin;C:\gstreamer\1.0\msvc_x86_64\bin;$env:Path"
& .\build\windows-maglab-x64\Release\Maglab.exe
```

内存紧张时用 `--jobs 2`。不使用离线语音或 YOLO 时可省略对应开关，已准备的资源仍可由 CMake 发现。仅需手动指定 LibTorch 时，在上面的构建命令追加 `--libtorch 'D:\SDK\libtorch'`。

| 资源 | Windows 准备方式 |
| --- | --- |
| 海域、Three.js、多旋翼、Q3000、船只、潜艇及其他目标 | 仓库内的 `src/Viewer3D/Offline` 资源随构建打包。无需 Blender、源 .blend、外部 CDN 或单独导入模型。保留 `QGC_ENABLE_CESIUM_3D=ON`，该开关也控制 Offline View。 |
| LibTorch | 构建助手下载并校验 [2.15.0 CPU Windows x64 Release shared-with-deps](https://download.pytorch.org/libtorch/cpu/libtorch-win-shared-with-deps-2.15.0%2Bcpu.zip)，解压到 `build/maglab-deps/libtorch-2.15.0-cpu`。无需 CUDA。已有 SDK 目录须包含 `share/cmake/Torch/TorchConfig.cmake`、`lib/torch.lib` 和 `lib/torch_cpu.dll`。 |
| ITL-ACNN | 链接上面的 C++ SDK。训练和补偿使用所选测量数据，无需导入 3D 模型。 |
| YOLO | Git 包含 `yolo11m-5000.pt`。首次加 `--yolo` 在 `build/maglab-deps/yolo-env` 创建独立 Python 环境，导出并检查 CPU TorchScript。已验证的同名 .torchscript 也可直接放到 `src/Maglab/Compensation/Detect/Yolo`，再重新配置。 |
| 离线中文语音 | `--voice` 构建 Windows whisper-cli.exe，校验并准备约 181 MiB 的多语种权重。运行时读取程序旁的 `voice` 子目录。 |
| RTSP | 依赖 GStreamer。设备地址及相机选项在 Windows 上单独配置。 |

脚本使用 Ninja 和 `QGC_CUSTOM_DIR=maglab`。CMake 将 LibTorch DLL、已有的本地 YOLO 模型和语音包复制到运行目录。检查配置输出中的 `MagLab: LibTorch found`，启动后选择应用设置中的 Three.js Offline 后端，分别验证语音预览和记录结束后的 YOLO 检测。实际航磁记录、照片、飞行日志、密钥和用户设置不随 Git 同步。

## 5. 可选安装包

已装 NSIS 时执行。勿只复制单个 Maglab.exe 到其他电脑，Qt WebEngine、QML、视频插件和 LibTorch 均需要运行时文件。

```powershell
cmake --install build\windows-maglab-x64 --config Release
Get-ChildItem build\windows-maglab-x64 -Filter '*installer*.exe'
```

本轮在 macOS 核对了 Windows SDK 压缩包、CMake 资源复制逻辑、从 Git 权重导出及 CPU 前向推理。Windows MSVC 完整编译、NSIS 安装包及实机运行尚待 Windows 环境验收。

## 6. VS 2026 x64 构建 NSIS 安装包

在 x64 Native Tools Command Prompt for VS 2026 中执行。以下示例沿用现有 VS 生成器目录 `build\windows-maglab`。Ninja 继续使用 `build\windows-maglab-x64`。更新前先确认工作区已保存，且 `origin` 指向 `kaputovoo-web/Maglab_QGC`。

```bat
cd /d D:\XXJIALE\QGC\Maglab_QGC
git status --short --branch
git remote -v
git switch maglab/qgc-5.1.5 && git pull --ff-only origin maglab/qgc-5.1.5
git submodule update --init --recursive
git log -1 --oneline
```

如果缺少 NSIS 或 GStreamer，先运行下方命令，完成后重新打开同一类终端。

```bat
cd /d D:\XXJIALE\QGC\Maglab_QGC
"E:\PYTHON\312\python.exe" tools\setup\install_dependencies --platform windows --nsis
```

关闭正在运行的 Maglab。确认拉取成功后，在仓库根目录执行以下命令。

```bat
cd /d D:\XXJIALE\QGC\Maglab_QGC
set "PATH=E:\Microsoft Visual Studio\18\Community\Common7\IDE\CommonExtensions\Microsoft\CMake\CMake\bin;%PATH%"
set "QT_ROOT=E:\QT\6.11.1\msvc2022_64"
if not exist .venv\Scripts\python.exe "E:\PYTHON\312\python.exe" -m venv .venv
.venv\Scripts\python.exe tools\setup\install_python.py scripts
.venv\Scripts\python.exe tools\maglab\build_windows.py --vs2026 --qt "%QT_ROOT%" --yolo --voice --jobs 4 --installer
```

成功时脚本会打印新生成的 `build\windows-maglab\Maglab-installer-*.exe` 的完整路径。移除 `--installer` 可仅编译，已经编译成功的同一版本也能直接运行 `cmake --install build\windows-maglab --config Release` 重新打包。图标来自 `maglab/res/maglab.ico`，程序、任务栏和 NSIS 共享同一资源。安装后旧快捷方式仍显示旧图标时，先从任务栏取消固定，再从开始菜单重新固定。

### Windows 3D View 回归检查

在应用设置中开启三维视图，并在地图设置中选择 Three.js Offline 3D，完全退出后再启动一次。启用该后端时 Windows 默认使用 Qt Quick 的 `basic` 渲染循环。设置在创建窗口之前生效，影响本次进程的所有 Qt Quick 窗口。已有的 `QSG_RENDER_LOOP` 环境变量优先。GPU 加速保持开启。

- 在海域演示中观察场景、左下局部图和中间姿态盘，连续切换视角、缩放窗口、最小化和恢复。再分别在有无视频流时重复。
- 若闪屏仍在，关闭程序，在同一个 CMD 窗口用 `set "QSG_RENDER_LOOP=threaded"` 启动同一程序进行对比。结束后执行 `set "QSG_RENDER_LOOP="` 恢复默认策略。测试时可设置 `set "QSG_INFO=1"` 查看图形后端。
- 打开 MagLab，选择数据并完成一次补偿或磁图绘制，切页、关闭面板再打开。检查结果、文件选择以及手动清屏状态是否保留。缓存的范围是当前 FlyView 实例，退出软件前请保存需要归档的结果。
