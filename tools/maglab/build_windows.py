#!/usr/bin/env python3
"""Build Maglab Release from a Visual Studio x64 developer shell and optionally package it with NSIS."""

import argparse
import os
import platform
import shutil
import subprocess
import sys
import tempfile
import zipfile
from pathlib import Path

from prepare_offline_voice import verified_asset

ROOT = Path(__file__).resolve().parents[2]
TOOLS = ROOT / "tools/maglab"
TORCH_ZIP = "libtorch-win-shared-with-deps-2.15.0%2Bcpu.zip"
TORCH_SHA256 = "390bdedd984c71c6b8120a99f7179269f8c17c4d53a3b00c76c73915eba5412f"


def run(*cmd: str | Path, env: dict[str, str] | None = None) -> None:
    subprocess.run([str(value) for value in cmd], cwd=ROOT, check=True, env=env)


def require_files(root: Path, names: list[str]) -> None:
    for name in names:
        if not (root / name).is_file():
            raise SystemExit(f"Missing {root / name}")


def windows_libtorch(deps: Path) -> Path:
    deps.mkdir(parents=True, exist_ok=True)
    target = deps / "libtorch-2.15.0-cpu"
    if not target.exists():
        archive = verified_asset(deps, TORCH_ZIP, f"https://download.pytorch.org/libtorch/cpu/{TORCH_ZIP}",
                                 TORCH_SHA256)
        with tempfile.TemporaryDirectory(dir=deps) as staging, zipfile.ZipFile(archive) as package:
            package.extractall(staging)
            (Path(staging) / "libtorch").rename(target)
    return target


def prepare_yolo(deps: Path) -> None:
    model = ROOT / "src/Maglab/Compensation/Detect/Yolo/yolo11m-5000.pt"
    exported = model.with_suffix(".torchscript")
    if exported.is_file() and exported.stat().st_size and exported.stat().st_mtime >= model.stat().st_mtime:
        return
    env = deps / "yolo-env"
    python = env / "Scripts/python.exe"
    if not python.is_file():
        run(sys.executable, "-m", "venv", env)
    run(python, "-m", "pip", "install", "--index-url", "https://download.pytorch.org/whl/cpu",
        "torch==2.14.1+cpu", "torchvision==0.29.1+cpu")
    run(python, "-m", "pip", "install", "ultralytics==8.4.237")
    run(python, TOOLS / "prepare_yolo.py")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--qt", type=Path, default=Path(r"C:\Qt\6.11.1\msvc2022_64"))
    parser.add_argument("--libtorch", type=Path, help="Use an extracted Win64 Release CPU SDK instead of downloading")
    parser.add_argument("--yolo", action="store_true", help="Prepare the CPU TorchScript detector if missing")
    parser.add_argument("--voice", action="store_true", help="Build whisper.cpp and stage the offline speech model")
    parser.add_argument("--vs2026", action="store_true", help="Use the VS 2026 x64 generator in build/windows-maglab")
    parser.add_argument("--installer", action="store_true", help="Deploy Release and create the NSIS installer")
    parser.add_argument("--jobs", type=int, default=4)
    args = parser.parse_args()
    if sys.platform != "win32" or platform.machine().lower() not in ("amd64", "x86_64") or sys.maxsize <= 2**32:
        parser.error("Use Windows x64 with 64-bit Python 3.12")
    if args.jobs < 1:
        parser.error("--jobs must be positive")
    if os.getenv("VSCMD_ARG_TGT_ARCH", "x64").lower() != "x64":
        parser.error("Select x64 as the MSVC target")
    qt = args.qt.resolve()
    require_files(qt, ["bin/Qt6Core.dll", "bin/Qt6WebEngineQuick.dll", "bin/Qt6WebChannel.dll",
                       "bin/Qt6Quick3D.dll", "bin/QtWebEngineProcess.exe"])
    commands = ["cl", "cmake", "git"]
    if not args.vs2026:
        commands.append("ninja")
    for command in commands:
        if not shutil.which(command):
            parser.error(f"{command} missing. Use an x64 Native Tools Command Prompt")
    generator = "Visual Studio 18 2026" if args.vs2026 else "Ninja"
    build = ROOT / ("build/windows-maglab" if args.vs2026 else "build/windows-maglab-x64")
    config = ["-DCMAKE_BUILD_TYPE=Release"]
    voice_env = None
    if args.vs2026:
        if generator not in subprocess.check_output(["cmake", "--help"], text=True, errors="replace"):
            parser.error("Select the VS 2026 CMake on PATH. Run where cmake and cmake --help first.")
        require_files(qt, ["lib/cmake/Qt6/qt.toolchain.cmake"])
        config = ["-A", "x64", "-DCMAKE_CONFIGURATION_TYPES=Release",
                  f"-DCMAKE_TOOLCHAIN_FILE:FILEPATH={qt.as_posix()}/lib/cmake/Qt6/qt.toolchain.cmake",
                  f"-DPython3_EXECUTABLE:FILEPATH={Path(sys.executable).as_posix()}",
                  f"-DPython3_ROOT_DIR:PATH={Path(sys.prefix).as_posix()}"]
        voice_env = dict(os.environ, CMAKE_GENERATOR=generator, CMAKE_GENERATOR_PLATFORM="x64")
    deps = ROOT / "build/maglab-deps"
    torch = args.libtorch.resolve() if args.libtorch else windows_libtorch(deps)
    require_files(torch, ["share/cmake/Torch/TorchConfig.cmake", "lib/torch.lib", "lib/torch_cpu.dll", "lib/c10.dll"])
    runtime = ["Maglab.exe", "torch_cpu.dll", "c10.dll", "torch.dll"]
    if args.yolo:
        prepare_yolo(deps)
        runtime.append("yolo11m-5000.torchscript")
    if args.voice:
        voice = build / "voice"
        if not all((voice / f).is_file() for f in ("whisper-cli.exe", "model.bin", "LICENSE")):
            run(sys.executable, TOOLS / "prepare_offline_voice.py", build, env=voice_env)
        runtime += ["voice/whisper-cli.exe", "voice/model.bin", "voice/LICENSE"]
        config.append(f"-DMAGLAB_VOICE_DIR:PATH={voice.as_posix()}")
    os.environ["PATH"] = str(qt / "bin") + os.pathsep + os.environ["PATH"]
    run("cmake", "-S", ROOT, "-B", build, "-G", generator, *config,
        f"-DCMAKE_PREFIX_PATH={qt.as_posix()}", f"-DMAGLAB_LIBTORCH_DIR={torch.as_posix()}",
        "-DQGC_CUSTOM_DIR=maglab", "-DQGC_BUILD_TESTING=OFF", "-DQGC_ENABLE_CESIUM_3D=ON",
        "-DQGC_ENABLE_GST_VIDEOSTREAMING=ON")
    run("cmake", "--build", build, "--config", "Release", "--parallel", str(args.jobs))
    require_files(build / "Release", runtime)
    print(f"Ready: {build / 'Release/Maglab.exe'}")
    if args.installer:
        pattern = "Maglab-installer-*.exe"
        previous = {p: p.stat().st_mtime_ns for p in build.glob(pattern)}
        run("cmake", "--install", build, "--config", "Release")
        packages = [p for p in build.glob(pattern)
                    if p.stat().st_size and p.stat().st_mtime_ns != previous.get(p)]
        if not packages:
            raise SystemExit(f"NSIS did not produce a new installer in {build}")
        for package in packages:
            print(f"Installer: {package}")


if __name__ == "__main__":
    main()
