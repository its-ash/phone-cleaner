import 'package:flutter/material.dart';
import 'package:theme/theme.dart';

import '../state/trim_controller.dart';
import 'benchmark_screen.dart';
import 'clutter_screen.dart';

class StorageTab extends StatelessWidget {
  const StorageTab({super.key, required this.controller});

  final TrimController controller;

  void _openClutter(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => UiScaffold(
          appBar: const UiAppBar(title: 'Files & Clutter'),
          padding: EdgeInsets.zero,
          body: CleanScreen(controller: controller),
        ),
      ),
    );
  }

  void _openBenchmark(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => UiScaffold(
          appBar: const UiAppBar(title: 'UFS Speed Benchmark'),
          padding: EdgeInsets.zero,
          body: BenchmarkScreen(controller: controller),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final s = controller.storage;
        if (s == null) return const Center(child: UiSpinner());
        final health = s.ftlHealth;
        final text = context.text;
        return ListView(
          padding: const EdgeInsets.fromLTRB(UiSpace.page, UiSpace.sm, UiSpace.page, UiSpace.xxl),
          children: [
            UiCard(
              variant: UiCardVariant.filled,
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('${s.controller} · ${s.fsType}', style: text.titleMedium),
                      UiStatusPill(health.label, status: health.status),
                    ],
                  ),
                  const UiGap(UiSpace.lg),
                  UiGauge(
                    value: s.usedRatio,
                    status: health.status,
                    size: 204,
                    center: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('${(s.freeRatio * 100).toStringAsFixed(0)}%', style: text.displaySmall),
                        Text('free FTL space', style: text.bodySmall),
                      ],
                    ),
                  ),
                  const UiGap(UiSpace.md),
                  Text(
                    '${UiFormat.bytes(s.availableBytes)} free of ${UiFormat.bytes(s.totalBytes)}',
                    style: text.titleMedium,
                  ),
                  if (s.evictableCacheBytes > 0) ...[
                    const UiGap(UiSpace.xs),
                    Text(
                      '${UiFormat.bytes(s.evictableCacheBytes)} reclaimable OS app cache',
                      style: text.bodySmall,
                    ),
                  ],
                  const UiGap(UiSpace.lg),
                  UiButton(
                    'Optimize UFS & Compact Cache',
                    icon: Icons.bolt_rounded,
                    expand: true,
                    loading: controller.compacting,
                    onPressed: () async {
                      final freed = await controller.runCompaction();
                      if (!context.mounted) return;
                      context.showToast(
                        freed > 0
                            ? 'Reclaimed ${UiFormat.bytes(freed)} for UFS over-provisioning.'
                            : 'App caches already compact. Tap Clear System Cache for deep eviction.',
                        status: UiStatus.success,
                      );
                    },
                  ),
                ],
              ),
            ),
            const UiGap(UiSpace.lg),
            UiListGroup(
              header: 'Storage Cleaners & Tools',
              footer: 'UFS flash uses wear-leveling (FTL). Keeping 18%+ free headroom and evicting stale caches '
                  'eliminates write amplification without wasting NAND write life.',
              children: [
                UiListTile(
                  'Scan duplicates, APKs & residual junk',
                  subtitle: 'Clean leftover installers, empty folders & duplicate downloads',
                  icon: Icons.cleaning_services_rounded,
                  iconStatus: UiStatus.accent,
                  chevron: true,
                  onTap: () => _openClutter(context),
                ),
                UiListTile(
                  'Clear all app caches (System)',
                  subtitle: 'Opens Android\'s built-in system cache eviction dialog',
                  icon: Icons.auto_fix_high_rounded,
                  chevron: true,
                  onTap: controller.platform.openSystemCacheClear,
                ),
                UiListTile(
                  'UFS 4K Random IOPS & Speed Benchmark',
                  subtitle: controller.benchmark != null
                      ? 'Last: ${controller.benchmark!.seqReadMbps.toStringAsFixed(0)} MB/s read · ${controller.benchmark!.randReadIops} IOPS'
                      : 'Measure sequential throughput and 4K random IOPS',
                  icon: Icons.speed_rounded,
                  iconStatus: UiStatus.info,
                  chevron: true,
                  onTap: () => _openBenchmark(context),
                ),
                UiListTile(
                  'Android idle TRIM (fstrim) readiness',
                  subtitle: s.charging
                      ? 'Charging detected — leave phone idle so Android runs kernel fstrim'
                      : 'Plug into charger overnight so Android runs automatic block discard (fstrim)',
                  icon: Icons.battery_charging_full_rounded,
                  iconStatus: s.charging ? UiStatus.success : UiStatus.warning,
                ),
              ],
            ),
            const UiGap(UiSpace.lg),
            UiListGroup(
              header: 'UFS Partition Geometry',
              children: [
                UiListTile('Controller', icon: Icons.developer_board_rounded, value: s.controller),
                UiListTile('Filesystem', icon: Icons.account_tree_rounded, value: s.fsType),
                UiListTile('Page / Block size', icon: Icons.grid_view_rounded, value: '${s.blockSize} B'),
                UiListTile(
                  'Online discard mount',
                  icon: Icons.swap_horiz_rounded,
                  value: s.discardMounted ? 'Enabled' : 'Batch fstrim',
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}
