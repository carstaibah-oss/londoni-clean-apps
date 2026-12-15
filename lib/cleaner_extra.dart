// Cleaner app extras: saved places (kept on the phone) and the "Office" page
// (holiday request, can't reach the place, running late, message the manager, replies).
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import 'api.dart';
import 'ui.dart';

/// Addresses the cleaner starred, kept on this phone only.
class Places {
  static const _k = 'places';
  static List<Map<String, dynamic>> all() {
    final s = Api.i.prefs.getString(_k);
    if (s == null) return [];
    try {
      return List<Map<String, dynamic>>.from((jsonDecode(s) as List).map((e) => Map<String, dynamic>.from(e as Map)));
    } catch (_) {
      return [];
    }
  }

  static String key(Map j) => '${j['addr'] ?? ''} ${j['pc'] ?? ''}'.trim().toLowerCase();
  static bool has(Map j) => all().any((p) => key(p) == key(j));

  static Future<void> toggle(Map j) async {
    final l = all();
    final k = key(j);
    if (l.any((p) => key(p) == k)) {
      l.removeWhere((p) => key(p) == k);
    } else {
      l.insert(0, {'addr': '${j['addr'] ?? ''}', 'pc': '${j['pc'] ?? ''}', 'note': '${j['notes'] ?? ''}', 'job': j['id']});
    }
    await Api.i.prefs.setString(_k, jsonEncode(l.take(100).toList()));
  }
}

class PlacesTab extends StatefulWidget {
  const PlacesTab({super.key, required this.jobs});
  final List jobs;
  @override
  State<PlacesTab> createState() => _PlacesTabState();
}

class _PlacesTabState extends State<PlacesTab> {
  @override
  Widget build(BuildContext context) {
    final l = Places.all();
    return ListView(padding: const EdgeInsets.only(bottom: 30), children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
        child: Text(L.t('اضغط ⭐ في صفحة أي عمل لحفظ عنوانه هنا.', 'Tap ⭐ on any job to keep its address here.'), style: const TextStyle(color: Colors.black54)),
      ),
      if (l.isEmpty) Empty(L.t('لا توجد أماكن محفوظة بعد', 'No saved places yet')),
      for (final p in l)
        Card(
          margin: const EdgeInsets.fromLTRB(12, 6, 12, 6),
          child: ListTile(
            leading: const Icon(Icons.star, color: kGold),
            title: Text('${p['addr']}', style: const TextStyle(fontWeight: FontWeight.w600)),
            subtitle: Text([
              '${p['pc']}',
              L.t('${_count(p)} عمل هنا', '${_count(p)} job(s) here'),
            ].where((x) => x.trim().isNotEmpty).join(' · ')),
            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
              IconButton(tooltip: L.t('الاتجاهات', 'Directions'), icon: const Icon(Icons.directions, color: kNavy2), onPressed: () => maps('${p['addr']} ${p['pc']}')),
              IconButton(
                tooltip: L.t('إزالة', 'Remove'),
                icon: const Icon(Icons.delete_outline),
                onPressed: () async {
                  await Places.toggle(p);
                  setState(() {});
                },
              ),
            ]),
          ),
        ),
    ]);
  }

  int _count(Map p) => widget.jobs.where((j) => Places.key(j as Map) == Places.key(p)).length;
}

/// The cleaner's line to the office.
class OfficeTab extends StatefulWidget {
  const OfficeTab({super.key, required this.jobs, required this.officeWa, required this.daysOff});
  final List jobs;
  final String officeWa;
  final VoidCallback daysOff;
  @override
  State<OfficeTab> createState() => _OfficeTabState();
}

