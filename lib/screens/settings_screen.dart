import 'package:flutter/material.dart';
import 'package:theme/theme.dart';

import '../media/grouping_options.dart';
import '../media/tidy_settings.dart';
import '../media/tidy_store.dart';
import '../sms/inbox_store.dart';
import '../sms/role_state.dart';
import '../state/trim_controller.dart';
import 'rcs_card.dart';
import 'restricted_guide.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({
    super.key,
    required this.trimController,
    required this.photoStore,
    required this.smsStore,
  });

  final TrimController trimController;
  final TidyStore photoStore;
  final InboxStore smsStore;

  TidySettings get photoSettings => photoStore.settings;

  @override
  Widget build(BuildContext context) {
    return UiScaffold(
      appBar: const UiAppBar(title: 'Settings'),
      scrollable: true,
      body: ListenableBuilder(
        listenable: Listenable.merge([trimController, photoSettings, photoStore, smsStore]),
        builder: (context, _) {
          final canTrash = photoStore.device?.supportsTrash ?? false;
          final options = photoSettings.options;
          final isSelfSms = smsStore.defaultApp.isSelf;

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              UiListGroup(
                header: 'Storage & UFS Optimization',
                children: [
                  UiListTile(
                    'All-files access',
                    subtitle: trimController.hasStorageAccess
                        ? 'Granted — shared clutter and duplicate scanning enabled'
                        : 'Not granted — tap to allow shared storage scanning',
                    icon: Icons.folder_special_rounded,
                    chevron: true,
                    onTap: trimController.platform.requestStoragePermission,
                  ),
                  UiListTile(
                    'Android storage manager',
                    subtitle: 'Inspect per-app storage in system settings',
                    icon: Icons.storage_rounded,
                    chevron: true,
                    onTap: trimController.platform.openStorageSettings,
                  ),
                ],
              ),
              const UiGap(UiSpace.lg),
              UiListGroup(
                header: 'Gallery Cleaner',
                footer: 'Sensitivity changes apply immediately without rescanning.',
                children: [
                  UiSwitchTile(
                    'Move photos to Trash',
                    subtitle: canTrash ? 'Keeps deleted gallery items for 30 days' : 'Requires Android 11+',
                    icon: Icons.delete_sweep_rounded,
                    value: canTrash && photoSettings.moveToTrash,
                    onChanged: canTrash ? photoSettings.setMoveToTrash : null,
                  ),
                  UiListTile(
                    'Large videos threshold',
                    icon: Icons.movie_rounded,
                    value: _mb(options.largeVideoBytes),
                    chevron: true,
                    onTap: () => _pickLargeVideo(context),
                  ),
                  UiListTile(
                    'Similar photo sensitivity',
                    subtitle: 'Matches within ${_window(options.similarWindow)}',
                    icon: Icons.burst_mode_rounded,
                    value: options.similarity.label,
                    chevron: true,
                    onTap: () => _pickLevel(
                      context,
                      'Similar photo sensitivity',
                      options.similarity,
                      photoSettings.setSimilarity,
                    ),
                  ),
                  UiListTile(
                    'Blurry photo sensitivity',
                    icon: Icons.blur_on_rounded,
                    value: options.blurriness.label,
                    chevron: true,
                    onTap: () => _pickLevel(
                      context,
                      'Blur sensitivity',
                      options.blurriness,
                      photoSettings.setBlurriness,
                    ),
                  ),
                  UiListTile(
                    'Full gallery rescan',
                    icon: Icons.refresh_rounded,
                    chevron: true,
                    enabled: photoStore.status != TidyStatus.scanning,
                    onTap: () => _rescanPhotos(context),
                  ),
                ],
              ),
              const UiGap(UiSpace.lg),
              UiListGroup(
                header: 'SMS Cleaner & Default Role',
                footer: 'Android allows only the default SMS app to delete messages. Cleaner requests the role '
                    'only when deleting, then helps you switch right back.',
                children: [
                  UiListTile(
                    'Current default SMS app',
                    icon: Icons.sms_rounded,
                    iconStatus: isSelfSms ? UiStatus.warning : UiStatus.success,
                    value: isSelfSms ? 'Cleaner' : (smsStore.defaultApp.label ?? 'Unknown'),
                  ),
                  UiListTile(
                    'SMS role status',
                    subtitle: switch (smsStore.roleUi) {
                      SmsRoleUiState.defaultApp =>
                        'Cleaner holds the SMS role. Switch back to ${smsStore.previousName} after cleaning.',
                      SmsRoleUiState.notDefault => 'Not default — requested automatically when deleting.',
                      SmsRoleUiState.unavailable => 'This device has no SMS role.',
                    },
                    icon: Icons.verified_user_rounded,
                    value: smsStore.roleUi.title,
                  ),
                  UiListTile(
                    isSelfSms ? 'Switch back to ${smsStore.previousName}' : 'Default apps settings',
                    icon: Icons.swap_horiz_rounded,
                    chevron: true,
                    onTap: smsStore.restoreDefault,
                  ),
                ],
              ),
              const UiGap(UiSpace.lg),
              UiSection(
                title: 'SMS Restricted Settings Help',
                subtitle: 'If Android blocks SMS permissions on sideloaded apps, allow restricted settings.',
                child: RestrictedSettingsGuide(store: smsStore, showBanner: false),
              ),
              const UiGap(UiSpace.lg),
              RcsCard(store: smsStore),
              const UiGap(UiSpace.lg),
              const UiListGroup(
                header: 'Privacy',
                children: [
                  UiListTile(
                    '100% on-device cleaning',
                    subtitle: 'Storage, photos, SMS and RAM are analysed locally on your phone and never uploaded.',
                    icon: Icons.lock_rounded,
                    iconStatus: UiStatus.success,
                  ),
                ],
              ),
              const UiGap(UiSpace.lg),
              const UiAppearanceSection(),
              const UiGap(UiSpace.lg),
              const UiUpdateSection(storeId: 'phone-cleaner'),
            ],
          );
        },
      ),
    );
  }

  static String _mb(int bytes) {
    final mb = bytes ~/ GroupingOptions.megabyte;
    return mb >= 1000 ? '${mb ~/ 1000} GB' : '$mb MB';
  }

  static String _window(Duration d) => d.inMinutes == 1 ? '1 minute' : '${d.inMinutes} minutes';

  Future<void> _pickLargeVideo(BuildContext context) async {
    final mb = await UiActionSheet.show<int>(
      context,
      title: 'Large videos',
      message: 'Show videos at least this big',
      actions: [
        for (final v in TidySettings.largeVideoChoicesMb) UiSheetAction(_mb(v * GroupingOptions.megabyte), value: v),
      ],
    );
    if (mb != null) await photoSettings.setLargeVideoMb(mb);
  }

  Future<void> _pickLevel(
    BuildContext context,
    String title,
    Sensitivity current,
    Future<void> Function(Sensitivity) apply,
  ) async {
    final level = await UiActionSheet.show<Sensitivity>(
      context,
      title: title,
      actions: [
        for (final l in Sensitivity.values)
          UiSheetAction(l.label, value: l, icon: l == current ? Icons.check_rounded : null),
      ],
    );
    if (level != null) await apply(level);
  }

  Future<void> _rescanPhotos(BuildContext context) async {
    final ok = await UiDialog.confirm(
      context,
      title: 'Rescan all photos?',
      message: 'Cleaner clears its analysis cache and checks every photo again.',
      confirmLabel: 'Rescan',
      icon: Icons.refresh_rounded,
    );
    if (!ok || !context.mounted) return;
    Navigator.of(context).pop();
    await photoStore.scan(force: true);
  }
}
