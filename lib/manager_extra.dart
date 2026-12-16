// Manager app extras: cleaners' messages (holiday approve/reply), planner, clients (hotels/offices), new job.
import 'package:flutter/material.dart';

import 'api.dart';
import 'inbox.dart';
import 'ui.dart';

String _d2(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
String _hm(TimeOfDay t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

String msgLabel(String k) => {
      'holiday': L.t('🏖️ طلب إجازة', '🏖️ Holiday request'),
      'cantreach': L.t('🚫 لا تستطيع الوصول', "🚫 Can't reach the place"),
      'late': L.t('⏰ ستتأخر', '⏰ Running late'),
      'other': L.t('✉️ رسالة', '✉️ Message'),
      'office': L.t('📤 رسالتك إلى', '📤 You wrote to'),
    }[k] ??
    k;

/// Manager writes to one cleaner (to = id) or all cleaners (to = 'all'). Push + shows in her Office page.
Future<void> messageCleaner(BuildContext context, {required String to, required String name, Future<void> Function({bool quiet})? reload}) async {
  final t = TextEditingController();
  final go = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(L.t('💬 رسالة إلى $name', '💬 Message to $name')),
      content: TextField(controller: t, maxLines: 4, autofocus: true, decoration: InputDecoration(hintText: L.t('اكتب رسالتك', 'Write your message'))),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: Text(L.t('إلغاء', 'Cancel'))),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(L.t('أرسل', 'Send'))),
      ],
    ),
  );
  if (go != true || t.text.trim().isEmpty || !context.mounted) return;
  await run(context, () => Api.i.post('cmsg_send', {'to': to, 'text': t.text.trim()}), ok: L.t('أُرسلت ✓', 'Sent ✓'));
  await reload?.call(quiet: true);
}

/// Messages from cleaners, newest first. Reply; approve or refuse a holiday.
class MessagesPage extends StatelessWidget {
  const MessagesPage({super.key, required this.d, required this.reload});
  final Map<String, dynamic> d;
  final Future<void> Function({bool quiet}) reload;

  Future<void> _reply(BuildContext context, Map m, {bool? ok}) async {
    final t = TextEditingController();
    final go = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(ok == null ? L.t('رد على ${m['name']}', 'Reply to ${m['name']}') : (ok ? L.t('الموافقة على الإجازة', 'Approve holiday') : L.t('رفض الإجازة', 'Refuse holiday'))),
        content: TextField(controller: t, maxLines: 3, autofocus: ok == null, decoration: InputDecoration(hintText: L.t('رسالتك (اختياري)', 'Your message (optional)'))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(L.t('إلغاء', 'Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(L.t('أرسل', 'Send'))),
        ],
      ),
    );
    if (go != true || !context.mounted) return;
    if (ok == null && t.text.trim().isEmpty) return;
    await run(context, () async {
      await Api.i.post('cmsg_reply', {'id': m['id'], 'reply': t.text.trim(), if (ok != null) 'ok': ok ? '1' : '0'});
      await reload(quiet: true);
    }, ok: L.t('أُرسل ✓', 'Sent ✓'));
  }

