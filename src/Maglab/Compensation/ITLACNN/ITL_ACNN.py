# others_method/GQZ/ITL_ACNN/ITL_ACNN.py
import numpy as np, torch
from scipy.signal import butter, filtfilt
from ITL import enhanced_total_compensation, construct_design_matrix
from ADCNN import Net, train_network, predict, build_nn_features, adaptive_gate
import os.path
from pathlib import Path
_DEFAULT_MODEL_DIR = Path(__file__).resolve().parents[3] / "models"

class ITL_ACNN:
    def __init__(self, fs=20.0, lpf_cutoff=1.0, model_dir=None):
        self.fs = fs
        self.lpf_cutoff = lpf_cutoff
        self.model_dir = Path(model_dir) if model_dir is not None else _DEFAULT_MODEL_DIR

    def fit(self, Fx, Fy, Fz, reference=None):

        Fx, Fy, Fz = map(lambda a: np.asarray(a, float).ravel(), (Fx, Fy, Fz))
        Ft = np.sqrt(Fx**2 + Fy**2 + Fz**2)
        ref = np.mean(Ft) if reference is None else np.asarray(reference, float)

        # ITL
        p_tl, comp_tl, stats = enhanced_total_compensation(Fx, Fy, Fz, Ft, ref)

        # ACNN
        X = build_nn_features(Fx, Fy, Fz, Ft, comp_tl)
        Y = comp_tl - np.mean(comp_tl)
        self.muX, self.sX = X.mean(0), X.std(0, ddof=1); self.sX[self.sX==0]=1
        self.muY, self.sY = Y.mean(), Y.std(ddof=1); self.sY = self.sY or 1.0
        Xn = (X - self.muX) / self.sX
        Yn = (Y - self.muY) / self.sY
        self.num_features = int(X.shape[1])
        self.net = train_network(Xn, Yn, num_features=self.num_features)
        self.p_tl = p_tl
        return self

    def apply(self, Fx, Fy, Fz):

        Fx, Fy, Fz = map(lambda a: np.asarray(a, float).ravel(), (Fx, Fy, Fz))
        Ft = np.sqrt(Fx**2 + Fy**2 + Fz**2)
        # ITL 
        Xtl, _, _ = construct_design_matrix(Fx, Fy, Fz, Ft, np.mean(Ft))
        comp_tl = Ft - Xtl @ self.p_tl
        # ACNN 
        X = build_nn_features(Fx, Fy, Fz, Ft, comp_tl)
        Xn = (X - self.muX) / self.sX
        nn = predict(self.net, Xn) * self.sY + self.muY
        rot = np.sqrt(X[:,3]**2 + X[:,4]**2 + X[:,5]**2)
        w, _, _ = adaptive_gate(rot)
        out = comp_tl - nn * w
        # lowpass
        b, a = butter(4, self.lpf_cutoff / (self.fs/2.0), btype='low')
        return filtfilt(b, a, out)

    def save(self, name="itl_acnn.pt"):
        self.model_dir.mkdir(parents=True, exist_ok=True)
        path = self.model_dir / name
        bundle = {
            "p_tl": np.asarray(self.p_tl),
            "num_features": int(self.num_features),
            "state_dict": {k: v.detach().cpu() for k, v in self.net.state_dict().items()},
            "muX": np.asarray(self.muX),
            "sX": np.asarray(self.sX),
            "muY": float(self.muY),
            "sY": float(self.sY),
        }
        torch.save(bundle, path)
        return path

    @classmethod
    def load(cls, name="itl_acnn.pt", fs=20.0, lpf_cutoff=1.0, model_dir=None):
        obj = cls(fs=fs, lpf_cutoff=lpf_cutoff, model_dir=model_dir)
        path = obj.model_dir / name
        try:
            bundle = torch.load(path, map_location="cpu", weights_only=False)
        except TypeError:                       
            bundle = torch.load(path, map_location="cpu")
        obj.p_tl = bundle["p_tl"]
        obj.num_features = int(bundle["num_features"])
        obj.muX = bundle["muX"]; obj.sX = bundle["sX"]
        obj.muY = bundle["muY"]; obj.sY = bundle["sY"]
        obj.net = Net(obj.num_features)
        obj.net.load_state_dict(bundle["state_dict"])
        obj.net.eval()
        return obj