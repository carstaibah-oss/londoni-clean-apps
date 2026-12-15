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

/// Manager: this month's money — what clients paid, what cleaners cost, what is left.
class ProfitPage extends StatefulWidget {
  const ProfitPage({super.key});
  @override
  State<ProfitPage> createState() => _ProfitPageState();
}

class _ProfitPageState extends State<ProfitPage> {
  DateTime _m = DateTime(DateTime.now().year, DateTime.now().month);
  Map? _p;
  String? _err;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _p = null);
    try {
      final key = '${_m.year}-${_m.month.toString().padLeft(2, '0')}';
      final d = await Api.i.get('profit', {'month': key}) as Map;
      if (mounted) setState(() => _p = d);
    } catch (e) {
      if (mounted) setState(() => _err = '$e');
    }
  }

  String _f(dynamic x) => '£${((x as num?) ?? 0).toStringAsFixed(2)}';

  @override
  Widget build(BuildContext context) {
    final p = _p;
    Widget row(String a, String b, {bool big = false}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(children: [Expanded(child: Text(a, style: TextStyle(fontSize: big ? 18 : 15, fontWeight: big ? FontWeight.w800 : FontWeight.w400))), Text(b, style: TextStyle(fontSize: big ? 20 : 15, fontWeight: big ? FontWeight.w800 : FontWeight.w600, color: big ? Colors.green.shade800 : null))]),
        );
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(padding: const EdgeInsets.only(bottom: 30), children: [
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          IconButton(onPressed: () { _m = DateTime(_m.year, _m.month - 1); _load(); }, icon: const Icon(Icons.chevron_left)),
          Text('${_m.month}/${_m.year}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          IconButton(onPressed: () { _m = DateTime(_m.year, _m.month + 1); _load(); }, icon: const Icon(Icons.chevron_right)),
        ]),
        if (p == null)
          Padding(padding: const EdgeInsets.all(30), child: Center(child: _err == null ? const CircularProgressIndicator() : Text(_err!)))
        else ...[
          Section(L.t('الحساب', 'Summary'), [
            row(L.t('أعمال منتهية', 'Finished jobs'), '${p['jobs']}'),
            row(L.t('دفع العملاء', 'Clients paid'), _f(p['income'])),
            row(L.t('منها رسوم المستعجل', '… urgent / ASAP extra'), _f(p['extra'])),
            row(L.t('المنظفون', 'Cleaners'), '− ${_f(p['cleaners'])}'),
            row(L.t('الرواتب', 'Salaries'), '− ${_f(p['salaries'])}'),
            row(L.t('أجور النقل', 'Travel fees'), '− ${_f(p['travel'])}'),
            row(L.t('الإيصالات', 'Receipts'), '− ${_f(p['receipts'])}'),
            const Divider(),
            row(L.t('ربحك', 'Your profit'), _f(p['profit']), big: true),
            if ((p['no_price'] as num? ?? 0) > 0) Text(L.t('⚠ ${p['no_price']} عمل بدون سعر: حدّد سعر العميل', '⚠ ${p['no_price']} job(s) have no price: set the client price'), style: const TextStyle(color: Colors.red)),
          ]),
          Section(L.t('حسب العميل', 'By client'), [
            if ((p['clients'] as List).isEmpty) Text(L.t('لا أعمال منتهية', 'No finished jobs')),
            for (final c in p['clients'] as List)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('${c['name']}', style: const TextStyle(fontWeight: FontWeight.w600)),
                subtitle: Text(L.t('${c['jobs']} عمل · دفع ${_f(c['income'])} · كلفة ${_f(c['cost'])}', '${c['jobs']} jobs · paid ${_f(c['income'])} · cost ${_f(c['cost'])}')),
                trailing: Text(_f(c['profit']), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
              ),
          ]),
        ],
      ]),
    );
  }
}

/// Manager: one office's ledger — invoices (debit), payments (credit), balance; record a payment or charge, make an invoice.
class AccountPage extends StatefulWidget {
  const AccountPage({super.key, required this.oid});
  final int oid;
  @override
  State<AccountPage> createState() => _AccountPageState();
}