  Future<void> _pickAndSend(BuildContext context) async {
    final cls = (d['cleaners'] as List?) ?? [];
    final c = await showModalBottomSheet<Map>(
      context: context,
      builder: (ctx) => ListView(shrinkWrap: true, children: [
        Padding(padding: const EdgeInsets.all(14), child: Text(L.t('لمن؟', 'To whom?'), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold))),
        for (final x in cls) ListTile(leading: const Icon(Icons.person_outline), title: Text('${x['name']}'), onTap: () => Navigator.pop(ctx, x as Map)),
      ]),
    );
    if (c == null || !context.mounted) return;
    await messageCleaner(context, to: '${c['id']}', name: '${c['name']}', reload: reload);
  }

  @override
  Widget build(BuildContext context) {
    final l = (d['msgs'] as List?) ?? [];
    return RefreshIndicator(
      onRefresh: () => reload(quiet: true),
      child: ListView(padding: const EdgeInsets.fromLTRB(12, 10, 12, 30), children: [
        Row(children: [
          Expanded(child: FilledButton.icon(onPressed: () => _pickAndSend(context), icon: const Icon(Icons.edit_outlined), label: Text(L.t('رسالة لمنظفة', 'Message a cleaner')))),
          const SizedBox(width: 8),
          Expanded(child: OutlinedButton.icon(onPressed: () => messageCleaner(context, to: 'all', name: L.t('كل المنظفين', 'all cleaners'), reload: reload), icon: const Icon(Icons.campaign_outlined), label: Text(L.t('للكل', 'To everyone')))),
        ]),
        const SizedBox(height: 10),
        if (l.isEmpty) Empty(L.t('لا توجد رسائل من المنظفين', 'No messages from cleaners')),
        for (final x in l)
          Builder(builder: (context) {
            final m = x as Map;
            final when = DateTime.fromMillisecondsSinceEpoch(((m['t'] as num?) ?? 0).toInt() * 1000);
            final unread = '${m['read']}' != '1';
            final hol = m['kind'] == 'holiday';
            final mine = m['kind'] == 'office';
            final ok = m['ok'];
            return Card(
              color: mine ? const Color(0xFFEFF4FB) : (unread ? const Color(0xFFFFFBEB) : null),
              margin: const EdgeInsets.only(bottom: 8),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Row(children: [
                    Expanded(child: Text(mine ? '${msgLabel('office')} ${m['all'] == 1 ? L.t('الكل', 'everyone') : m['name']}' : '${msgLabel('${m['kind']}')} · ${m['name']}', style: const TextStyle(fontWeight: FontWeight.w700))),
                    Text('${when.day}/${when.month} ${when.hour.toString().padLeft(2, '0')}:${when.minute.toString().padLeft(2, '0')}', textDirection: TextDirection.ltr, style: const TextStyle(fontSize: 12, color: Colors.black45)),
                  ]),
                  if (hol) Text('${ukD(m['from'])}${m['to'] != m['from'] ? ' → ${ukD(m['to'])}' : ''}', style: const TextStyle(fontSize: 15)),
                  if ((m['job'] ?? 0) != 0) Text(L.t('الطلب #${m['job']}', 'Job #${m['job']}')),
                  if ('${m['text'] ?? ''}'.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text('${m['text']}')),
                  if ('${m['reply'] ?? ''}'.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text('↩ ${m['reply']}', style: const TextStyle(color: kNavy2))),
                  if (hol && ok != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(ok == true ? L.t('✅ وافقت', '✅ Approved') : L.t('❌ رفضت', '❌ Refused'), style: TextStyle(fontWeight: FontWeight.bold, color: ok == true ? const Color(0xFF2E9E5B) : const Color(0xFFC53030))),
                    ),
                  const SizedBox(height: 8),
                  Wrap(spacing: 8, runSpacing: 6, children: [
                    if (hol && ok == null) ...[
                      FilledButton(style: FilledButton.styleFrom(backgroundColor: const Color(0xFF2E9E5B)), onPressed: () => _reply(context, m, ok: true), child: Text(L.t('موافقة', 'Approve'))),
                      OutlinedButton(onPressed: () => _reply(context, m, ok: false), child: Text(L.t('رفض', 'Refuse'))),
                    ],
                    if (!mine) OutlinedButton.icon(onPressed: () => _reply(context, m), icon: const Icon(Icons.reply), label: Text(L.t('رد', 'Reply'))),
                  ]),
                ]),
              ),
            );
          }),
      ]),
    );
  }
}

/// Planner: things the manager knows are coming ("Flat 45 empty tomorrow"). Reminded the evening before and on the day.
class PlansPage extends StatelessWidget {
  const PlansPage({super.key, required this.d, required this.reload, required this.newJob});
  final Map<String, dynamic> d;
  final Future<void> Function({bool quiet}) reload;
  final void Function(Map plan) newJob;

