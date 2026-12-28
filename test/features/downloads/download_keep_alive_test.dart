import 'package:anymusic/domain/repositories/download_repository.dart';
import 'package:anymusic/features/downloads/downloads_controller.dart';
import 'package:anymusic/features/downloads/lifecycle/download_keep_alive.dart';
import 'package:flutter_test/flutter_test.dart';

SongDownloadState _running(int received) => SongDownloadState(
  SongDownloadStatus.downloading,
  null,
  DownloadProgress(receivedBytes: received, totalBytes: 100),
);

void main() {
  test('notification de téléchargement', () {
    expect(downloadNotice(const DownloadsState()), isNull);
    expect(
      downloadNotice(
        const DownloadsState(
          songStates: {'a': SongDownloadState(SongDownloadStatus.downloaded)},
        ),
      ),
      isNull,
    );
    expect(downloadNotice(DownloadsState(songStates: {'a': _running(43)})), (
      text: '1 titre',
      percent: 40,
    ));
    expect(
      downloadNotice(
        DownloadsState(
          queue: const DownloadQueueState(done: 1, total: 4, currentId: 'b'),
          songStates: {'b': _running(50)},
        ),
      ),
      (text: 'Titre 2 sur 4', percent: 35),
    );
    expect(
      downloadNotice(
        const DownloadsState(queue: DownloadQueueState(done: 4, total: 4)),
      ),
      (text: 'Titre 4 sur 4', percent: 100),
    );
  });
}
