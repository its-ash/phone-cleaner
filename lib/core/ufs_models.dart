import 'package:theme/theme.dart';

enum FtlHealth {
  healthy('Optimal FTL headroom', UiStatus.success),
  moderate('Moderate FTL pressure', UiStatus.warning),
  throttled('Write-amplification risk', UiStatus.danger);

  const FtlHealth(this.label, this.status);
  final String label;
  final UiStatus status;
}

FtlHealth evaluateFtlHealth(double freeRatio) {
  if (freeRatio >= 0.18) return FtlHealth.healthy;
  if (freeRatio >= 0.10) return FtlHealth.moderate;
  return FtlHealth.throttled;
}

String classifyStorageTier(double seqReadMbps, int randReadIops) {
  if (seqReadMbps >= 1400 || randReadIops >= 40000) return 'UFS 4.0 class';
  if (seqReadMbps >= 750 || randReadIops >= 22000) return 'UFS 3.1 class';
  if (seqReadMbps >= 340 || randReadIops >= 8000) return 'UFS 2.2 / 2.1 class';
  return 'eMMC 5.1 / Entry Flash';
}

class StorageStats {
  const StorageStats({
    required this.totalBytes,
    required this.availableBytes,
    required this.usedBytes,
    required this.evictableCacheBytes,
    required this.blockSize,
    required this.fsType,
    required this.discardMounted,
    required this.controller,
    required this.charging,
  });

  final int totalBytes;
  final int availableBytes;
  final int usedBytes;
  final int evictableCacheBytes;
  final int blockSize;
  final String fsType;
  final bool discardMounted;
  final String controller;
  final bool charging;

  double get usedRatio => totalBytes <= 0 ? 0 : (usedBytes / totalBytes).clamp(0.0, 1.0);
  double get freeRatio => totalBytes <= 0 ? 0 : (availableBytes / totalBytes).clamp(0.0, 1.0);
  FtlHealth get ftlHealth => evaluateFtlHealth(freeRatio);

  factory StorageStats.fromMap(Map<Object?, Object?> m) => StorageStats(
    totalBytes: (m['totalBytes'] as num?)?.toInt() ?? 0,
    availableBytes: (m['availableBytes'] as num?)?.toInt() ?? 0,
    usedBytes: (m['usedBytes'] as num?)?.toInt() ?? 0,
    evictableCacheBytes: (m['evictableCacheBytes'] as num?)?.toInt() ?? 0,
    blockSize: (m['blockSize'] as num?)?.toInt() ?? 4096,
    fsType: (m['fsType'] as String?) ?? 'F2FS',
    discardMounted: (m['discardMounted'] as bool?) ?? false,
    controller: (m['controller'] as String?) ?? 'UFS',
    charging: (m['charging'] as bool?) ?? false,
  );
}

class MemoryStats {
  const MemoryStats({
    required this.totalBytes,
    required this.availableBytes,
    required this.thresholdBytes,
    required this.lowMemory,
    required this.cachedBytes,
    required this.buffersBytes,
    required this.dirtyBytes,
    required this.swapTotalBytes,
    required this.swapFreeBytes,
  });

  final int totalBytes;
  final int availableBytes;
  final int thresholdBytes;
  final bool lowMemory;
  final int cachedBytes;
  final int buffersBytes;
  final int dirtyBytes;
  final int swapTotalBytes;
  final int swapFreeBytes;

  int get usedBytes => (totalBytes - availableBytes).clamp(0, totalBytes);
  int get swapUsedBytes => (swapTotalBytes - swapFreeBytes).clamp(0, swapTotalBytes);
  double get usedRatio => totalBytes <= 0 ? 0 : (usedBytes / totalBytes).clamp(0.0, 1.0);
  double get swapUsedRatio => swapTotalBytes <= 0 ? 0 : (swapUsedBytes / swapTotalBytes).clamp(0.0, 1.0);

  factory MemoryStats.fromMap(Map<Object?, Object?> m) => MemoryStats(
    totalBytes: (m['totalBytes'] as num?)?.toInt() ?? 0,
    availableBytes: (m['availableBytes'] as num?)?.toInt() ?? 0,
    thresholdBytes: (m['thresholdBytes'] as num?)?.toInt() ?? 0,
    lowMemory: (m['lowMemory'] as bool?) ?? false,
    cachedBytes: (m['cachedBytes'] as num?)?.toInt() ?? 0,
    buffersBytes: (m['buffersBytes'] as num?)?.toInt() ?? 0,
    dirtyBytes: (m['dirtyBytes'] as num?)?.toInt() ?? 0,
    swapTotalBytes: (m['swapTotalBytes'] as num?)?.toInt() ?? 0,
    swapFreeBytes: (m['swapFreeBytes'] as num?)?.toInt() ?? 0,
  );
}

class BenchmarkResult {
  const BenchmarkResult({
    required this.seqReadMbps,
    required this.seqWriteMbps,
    required this.randReadIops,
    required this.randWriteIops,
  });

  final double seqReadMbps;
  final double seqWriteMbps;
  final int randReadIops;
  final int randWriteIops;

  String get tier => classifyStorageTier(seqReadMbps, randReadIops);

  factory BenchmarkResult.fromMap(Map<Object?, Object?> m) => BenchmarkResult(
    seqReadMbps: (m['seqReadMbps'] as num?)?.toDouble() ?? 0,
    seqWriteMbps: (m['seqWriteMbps'] as num?)?.toDouble() ?? 0,
    randReadIops: (m['randReadIops'] as num?)?.toInt() ?? 0,
    randWriteIops: (m['randWriteIops'] as num?)?.toInt() ?? 0,
  );
}

enum ClutterKind {
  apk('APK installers', true),
  temp('Temp, logs & thumbnails', true),
  duplicate('Duplicate files', true),
  empty('Empty folders', true),
  large('Large files (50 MB+)', false);

  const ClutterKind(this.label, this.safeDefault);
  final String label;
  final bool safeDefault;

  static ClutterKind parse(String raw) => switch (raw) {
    'apk' => ClutterKind.apk,
    'temp' => ClutterKind.temp,
    'duplicate' => ClutterKind.duplicate,
    'empty' => ClutterKind.empty,
    _ => ClutterKind.large,
  };
}

class ClutterItem {
  const ClutterItem({
    required this.path,
    required this.name,
    required this.bytes,
    required this.kind,
  });

  final String path;
  final String name;
  final int bytes;
  final ClutterKind kind;

  factory ClutterItem.fromMap(Map<Object?, Object?> m) => ClutterItem(
    path: (m['path'] as String?) ?? '',
    name: (m['name'] as String?) ?? '',
    bytes: (m['bytes'] as num?)?.toInt() ?? 0,
    kind: ClutterKind.parse((m['kind'] as String?) ?? 'temp'),
  );
}