class _OfficeTabState extends State<OfficeTab> {
  List _msgs = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await Api.i.get('cmsgs') as Map;
      if (mounted) setState(() => _msgs = (r['msgs'] as List?) ?? []);
    } catch (_) {}
    if (mounted) setState(() => _loading = false);
  }

  List get _open => widget.jobs.where((j) => ['sent', 'accepted', 'started'].contains(j['st'])).toList();

  Future<int?> _pickJob() async {
    final l = _open;
    if (l.isEmpty) return 0;
    if (l.length == 1) return l.first['id'] as int;
    return showModalBottomSheet<int>(
      context: context,
      builder: (c) => SafeArea(
        child: ListView(shrinkWrap: true, children: [
          Padding(padding: const EdgeInsets.all(16), child: Text(L.t('أي عمل؟', 'Which job?'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold))),
          for (final j in l)
            ListTile(
              title: Text('#${j['id']} · ${j['addr'] ?? ''}'),
              subtitle: Text('${ukD(j['date'])} ${j['time'] ?? ''}'),
              onTap: () => Navigator.pop(c, j['id'] as int),
            ),
        ]),
      ),
    );
  }

  Future<void> _send(String kind) async {
    final body = <String, dynamic>{'kind': kind};
    if (kind == 'cantreach' || kind == 'late') {
      final j = await _pickJob();
      if (j == null) return;
      if (j > 0) body['job'] = j;
    }
    if (kind == 'holiday') {
      if (!mounted) return;
      final now = DateTime.now();
      final r = await showDateRangePicker(context: context, firstDate: now, lastDate: now.add(const Duration(days: 365)), helpText: L.t('اختر أيام الإجازة', 'Choose your holiday days'));
      if (r == null) return;
      String f(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
      body['from'] = f(r.start);
      body['to'] = f(r.end);
    }
    if (!mounted) return;
    final t = TextEditingController();
    final hints = {
      'holiday': L.t('سبب الإجازة (اختياري)', 'Reason (optional)'),
      'cantreach': L.t('ما المشكلة؟ مثلًا: لا أحد يفتح الباب', 'What happened? e.g. nobody opens the door'),
      'late': L.t('كم دقيقة تقريبًا؟', 'About how many minutes?'),
      'other': L.t('اكتب رسالتك للمدير', 'Write your message to the manager'),
    };
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(_label(kind)),
        content: TextField(controller: t, autofocus: kind == 'other', maxLines: 3, decoration: InputDecoration(hintText: hints[kind])),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(L.t('إلغاء', 'Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(L.t('أرسل', 'Send'))),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    body['text'] = t.text.trim();
    final sent = await run(context, () => Api.i.post('cmsg', body), ok: L.t('أُرسل للمدير ✓', 'Sent to the manager ✓'));
    if (sent) _load();
  }

  static String _label(String k) => {
        'holiday': L.t('🏖️ طلب إجازة', '🏖️ Ask for a holiday'),
        'cantreach': L.t('🚫 لا أستطيع الوصول', '🚫 I can\'t get in / reach the place'),
        'late': L.t('⏰ سأتأخر', '⏰ I\'m running late'),
        'other': L.t('✉️ رسالة للمدير', '✉️ Message the manager'),
        'office': L.t('💬 رسالة من المكتب', '💬 Message from the office'),
      }[k] ??
      k;

  Widget _big(String kind, Color c) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: FilledButton(
          style: FilledButton.styleFrom(backgroundColor: c, minimumSize: const Size(0, 58), alignment: AlignmentDirectional.centerStart, padding: const EdgeInsets.symmetric(horizontal: 18)),
          onPressed: () => _send(kind),
          child: Text(_label(kind), style: const TextStyle(fontSize: 17)),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(padding: const EdgeInsets.fromLTRB(14, 14, 14, 40), children: [
        _big('late', const Color(0xFFF07C1A)),
        _big('cantreach', const Color(0xFFC53030)),
        _big('holiday', kNavy2),
        _big('other', const Color(0xFF2F6FD6)),
        Row(children: [
          Expanded(child: OutlinedButton.icon(onPressed: widget.daysOff, icon: const Icon(Icons.event_busy), label: Text(L.t('أيام إجازتي', 'My days off')))),
          if (widget.officeWa.isNotEmpty) ...[
            const SizedBox(width: 8),
            Expanded(child: OutlinedButton.icon(onPressed: () => wa(widget.officeWa), icon: const Icon(Icons.chat), label: const Text('WhatsApp'))),
          ],
        ]),
        const SizedBox(height: 18),
        Text(L.t('رسائلي', 'My messages'), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: kNavy)),
        const SizedBox(height: 6),
        if (_loading) const Center(child: Padding(padding: EdgeInsets.all(20), child: CircularProgressIndicator())),
        if (!_loading && _msgs.isEmpty) Empty(L.t('لا توجد رسائل بعد', 'No messages yet')),
        for (final m in _msgs) _msgCard(m as Map),
      ]),
    );
  }

  Widget _msgCard(Map m) {
    final ok = m['ok'];
    final when = DateTime.fromMillisecondsSinceEpoch(((m['t'] as num?) ?? 0).toInt() * 1000);
    String two(int n) => n.toString().padLeft(2, '0');
    final ts = '${two(when.day)}/${two(when.month)} ${two(when.hour)}:${two(when.minute)}';
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text(_label('${m['kind']}'), style: const TextStyle(fontWeight: FontWeight.w600))),
            Text(ts, textDirection: TextDirection.ltr, style: const TextStyle(fontSize: 12, color: Colors.black45)),
          ]),
          if ('${m['from'] ?? ''}'.isNotEmpty) Text('${ukD(m['from'])}${m['to'] != m['from'] ? ' → ${ukD(m['to'])}' : ''}'),
          if ((m['job'] ?? 0) != 0) Text('#${m['job']}'),
          if ('${m['text'] ?? ''}'.isNotEmpty) Text('${m['text']}'),
          const SizedBox(height: 6),
          if (m['kind'] == 'holiday')
            Text(
              ok == true ? L.t('✅ وافق المدير', '✅ Approved') : (ok == false ? L.t('❌ لم يوافق المدير', '❌ Not approved') : L.t('⏳ بانتظار المدير', '⏳ Waiting for the manager')),
              style: TextStyle(fontWeight: FontWeight.bold, color: ok == true ? const Color(0xFF2E9E5B) : (ok == false ? const Color(0xFFC53030) : Colors.black54)),
            ),
          if ('${m['reply'] ?? ''}'.isNotEmpty)
            Container(
              margin: const EdgeInsets.only(top: 6),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(color: const Color(0xFFEFF4FB), borderRadius: BorderRadius.circular(10)),
              child: Text('📩 ${L.t('المدير', 'Manager')}: ${m['reply']}'),
            )
          else if (m['kind'] != 'holiday')
            Text('${m['read']}' == '1' ? L.t('✓ قرأها المدير', '✓ Seen by the manager') : L.t('أُرسلت', 'Sent'), style: const TextStyle(fontSize: 12, color: Colors.black45)),
        ]),
      ),
    );
  }
}


