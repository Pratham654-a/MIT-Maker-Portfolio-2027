import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../settings_service.dart';
import '../theme/vd_theme.dart';
import '../widgets/vd_widgets.dart';

class PrivacySecurityScreen extends StatefulWidget {
  const PrivacySecurityScreen({super.key, this.settingsService});

  final SettingsService? settingsService;

  @override
  State<PrivacySecurityScreen> createState() => _PrivacySecurityScreenState();
}

class _PrivacySecurityScreenState extends State<PrivacySecurityScreen> {
  AppSettings? _settings;
  bool _loading = true;
  bool _saving = false;
  String? _notice;
  VdTone _noticeTone = VdTone.primary;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
    });
    try {
      final settings =
          await (widget.settingsService ?? SettingsService.instance).load();
      if (!mounted) return;
      setState(() {
        _settings = settings;
        _loading = false;
        _notice = null;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _notice = 'Settings are unavailable in this context. No privacy preference was changed.';
        _noticeTone = VdTone.warning;
      });
    }
  }

  Future<void> _setHideDetails(bool value) async {
    final current = _settings;
    if (current == null || _saving) return;
    setState(() {
      _saving = true;
      _notice = null;
    });
    try {
      final updated = current.copyWith(hideNotificationDetails: value);
      await (widget.settingsService ?? SettingsService.instance).save(updated);
      if (!mounted) return;
      setState(() {
        _settings = updated;
        _saving = false;
        _notice = value ? 'Notification previews will hide case details.' : 'Notification previews may include the reminder text on your lock screen.';
        _noticeTone = value ? VdTone.success : VdTone.warning;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _notice = 'Could not save this privacy preference. Your previous setting is unchanged.';
        _noticeTone = VdTone.error;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final hideDetails = _settings?.hideNotificationDetails ?? true;
    return Scaffold(
      appBar: AppBar(title: const Text('Privacy & security')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 36),
        children: [
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: VdColors.lavenderSoft,
              borderRadius: BorderRadius.circular(VdRadii.cardLarge),
              border: Border.all(color: const Color(0xFFDCD3FF)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(
                      Icons.shield_outlined,
                      color: VdColors.primary,
                      size: 21,
                    ),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Privacy & security overview',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          color: VdColors.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  'A factual view of controls present in this build and controls that are not implemented. This page does not claim a security certification.',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ],
            ),
          ),
          if (_notice != null) ...[
            const SizedBox(height: 12),
            VdInfoBanner(message: _notice!, tone: _noticeTone),
          ],
          const SizedBox(height: 18),
          VdSectionHeader(
            title: 'Local controls',
            subtitle: 'Change safe preferences stored on this device',
          ),
          VdCard(
            child: _loading
                ? const VdLoadingState(message: 'Reading privacy preferences…')
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Hide notification details',
                              style: TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w700,
                                color: VdColors.textPrimary,
                              ),
                            ),
                            SizedBox(height: 3),
                            Text(
                              'Keep reminder text out of notification previews where the operating system supports it. Lock-screen behaviour still depends on device settings.',
                              style: TextStyle(
                                fontSize: 12.5,
                                height: 1.4,
                                color: VdColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      Switch(
                        key: const ValueKey('hideNotificationDetails'),
                        value: hideDetails,
                        onChanged: _settings == null || _saving
                            ? null
                            : _setHideDetails,
                      ),
                    ],
                  ),
          ),
          const SizedBox(height: 20),
          VdSectionHeader(
            title: 'Configured in this project',
            subtitle: 'Verified from repository configuration and source',
          ),
          const VdCard(
            child: Column(
              children: [
                _CheckRow(
                  title: 'Local SQLite workspace (schema V14)',
                  detail: 'Cases, fees, documents metadata, notes, diary entries and judicial twin records stay in the app-private database. There is no cloud sync or third-party analytics SDK in app code.',
                  status: 'Configured',
                  tone: VdTone.success,
                ),
                _CheckRow(
                  title: 'Android backup extraction disabled',
                  detail: 'The manifest sets allowBackup=false and fullBackupContent=false and declares data extraction rules. Device-level or debug access is outside this control.',
                  status: 'Configured',
                  tone: VdTone.success,
                ),
                _CheckRow(
                  title: 'No cleartext HTTP traffic',
                  detail: 'usesCleartextTraffic is false. The evaluation flavour manifest removes the Android INTERNET permission for debug/profile builds, and the app contains no live court API integration.',
                  status: 'Configured',
                  tone: VdTone.success,
                ),
                _CheckRow(
                  title: 'Vault path checks',
                  detail: 'Document access is limited to confirmed app-private vault files; sibling or missing files are rejected by the existing document-access guard.',
                  status: 'Configured',
                  tone: VdTone.success,
                ),
                _CheckRow(
                  title: 'Explicit microphone action',
                  detail: 'Speech capture starts only from the voice or assistant microphone action. Android system speech recognition is used; recognition behaviour and offline support depend on the device.',
                  status: 'Conditional',
                  tone: VdTone.warning,
                ),
                _CheckRow(
                  title: 'No runtime secret logging added',
                  detail: 'The Master C screens do not log records, amounts, names or tokens. Diary cleanup warnings omit file paths and record contents.',
                  status: 'Configured',
                  tone: VdTone.success,
                ),
                _CheckRow(
                  title: 'Destructive actions confirmed',
                  detail: 'Guided demo seeding and synthetic linking ask for explicit confirmation. Existing delete flows in legacy screens are unchanged to preserve their tested behaviour.',
                  status: 'Partial',
                  tone: VdTone.warning,
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          VdSectionHeader(
            title: 'Not implemented in this build',
            subtitle: 'Known limits that must not be represented as protected',
          ),
          const VdCard(
            child: Column(
              children: [
                _CheckRow(
                  title: 'Secure app lock or biometric gate',
                  detail: 'Anyone who can unlock the device and open the app can view local records. No PIN, password, biometric or session timeout lock exists.',
                  status: 'Not present',
                  tone: VdTone.error,
                ),
                _CheckRow(
                  title: 'Encrypted database or document vault',
                  detail: 'SQLite and vault files rely on the operating system app sandbox. No application-level SQLCipher encryption, key management or encrypted vault container is implemented.',
                  status: 'Not present',
                  tone: VdTone.error,
                ),
                _CheckRow(
                  title: 'Screenshot and recent-apps protection',
                  detail: 'Synthetic evaluation allows screenshots and recording. Other Android builds request FLAG_SECURE for the app window. Device behaviour remains unverified.',
                  status: 'Device check required',
                  tone: VdTone.warning,
                ),
                _CheckRow(
                  title: 'Remote wipe, device management or audit export',
                  detail: 'There is no remote revoke, MDM policy, tamper-evident security log or compliance reporting. The judicial reconciliation history is a functional audit trail, not a security log.',
                  status: 'Not present',
                  tone: VdTone.error,
                ),
                _CheckRow(
                  title: 'Legal compliance certification',
                  detail: 'No claim is made under the DPDP Act, Bar Council rules, court rules or any security standard. A qualified professional must review production use.',
                  status: 'Not claimed',
                  tone: VdTone.neutral,
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          const VdInfoBanner(
            title: 'Recommended deployment practice',
            message: 'Use a dedicated device with a strong screen lock and OS encryption, keep the evaluation build separate from real client data, and treat notifications as potentially visible on the lock screen.',
            icon: Icons.tips_and_updates_outlined,
          ),
        ],
      ),
    );
  }
}

class _CheckRow extends StatelessWidget {
  const _CheckRow({
    required this.title,
    required this.detail,
    required this.status,
    required this.tone,
  });

  final String title;
  final String detail;
  final String status;
  final VdTone tone;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: VdColors.textPrimary,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              VdStatusBadge(label: status, tone: tone),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            detail,
            style: const TextStyle(
              fontSize: 12.5,
              height: 1.4,
              color: VdColors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}
