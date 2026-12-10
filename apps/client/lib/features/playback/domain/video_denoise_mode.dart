enum VideoDenoiseMode {
  off('关闭'),
  light('轻微'),
  medium('适中'),
  strong('明显');

  const VideoDenoiseMode(this.displayName);
  final String displayName;
}