  Future<void> _add(BuildContext context) async {
    final text = TextEditingController(), addr = TextEditingController();
    var day = DateTime.now().add(const Duration(days: 1));
    TimeOfDay? time;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: Text(L.t('📅 أضف للمخطط', '📅 Add to planner')),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(controller: text, autofocus: true, decoration: InputDecoration(labelText: L.t('ما المطلوب؟ مثلًا: شقة 45 تفرغ', 'What is needed? e.g. Flat 45 empty'))),
              const SizedBox(height: 8),
              TextField(controller: addr, decoration: InputDecoration(labelText: L.t('العنوان (اختياري)', 'Address (optional)'))),
              const SizedBox(height: 8),
              Row(children: [
                Expanded(
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.event),
                    label: Text(ukD(_d2(day))),
                    onPressed: () async {
                      final p = await showDatePicker(context: c, initialDate: day, firstDate: DateTime.now().subtract(const Duration(days: 1)), lastDate: DateTime.now().add(const Duration(days: 365)));
                      if (p != null) set(() => day = p);
                    },
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.schedule),
                    label: Text(time == null ? L.t('الوقت', 'Time') : _hm(time!)),
                    onPressed: () async {
                      final p = await showTimePicker(context: c, initialTime: const TimeOfDay(hour: 10, minute: 0));
                      if (p != null) set(() => time = p);
                    },
                  ),
                ),
              ]),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: Text(L.t('إلغاء', 'Cancel'))),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(L.t('حفظ', 'Save'))),
          ],
        ),
      ),
    );
    if (ok != true || !context.mounted) return;
    await run(context, () async {
      await Api.i.post('plans', {'do': 'add', 'text': text.text.trim(), 'addr': addr.text.trim(), 'date': _d2(day), 'time': time == null ? '' : _hm(time!)});
      await reload(quiet: true);
    }, ok: L.t('حُفظ. سيصلك تذكير ✓', 'Saved. You will be reminded ✓'));
  }

  @override
  Widget build(BuildContext context) {
    final l = (d['plans'] as List?) ?? [];
    final open = l.where((p) => '${p['done']}' != '1').toList();
    final done = l.where((p) => '${p['done']}' == '1').toList();
    final today = '${d['today']}';
    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton.extended(onPressed: () => _add(context), icon: const Icon(Icons.add), label: Text(L.t('أضف', 'Add'))),
      body: RefreshIndicator(
        onRefresh: () => reload(quiet: true),
        child: ListView(padding: const EdgeInsets.fromLTRB(12, 10, 12, 90), children: [
          Text(L.t('اكتب ما تعرفه مسبقًا، مثل شقة ستفرغ. يصلك تذكير مساء اليوم السابق وصباح اليوم نفسه، وبضغطة تصبح طلبًا.', 'Write what you know is coming, like a flat getting empty. You get a reminder the evening before and that morning; one tap makes it a job.'), style: const TextStyle(color: Colors.black54)),
          const SizedBox(height: 8),
          if (open.isEmpty) Empty(L.t('لا شيء في المخطط', 'Nothing planned')),
          for (final p in open)
            Card(
              color: '${p['date']}'.compareTo(today) <= 0 ? const Color(0xFFFFF4D6) : null,
              margin: const EdgeInsets.only(bottom: 8),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text('${p['text']}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                  Text('${p['date'] == today ? L.t('اليوم', 'Today') : ukD(p['date'])} ${p['time'] ?? ''}  ${p['addr'] ?? ''}'),
                  const SizedBox(height: 8),
                  Row(children: [
                    Expanded(child: FilledButton.icon(onPressed: () => newJob(p as Map), icon: const Icon(Icons.add_task), label: Text(L.t('اجعله طلبًا', 'Make it a job')))),
                    IconButton(
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () => run(context, () async {
                        await Api.i.post('plans', {'do': 'del', 'id': p['id']});
                        await reload(quiet: true);
                      }),
                    ),
                  ]),
                ]),
              ),
            ),
          if (done.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 12, bottom: 4), child: Text(L.t('تم', 'Done'), style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.black54))),
          for (final p in done) ListTile(dense: true, leading: const Icon(Icons.check_circle, color: Color(0xFF2E9E5B)), title: Text('${p['text']}'), subtitle: Text('${ukD(p['date'])}${(p['job'] ?? 0) != 0 ? ' · #${p['job']}' : ''}')),
        ]),
      ),
    );
  }
}

/// Manager adds a job (phone call, hotel, planner item).
class NewJobPage extends StatefulWidget {
  const NewJobPage({super.key, this.plan, this.offices = const [], this.office, this.job});
  final Map? plan;
  final Map? job; // set = edit this job
  final List offices;
  final Map? office;
  @override
  State<NewJobPage> createState() => _NewJobPageState();
}

class _NewJobPageState extends State<NewJobPage> {
  late final _addr = TextEditingController(text: '${widget.plan?['addr'] ?? ''}');
  final _pc = TextEditingController(), _name = TextEditingController(), _phone = TextEditingController(), _price = TextEditingController(), _buy = TextEditingController(), _travel = TextEditingController();
  late final _notes = TextEditingController(text: '${widget.plan?['text'] ?? ''}');
  late DateTime _day = DateTime.tryParse('${widget.plan?['date'] ?? ''}') ?? DateTime.now();
  TimeOfDay? _time;
  String _type = 'End of tenancy / checkout clean';
  int _office = 0;
  bool _busy = false;
  String _repeat = '';
  DateTime? _until;
  bool get _edit => widget.job != null;