class _AccountPageState extends State<AccountPage> {
  Map? _s;
  String? _err;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final d = await Api.i.get('ledger', {'oid': '${widget.oid}'}) as Map;
      if (mounted) setState(() => _s = d);
    } catch (e) {
      if (mounted) setState(() => _err = '$e');
    }
  }

  Future<void> _post(Map<String, dynamic> b, [String? ok]) async {
    setState(() => _busy = true);
    try {
      final d = await Api.i.post('ledger', {'oid': widget.oid, ...b}) as Map;
      if (mounted) setState(() => _s = d);
      if (ok != null && mounted) toast(context, ok);
    } catch (e) {
      if (mounted) toast(context, '$e', err: true);
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _add(String kind) async {
    final amt = TextEditingController(), note = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(kind == 'pay' ? L.t('💷 دفعة وصلت', '💷 Payment received') : L.t('➕ مبلغ إضافي عليه', '➕ Extra charge')),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: amt, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: '£', prefixText: '£ ')),
          TextField(controller: note, decoration: InputDecoration(labelText: L.t('ملاحظة (مثلاً تحويل بنكي)', 'Note (e.g. bank transfer)'))),
        ]),
        actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: Text(L.t('إلغاء', 'Cancel'))), FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(L.t('حفظ', 'Save')))],
      ),
    );
    if (ok == true && amt.text.trim().isNotEmpty) await _post({'do': kind, 'amt': amt.text.trim(), 'note': note.text.trim()}, '✓');
  }

  String _f(dynamic x) => '£${((x as num?) ?? 0).toStringAsFixed(2)}';

  @override
  Widget build(BuildContext context) {
    final s = _s;
    if (s == null) return Center(child: _err == null ? const CircularProgressIndicator() : Text(_err!));
    final owed = (s['owed'] as num? ?? 0).toDouble();
    final stName = {'paid': L.t('✅ مدفوع', '✅ Paid'), 'part': L.t('◐ جزء', '◐ Part'), 'unpaid': L.t('⏳ غير مدفوع', '⏳ Unpaid'), 'overdue': L.t('❗ متأخر', '❗ Overdue')};
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(padding: const EdgeInsets.only(bottom: 30), children: [
        Section(L.t('الرصيد', 'Balance'), [
          Text(owed > 0 ? L.t('عليه: ${_f(owed)}', 'Owes: ${_f(owed)}') : (owed < 0 ? L.t('له رصيد: ${_f(-owed)}', 'In credit: ${_f(-owed)}') : L.t('كله مدفوع ✅', 'All paid ✅')), style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: owed > 0 ? Colors.red.shade700 : Colors.green.shade800)),
          if ((s['unbilled'] as num? ?? 0) > 0) Text(L.t('منها ${_f(s['unbilled'])} ما انعملت فاتورة بعد', '${_f(s['unbilled'])} of it not invoiced yet')),
          if ((s['overdue'] as num? ?? 0) > 0) Text(L.t('متأخر: ${_f(s['overdue'])} (${s['overdue_days']} يوم)', 'Overdue: ${_f(s['overdue'])} (${s['overdue_days']} days)'), style: const TextStyle(color: Colors.red, fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 6, children: [
            FilledButton.icon(onPressed: _busy ? null : () => _add('pay'), icon: const Icon(Icons.payments_outlined), label: Text(L.t('دفعة وصلت', 'Payment received'))),
            OutlinedButton.icon(onPressed: _busy ? null : () => _add('charge'), icon: const Icon(Icons.add), label: Text(L.t('مبلغ إضافي', 'Extra charge'))),
            OutlinedButton.icon(onPressed: _busy || (s['unbilled_jobs'] as List? ?? []).isEmpty ? null : () => _post({'do': 'invoice'}, L.t('انعملت الفاتورة وانرسلت', 'Invoice made and emailed')), icon: const Icon(Icons.receipt_long), label: Text(L.t('فاتورة الآن (${(s['unbilled_jobs'] as List? ?? []).length})', 'Invoice now (${(s['unbilled_jobs'] as List? ?? []).length})'))),
          ]),
          SwitchListTile(contentPadding: EdgeInsets.zero, value: s['prepay'] == true, onChanged: _busy ? null : (v) => _post({'do': 'prepay', 'on': v ? 1 : 0}), title: Text(L.t('يدفع مقدماً', 'Must pay in advance'))),
        ]),
        Section(L.t('كشف الحساب', 'Statement'), [
          if ((s['rows'] as List).isEmpty) Text(L.t('لا شيء بعد', 'Nothing yet')),
          for (final r in s['rows'] as List)
            ListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              leading: Icon(r['kind'] == 'invoice' ? Icons.receipt_long : (r['kind'] == 'pay' ? Icons.payments_outlined : Icons.add_circle_outline), color: r['kind'] == 'pay' ? Colors.green.shade700 : kNavy),
              title: Text(r['kind'] == 'invoice' ? '${r['no']} · ${stName[r['status']] ?? ''}' : (r['kind'] == 'pay' ? L.t('دفعة', 'Payment') : L.t('مبلغ إضافي', 'Charge')) + ('${r['note']}'.isNotEmpty ? ' · ${r['note']}' : '')),
              subtitle: Text('${hm(toInt(r['t']))} · ${L.t('الرصيد', 'balance')} ${_f(r['balance'])}'),
              trailing: Text((r['debit'] as num? ?? 0) > 0 ? '+${_f(r['debit'])}' : '−${_f(r['credit'])}', style: TextStyle(fontWeight: FontWeight.w700, color: (r['debit'] as num? ?? 0) > 0 ? Colors.red.shade700 : Colors.green.shade700)),
              onLongPress: r['kind'] == 'invoice' || _busy
                  ? null
                  : () async {
                      final y = await showDialog<bool>(context: context, builder: (c) => AlertDialog(content: Text(L.t('أمسح هذا السطر؟', 'Remove this line?')), actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: Text(L.t('لا', 'No'))), FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(L.t('امسح', 'Remove')))]));
                      if (y == true) await _post({'do': 'del', 'id': r['id']});
                    },
            ),
        ]),
      ]),
    );
  }
}
