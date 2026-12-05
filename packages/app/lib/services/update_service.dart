import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

/// What the update manifest (update.json, published by CI next to the APK) says is the newest Android build.
class UpdateInfo {
  const UpdateInfo({required this.version, required this.build, required this.apkUrl});
  final String version;
  final int build;
  final String apkUrl;

  /// Null when [json] is not a valid manifest.
  static UpdateInfo? parse(String json) {
    try {
      final m = jsonDecode(json) as Map<String, dynamic>;
      final build = m['build'];
      final apk = m['apk'];
      if (build is! int || apk is! String || !apk.startsWith('https://')) return null;
      return UpdateInfo(version: '${m['version'] ?? ''}', build: build, apkUrl: apk);
    } catch (_) {
      return null;
    }
  }

  bool isNewerThan(int currentBuild) => build > currentBuild;
}

/// Result of comparing the installed build with update.json. [latest] is null when the manifest could not be read.
class UpdateCheck {
  const UpdateCheck({required this.currentVersion, required this.currentBuild, this.latest});
  final String currentVersion;
  final int currentBuild;
  final UpdateInfo? latest;

  bool get updateAvailable => latest != null && latest!.isNewerThan(currentBuild);
}

/// "A newer build is available" check, used at launch (Android) and by Settings → Check for updates (Android and iOS).
/// The app compares its own build number with update.json from the `android-latest` GitHub release. On Android it
/// offers to open the APK link and Android's installer does the rest (it installs over the current app only when both
/// builds are signed with the same key). iOS cannot install its own update: it only reports that a newer build exists.
class UpdateService {
  static const manifestUrl =
      'https://github.com/siddharthasharma9537/GatiVani/releases/download/android-latest/update.json';
  static bool _checked = false;

  static bool get _isAndroid => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// Installed version and, if reachable, the newest published one.
  static Future<UpdateCheck> check() async {
    final pkg = await PackageInfo.fromPlatform();
    UpdateInfo? latest;
    try {
      final res = await http.get(Uri.parse(manifestUrl)).timeout(const Duration(seconds: 10));
      if (res.statusCode == 200) latest = UpdateInfo.parse(res.body);
    } catch (e) {
      debugPrint('Update check failed: $e');
    }
    return UpdateCheck(currentVersion: pkg.version, currentBuild: int.tryParse(pkg.buildNumber) ?? 0, latest: latest);
  }

  /// Launch check: Android only, once per launch, silent unless a newer build exists.
  static Future<void> checkAndPrompt(BuildContext context) async {
    if (!_isAndroid || _checked) return;
    _checked = true;
    final r = await check();
    if (r.updateAvailable && context.mounted) await showUpdateDialog(context, r.latest!);
  }

  /// "Update available" dialog. Android offers the download; other platforms say how to get the new build.
  static Future<void> showUpdateDialog(BuildContext context, UpdateInfo info) async {
    final android = _isAndroid;
    final go = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Update available'),
        content: Text(android
            ? 'GatiVani ${info.version} (build ${info.build}) is ready to install.'
            : 'GatiVani ${info.version} (build ${info.build}) is available. Install the new build the same way you installed this one (TestFlight or your sideloading tool).'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(android ? 'Later' : 'OK')),
          if (android) TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Download')),
        ],
      ),
    );
    if (go == true) await launchUrl(Uri.parse(info.apkUrl), mode: LaunchMode.externalApplication);
  }
}