  @override
  void initState() {
    super.initState();
    final t = '${widget.plan?['time'] ?? ''}'.split(':');
    if (t.length == 2) _time = TimeOfDay(hour: int.tryParse(t[0]) ?? 10, minute: int.tryParse(t[1]) ?? 0);
    if (widget.office != null) _pickOffice(widget.office!);
    final j = widget.job;
    if (j != null) {
      _addr.text = '${j['addr'] ?? ''}';
      _pc.text = '${j['pc'] ?? ''}';
      _name.text = '${j['name'] ?? ''}';
      _phone.text = '${j['phone'] ?? ''}';
      _price.text = '${j['price'] ?? ''}';
      _notes.text = '${j['notes'] ?? ''}';
      _buy.text = '${j['buy'] ?? ''}';
      _travel.text = '${j['travel'] ?? ''}';
      _day = DateTime.tryParse('${j['date']}') ?? _day;
      final tt = '${j['time'] ?? ''}'.split(':');
      _time = tt.length == 2 && int.tryParse(tt[0]) != null ? TimeOfDay(hour: int.parse(tt[0]), minute: int.tryParse(tt[1]) ?? 0) : null;
      if ('${j['type'] ?? ''}'.isNotEmpty) _type = '${j['type']}';
    }
  }

  void _pickOffice(Map o) {
    _office = o['id'] as int;
    _name.text = '${o['name']}';
    _phone.text = '${o['phone'] ?? ''}';
    if ('${o['price'] ?? ''}'.isNotEmpty) _price.text = '${o['price']}';
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    final ok = await run(context, () async {
      await Api.i.post('mjob', {
        if (_edit) 'id': widget.job!['id'],
        if (!_edit && _repeat.isNotEmpty && _until != null) 'repeat': _repeat,
        if (!_edit && _repeat.isNotEmpty && _until != null) 'until': _d2(_until!),
        'addr': _addr.text.trim(),
        'pc': _pc.text.trim(),
        'name': _name.text.trim(),
        'phone': _phone.text.trim(),
        'date': _d2(_day),
        'time': _time == null ? 'Any time' : _hm(_time!),
        'type': _type,
        'notes': _notes.text.trim(),
        'price': _price.text.trim(),
        'buy': _buy.text.trim(),
        'travel': _travel.text.trim(),
        if (_office > 0) 'office': _office,
        if (widget.plan != null) 'plan': widget.plan!['id'],
      });
    }, ok: _edit ? L.t('حُفظ التعديل ✓', 'Changes saved ✓') : L.t('أُضيف الطلب ✓', 'Job added ✓'));
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    const types = ['End of tenancy / checkout clean', 'Changeover (short-let)', 'Regular clean', 'Deep clean', 'Hotel room(s)', 'Office clean'];
    return Scaffold(
      appBar: AppBar(title: Text(_edit ? L.t('تعديل الطلب #${widget.job!['id']}', 'Edit job #${widget.job!['id']}') : L.t('طلب جديد', 'New job'))),
      body: ListView(padding: const EdgeInsets.all(14), children: [
        if (widget.offices.isNotEmpty && !_edit) ...[
          DropdownButtonFormField<int>(
            initialValue: _office,
            decoration: InputDecoration(labelText: L.t('العميل (فندق / مكتب)', 'Client (hotel / office)')),
            items: [
              DropdownMenuItem(value: 0, child: Text(L.t('— زبون عادي —', '— Private customer —'))),
              for (final o in widget.offices) DropdownMenuItem(value: o['id'] as int, child: Text('${o['name']}')),
            ],
            onChanged: (v) => setState(() {
              _office = v ?? 0;
              final o = widget.offices.where((x) => x['id'] == v).toList();
              if (o.isNotEmpty) _pickOffice(o.first as Map);
            }),
          ),
          const SizedBox(height: 10),
        ],
        TextField(controller: _addr, decoration: InputDecoration(labelText: L.t('العنوان *', 'Address *'))),
        const SizedBox(height: 10),
        TextField(controller: _pc, decoration: InputDecoration(labelText: L.t('الرمز البريدي', 'Postcode'))),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(
            child: OutlinedButton.icon(
              icon: const Icon(Icons.event),
              label: Text(ukD(_d2(_day))),
              onPressed: () async {
                final p = await showDatePicker(context: context, initialDate: _day, firstDate: DateTime.now().subtract(const Duration(days: 1)), lastDate: DateTime.now().add(const Duration(days: 365)));
                if (p != null) setState(() => _day = p);
              },
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: OutlinedButton.icon(
              icon: const Icon(Icons.schedule),
              label: Text(_time == null ? L.t('أي وقت', 'Any time') : _hm(_time!)),
              onPressed: () async {
                final p = await showTimePicker(context: context, initialTime: _time ?? const TimeOfDay(hour: 10, minute: 0));
                if (p != null) setState(() => _time = p);
              },
            ),
          ),
        ]),
        const SizedBox(height: 10),
        DropdownButtonFormField<String>(
          initialValue: _type,
          decoration: InputDecoration(labelText: L.t('نوع التنظيف', 'Type of clean')),
          items: [for (final t in {...types, _type}) DropdownMenuItem(value: t, child: Text(t))],
          onChanged: (v) => setState(() => _type = v ?? _type),
        ),
        const SizedBox(height: 10),
        TextField(controller: _name, decoration: InputDecoration(labelText: L.t('اسم الزبون', 'Customer name'))),
        const SizedBox(height: 10),
        TextField(controller: _phone, keyboardType: TextInputType.phone, decoration: InputDecoration(labelText: L.t('هاتف الزبون', 'Customer phone'))),
        const SizedBox(height: 10),
        TextField(controller: _price, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(labelText: L.t('السعر £ (اختياري)', 'Price £ (optional)'))),
        const SizedBox(height: 10),
        TextField(controller: _notes, maxLines: 3, decoration: InputDecoration(labelText: L.t('ملاحظات (المفتاح، الباب...)', 'Notes (keys, door...)'))),
        const SizedBox(height: 10),
        TextField(controller: _travel, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(labelText: L.t('🚌 أجرة مواصلات للمنظفة £ (خارج المنطقة)', '🚌 Travel fee for the cleaner £ (outside the area)'))),
        const SizedBox(height: 10),
        TextField(controller: _buy, maxLines: 2, decoration: InputDecoration(labelText: L.t('🛒 تشتري المنظفة قبل التنظيف (اختياري)', '🛒 Cleaner buys first (optional)'), hintText: L.t('مثلًا: شراشف لسرير مزدوج', 'e.g. sheets for a double bed'))),
        if (!_edit) ...[
          const SizedBox(height: 10),
          DropdownButtonFormField<String>(
            initialValue: _repeat,
            decoration: InputDecoration(labelText: L.t('🔁 تكرار', '🔁 Repeat')),
            items: [
              DropdownMenuItem(value: '', child: Text(L.t('مرة وحدة', 'Just once'))),
              DropdownMenuItem(value: 'daily', child: Text(L.t('كل يوم', 'Every day'))),
              DropdownMenuItem(value: 'weekdays', child: Text(L.t('أيام الدوام (الإثنين–الجمعة)', 'Weekdays (Mon–Fri)'))),
              DropdownMenuItem(value: 'weekly', child: Text(L.t('كل أسبوع بنفس اليوم', 'Every week, same day'))),
            ],
            onChanged: (v) => setState(() => _repeat = v ?? ''),
          ),
          if (_repeat.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: OutlinedButton.icon(
                icon: const Icon(Icons.event_repeat),
                label: Text(_until == null ? L.t('لغاية أي يوم؟ *', 'Until which day? *') : L.t('لغاية ${ukD(_d2(_until!))}', 'Until ${ukD(_d2(_until!))}')),
                onPressed: () async {
                  final p = await showDatePicker(context: context, initialDate: _day.add(const Duration(days: 28)), firstDate: _day.add(const Duration(days: 1)), lastDate: _day.add(const Duration(days: 366)));
                  if (p != null) setState(() => _until = p);
                },
              ),
            ),
          if (_repeat.isNotEmpty) Text(L.t('كل يوم يصير طلب لوحده (60 طلب كحد أقصى).', 'Each day becomes its own job (max 60).'), style: const TextStyle(color: Colors.black54)),
        ],
        const SizedBox(height: 16),
        FilledButton.icon(onPressed: _busy || (_repeat.isNotEmpty && _until == null && !_edit) ? null : _save, icon: const Icon(Icons.check), label: Text(_edit ? L.t('احفظ التعديل', 'Save changes') : L.t('أضف الطلب', 'Add the job'))),
      ]),
    );
  }
}

