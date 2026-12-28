import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:theme/theme.dart';

import '../media/tidy_store.dart';
import '../sms/inbox_store.dart';
import '../state/trim_controller.dart';
import 'memory_tab.dart';
import 'photos_tab.dart';
import 'settings_screen.dart';
import 'sms_tab.dart';
import 'storage_tab.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    required this.trimController,
    required this.photoStore,
    required this.smsStore,
  });

  final TrimController trimController;
  final TidyStore photoStore;
  final InboxStore smsStore;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  static const _navItems = [
    UiNavItem(Icons.storage_outlined, 'Storage', selectedIcon: Icons.storage_rounded),
    UiNavItem(Icons.photo_library_outlined, 'Photos', selectedIcon: Icons.photo_library_rounded),
    UiNavItem(Icons.sms_outlined, 'SMS', selectedIcon: Icons.sms_rounded),
    UiNavItem(Icons.memory_outlined, 'Memory', selectedIcon: Icons.memory_rounded),
  ];

  int _tab = 0;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    widget.photoStore.init();
    widget.smsStore.init();
    _lifecycle = AppLifecycleListener(onResume: _onResume);
  }

  Future<void> _onResume() async {
    await widget.trimController.refresh();
    await widget.photoStore.refreshDevice();
    await widget.smsStore.refreshDefaultApp();
    if (widget.smsStore.status == InboxStatus.needsPermission ||
        widget.smsStore.status == InboxStatus.permanentlyDenied) {
      if (await Permission.sms.isGranted) await widget.smsStore.load();
    }
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  void _refreshActiveTab() {
    switch (_tab) {
      case 0:
      case 3:
        widget.trimController.refresh();
      case 1:
        if (widget.photoStore.status != TidyStatus.scanning) {
          widget.photoStore.scan();
        }
      case 2:
        if (!widget.smsStore.deleting) {
          widget.smsStore.load();
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    final title = switch (_tab) {
      0 => 'Cleaner',
      1 => 'Photo Cleaner',
      2 => 'SMS Cleaner',
      _ => 'Memory',
    };

    return UiShell(
      items: _navItems,
      index: _tab,
      onChanged: (i) => setState(() => _tab = i),
      appBar: UiAppBar(
        title: title,
        actions: [
          UiIconButton(
            Icons.refresh_rounded,
            tooltip: 'Refresh',
            onPressed: _refreshActiveTab,
          ),
          UiIconButton(
            Icons.settings_rounded,
            tooltip: 'Settings',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => SettingsScreen(
                  trimController: widget.trimController,
                  photoStore: widget.photoStore,
                  smsStore: widget.smsStore,
                ),
              ),
            ),
          ),
        ],
      ),
      pages: [
        StorageTab(controller: widget.trimController),
        PhotosTab(store: widget.photoStore),
        SmsTab(store: widget.smsStore),
        MemoryScreen(controller: widget.trimController),
      ],
    );
  }
}
