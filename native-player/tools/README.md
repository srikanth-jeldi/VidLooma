# Local AI video enhancement

This optional Windows tool runs Real-ESRGAN on the local GPU and saves an enhanced
MP4. It requires Node.js 22, FFmpeg with the libx264 encoder, FFprobe, and a
Vulkan-compatible GPU with current drivers. Keep FFmpeg and FFprobe on PATH.
Extract [the official Real-ESRGAN package](https://github.com/xinntao/Real-ESRGAN/releases/download/v0.2.5.0/realesrgan-ncnn-vulkan-20220424-windows.zip)
and keep the models folder beside its executable.

In the Windows player, choose **Enhance → AI enhance & export**, select a clip,
and choose the Real-ESRGAN executable and output folder.

To use the terminal, run from the repository root:

    node native-player/tools/enhance-video.mjs "C:\Videos\input.mp4" "C:\Videos\enhanced.mp4" "C:\Tools\Real-ESRGAN\realesrgan-ncnn-vulkan.exe"

Use a short local SDR clip with constant frame rate, square pixels, and its
rotation already applied. The tool accepts up to 15 seconds, 450 frames, and
960×540 input. Larger clips within those limits may need trimming to meet the
temporary storage limit. It enhances 4× and includes the first audio track
when available. Choose an unused output path on an NTFS drive with enough space
for intermediate frames. The video and frames stay on the device.
