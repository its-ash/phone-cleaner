import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:theme/theme.dart';

import '../sms/categorizer.dart';
import '../sms/inbox_store.dart';
import '../sms/role_state.dart';
import '../sms/sms_message.dart';
import 'category_screen.dart';
import 'delete_flow.dart';
import 'rcs_card.dart';
import 'restricted_guide.dart';

class SmsTab extends StatelessWidget {
  const SmsTab({super.key, required this.store});

  final InboxStore store;

  void _openCategory(BuildContext context, SmsCategory c) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => CategoryScreen(store: store, category: c)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final ready = store.status == InboxStatus.ready && store.total > 0;
        return Column(
          children: [
            Expanded(child: _body(context)),
            if (ready) _bottomBar(context),
          ],
        );
      },
    );
  }

  Widget _body(BuildContext context) {
    switch (store.status) {
      case InboxStatus.loading:
        return const Center(child: UiSpinner(size: 28));
      case InboxStatus.needsPermission:
        if (store.restrictedSuspected) return _restrictedBody(context);
        return UiEmptyState(
          icon: Icons.sms_rounded,
          title: 'Allow SMS access',
          message: 'Cleaner reads your SMS inbox locally to sort OTPs, promos and alerts into categories.',
          action: UiButton('Allow access', icon: Icons.lock_open_rounded, onPressed: store.requestPermission),
        );
      case InboxStatus.permanentlyDenied:
        if (store.restrictedSuspected || store.role.sdk >= restrictedSettingsMinSdk) return _restrictedBody(context);
        return const UiEmptyState(
          icon: Icons.sms_failed_rounded,
          title: 'SMS access is off',
          message: 'Turn on the SMS permission for Cleaner in Android settings, then come back.',
          action: UiButton('Open app settings', icon: Icons.open_in_new_rounded, onPressed: openAppSettings),
        );
      case InboxStatus.error:
        return UiErrorState(message: store.error ?? 'Could not read the inbox.', onRetry: store.load);
      case InboxStatus.ready:
        return _categoryList(context);
    }
  }

  Widget _restrictedBody(BuildContext context) {
    return ListView(
      padding: EdgeInsets.all(UiContent.pagePadding(context)),
      children: [
        Text('SMS access is blocked', style: context.text.headlineSmall),
        const UiGap(UiSpace.sm),
        RestrictedSettingsGuide(store: store),
      ],
    );
  }

  Widget _categoryList(BuildContext context) {
    final text = context.text;
    final colors = context.colors;
    final pad = UiContent.pagePadding(context);
    return ListView(
      padding: EdgeInsets.fromLTRB(pad, UiSpace.sm, pad, UiSpace.xl),
      children: [
        if (store.defaultApp.isSelf) ...[
          UiBanner(
            'Cleaner is currently your default SMS app. Switch back to ${store.previousName} when you finish deleting.',
            status: UiStatus.warning,
            actionLabel: 'Switch back',
            onAction: store.restoreDefault,
          ),
          const UiGap(UiSpace.lg),
        ],
        if (store.lastSummary != null) ...[
          RcsCard(store: store, summary: store.lastSummary!.message, onDismiss: store.dismissSummary),
          const UiGap(UiSpace.lg),
        ],
        Text('${store.total} messages', style: text.headlineSmall),
        const UiGap(UiSpace.xs),
        Text(
          'Sorted on-device into ${store.categories.length} categories. Tick a category to select all of it, or open it to pick individual texts.',
          style: text.bodyMedium?.copyWith(color: colors.textMuted),
        ),
        const UiGap(UiSpace.md),
        UiChoiceChips<MessageFilter>(
          options: [for (final f in MessageFilter.values) UiChoice(f, f.label)],
          value: store.filter,
          scrollable: true,
          onChanged: store.setFilter,
        ),
        const UiGap(UiSpace.lg),
        if (store.total == 0)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: UiSpace.xl),
            child: UiEmptyState(
              icon: Icons.mark_email_read_rounded,
              title: 'Nothing here',
              message: 'There are no messages to clean up in this view.',
            ),
          )
        else ...[
          UiListGroup(
            header: 'Categories',
            children: [
              for (final c in store.categories) _categoryTile(context, c),
            ],
          ),
          const UiGap(UiSpace.lg),
          UiButton(
            'Delete everything shown',
            icon: Icons.delete_forever_rounded,
            variant: UiButtonVariant.danger,
            loading: store.deleting,
            onPressed: () => confirmDeleteShown(context, store),
          ),
        ],
      ],
    );
  }

  Widget _categoryTile(BuildContext context, SmsCategory c) {
    final list = store.inCategory(c);
    final picked = store.selectedIn(c);
    return UiListTile(
      c.label,
      subtitle: picked == 0 ? c.description : '$picked of ${list.length} selected',
      leading: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          UiCheckbox(store.selectionState(list), tristate: true, onChanged: (_) => store.toggleAll(list)),
          const UiGap(UiSpace.sm),
          UiIconBox(c.icon, status: c.status),
        ],
      ),
      value: '${list.length}',
      chevron: true,
      onTap: () => _openCategory(context, c),
    );
  }

  Widget _bottomBar(BuildContext context) {
    final all = store.selectionState(store.messages);
    final n = store.selectedCount;
    return UiBottomBar(
      children: [
        UiCheckbox(all, tristate: true, label: 'Select all', onChanged: (_) => store.toggleAll(store.messages)),
        UiButton(
          n == 0 ? 'Delete' : 'Delete $n',
          icon: Icons.delete_rounded,
          variant: UiButtonVariant.danger,
          loading: store.deleting,
          onPressed: n == 0 ? null : () => confirmAndDelete(context, store, store.selected.toList()),
        ),
      ],
    );
  }
}
