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

/// Android-only "a newer build is available" prompt. The app compares its own build number with update.json from the
/// `android-latest` GitHub release and, if newer, offers to open the APK link; Android's installer does the rest.
/// Updates install over the current app only when both builds are signed with the same key.
class UpdateService {
  static const manifestUrl =
      'https://github.com/siddharthasharma9537/GatiVani/releases/download/android-latest/update.json';
  static bool _checked = false;

  static Future<void> checkAndPrompt(BuildContext context) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android || _checked) return;
    _checked = true;
    try {
      final current = int.tryParse((await PackageInfo.fromPlatform()).buildNumber) ?? 0;
      final res = await http.get(Uri.parse(manifestUrl)).timeout(const Duration(seconds: 10));
      if (res.statusCode != 200) return;
      final info = UpdateInfo.parse(res.body);
      if (info == null || !info.isNewerThan(current) || !context.mounted) return;
      final go = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Update available'),
          content: Text('GatiVani ${info.version} (build ${info.build}) is ready to install.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Later')),
            TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Download')),
          ],
        ),
      );
      if (go == true) await launchUrl(Uri.parse(info.apkUrl), mode: LaunchMode.externalApplication);
    } catch (e) {
      debugPrint('Update check failed: $e');
    }
  }
}
