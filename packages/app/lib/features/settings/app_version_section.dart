import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../design/tokens.dart';
import '../../services/update_service.dart';

/// Settings → App version: the installed version and build, and (Android, iOS) a Check for updates button.
class AppVersionSection extends StatefulWidget {
  const AppVersionSection({super.key, required this.p, required this.sectionLabel, required this.card});
  final GatiPalette p;
  final Widget Function(GatiPalette, String) sectionLabel;
  final Widget Function(GatiPalette, Widget) card;

  @override
  State<AppVersionSection> createState() => _AppVersionSectionState();
}

class _AppVersionSectionState extends State<AppVersionSection> {
  String _version = '';
  bool _checking = false;
  String? _status;

  @override
  void initState() {
    super.initState();
    PackageInfo.fromPlatform().then((i) {
      if (mounted) setState(() => _version = '${i.version} (build ${i.buildNumber})');
    });
  }

  Future<void> _check() async {
    setState(() {
      _checking = true;
      _status = null;
    });
    final r = await UpdateService.check();
    if (!mounted) return;
    setState(() {
      _checking = false;
      _status = r.latest == null
          ? "Couldn't check for updates. Try again later."
          : r.updateAvailable
              ? 'Version ${r.latest!.version} (build ${r.latest!.build}) is available.'
              : "You're on the latest version.";
    });
    if (r.updateAvailable) await UpdateService.showUpdateDialog(context, r.latest!);
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.p;
    final canCheck = !kIsWeb;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      widget.sectionLabel(p, 'App version'),
      widget.card(
        p,
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(_version.isEmpty ? 'Version …' : 'Version $_version', style: TextStyle(fontSize: 14.5, color: p.ink)),
            if (_status != null) ...[
              const SizedBox(height: 6),
              Text(_status!, style: TextStyle(fontSize: 12.5, color: p.muted)),
            ],
            if (canCheck) ...[
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerLeft,
                child: FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: kAccent, foregroundColor: kPaper),
                  onPressed: _checking ? null : _check,
                  child: _checking
                      ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: kPaper))
                      : const Text('Check for updates'),
                ),
              ),
            ],
          ]),
        ),
      ),
      const SizedBox(height: 20),
    ]);
  }
}
