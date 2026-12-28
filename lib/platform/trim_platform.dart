import 'package:flutter/services.dart';

import '../core/ufs_models.dart';

abstract class TrimPlatform {
  Future<StorageStats> storageStats();
  Future<MemoryStats> memoryStats();
  Future<int> compactStorage();
  Future<void> openSystemCacheClear();
  Future<void> openStorageSettings();
  Future<bool> hasStoragePermission();
  Future<void> requestStoragePermission();
  Future<List<ClutterItem>> scanClutter();
  Future<int> deletePaths(List<String> paths);
  Future<BenchmarkResult> benchmarkUfs();
}

class TrimChannel implements TrimPlatform {
  const TrimChannel();

  static const _ch = MethodChannel('com.itsash.trim/storage');

  @override
  Future<StorageStats> storageStats() async {
    final m = await _ch.invokeMapMethod<Object?, Object?>('storageStats');
    return StorageStats.fromMap(m ?? const {});
  }

  @override
  Future<MemoryStats> memoryStats() async {
    final m = await _ch.invokeMapMethod<Object?, Object?>('memoryStats');
    return MemoryStats.fromMap(m ?? const {});
  }

  @override
  Future<int> compactStorage() async {
    final m = await _ch.invokeMapMethod<Object?, Object?>('compactStorage');
    return (m?['freedBytes'] as num?)?.toInt() ?? 0;
  }

  @override
  Future<void> openSystemCacheClear() => _ch.invokeMethod<void>('openSystemCacheClear');

  @override
  Future<void> openStorageSettings() => _ch.invokeMethod<void>('openStorageSettings');

  @override
  Future<bool> hasStoragePermission() async => (await _ch.invokeMethod<bool>('hasStoragePermission')) ?? false;

  @override
  Future<void> requestStoragePermission() => _ch.invokeMethod<void>('requestStoragePermission');

  @override
  Future<List<ClutterItem>> scanClutter() async {
    final raw = await _ch.invokeListMethod<Map<Object?, Object?>>('scanClutter');
    return [for (final m in raw ?? const <Map<Object?, Object?>>[]) ClutterItem.fromMap(m)];
  }

  @override
  Future<int> deletePaths(List<String> paths) async =>
      (await _ch.invokeMethod<int>('deletePaths', {'paths': paths})) ?? 0;

  @override
  Future<BenchmarkResult> benchmarkUfs() async {
    final m = await _ch.invokeMapMethod<Object?, Object?>('benchmarkUfs');
    return BenchmarkResult.fromMap(m ?? const {});
  }
}
