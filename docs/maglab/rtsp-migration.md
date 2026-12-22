# RTSP 安全迁移审查

## 当前地面站视频流

3D View 的相机面板、照片与磁图叠加页、Camera Snapshot and Record 共用 QGC 当前的视频流。在应用设置的 Video 页面选择来源。若 MAVLink 相机已自动配置视频流，QGC 会隐藏手动地址。

- RTSP 选择 `RTSP Video Stream`，在 RTSP URL 填写相机提供的完整地址，例如 `rtsp://192.168.42.1:554/live`。示例路径仅供参考。
- RTP/UDP H.264 选择 `UDP h.264 Video Stream`，在 UDP URL 填写本地监听地址，例如 `0.0.0.0:5600`。发送端需将 RTP 数据送至地面站 IP 和相同端口。
- 等待解码后再拍照或录像。3D 面板的快捷键保存地面站收到的画面。机载相机控制仍从“相机控制”进入。录像写入 QGC 的 Video 保存目录，照片写入 MagLab 的 photos 目录。
- 点击“录像”后，收到首个带时间戳的关键帧才会开始计时。点击“停止录像”后等待面板显示保存的文件名。若提示未收到关键帧，请延长录制时间并检查相机的关键帧间隔。
- GStreamer 的 MP4 录像采用分片封装。首段写入可能受关键帧间隔影响。停止后程序检查 MP4 是否包含媒体数据，完整回放仍需通过播放器或解码测试确认。
- 在 3D 面板或照片叠加页拍照，程序会在请求截图时读取载具位姿，待 JPEG 写入完成再保存位姿文件。位姿不可用时保留照片，可导入位姿。视频传输和解码有延时，需单独校核相机外参、航高和时间偏差。

### 回归检查

用动态测试图分别输入 RTSP/TCP 和 RTP/UDP，拍照时保持录像。用 `ffprobe -count_frames -show_streams` 核对 JPG 与视频源分辨率一致，并确认录制文件有视频帧。用 `ffmpeg -v error -xerror -i recording.mp4 -f null -` 检查完整解码。切回二维地图后，确认仍在解码，3D 相机面板隐藏。

## 旧独立 RTSP 接收器的实现边界

旧 RtspCapture.cpp 尚未参与主构建，不应恢复启用：

- detached std::thread 捕获 this，析构不取消/等待；阻塞 av_read_frame 没有 interrupt callback 或有效取消时限。
- 多条失败路径泄漏 format/codec/packet/frame/dictionary；输出上下文/视频流/写头/写包/收尾错误未完整检查。
- 同秒固定名称可覆盖文件，MP4 收尾未确认就可能销毁对象；无法准确区分录制请求与已开始/已完成。
- 截图同步阻塞 UI，以不存在的 extern g_simpleTest 读取数据，飞控/采集 QObject 在线程间访问不安全。
- 已带的 Android FFmpeg 静态库来源、许可证/构建配置、ABI 和 native 页对齐尚未核清；macOS 不可直接使用这些 Android 库。

当前 GStreamer 后端已支持从主视频流解码帧生成 JPEG。`VideoManager::imageFileChanged` 通知截图请求，`screenshotComplete` 通知接收器写盘结果。流媒体不再用 QML 窗口截图覆盖原始帧。独立于当前飞行画面的第二路任意 RTSP 地址仍未开放。

## 未来独立接收器迁移路线

优先复用保留的 GStreamer，不链接未知旧库；需要独立接收实例，避免变更飞行界面流设置。

1. 明确 Idle/Connecting/Streaming/Recording/Finalizing/Failed 状态，重复请求拒绝；异步完成及失败信号，关闭页与应用退出取消。
2. RTSP URL 校验、显式用户发起，日志不得暴露 URL userInfo；连接/读流超时、无帧/断链反馈。
3. 录像复用 receiver 的 start/stopRecording 完成信号；EOS/mux 索引落盘后才成功，唯一私有路径，不覆盖已有文件。
4. 增加可用的 GStreamer 截图分支/帧获取，限制分辨率和内存，异步编码 QSaveFile；验证实际文件，不能只返回 STATUS_OK。
5. GUI 线程快照采集与飞控数据，附 UTC/有效性/来源和时间，不把不同时间的数据冒充帧同步定位；截图与侧车均写成功才报告完整成功。
6. 无服务器、迟到成功、销毁、连续截图/录像、磁场/载具断链及应用退出故障测试；macOS 和 Android 分别验证。

以上是已核对源代码后的迁移方案，不是功能完成声明。尚未开放旧 RTSP 页面入口。
