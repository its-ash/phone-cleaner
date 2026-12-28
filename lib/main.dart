import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:theme/theme.dart';

import 'media/media_platform.dart';
import 'media/tidy_settings.dart';
import 'media/tidy_store.dart';
import 'platform/trim_platform.dart';
import 'screens/home_screen.dart';
import 'sms/inbox_store.dart';
import 'state/trim_controller.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();
  final trimController = TrimController(const TrimChannel(), prefs: prefs);
  await trimController.init();
  final photoStore = TidyStore(platform: ChannelMediaPlatform(), settings: TidySettings());
  final smsStore = InboxStore();
  runApp(
    CleanerApp(
      trimController: trimController,
      photoStore: photoStore,
      smsStore: smsStore,
    ),
  );
}

class CleanerApp extends StatelessWidget {
  const CleanerApp({
    super.key,
    required this.trimController,
    required this.photoStore,
    required this.smsStore,
  });

  final TrimController trimController;
  final TidyStore photoStore;
  final InboxStore smsStore;

  @override
  Widget build(BuildContext context) {
    return UiApp(
      title: 'Cleaner',
      home: HomeScreen(
        trimController: trimController,
        photoStore: photoStore,
        smsStore: smsStore,
      ),
    );
  }
}
