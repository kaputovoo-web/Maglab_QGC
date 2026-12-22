#!/usr/bin/env python3
# -*- coding: utf-8 -*-
import numpy as np
import torch
import torch.nn as nn
from torch.utils.data import TensorDataset, DataLoader
from scipy.signal import savgol_filter



# ---------------- 网络结构 ----------------
class Net(nn.Module):
    def __init__(self, num_features=8):
        super().__init__()
        self.net = nn.Sequential(
            nn.Linear(num_features, 32),   # fc1
            nn.ReLU(),                     # relu1
            nn.Linear(32, 16),             # fc2
            nn.ReLU(),                     # relu2
            nn.Linear(16, 1),              # fc_out
        )

    def forward(self, x):
        return self.net(x)


# ---------------- 训练 ----------------
def train_network(X_tr_norm, Y_tr_norm,
                  num_features=8,
                  max_epochs=50,
                  mini_batch_size=256,
                  initial_lr=1e-3,
                  l2_reg=0.05,
                  grad_clip=1.0,
                  device=None,
                  verbose=True):
    if device is None:
        device = torch.device("cuda" if torch.cuda.is_available() else "cpu")

    X = torch.as_tensor(X_tr_norm, dtype=torch.float32)
    Y = torch.as_tensor(Y_tr_norm, dtype=torch.float32).view(-1, 1)

    dataset = TensorDataset(X, Y)
    loader = DataLoader(dataset, batch_size=mini_batch_size,
                        shuffle=True, drop_last=False)

    net = Net(num_features).to(device)

    optimizer = torch.optim.Adam(net.parameters(),
                                 lr=initial_lr,
                                 weight_decay=l2_reg)

    criterion = nn.MSELoss()

    for epoch in range(1, max_epochs + 1):
        net.train()
        running_loss = 0.0
        n_seen = 0
        for xb, yb in loader:
            xb = xb.to(device)
            yb = yb.to(device)

            optimizer.zero_grad()
            pred = net(xb)
            loss = criterion(pred, yb)
            loss.backward()

            # GradientThreshold -> 梯度裁剪
            torch.nn.utils.clip_grad_norm_(net.parameters(), grad_clip)

            optimizer.step()

            running_loss += loss.item() * xb.size(0)
            n_seen += xb.size(0)

        if verbose and (epoch % 10 == 0 or epoch == 1 or epoch == max_epochs):
            print(f"Epoch {epoch:3d}/{max_epochs}  loss={running_loss / n_seen:.6f}")

    return net


def predict(net, X_new, batch_size=1024, device=None):
    if device is None:
        device = next(net.parameters()).device

    X_new = np.asarray(X_new, dtype=np.float32)
    if X_new.ndim == 1:
        X_new = X_new.reshape(1, -1)

    net.eval() 
    preds = []
    with torch.no_grad():
        for i in range(0, X_new.shape[0], batch_size):
            xb = torch.as_tensor(X_new[i:i + batch_size], dtype=torch.float32).to(device)
            yb = net(xb)
            preds.append(yb.cpu().numpy())

    Y_pred = np.concatenate(preds, axis=0)
    if Y_pred.shape[1] == 1:
        Y_pred = Y_pred.ravel()
    return Y_pred

def build_nn_features(Fx, Fy, Fz, Ft, comp_tl_input):
    Fx = np.asarray(Fx, dtype=float).ravel()
    Fy = np.asarray(Fy, dtype=float).ravel()
    Fz = np.asarray(Fz, dtype=float).ravel()
    Ft = np.asarray(Ft, dtype=float).ravel()
    comp_tl_input = np.asarray(comp_tl_input, dtype=float).ravel()
    u = Fx / Ft
    v = Fy / Ft
    w = Fz / Ft
    du = savgol_filter(np.gradient(u, 1/20), window_length=11, polyorder=3)
    dv = savgol_filter(np.gradient(v, 1/20), window_length=11, polyorder=3)
    dw = savgol_filter(np.gradient(w, 1/20), window_length=11, polyorder=3)

    rot_speed = np.sqrt(du**2 + dv**2 + dw**2)
    X = np.column_stack([u, v, w, du, dv, dw, comp_tl_input, rot_speed])
    return X
def adaptive_gate(rot_speed):
    rot_speed = np.asarray(rot_speed, dtype=float).ravel()

    rot_speed_min = rot_speed.min()
    rot_speed_max = rot_speed.max()
    rot_speed_norm = (rot_speed - rot_speed_min) / (rot_speed_max - rot_speed_min)
    rot_speed = rot_speed_norm

    sorted_rs = np.sort(rot_speed)
    n = sorted_rs.size
    x = np.arange(1, n + 1, dtype=float)  
    y = sorted_rs

    idx_end = n
    y_end = y[-1]                         

    # ---- 肘点检测（基线从 y(1) 到 y(idx_end)）----
    A = y_end - y[0]
    B = -(idx_end - 1)
    C = (idx_end - 1) * y[0] - A * 1

    # 点到直线 Ax + By + C = 0 的距离
    distances = np.abs(A * x[:idx_end] + B * y[:idx_end] + C) / np.sqrt(A**2 + B**2)
    knee_idx = int(np.argmax(distances))
    Threshold = y[knee_idx]

    # ---- k_sig ----
    k_sig = 100

    # ---- sigmoid 权重 ----
    weight = 1.0 / (1.0 + np.exp(-k_sig * (rot_speed - Threshold)))

    return weight, Threshold, k_sig
