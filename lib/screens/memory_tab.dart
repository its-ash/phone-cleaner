import 'package:flutter/material.dart';
import 'package:theme/theme.dart';

import '../state/trim_controller.dart';

class MemoryScreen extends StatelessWidget {
  const MemoryScreen({super.key, required this.controller});

  final TrimController controller;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final m = controller.memory;
        if (m == null) return const Center(child: UiSpinner());
        final status = m.lowMemory
            ? UiStatus.danger
            : m.usedRatio > 0.85
                ? UiStatus.warning
                : UiStatus.success;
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
                      Text('System RAM', style: context.text.titleMedium),
                      UiStatusPill(m.lowMemory ? 'Low memory' : 'Healthy', status: status),
                    ],
                  ),
                  const UiGap(UiSpace.lg),
                  UiGauge(
                    value: m.usedRatio,
                    status: status,
                    size: 200,
                    center: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('${(m.usedRatio * 100).toStringAsFixed(0)}%', style: context.text.displaySmall),
                        Text('in use', style: context.text.bodySmall),
                      ],
                    ),
                  ),
                  const UiGap(UiSpace.md),
                  Text(
                    '${UiFormat.bytes(m.availableBytes)} available of ${UiFormat.bytes(m.totalBytes)}',
                    style: context.text.titleMedium,
                  ),
                ],
              ),
            ),
            const UiGap(UiSpace.lg),
            if (m.swapTotalBytes > 0) ...[
              UiCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('zRAM Compressed Swap', style: context.text.titleMedium),
                    const UiGap(UiSpace.xs),
                    Text(
                      '${UiFormat.bytes(m.swapUsedBytes)} used of ${UiFormat.bytes(m.swapTotalBytes)}',
                      style: context.text.bodySmall,
                    ),
                    const UiGap(UiSpace.md),
                    UiProgressBar(m.swapUsedRatio),
                  ],
                ),
              ),
              const UiGap(UiSpace.lg),
            ],
            UiListGroup(
              header: 'Kernel Memory Breakdown (/proc/meminfo)',
              children: [
                UiListTile('Active & apps', icon: Icons.apps_rounded, value: UiFormat.bytes(m.usedBytes)),
                UiListTile('Available immediately', icon: Icons.check_circle_rounded, value: UiFormat.bytes(m.availableBytes)),
                UiListTile('Page cache (reclaimable)', icon: Icons.cached_rounded, value: UiFormat.bytes(m.cachedBytes)),
                UiListTile('Kernel buffers', icon: Icons.layers_rounded, value: UiFormat.bytes(m.buffersBytes)),
                UiListTile('Dirty writeback', icon: Icons.save_rounded, value: UiFormat.bytes(m.dirtyBytes)),
                UiListTile('LMK low-memory threshold', icon: Icons.warning_amber_rounded, value: UiFormat.bytes(m.thresholdBytes)),
              ],
            ),
          ],
        );
      },
    );
  }
}