/// Clients: hotels, letting offices, agents. Agreed price, favourite cleaner, this month's jobs and total.
class ClientsPage extends StatefulWidget {
  const ClientsPage({super.key, required this.cleaners, required this.newJob});
  final List cleaners;
  final void Function(Map office, List offices) newJob;
  @override
  State<ClientsPage> createState() => _ClientsPageState();
}

class _ClientsPageState extends State<ClientsPage> {
  List _l = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load([Map<String, dynamic>? body]) async {
    try {
      final r = await Api.i.post('offices', body ?? {'do': 'list'}) as Map;
      if (mounted) setState(() => _l = (r['offices'] as List?) ?? []);
    } catch (e) {
      if (mounted) toast(context, '$e', err: true);
    }
    if (mounted) setState(() => _loading = false);
  }

  static const kinds = {'hotel': ['🏨 فندق', '🏨 Hotel'], 'office': ['🏢 مكتب عقارات', '🏢 Letting office'], 'agent': ['🔑 مدير شقق', '🔑 Property manager'], 'other': ['👤 آخر', '👤 Other']};
  String _kind(String k) => kinds[k] == null ? '' : L.t(kinds[k]![0], kinds[k]![1]);

  Future<void> _edit([Map? o]) async {
    final name = TextEditingController(text: '${o?['name'] ?? ''}'), phone = TextEditingController(text: '${o?['phone'] ?? ''}');
    var unit = '${o?['unit'] ?? 'job'}';
    final email = TextEditingController(text: '${o?['email'] ?? ''}');
    final contact = TextEditingController(text: '${o?['contact'] ?? ''}'), price = TextEditingController(text: '${o?['price'] ?? ''}'), note = TextEditingController(text: '${o?['note'] ?? ''}');
    var kind = '${o?['kind'] ?? ''}'.isEmpty ? 'hotel' : '${o!['kind']}';
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: Text(o == null ? L.t('عميل جديد', 'New client') : '${o['name']}'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              DropdownButtonFormField<String>(
                initialValue: kind,
                items: [for (final k in kinds.keys) DropdownMenuItem(value: k, child: Text(_kind(k)))],
                onChanged: (v) => set(() => kind = v ?? kind),
              ),
              const SizedBox(height: 8),
              TextField(controller: name, decoration: InputDecoration(labelText: L.t('الاسم', 'Name'))),
              if (o == null) ...[
                const SizedBox(height: 8),
                TextField(controller: phone, keyboardType: TextInputType.phone, decoration: InputDecoration(labelText: L.t('الهاتف (يدخل به للطلب)', 'Phone (they log in with it)'))),
              ],
              const SizedBox(height: 8),
              TextField(controller: contact, decoration: InputDecoration(labelText: L.t('الشخص المسؤول', 'Contact person'))),
              const SizedBox(height: 8),
              TextField(controller: email, keyboardType: TextInputType.emailAddress, decoration: InputDecoration(labelText: L.t('الإيميل (لنسيان كلمة السر)', 'Email (for a forgotten password)'))),
              const SizedBox(height: 8),
              Wrap(spacing: 8, children: [
                ChoiceChip(label: Text(L.t('لكل تنظيف', 'Per clean')), selected: unit != 'hour', onSelected: (_) => set(() => unit = 'job')),
                ChoiceChip(label: Text(L.t('بالساعة', 'Per hour')), selected: unit == 'hour', onSelected: (_) => set(() => unit = 'hour')),
              ]),
              TextField(controller: price, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(labelText: unit == 'hour' ? L.t('السعر المتفق للساعة £', 'Agreed price per hour £') : L.t('السعر المتفق لكل تنظيف £', 'Agreed price per clean £'))),
              if (unit == 'hour') Text(L.t('السعر يُحسب من وقت البدء للنهاية (كل نص ساعة، أقل شي ساعة).', 'Worked out from start to finish (half hours, at least 1 hour).'), style: const TextStyle(fontSize: 12, color: Colors.black54)),
              const SizedBox(height: 8),
              TextField(controller: note, decoration: InputDecoration(labelText: L.t('ملاحظة (العقد، الدفع...)', 'Note (contract, payment...)'))),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: Text(L.t('إلغاء', 'Cancel'))),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(L.t('حفظ', 'Save'))),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;
    var id = o?['id'];
    if (o == null) {
      final r = await run(context, () async {
        final x = await Api.i.post('offices', {'do': 'add', 'name': name.text.trim(), 'phone': phone.text.trim(), 'contact': contact.text.trim(), 'email': email.text.trim()}) as Map;
        final l = (x['offices'] as List?) ?? [];
        final f = l.where((e) => '${e['name']}' == name.text.trim()).toList();
        if (f.isNotEmpty) id = f.first['id'];
      });
      if (!r || id == null) return;
    }
    await _load({'do': 'edit', 'id': id, 'kind': kind, 'name': name.text.trim(), 'contact': contact.text.trim(), 'price': price.text.trim(), 'unit': unit, 'email': email.text.trim(), 'note': note.text.trim()});
    if (mounted) toast(context, L.t('حُفظ ✓', 'Saved ✓'));
  }

  Future<void> _fav(Map o) async {
    final c = await showModalBottomSheet<int>(
      context: context,
      builder: (ctx) => SafeArea(
        child: ListView(shrinkWrap: true, children: [
          Padding(padding: const EdgeInsets.all(16), child: Text(L.t('المنظفة المفضلة لـ ${o['name']}', 'Favourite cleaner for ${o['name']}'), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16))),
          ListTile(title: Text(L.t('— بلا —', '— None —')), onTap: () => Navigator.pop(ctx, 0)),
          for (final x in widget.cleaners) ListTile(title: Text('${x['name']}'), onTap: () => Navigator.pop(ctx, x['id'] as int)),
        ]),
      ),
    );
    if (c == null) return;
    await _load({'do': 'fav', 'id': o['id'], 'cleaner': c});
  }

  @override
  Widget build(BuildContext context) {
    String clName(int id) {
      for (final c in widget.cleaners) {
        if (c['id'] == id) return '${c['name']}'.replaceFirst(RegExp(r'^#\d+ '), '');
      }
      return '';
    }

    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton.extended(onPressed: () => _edit(), icon: const Icon(Icons.add_business), label: Text(L.t('عميل جديد', 'New client'))),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(padding: const EdgeInsets.fromLTRB(12, 10, 12, 90), children: [
          if (_loading) const Center(child: Padding(padding: EdgeInsets.all(30), child: CircularProgressIndicator())),
          if (!_loading && _l.isEmpty) Empty(L.t('أضف فندقًا أو مكتبًا تتعامل معه', 'Add a hotel or office you work with')),
          for (final x in _l)
            Builder(builder: (context) {
              final o = x as Map;
              final fav = clName((o['fav'] as num?)?.toInt() ?? 0);
              return Card(
                margin: const EdgeInsets.only(bottom: 10),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Row(children: [
                      Expanded(child: Text('${o['name']}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 17, color: kNavy))),
                      if (o['susp'] == true) Text(L.t('⏸ موقوف', '⏸ Paused'), style: const TextStyle(color: Colors.red, fontWeight: FontWeight.w700)),
                      Text(_kind('${o['kind']}'), style: const TextStyle(color: Colors.black54)),
                    ]),
                    if (o['pending'] == true)
                      Container(
                        margin: const EdgeInsets.only(top: 8),
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(color: const Color(0xFFFFF6DC), borderRadius: BorderRadius.circular(10)),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                          Text(L.t('🆕 سجّل من الموقع، ينتظر موافقتك', '🆕 Signed up on the website, waiting for you'), style: const TextStyle(fontWeight: FontWeight.w700)),
                          if ('${o['note'] ?? ''}'.isNotEmpty) Text('${o['note']}'),
                          const SizedBox(height: 6),
                          Row(children: [
                            Expanded(child: FilledButton(style: FilledButton.styleFrom(backgroundColor: const Color(0xFF2E9E5B)), onPressed: () => _load({'do': 'approve', 'id': o['id']}), child: Text(L.t('موافقة', 'Approve')))),
                            const SizedBox(width: 8),
                            Expanded(
                              child: OutlinedButton(
                                onPressed: () async {
                                  final y = await showDialog<bool>(context: context, builder: (c) => AlertDialog(content: Text(L.t('رفض ${o['name']} ومسحه؟', 'Decline and delete ${o['name']}?')), actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: Text(L.t('لا', 'No'))), FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(L.t('رفض', 'Decline')))]));
                                  if (y == true) await _load({'do': 'decline', 'id': o['id']});
                                },
                                child: Text(L.t('رفض', 'Decline')),
                              ),
                            ),
                          ]),
                        ]),
                      ),
                    if ('${o['contact'] ?? ''}'.isNotEmpty) Text('${o['contact']} · ${o['phone'] ?? ''}', style: const TextStyle(color: Colors.black54)),
                    const SizedBox(height: 8),
                    Row(children: [
                      _stat(L.t('هذا الشهر', 'This month'), L.t('${o['month_jobs']} طلب', '${o['month_jobs']} jobs')),
                      _stat(L.t('المجموع', 'Total'), '£${o['month_total']}'),
                      _stat(L.t('السعر المتفق', 'Agreed price'), '${o['price'] ?? ''}'.isEmpty ? '—' : '£${o['price']}${o['unit'] == 'hour' ? L.t('/ساعة', '/hour') : ''}'),
                    ]),
                    const SizedBox(height: 6),
                    Text('⭐ ${fav.isEmpty ? L.t('بلا منظفة مفضلة', 'No favourite cleaner') : fav}  ·  ${L.t('${o['flats']} شقة محفوظة', '${o['flats']} saved flat(s)')}'),
                    if ('${o['note'] ?? ''}'.isNotEmpty) Text('📝 ${o['note']}', style: const TextStyle(color: Colors.black54)),
                    const SizedBox(height: 8),
                    Wrap(spacing: 8, runSpacing: 6, children: [
                      FilledButton.icon(onPressed: () => widget.newJob(o, _l), icon: const Icon(Icons.add_task), label: Text(L.t('طلب جديد', 'New job'))),
                      OutlinedButton.icon(onPressed: () => _fav(o), icon: const Icon(Icons.star_outline), label: Text(L.t('المفضلة', 'Favourite'))),
                      OutlinedButton.icon(onPressed: () => _edit(o), icon: const Icon(Icons.edit), label: Text(L.t('تعديل', 'Edit'))),
                      OutlinedButton.icon(
                        onPressed: () async {
                          final on = o['susp'] != true;
                          final y = await showDialog<bool>(context: context, builder: (c) => AlertDialog(content: Text(on ? L.t('توقيف ${o['name']}؟ ما يگدر يدخل أو يطلب لحد ما ترجعه.', 'Pause ${o['name']}? They cannot log in or order until you turn it back on.') : L.t('ترجيع ${o['name']}؟', 'Turn ${o['name']} back on?')), actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: Text(L.t('لا', 'No'))), FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(L.t('نعم', 'Yes')))]));
                          if (y != true) return;
                          try {
                            await Api.i.post('offices', {'do': 'suspend', 'id': o['id'], 'on': on ? 1 : 0});
                            await _load();
                          } catch (e) {
                            if (context.mounted) toast(context, '$e', err: true);
                          }
                        },
                        icon: Icon(o['susp'] == true ? Icons.play_arrow : Icons.pause),
                        label: Text(o['susp'] == true ? L.t('تشغيل', 'Turn on') : L.t('توقيف', 'Pause')),
                      ),
                      OutlinedButton.icon(onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => Scaffold(appBar: AppBar(title: Text('📒 ${o['name']}')), body: AccountPage(oid: toInt(o['id']))))), icon: const Icon(Icons.account_balance_wallet_outlined), label: Text(L.t('الحساب', 'Account'))),
                      if ('${o['wa'] ?? ''}'.isNotEmpty)
                        OutlinedButton.icon(onPressed: () => wa('${o['wa']}', 'Order your cleaning here: ${o['link']}'), icon: const Icon(Icons.chat), label: Text(L.t('أرسل رابط الطلب', 'Send order link'))),
                    ]),
                  ]),
                ),
              );
            }),
        ]),
      ),
    );
  }

  Widget _stat(String a, String b) => Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(a, style: const TextStyle(fontSize: 12, color: Colors.black54)),
          Text(b, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
        ]),
      );
}


