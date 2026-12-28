import 'package:flutter/material.dart';
import 'package:theme/theme.dart';

import '../state/trim_controller.dart';

class BenchmarkScreen extends StatelessWidget {
  const BenchmarkScreen({super.key, required this.controller});

  final TrimController controller;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final b = controller.benchmark;
        final prev = controller.previousBenchmark;
        return ListView(
          padding: const EdgeInsets.fromLTRB(UiSpace.page, UiSpace.sm, UiSpace.page, UiSpace.xxl),
          children: [
            UiCard(
              variant: UiCardVariant.filled,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('UFS I/O Benchmark', style: context.text.titleLarge),
                      if (b != null) UiStatusPill(b.tier, status: UiStatus.accent),
                    ],
                  ),
                  const UiGap(UiSpace.xs),
                  Text(
                    'Measures real hardware-synced sequential throughput (MB/s) and 4 KB random IOPS.',
                    style: context.text.bodySmall,
                  ),
                  const UiGap(UiSpace.lg),
                  UiButton(
                    b == null ? 'Run UFS Benchmark' : 'Run Again',
                    icon: Icons.speed_rounded,
                    expand: true,
                    loading: controller.benchmarking,
                    onPressed: controller.runBenchmark,
                  ),
                ],
              ),
            ),
            if (b != null) ...[
              const UiGap(UiSpace.lg),
              UiResponsiveGrid(
                minItemWidth: 150,
                children: [
                  UiStatCard(
                    label: 'Sequential Read',
                    value: '${b.seqReadMbps.toStringAsFixed(0)} MB/s',
                    icon: Icons.download_rounded,
                    delta: prev == null || prev.seqReadMbps <= 0
                        ? null
                        : ((b.seqReadMbps - prev.seqReadMbps) / prev.seqReadMbps) * 100,
                  ),
                  UiStatCard(
                    label: 'Sequential Write',
                    value: '${b.seqWriteMbps.toStringAsFixed(0)} MB/s',
                    icon: Icons.upload_rounded,
                    delta: prev == null || prev.seqWriteMbps <= 0
                        ? null
                        : ((b.seqWriteMbps - prev.seqWriteMbps) / prev.seqWriteMbps) * 100,
                  ),
                  UiStatCard(
                    label: '4K Random Read',
                    value: '${b.randReadIops} IOPS',
                    icon: Icons.bolt_rounded,
                  ),
                  UiStatCard(
                    label: '4K Random Write',
                    value: '${b.randWriteIops} IOPS',
                    icon: Icons.edit_note_rounded,
                  ),
                ],
              ),
              const UiGap(UiSpace.lg),
              UiCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Throughput Profile (MB/s)', style: context.text.titleMedium),
                    const UiGap(UiSpace.md),
                    UiBarChart(
                      labels: const ['Seq Read', 'Seq Write'],
                      series: [
                        UiChartSeries('Current', [b.seqReadMbps, b.seqWriteMbps]),
                        if (prev != null) UiChartSeries('Previous', [prev.seqReadMbps, prev.seqWriteMbps]),
                      ],
                      height: 180,
                    ),
                  ],
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}
