class MusicTagApplyResult {
  const MusicTagApplyResult({this.didWriteFile = false, this.warning});

  final bool didWriteFile;
  final String? warning;
}
