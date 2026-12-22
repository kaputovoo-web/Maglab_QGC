import cv2
import matplotlib
from scipy.interpolate import Rbf
import numpy as np
import matplotlib.pyplot as plt
from ultralytics import YOLO
import tkinter as tk
import os

matplotlib.use('TkAgg')

# 配置参数
CONFIG = {
    "model_path": r"yolo11m-5000.pt",
    "conf_threshold": 0.5,
    "output_file": "数据/detection_results.txt",
    "data_file": r"数据/102302补偿后数据.txt",  # 更新文件名称
    "grid_size": 200,
    "base_size": 8,
    "iou_threshold": 0.2,
    "device": 0
}

def generate_magnetic_map(data, grid_size=200, base_size=8):
    """生成磁场分布图并转换为图像数组"""
    try:
        # 根据新的数据结构，第一列为x，第二列为y，第三列减第四列为B
        x, y, B = data[:, 0], data[:, 1], data[:, 2] - data[:, 3]
        B = B - np.mean(B)  # 去均值
        x_min, x_max = np.min(x), np.max(x)
        y_min, y_max = np.min(y), np.max(y)

        gridx = np.linspace(x_min, x_max, grid_size)
        gridy = np.linspace(y_min, y_max, grid_size)
        XI, YI = np.meshgrid(gridx, gridy)

        aspect_ratio = (x_max - x_min) / (y_max - y_min)
        if aspect_ratio > 1:
            fig_width = base_size * aspect_ratio
            fig_height = base_size
        else:
            fig_width = base_size
            fig_height = base_size / aspect_ratio

        rbf = Rbf(x, y, B, function='multiquadric', smooth=0.1)
        B_interp = rbf(XI, YI)

        fig = plt.figure(figsize=(fig_width, fig_height), frameon=False)
        ax = plt.Axes(fig, [0., 0., 1., 1.])
        ax.set_axis_off()
        fig.add_axes(ax)

        ax.pcolormesh(XI, YI, B_interp, cmap='jet',
                      vmin=np.min(B_interp),
                      vmax=np.max(B_interp),
                      shading='auto')
        ax.set_aspect('equal')
        fig.subplots_adjust(left=0, right=1, top=1, bottom=0)
        plt.margins(0, 0)
        ax.margins(0, 0)

        fig.canvas.draw()
        img_array = np.frombuffer(fig.canvas.buffer_rgba(), dtype=np.uint8)
        img_array = img_array.reshape(fig.canvas.get_width_height()[::-1] + (4,))[:, :, :3]
        img_width, img_height = fig.canvas.get_width_height()
        plt.close(fig)

        return img_array, (x_min, x_max, y_min, y_max), (img_width, img_height)
    except Exception as e:
        print(f"生成磁场图时出错: {e}")
        return None, None, None

def detect_objects(model, img_array, conf_threshold, coords_range, img_dims, output_file):
    """在图像上执行目标检测并按指定格式写入文件"""
    try:
        img_rgb = img_array.astype(np.uint8)
        x_min, x_max, y_min, y_max = coords_range
        img_width, img_height = img_dims

        results = model.predict(
            source=img_rgb,
            conf=conf_threshold,
            iou=CONFIG["iou_threshold"],
            device=CONFIG["device"],
            save=False
        )

        # 保存检测结果到文件，每个目标都输出完整信息
        with open(output_file, 'a', encoding='utf-8') as f:
            for i, result in enumerate(results):
                for j, box in enumerate(result.boxes):
                    box_id = i * len(result.boxes) + j + 1  # 连续编号
                    x1, y1, x2, y2 = map(int, box.xyxy[0])
                    confidence = float(box.conf)
                    class_id = int(box.cls)
                    label = f"{model.names[class_id]} {confidence:.2f}"

                    # 转换为经纬度
                    lon1 = x_min + (x1 / img_width) * (x_max - x_min)
                    lat1 = y_max - (y1 / img_height) * (y_max - y_min)
                    lon2 = x_min + (x2 / img_width) * (x_max - x_min)
                    lat2 = y_max - (y2 / img_height) * (y_max - y_min)

                    # 格式化输出行，每个目标都包含完整坐标
                    output_line = f"{box_id} {confidence:.2f} {lon1:.6f} {lat1:.6f} {lon2:.6f} {lat2:.6f}"
                    print(output_line)
                    f.write(output_line + "\n")

                    # 绘制边界框和标签
                    cv2.rectangle(img_rgb, (x1, y1), (x2, y2), (0, 0, 255), 3)
                    cv2.putText(img_rgb, label, (x1, y1 - 20), cv2.FONT_HERSHEY_SIMPLEX, 1, (0, 0, 255), 2)

        return img_rgb
    except Exception as e:
        print(f"目标检测时出错: {e}")
        return None

def display_image(img_rgb, img_width, img_height):
    """显示带有检测结果的图像"""
    try:
        window_name = "YOLO Detection on Magnetic Map"
        cv2.namedWindow(window_name, cv2.WINDOW_NORMAL)
        root = tk.Tk()
        screen_width, screen_height = root.winfo_screenwidth(), root.winfo_screenheight()
        root.destroy()

        x_pos = (screen_width - img_width) // 2
        y_pos = (screen_height - img_height) // 2
        cv2.moveWindow(window_name, x_pos, y_pos)

        cv2.imshow(window_name, img_rgb)
        cv2.waitKey(0)
        cv2.destroyAllWindows()
    except Exception as e:
        print(f"显示图像时出错: {e}")

def generate_and_detect(data, model_path, conf_threshold, output_file):
    """生成磁场图并执行目标检测"""
    img_array, coords_range, img_dims = generate_magnetic_map(data, CONFIG["grid_size"], CONFIG["base_size"])
    if img_array is None:
        return None

    model = YOLO(model_path)
    detected_img = detect_objects(model, img_array, conf_threshold, coords_range, img_dims, output_file)
    if detected_img is not None:
        display_image(detected_img, img_dims[0], img_dims[1])
    return detected_img

def main():
    """主函数"""
    try:
        if not os.path.exists(CONFIG["data_file"]):
            raise FileNotFoundError(f"数据文件 {CONFIG['data_file']} 不存在")
        if not os.path.exists(CONFIG["model_path"]):
            raise FileNotFoundError(f"模型文件 {CONFIG['model_path']} 不存在")

        print("正在生成磁图并进行目标检测...")
        # 加载数据，假设数据以逗号分隔
        data = np.loadtxt(CONFIG["data_file"], delimiter=',', dtype=np.float64, encoding='utf-8')

        if os.path.exists(CONFIG["output_file"]):
            os.remove(CONFIG["output_file"])

        detected_img = generate_and_detect(data, CONFIG["model_path"], CONFIG["conf_threshold"], CONFIG["output_file"])
        if detected_img is not None:
            print(f"检测结果已保存到 {CONFIG['output_file']}")
        else:
            print("处理过程中发生错误")
    except Exception as e:
        print(f"主函数执行出错: {e}")

if __name__ == "__main__":
    main()