/// Photo of a receipt + amount, for one job (id) or general shopping (id 0). Returns true when sent.
Future<bool> addReceipt(BuildContext context, int jobId) async {
  final amt = TextEditingController(), what = TextEditingController();
  XFile? ph;
  final ok = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => Padding(
        padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.of(ctx).viewInsets.bottom + 16),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(L.t('🧾 إيصال شراء', '🧾 Receipt'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          Text(jobId > 0 ? L.t('للعمل #$jobId', 'For job #$jobId') : L.t('مواد تنظيف أو أغراض للعمل', 'Cleaning products or things for work'), style: const TextStyle(color: Colors.black54)),
          const SizedBox(height: 10),
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: ph == null ? kNavy2 : const Color(0xFF2E9E5B)),
            onPressed: () async {
              final f = await ImagePicker().pickImage(source: ImageSource.camera, imageQuality: 75, maxWidth: 1800);
              if (f != null) set(() => ph = f);
            },
            icon: Icon(ph == null ? Icons.photo_camera : Icons.check),
            label: Text(ph == null ? (Rules.receiptPhoto ? L.t('صوّر الإيصال', 'Take a photo of the receipt') : L.t('صوّر الإيصال (اختياري)', 'Photo of the receipt (optional)')) : L.t('تم تصوير الإيصال ✓', 'Receipt photo taken ✓')),
          ),
          const SizedBox(height: 10),
          TextField(controller: amt, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(labelText: L.t('المبلغ £', 'Amount £'), prefixText: '£ ')),
          const SizedBox(height: 10),
          TextField(controller: what, decoration: InputDecoration(labelText: L.t('ماذا اشتريت؟', 'What did you buy?'))),
          const SizedBox(height: 14),
          FilledButton(onPressed: Rules.receiptPhoto && ph == null ? null : () => Navigator.pop(ctx, true), child: Text(L.t('أرسل للمدير', 'Send to the manager'))),
        ]),
      ),
    ),
  );
  if (ok != true || !context.mounted) return false;
  final f = {'id': '$jobId', 'amount': amt.text.trim(), 'what': what.text.trim()};
  return run(context, () => ph != null ? Api.i.upload('expense', f, ph!.path) : Api.i.post('expense', f), ok: L.t('أُرسل الإيصال ✓', 'Receipt sent ✓'));
}

/// My pay: how I am paid, this week / month, next pay day, receipts to be paid back.
class PayPage extends StatelessWidget {
  const PayPage({super.key, required this.d, required this.reload});
  final Map<String, dynamic> d;
  final Future<void> Function({bool quiet}) reload;

