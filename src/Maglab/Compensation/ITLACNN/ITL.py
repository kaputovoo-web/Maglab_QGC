#!/usr/bin/env python3
# -*- coding: utf-8 -*-
import numpy as np
from scipy.signal import savgol_filter

def construct_design_matrix(Fx, Fy, Fz, Ft, RF_field):

    Fx = np.asarray(Fx, dtype=float).ravel()
    Fy = np.asarray(Fy, dtype=float).ravel()
    Fz = np.asarray(Fz, dtype=float).ravel()
    Ft = np.asarray(Ft, dtype=float).ravel()
    RF_field = np.asarray(RF_field, dtype=float).ravel()

    u = Fx / Ft
    v = Fy / Ft
    w = Fz / Ft

    du = savgol_filter(np.gradient(u, 1/20), window_length=11, polyorder=3)
    dv = savgol_filter(np.gradient(v, 1/20), window_length=11, polyorder=3)
    dw = savgol_filter(np.gradient(w, 1/20), window_length=11, polyorder=3)

    B_error = Ft - RF_field

    design_matrix = np.column_stack([
        u**2, u * v, u * w, v**2, v * w,
        u * du, u * dv, u * dw,
        v * du, v * dv, v * dw,
        w * du, w * dv,
        u, v, w
    ])

    col_norms = np.sqrt(np.sum(design_matrix**2, axis=0))
    col_norms[col_norms == 0] = 1.0

    feature_info = {
        "column_norms": col_norms
    }

    return design_matrix, B_error, feature_info

def enhanced_total_compensation(Fx, Fy, Fz, Ft, RF):

    design_matrix, B_error, info = construct_design_matrix(Fx, Fy, Fz, Ft, RF)

    p_tl = ridge_gcv(design_matrix, B_error, info["column_norms"])

    comp_tl = Ft - design_matrix @ p_tl

    RawStd = np.std(Ft - np.mean(Ft))
    CompStd = np.std(comp_tl - np.mean(comp_tl))
    IR = RawStd / max(CompStd, 1e-10)

    stats = {
        "RawStd": RawStd,
        "CompStd": CompStd,
        "IR": IR,
    }
    return p_tl, comp_tl, stats


def ridge_gcv(A, Berr, col_norms):
\
    A = np.asarray(A, dtype=float)
    Berr = np.asarray(Berr, dtype=float).ravel()
    col_norms = np.asarray(col_norms, dtype=float).copy()
    col_norms[col_norms == 0] = 1.0

    Xn = A / col_norms

    U, sd, Vt = np.linalg.svd(Xn, full_matrices=False)
    V = Vt.T
    Uy = U.T @ Berr
    n = Berr.size

    lam_list = np.logspace(-8, 3, 200)
    gcv = np.zeros(lam_list.size)

    Berr_sq = np.sum(Berr ** 2)
    Uy_sq = np.sum(Uy ** 2)

    for i, lam in enumerate(lam_list):
        f = sd ** 2 / (sd ** 2 + lam)
        rss = np.sum(((1 - f) * Uy) ** 2) + (Berr_sq - Uy_sq)
        gcv[i] = (rss / n) / ((1 - np.sum(f) / n) ** 2)

    idx = np.argmin(gcv)
    f_opt = sd ** 2 / (sd ** 2 + lam_list[idx])

    p = (V @ (f_opt * Uy / sd)) / col_norms
    return p

def build_nn_featuresxyz(Fx, Fy, Fz, Ft, comp_tl_input):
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