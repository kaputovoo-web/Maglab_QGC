#!/usr/bin/env python3
"""Export the repository YOLO checkpoint for the MagLab CPU inference path."""

import hashlib
import os
import shutil
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
WEIGHTS = ROOT / "src/Maglab/Compensation/Detect/Yolo/yolo11m-5000.pt"
WEIGHTS_SHA256 = "9f2934a42d79c2b6e25641c241a3d690ca7e1efedab8c6945f80f9534dc52b8e"


def main() -> None:
    if hashlib.sha256(WEIGHTS.read_bytes()).hexdigest() != WEIGHTS_SHA256:
        raise SystemExit("The checkpoint differs from the MagLab release. Check the Git checkout.")
    os.environ.setdefault("YOLO_OFFLINE", "true")
    import torch
    from ultralytics import YOLO

    output = WEIGHTS.with_suffix(".torchscript")
    # Keep the previous export usable until the new one passes a CPU forward pass.
    with tempfile.TemporaryDirectory(dir=WEIGHTS.parent) as staging:
        checkpoint = Path(staging) / WEIGHTS.name
        shutil.copyfile(WEIGHTS, checkpoint)
        model = YOLO(str(checkpoint), task="detect")
        exported = Path(model.export(format="torchscript", imgsz=640, batch=1, device="cpu",
                                     half=False, dynamic=False, nms=False))
        with torch.inference_mode():
            runtime = torch.jit.load(str(exported), map_location="cpu").eval()
            result = runtime(torch.zeros((1, 3, 640, 640)))
            if (not isinstance(result, torch.Tensor) or result.dtype != torch.float32
                    or result.ndim != 3 or result.shape[0] != 1 or result.shape[1] < 5
                    or result.shape[2] < result.shape[1] or not torch.isfinite(result).all()):
                raise RuntimeError("YOLO output does not match the MagLab detector.")
            print(f"CPU check passed: {tuple(result.shape)}")
        exported.replace(output)
    print(f"Ready: {output}")


if __name__ == "__main__":
    main()
