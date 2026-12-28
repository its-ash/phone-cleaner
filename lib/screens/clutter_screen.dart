import 'package:flutter/material.dart';
import 'package:theme/theme.dart';

import '../core/ufs_models.dart';
import '../state/trim_controller.dart';

class CleanScreen extends StatelessWidget {
  const CleanScreen({super.key, required this.controller});

  final TrimController controller;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        if (!controller.hasStorageAccess) {
          return UiEmptyState(
            icon: Icons.folder_open_rounded,
            title: 'Allow storage access to scan clutter',
            message: 'Trim scans shared folders locally for leftover APK installers, duplicate downloads, '
                'thumbnail caches, empty directories and temp files. Nothing leaves your phone.',
            action: UiButton(
              'Grant storage access',
              icon: Icons.security_rounded,
              onPressed: controller.platform.requestStoragePermission,
            ),
          );
        }
        if (controller.scanningClutter) {
          return const Center(child: UiSpinner());
        }
        final items = controller.clutter;
        if (items.isEmpty) {
          return UiEmptyState(
            icon: Icons.check_circle_outline_rounded,
            title: 'Ready to scan shared storage',
            message: 'Find duplicate files, old APK packages, empty directories and temporary cache files.',
            action: UiButton('Scan storage', icon: Icons.search_rounded, onPressed: controller.scanClutter),
          );
        }

        final grouped = <ClutterKind, List<ClutterItem>>{};
        for (final item in items) {
          (grouped[item.kind] ??= []).add(item);
        }

        return Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(UiSpace.page, UiSpace.sm, UiSpace.page, UiSpace.lg),
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: UiButton(
                          'Rescan',
                          icon: Icons.refresh_rounded,
                          variant: UiButtonVariant.soft,
                          onPressed: controller.scanClutter,
                        ),
                      ),
                      const UiGap(UiSpace.sm),
                      UiButton(
                        'Select safe',
                        variant: UiButtonVariant.secondary,
                        onPressed: controller.selectAllSafe,
                      ),
                    ],
                  ),
                  const UiGap(UiSpace.lg),
                  for (final kind in ClutterKind.values)
                    if (grouped[kind] != null) ...[
                      UiListGroup(
                        header: '${kind.label} (${grouped[kind]!.length})',
                        children: [
                          for (final item in grouped[kind]!)
                            UiCheckboxTile(
                              item.name,
                              subtitle: '${UiFormat.bytes(item.bytes)} · ${item.path.replaceFirst('/storage/emulated/0/', '')}',
                              value: controller.selectedPaths.contains(item.path),
                              onChanged: (v) => controller.togglePath(item.path, v ?? false),
                            ),
                        ],
                      ),
                      const UiGap(UiSpace.lg),
                    ],
                ],
              ),
            ),
            UiBottomBar(
              children: [
                Expanded(
                  child: UiButton(
                    controller.selectedPaths.isEmpty
                        ? 'Select items to clean'
                        : 'Clean ${controller.selectedPaths.length} items (${UiFormat.bytes(controller.selectedBytes)})',
                    icon: Icons.delete_sweep_rounded,
                    loading: controller.cleaning,
                    onPressed: controller.selectedPaths.isEmpty
                        ? null
                        : () async {
                            final ok = await UiDialog.confirm(
                              context,
                              title: 'Delete ${controller.selectedPaths.length} items?',
                              message: 'This permanently frees ${UiFormat.bytes(controller.selectedBytes)} from storage.',
                              confirmLabel: 'Delete',
                              destructive: true,
                            );
                            if (!ok) return;
                            final freed = await controller.deleteSelected();
                            if (!context.mounted) return;
                            context.showToast('Freed ${UiFormat.bytes(freed)}.', status: UiStatus.success);
                          },
                  ),
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}
