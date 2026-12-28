import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/ufs_models.dart';
import '../platform/trim_platform.dart';

class TrimController extends ChangeNotifier {
  TrimController(this.platform, {this.prefs});

  final TrimPlatform platform;
  final SharedPreferences? prefs;

  StorageStats? storage;
  MemoryStats? memory;
  BenchmarkResult? benchmark;
  BenchmarkResult? previousBenchmark;
  List<ClutterItem> clutter = const [];
  final Set<String> selectedPaths = {};

  bool hasStorageAccess = false;
  bool compacting = false;
  bool scanningClutter = false;
  bool cleaning = false;
  bool benchmarking = false;
  int? lastFreedBytes;

  Future<void> init() async {
    _restoreBenchmark();
    await refresh();
  }

  void _restoreBenchmark() {
    final p = prefs;
    if (p == null) return;
    final sr = p.getDouble('trim.seqRead');
    if (sr != null) {
      benchmark = BenchmarkResult(
        seqReadMbps: sr,
        seqWriteMbps: p.getDouble('trim.seqWrite') ?? 0,
        randReadIops: p.getInt('trim.randRead') ?? 0,
        randWriteIops: p.getInt('trim.randWrite') ?? 0,
      );
    }
  }

  Future<void> refresh() async {
    try {
      final results = await Future.wait([
        platform.storageStats(),
        platform.memoryStats(),
        platform.hasStoragePermission(),
      ]);
      storage = results[0] as StorageStats;
      memory = results[1] as MemoryStats;
      hasStorageAccess = results[2] as bool;
      notifyListeners();
    } catch (_) {}
  }

  Future<int> runCompaction() async {
    if (compacting) return 0;
    compacting = true;
    notifyListeners();
    try {
      final freed = await platform.compactStorage();
      lastFreedBytes = freed;
      await refresh();
      return freed;
    } finally {
      compacting = false;
      notifyListeners();
    }
  }

  Future<void> scanClutter() async {
    if (scanningClutter) return;
    hasStorageAccess = await platform.hasStoragePermission();
    if (!hasStorageAccess) {
      notifyListeners();
      return;
    }
    scanningClutter = true;
    notifyListeners();
    try {
      final items = await platform.scanClutter();
      clutter = items;
      selectedPaths
        ..clear()
        ..addAll([
          for (final item in items)
            if (item.kind.safeDefault) item.path,
        ]);
    } finally {
      scanningClutter = false;
      notifyListeners();
    }
  }

  void togglePath(String path, bool selected) {
    selected ? selectedPaths.add(path) : selectedPaths.remove(path);
    notifyListeners();
  }

  void selectAllSafe() {
    selectedPaths
      ..clear()
      ..addAll([for (final i in clutter) if (i.kind.safeDefault) i.path]);
    notifyListeners();
  }

  int get selectedBytes =>
      clutter.where((i) => selectedPaths.contains(i.path)).fold(0, (sum, i) => sum + i.bytes);

  Future<int> deleteSelected() async {
    if (cleaning || selectedPaths.isEmpty) return 0;
    cleaning = true;
    notifyListeners();
    try {
      final targets = selectedPaths.toList();
      final freed = await platform.deletePaths(targets);
      clutter = [for (final i in clutter) if (!selectedPaths.contains(i.path)) i];
      selectedPaths.clear();
      await refresh();
      return freed;
    } finally {
      cleaning = false;
      notifyListeners();
    }
  }

  Future<void> runBenchmark() async {
    if (benchmarking) return;
    benchmarking = true;
    notifyListeners();
    try {
      final prev = benchmark;
      final res = await platform.benchmarkUfs();
      previousBenchmark = prev;
      benchmark = res;
      final p = prefs;
      if (p != null) {
        await p.setDouble('trim.seqRead', res.seqReadMbps);
        await p.setDouble('trim.seqWrite', res.seqWriteMbps);
        await p.setInt('trim.randRead', res.randReadIops);
        await p.setInt('trim.randWrite', res.randWriteIops);
      }
      await refresh();
    } finally {
      benchmarking = false;
      notifyListeners();
    }
  }
}
