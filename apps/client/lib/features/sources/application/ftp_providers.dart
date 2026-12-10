import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../sources/ftp/ftp_client.dart';
import '../data/ftp_source_repository.dart';
import 'source_providers.dart';

export '../data/ftp_source_repository.dart' show FtpFolder, FtpSourceRepository;

final ftpClientProvider = Provider<FtpClient>((_) => const FtpClient());

final ftpSourceRepositoryProvider = Provider<FtpSourceRepository>((ref) {
  return FtpSourceRepository(
    ref.watch(sourceRepositoryProvider),
    ref.watch(ftpClientProvider),
  );
});
