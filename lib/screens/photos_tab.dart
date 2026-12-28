import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:theme/theme.dart';

import '../media/media_platform.dart';
import '../media/tidy_store.dart';
import '../widgets/group_style.dart';
import 'photo_group_screen.dart';

class PhotosTab extends StatelessWidget {
  const PhotosTab({super.key, required this.store});

  final TidyStore store;

  Future<void> _allowFullAccess() async {
    final access = await store.requestAccess();
    if (access == MediaAccess.partial) await openAppSettings();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        switch (store.status) {
          case TidyStatus.loading:
            return const Center(child: UiSpinner(size: 28));
          case TidyStatus.needsPermission:
            return UiEmptyState(
              icon: Icons.photo_library_rounded,
              title: 'Allow gallery access',
              message:
                  'Cleaner scans your photos and videos locally to find duplicates, similar burst shots, blurry photos, screenshots and large videos.',
              action: UiButton('Allow access', icon: Icons.lock_open_rounded, onPressed: store.requestAccess),
            );
          case TidyStatus.permanentlyDenied:
            return const UiEmptyState(
              icon: Icons.no_photography_rounded,
              title: 'Gallery access is off',
              message: 'Turn on Photos and videos for Cleaner in Android settings, then come back.',
              action: UiButton('Open app settings', icon: Icons.open_in_new_rounded, onPressed: openAppSettings),
            );
          case TidyStatus.error:
            return UiErrorState(message: store.error ?? 'The scan failed.', onRetry: store.scan);
          case TidyStatus.idle:
          case TidyStatus.scanning:
          case TidyStatus.ready:
            return _dashboard(context);
        }
      },
    );
  }

  Widget _dashboard(BuildContext context) {
    final pad = UiContent.pagePadding(context);
    final scanning = store.status == TidyStatus.scanning;
    return ListView(
      padding: EdgeInsets.fromLTRB(pad, UiSpace.sm, pad, UiSpace.xxl),
      children: [
        if (store.partialAccess) ...[
          UiBanner(
            'Cleaner can only see the photos you selected. Allow all photos and videos for a complete scan.',
            status: UiStatus.warning,
            actionLabel: 'Allow all',
            onAction: _allowFullAccess,
          ),
          const UiGap(UiSpace.lg),
        ],
        _summaryCard(context),
        const UiGap(UiSpace.lg),
        if (scanning) _progress(context) else _scanButton(),
        const UiGap(UiSpace.lg),
        if (!scanning && store.status == TidyStatus.ready) _groups(context),
      ],
    );
  }

  Widget _summaryCard(BuildContext context) {
    final text = context.text;
    final colors = context.colors;
    final summary = store.summary;
    final device = store.device;
    final ready = store.status == TidyStatus.ready;
    return UiCard(
      variant: UiCardVariant.filled,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            ready ? UiFormat.bytes(summary.bytes) : '—',
            style: text.displaySmall?.copyWith(color: ready && summary.bytes > 0 ? colors.accent : colors.text),
          ),
          const UiGap(UiSpace.xs),
          Text(
            ready
                ? summary.count == 0
                    ? 'Nothing to clean up. Your gallery is spotless.'
                    : '${UiFormat.compact(summary.count)} gallery files you can clear'
                : 'Scan to find duplicate, blurry & large media in your gallery',
            style: text.bodyMedium?.copyWith(color: colors.textMuted),
          ),
          if (device != null && device.totalBytes > 0) ...[
            const UiGap(UiSpace.lg),
            UiProgressBar(device.usedFraction, label: 'Gallery storage', showPercent: true),
            const UiGap(UiSpace.xs),
            Text(
              '${UiFormat.bytes(device.usedBytes)} used of ${UiFormat.bytes(device.totalBytes)} · ${UiFormat.bytes(device.freeBytes)} free',
              style: text.bodySmall,
            ),
          ],
        ],
      ),
    );
  }

  Widget _scanButton() {
    final scanned = store.status == TidyStatus.ready;
    return UiButton(
      scanned ? 'Scan gallery again' : 'Scan gallery',
      icon: Icons.photo_filter_rounded,
      variant: scanned ? UiButtonVariant.soft : UiButtonVariant.primary,
      expand: true,
      onPressed: store.scan,
    );
  }

  Widget _progress(BuildContext context) {
    final p = store.progress;
    final (label, detail) = switch (p?.phase) {
      'analyzing' => ('Analysing photos', '${UiFormat.compact(p!.done)} of ${UiFormat.compact(p.total)}'),
      'hashing' =>
        ('Looking for duplicates', p!.total == 0 ? '' : '${UiFormat.compact(p.done)} of ${UiFormat.compact(p.total)}'),
      _ => ('Reading your gallery', ''),
    };
    return UiCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          UiProgressBar(
            p?.fraction,
            label: detail.isEmpty ? label : '$label · $detail',
            showPercent: p?.fraction != null,
          ),
          const UiGap(UiSpace.xs),
          Text(
            'The first scan of a big gallery takes a moment. Later scans only check new photos.',
            style: context.text.bodySmall,
          ),
          const UiGap(UiSpace.md),
          UiButton('Cancel', variant: UiButtonVariant.ghost, onPressed: store.cancelScan),
        ],
      ),
    );
  }

  Widget _groups(BuildContext context) {
    final groups = store.groups;
    if (groups.isEmpty) {
      return const UiEmptyState(
        icon: Icons.check_circle_rounded,
        title: 'Gallery is clean',
        message: 'No duplicates, blurry photos or oversized media found.',
        compact: true,
      );
    }
    return UiListGroup(
      header: 'Gallery Clutter',
      children: [
        for (final g in groups)
          UiListTile(
            g.kind.title,
            subtitle: '${g.summary} · ${g.kind.description}',
            icon: g.kind.icon,
            iconStatus: g.kind.status,
            value: UiFormat.bytes(g.reclaimableBytes),
            chevron: true,
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => GroupScreen(store: store, kind: g.kind)),
            ),
          ),
      ],
    );
  }
}
