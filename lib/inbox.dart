import 'package:flutter/material.dart';

import 'api.dart';
import 'push.dart';
import 'ui.dart';

String _when(int t) => hm(t);

IconData _icon(Map x) {
  if ((x['job'] as int? ?? 0) > 0) return Icons.cleaning_services;
  switch ('${x['open']}') {
    case 'clients':
      return Icons.apartment;
    case 'messages':
      return Icons.mark_email_unread_outlined;
    case 'receipts':
      return Icons.receipt_long;
    case 'planner':
      return Icons.event_note;
    case 'cleaners':
      return Icons.people;
  }
  return Icons.notifications;
}

/// One notification line; tapping it opens its job or page.
class NoticeTile extends StatelessWidget {
  const NoticeTile(this.x, {super.key, this.onTap});
  final Map x;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final isNew = x['new'] == true;
    return ListTile(
      dense: true,
      leading: CircleAvatar(backgroundColor: isNew ? kGold : Colors.grey.shade200, child: Icon(_icon(x), color: isNew ? Colors.white : kNavy, size: 20)),
      title: Text('${x['title']}', style: TextStyle(fontWeight: isNew ? FontWeight.w800 : FontWeight.w500)),
      subtitle: Text([if ('${x['body']}'.isNotEmpty) '${x['body']}', _when(x['t'] as int? ?? 0)].join('\n')),
      isThreeLine: '${x['body']}'.isNotEmpty,
      trailing: onTap == null ? null : const Icon(Icons.chevron_right),
      onTap: onTap,
    );
  }
}

/// 🔔 in the top bar with the number of unread notifications.
class InboxButton extends StatelessWidget {
  const InboxButton({super.key, required this.unread, required this.onClosed});
  final int unread;
  final VoidCallback onClosed;
  @override
  Widget build(BuildContext context) => IconButton(
        tooltip: L.t('الإشعارات', 'Notifications'),
        onPressed: () async {
          await Navigator.push(context, MaterialPageRoute(builder: (_) => const InboxPage()));
          onClosed();
        },
        icon: Badge(isLabelVisible: unread > 0, label: Text('$unread'), child: const Icon(Icons.notifications_outlined)),
      );
}

/// All notifications, newest first. Opening the page marks them read.
class InboxPage extends StatefulWidget {
  const InboxPage({super.key});
  @override
  State<InboxPage> createState() => _InboxPageState();
}

class _InboxPageState extends State<InboxPage> {
  List? _items;
  String? _err;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final d = await Api.i.get('inbox') as Map;
      if (mounted) setState(() => _items = (d['items'] as List?) ?? []);
      await Api.i.post('inbox', {});
    } catch (e) {
      if (mounted) setState(() => _err = '$e');
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(L.t('🔔 الإشعارات', '🔔 Notifications'))),
        body: _items == null
            ? Center(child: _err == null ? const CircularProgressIndicator() : Text(_err!))
            : RefreshIndicator(
                onRefresh: _load,
                child: _items!.isEmpty
                    ? ListView(children: [Empty(L.t('لا إشعارات بعد', 'No notifications yet'))])
                    : ListView.separated(
                        itemCount: _items!.length,
                        separatorBuilder: (_, _) => const Divider(height: 1),
                        itemBuilder: (_, i) {
                          final x = (_items![i] as Map);
                          final go = (x['job'] as int? ?? 0) > 0 || '${x['open'] ?? ''}'.isNotEmpty;
                          return NoticeTile(x, onTap: go ? () {
                            Navigator.pop(context);
                            Push.open({'job': '${x['job'] ?? ''}', 'open': '${x['open'] ?? ''}'});
                          } : null);
                        },
                      ),
              ),
      );
}

/// The notifications about one job, shown on the job page (they move with the job).
class JobNotices extends StatefulWidget {
  const JobNotices({super.key, required this.job});
  final int job;
  @override
  State<JobNotices> createState() => _JobNoticesState();
}

class _JobNoticesState extends State<JobNotices> {
  List _items = [];
  @override
  void initState() {
    super.initState();
    Api.i.get('inbox', {'job': '${widget.job}'}).then((d) {
      if (mounted) setState(() => _items = ((d as Map)['items'] as List?) ?? []);
    }).catchError((_) {});
  }

  @override
  Widget build(BuildContext context) {
    if (_items.isEmpty) return const SizedBox.shrink();
    return Card(
      margin: const EdgeInsets.fromLTRB(12, 6, 12, 6),
      child: ExpansionTile(
        leading: const Icon(Icons.notifications_outlined, color: kNavy),
        title: Text(L.t('🔔 إشعارات هذا الطلب (${_items.length})', '🔔 Notifications for this job (${_items.length})'), style: const TextStyle(fontWeight: FontWeight.w700)),
        children: [for (final x in _items) NoticeTile(x as Map)],
      ),
    );
  }
}

/// Cleaner: tick the offices she likes; their jobs come to her first.
class FavOfficesPage extends StatefulWidget {
  const FavOfficesPage({super.key, required this.offices, required this.chosen, required this.reload});
  final List offices;
  final List chosen;
  final Future<void> Function({bool quiet}) reload;
  @override
  State<FavOfficesPage> createState() => _FavOfficesPageState();
}

class _FavOfficesPageState extends State<FavOfficesPage> {
  late final Set<int> _on = {for (final x in widget.chosen) toInt(x)};
  bool _busy = false;

  Future<void> _toggle(int id, bool v) async {
    setState(() {
      v ? _on.add(id) : _on.remove(id);
      _busy = true;
    });
    try {
      await Api.i.post('cfav', {'ids': _on.join(',')});
      await widget.reload(quiet: true);
    } catch (e) {
      if (mounted) toast(context, '$e');
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => ListView(padding: const EdgeInsets.only(bottom: 30), children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            L.t('حدّد المكاتب المفضلة لك. شغلها يوصلك أولاً، وإذا ما عندها شغل يوصلك أي شغل ثاني متوفر.', 'Tick the offices you like to work for. Their jobs come to you first. When they have no work, you still get other jobs.'),
            style: const TextStyle(fontSize: 16),
          ),
        ),
        for (final o in widget.offices)
          CheckboxListTile(
            value: _on.contains(toInt(o['id'])),
            onChanged: _busy ? null : (v) => _toggle(toInt(o['id']), v ?? false),
            title: Text('${o['name']}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
            secondary: const Icon(Icons.apartment, color: kNavy),
          ),
      ]);
}