  @override
  Widget build(BuildContext context) {
    final pay = (d['pay'] as Map?) ?? {};
    final jobs = (d['jobs'] as List?) ?? [];
    final e = earnings(pay, jobs);
    final wk = weekWork(jobs);
    final ex = (d['expenses'] as List?) ?? [];
    final owed = ex.where((x) => '${x['paid']}' == '0').fold<double>(0, (a, x) => a + ((x['amt'] as num?) ?? 0).toDouble());
    final set = '${pay['rate'] ?? ''}'.isNotEmpty && '${pay['rate']}' != '0';
    Widget row(String a, String b) => Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Row(children: [Expanded(child: Text(a, style: const TextStyle(color: Colors.black54))), Text(b, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16))]));
    return RefreshIndicator(
      onRefresh: () => reload(quiet: true),
      child: ListView(padding: const EdgeInsets.fromLTRB(14, 14, 14, 40), children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('💷 ${payText(pay)}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: kNavy)),
              const Divider(),
              row(L.t('أعمال هذا الأسبوع', 'Jobs this week'), '${wk.$1} · ${hrs(wk.$2)}'),
              if (set) row(pay['type'] == 'salary' ? L.t('الراتب', 'Salary') : L.t('هذا الأسبوع', 'This week'), '£${e.$1.toStringAsFixed(2)}'),
              if (set && pay['type'] != 'salary') row(L.t('هذا الشهر', 'This month'), '£${e.$2.toStringAsFixed(2)}'),
              if (set && pay['type'] == 'salary') row(L.t('يوم القبض القادم', 'Next pay day'), ukD(nextPayday(pay))),
              row(L.t('إيصالات لم تُدفع لك بعد', 'Receipts not paid back yet'), '£${owed.toStringAsFixed(2)}'),
              const SizedBox(height: 4),
              Text(L.t('الأرقام تقريبية، والحساب النهائي عند المدير.', 'Figures are a guide; the manager does the final sum.'), style: const TextStyle(fontSize: 12, color: Colors.black45)),
            ]),
          ),
        ),
        const SizedBox(height: 8),
        Ledger(jobs: jobs, cleaner: (Api.i.me?['id'] as num?)?.toInt() ?? -1, pay: pay, payments: (d['payments'] as List?) ?? [], expenses: ex),
        const SizedBox(height: 8),
        FilledButton.icon(
          onPressed: () async {
            if (await addReceipt(context, 0)) reload(quiet: true);
          },
          icon: const Icon(Icons.receipt_long),
          label: Text(L.t('🧾 أضف إيصال شراء مواد', '🧾 Add a shopping receipt')),
        ),
        const SizedBox(height: 14),
        Text(L.t('إيصالاتي', 'My receipts'), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: kNavy)),
        if (ex.isEmpty) Empty(L.t('لا إيصالات', 'No receipts')),
        for (final x in ex)
          Card(
            margin: const EdgeInsets.only(top: 6),
            child: ListTile(
              leading: const Icon(Icons.receipt_long),
              title: Text('£${x['amt']}  ${x['what'] ?? ''}'),
              subtitle: Text('${(x['job'] ?? 0) != 0 ? '#${x['job']} · ' : ''}${'${x['paid']}' == '0' ? L.t('⏳ لم تُدفع بعد', '⏳ Not paid back yet') : L.t('✅ دُفعت لك', '✅ Paid back')}'),
            ),
          ),
      ]),
    );
  }
}

/// Pay register, the same list on both phones: jobs done and not paid yet, and past payments with their jobs.
class Ledger extends StatelessWidget {
  const Ledger({super.key, required this.jobs, required this.cleaner, required this.pay, required this.payments, required this.expenses, this.onPay});
  final List jobs;
  final int cleaner;
  final Map pay;
  final List payments;
  final List expenses;
  final Future<void> Function(List<int> jobs, double total, double receipts)? onPay; // manager only

  double _amt(Map j) {
    final rate = double.tryParse('${pay['rate'] ?? ''}') ?? 0;
    final travel = double.tryParse('${j['travel'] ?? ''}') ?? 0;
    final fee = double.tryParse('${j['cfee'] ?? ''}') ?? 0; // the company's fee per job, taken from per-job / per-hour pay
    if (pay['type'] == 'hour') return max0(rate * jobMins(j) / 60 - fee) + travel;
    if (pay['type'] == 'salary') return travel;
    return max0(rate - fee) + travel;
  }

