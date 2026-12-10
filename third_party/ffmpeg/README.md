# FFmpeg for writing music tags

ReelNest runs a separate FFmpeg process to write tags and artwork to local audio files. Its Windows package includes the dynamically linked LGPL build of FFmpeg and the DLLs required by that executable.

- FFmpeg source commit [a8029b6528](https://github.com/FFmpeg/FFmpeg/tree/a8029b6528), used for the bundled 8.1 build.
- Corresponding [FFmpeg source archive](https://github.com/FFmpeg/FFmpeg/archive/a8029b6528.tar.gz).
- [Windows build and configuration scripts](https://github.com/FFmpeg-Builds/FFmpeg-Builds/tree/autobuild-2026-11-27-12-42).
- [Windows LGPL archive and published checksum](https://github.com/FFmpeg-Builds/FFmpeg-Builds/releases/tag/autobuild-2026-11-27-12-42).

The installed copy of this notice is accompanied by the license from that Windows archive. The executable and DLLs reside in `data/tools` and may be replaced with an ABI-compatible build.
