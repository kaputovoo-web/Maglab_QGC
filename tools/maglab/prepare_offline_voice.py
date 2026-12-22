#!/usr/bin/env python3
"""Stage the optional local Chinese speech decoder before configuring desktop QGC."""

import argparse
import hashlib
import os
from pathlib import Path
import shutil
import subprocess
import tarfile
import tempfile
import urllib.request


def verified_asset(cache: Path, name: str, url: str, digest: str) -> Path:
    target = cache / name
    if not target.is_file():
        with tempfile.TemporaryDirectory(dir=cache) as staging:
            asset = Path(staging) / name
            with urllib.request.urlopen(url, timeout=120) as response, asset.open("wb") as stream:
                shutil.copyfileobj(response, stream)
            verify(asset, digest)
            asset.replace(target)
    else:
        verify(target, digest)
    return target


def verify(path: Path, digest: str) -> None:
    with path.open("rb") as stream:
        sha = hashlib.sha256()
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            sha.update(block)
    if sha.hexdigest() != digest:
        raise ValueError(f"Unexpected SHA-256 for {path}")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("build_dir", type=Path)
    parser.add_argument("--cache-dir", type=Path)
    args = parser.parse_args()
    output = args.build_dir.resolve() / "voice"
    cache = args.cache_dir or output.parent / "voice-cache"
    cache.mkdir(parents=True, exist_ok=True)
    source = verified_asset(
        cache, "whisper.tar.gz",
        "https://github.com/ggml-org/whisper.cpp/archive/refs/tags/v1.8.2.tar.gz",
        "bcee25589bb8052d9e155369f6759a05729a2022d2a8085c1aa4345108523077",
    )
    model = verified_asset(
        cache, "ggml-small-q5_1.bin",
        "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-small-q5_1.bin?download=true",
        "ae85e4a935d7a567bd102fe55afc16bb595bdb618e11b2fc7591bc08120411bb",
    )
    output.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=output.parent) as temp:
        with tarfile.open(source) as archive:
            archive.extractall(temp, filter="data")
        src = Path(temp) / "whisper.cpp-1.8.2"
        build = Path(temp) / "decoder"
        subprocess.run([
            "cmake", "-S", str(src), "-B", str(build), "-DWHISPER_BUILD_TESTS=OFF",
            "-DGGML_METAL=OFF", "-DBUILD_SHARED_LIBS=OFF", "-DGGML_NATIVE=OFF",
            "-DCMAKE_BUILD_TYPE=Release", "-DGGML_CCACHE=OFF",
        ], check=True)
        subprocess.run([
            "cmake", "--build", str(build), "--config", "Release", "--target", "whisper-cli", "--parallel", "4",
        ], check=True)
        cli = "whisper-cli.exe" if os.name == "nt" else "whisper-cli"
        executable = next((build / "bin").rglob(cli))
        for asset, name in ((executable, cli), (model, "model.bin"), (src / "LICENSE", "LICENSE")):
            staged = Path(temp) / ("stage-" + name)
            shutil.copy2(asset, staged)
            staged.replace(output / name)
    print(f"Ready: {output}")


if __name__ == "__main__":
    main()