/// Receipts cleaners sent (shopping for jobs or cleaning products). Mark as paid back.
class ReceiptsPage extends StatelessWidget {
  const ReceiptsPage({super.key, required this.d, required this.reload});
  final Map<String, dynamic> d;
  final Future<void> Function({bool quiet}) reload;
  @override
  Widget build(BuildContext context) {
    final l = (d['expenses'] as List?) ?? [];
    final owed = <String, double>{};
    for (final x in l) {
      if ('${x['paid']}' == '0') owed['${x['name']}'] = (owed['${x['name']}'] ?? 0) + ((x['amt'] as num?) ?? 0).toDouble();
    }
    return RefreshIndicator(
      onRefresh: () => reload(quiet: true),
      child: ListView(padding: const EdgeInsets.fromLTRB(12, 10, 12, 30), children: [
        if (owed.isNotEmpty)
          Card(
            color: const Color(0xFFFFF6DC),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(L.t('لم يُدفع بعد', 'Still to pay back'), style: const TextStyle(fontWeight: FontWeight.bold)),
                for (final e in owed.entries) Text('${e.key}: £${e.value.toStringAsFixed(2)}'),
              ]),
            ),
          ),
        if (l.isEmpty) Empty(L.t('لا إيصالات', 'No receipts')),
        for (final x in l)
          Card(
            margin: const EdgeInsets.only(top: 6),
            child: ListTile(
              leading: '${x['url'] ?? ''}'.isEmpty
                  ? const Icon(Icons.receipt_long)
                  : GestureDetector(
                      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => Scaffold(appBar: AppBar(), backgroundColor: Colors.black, body: InteractiveViewer(child: Center(child: Image.network('${x['url']}')))))),
                      child: ClipRRect(borderRadius: BorderRadius.circular(6), child: Image.network('${x['url']}', width: 48, height: 48, fit: BoxFit.cover, errorBuilder: (_, _, _) => const Icon(Icons.receipt_long))),
                    ),
              title: Text('£${x['amt']} · ${x['name']}'),
              subtitle: Text('${x['what'] ?? ''}${(x['job'] ?? 0) != 0 ? ' · #${x['job']}' : ''}'),
              trailing: '${x['paid']}' == '0'
                  ? FilledButton(
                      onPressed: () => run(context, () async {
                        await Api.i.post('expenses', {'id': x['id'], 'paid': '1'});
                        await reload(quiet: true);
                      }),
                      child: Text(L.t('دفعت', 'Paid')),
                    )
                  : const Icon(Icons.check_circle, color: Color(0xFF2E9E5B)),
            ),
          ),
      ]),
    );
  }
}
