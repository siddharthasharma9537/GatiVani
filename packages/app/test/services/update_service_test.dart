import 'package:flutter_test/flutter_test.dart';
import 'package:gativani_app/services/update_service.dart';

void main() {
  test('parses a valid manifest and compares build numbers', () {
    final u = UpdateInfo.parse('{"version":"2.0.1","build":3,"apk":"https://example.com/GatiVani.apk"}');
    expect(u, isNotNull);
    expect(u!.version, '2.0.1');
    expect(u.isNewerThan(2), true);
    expect(u.isNewerThan(3), false);
    expect(u.isNewerThan(4), false);
  });

  test('rejects malformed manifests and non-https links', () {
    expect(UpdateInfo.parse('not json'), isNull);
    expect(UpdateInfo.parse('{"build":3}'), isNull);
    expect(UpdateInfo.parse('{"build":"3","apk":"https://x/a.apk"}'), isNull);
    expect(UpdateInfo.parse('{"build":3,"apk":"http://x/a.apk"}'), isNull);
  });

  test('UpdateCheck reports an update only when the manifest is newer', () {
    const info = UpdateInfo(version: '2.1.1', build: 7, apkUrl: 'https://x/a.apk');
    expect(const UpdateCheck(currentVersion: '2.1.0', currentBuild: 6, latest: info).updateAvailable, true);
    expect(const UpdateCheck(currentVersion: '2.1.1', currentBuild: 7, latest: info).updateAvailable, false);
    expect(const UpdateCheck(currentVersion: '2.1.0', currentBuild: 6).updateAvailable, false);
  });
}
