# Cleaner (package: sift / com.itsash.sift)

Unified offline phone cleaner combining **UFS Storage Optimization** (`Trim`), **Gallery Photo & Video Cleaner** (`Spruce`/`Tidy`), **SMS & MMS Inbox Cleaner** (`Cleaner`/`Sift`), and **RAM / zRAM Monitor**.

## Modules
- `lib/core/`, `lib/platform/trim_platform.dart`, `lib/state/trim_controller.dart`, `lib/screens/storage_tab.dart`, `clutter_screen.dart`, `benchmark_screen.dart`, `memory_tab.dart`: UFS FTL health, OS cache eviction, leftover APK/duplicate/temp scanner, 4K random IOPS benchmark, and `/proc/meminfo` RAM/zRAM monitor.
- `lib/media/`, `lib/widgets/`, `lib/screens/photos_tab.dart`, `photo_group_screen.dart`, `photo_delete_flow.dart` + `android/.../com/itsash/tidy/`: Duplicate, burst-similar, blurry, screenshot, messenger, and large-video gallery cleaner with 30-day Trash support.
- `lib/sms/`, `lib/screens/sms_tab.dart`, `category_screen.dart`, `delete_flow.dart` + `android/.../com/itsash/sift/`: On-device SMS/MMS categorizer and `ROLE_SMS` bulk deleter.

## Commands
- `make run` — run on connected device
- `make build` — build arm64 release APK
- `make deploy` — bump, build, tag, push, and publish GitHub release (`store.mk`)