  @override
  Widget build(BuildContext context) {
    final open = jobs.where((x) => (x['cl'] as num?)?.toInt() == cleaner && ['check', 'done'].contains(x['st']) && ((x['settled'] as num?) ?? 0) == 0).toList()
      ..sort((a, b) => '${a['date']}'.compareTo('${b['date']}'));
    final total = open.fold<double>(0, (a, j) => a + _amt(j as Map));
    final rec = expenses.where((x) => (x['uid'] as num?)?.toInt() == cleaner && '${x['paid']}' == '0').fold<double>(0, (a, x) => a + ((x['amt'] as num?) ?? 0).toDouble());
    final byId = {for (final j in jobs) (j['id'] as num).toInt(): j};
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Card(
        color: const Color(0xFFFFF6DC),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(L.t('أعمال لم تُدفع بعد: ${open.length}', 'Jobs not paid yet: ${open.length}'), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 17, color: kNavy)),
            const SizedBox(height: 6),
            for (final j in open)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(children: [
                  Text('#${j['id']}  ', style: const TextStyle(fontWeight: FontWeight.w600)),
                  Expanded(child: Text('${ukD(j['date'])} · ${j['addr'] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis)),
                  if (pay['type'] == 'hour') Text('${hrs(jobMins(j as Map))}  ', style: const TextStyle(color: Colors.black54)),
                  if ('${j['travel'] ?? ''}'.isNotEmpty) Text('🚌£${j['travel']}  ', style: const TextStyle(color: Colors.black54)),
                  Text('£${_amt(j as Map).toStringAsFixed(2)}'),
                ]),
              ),
            if (open.isEmpty) Text(L.t('لا شيء، كل الأعمال مدفوعة', 'Nothing, all jobs are paid')),
            const Divider(),
            Text(L.t('المجموع: £${total.toStringAsFixed(2)}', 'Total: £${total.toStringAsFixed(2)}'), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
            if (rec > 0) Text(L.t('+ إيصالات: £${rec.toStringAsFixed(2)}', '+ receipts: £${rec.toStringAsFixed(2)}')),
            if (onPay != null && (open.isNotEmpty || rec > 0)) ...[
              const SizedBox(height: 8),
              FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: const Color(0xFF2E9E5B)),
                onPressed: () => onPay!([for (final j in open) (j['id'] as num).toInt()], total, rec),
                icon: const Icon(Icons.payments),
                label: Text(L.t('سجّل دفعة', 'Record a payment')),
              ),
            ],
          ]),
        ),
      ),
      const SizedBox(height: 10),
      Text(L.t('الدفعات السابقة', 'Past payments'), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: kNavy)),
      if (payments.isEmpty) Empty(L.t('لا دفعات بعد', 'No payments yet')),
      for (final p in payments)
        Card(
          margin: const EdgeInsets.only(top: 6),
          child: ExpansionTile(
            leading: const Icon(Icons.payments_outlined, color: Color(0xFF2E9E5B)),
            title: Text('£${p['amt']}  ·  ${_day((p['t'] as num).toInt())}'),
            subtitle: Text(L.t('${(p['jobs'] as List).length} عمل', '${(p['jobs'] as List).length} job(s)') + (((p['receipts'] as num?) ?? 0) > 0 ? L.t(' + إيصالات £${p['receipts']}', ' + receipts £${p['receipts']}') : '') + ('${p['note'] ?? ''}'.isNotEmpty ? ' · ${p['note']}' : '')),
            children: [
              if ('${p['slip'] ?? ''}'.isNotEmpty)
                Padding(padding: const EdgeInsets.all(8), child: OutlinedButton.icon(onPressed: () => openUrl('${p['slip']}'), icon: const Icon(Icons.receipt_long), label: Text(L.t('🧾 قسيمة الراتب (Payslip)', '🧾 Payslip')))),
              for (final id in (p['jobs'] as List))
                ListTile(dense: true, title: Text('#$id  ${byId[(id as num).toInt()] == null ? '' : '${ukD(byId[id]!['date'])} · ${byId[id]!['addr'] ?? ''}'}')),
            ],
          ),
        ),
    ]);
  }

  static String _day(int t) {
    final d = DateTime.fromMillisecondsSinceEpoch(t * 1000);
    return ukD('${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}');
  }
}

double max0(double x) => x < 0 ? 0 : x;
