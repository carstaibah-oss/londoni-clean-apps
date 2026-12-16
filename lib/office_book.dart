import 'package:flutter/material.dart';

import 'api.dart';
import 'book.dart' show StatusPage;
import 'ui.dart';

/// Book app, "Agents" tab: a letting agent / office (or someone it gives the phone to)
/// logs in once and orders cleans for its saved flats, like the /office web page.
class OfficeTab extends StatefulWidget {
  const OfficeTab({super.key, required this.cfg});
  final Map<String, dynamic>? cfg;
  @override
  State<OfficeTab> createState() => _OfficeTabState();
}

class _OfficeTabState extends State<OfficeTab> {
  @override
  Widget build(BuildContext context) => Api.i.isOffice
      ? OfficeHome(cfg: widget.cfg, onOut: () => setState(() {}))
      : _OfficeLogin(onIn: () => setState(() {}));
}

class _OfficeLogin extends StatefulWidget {
  const _OfficeLogin({required this.onIn});
  final VoidCallback onIn;
  @override
  State<_OfficeLogin> createState() => _OfficeLoginState();
}

class _OfficeLoginState extends State<_OfficeLogin> {
  final _who = TextEditingController(), _pin = TextEditingController();
  bool _busy = false, _show = false, _failed = false;

  Future<void> _go() async {
    if (_who.text.trim().isEmpty || _pin.text.isEmpty) {
      toast(context, L.t('اكتب الهاتف أو الإيميل وكلمة السر', 'Type your phone or e-mail and password'), err: true);
      return;
    }
    setState(() => _busy = true);
    try {
      await Api.i.officeLogin(_who.text.trim(), _pin.text);
      widget.onIn();
    } catch (e) {
      if (mounted) {
        setState(() => _failed = true);
        toast(context, '$e', err: true);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _forgot() async {
    if (_who.text.trim().isEmpty) {
      toast(context, L.t('اكتب الهاتف أو الإيميل أولاً', 'Type your phone or e-mail first'), err: true);
      return;
    }
    await run(context, () async => Api.i.post('oforgot', {'who': _who.text.trim()}),
        ok: L.t('إذا عندك حساب، وصلك رابط على الإيميل.', 'If you have an account, a link was sent to your e-mail.'));
  }

  @override
  Widget build(BuildContext context) {
    final site = 'https://${Api.i.host}/office';
    return ListView(padding: const EdgeInsets.all(18), children: [
      const SizedBox(height: 10),
      const Icon(Icons.apartment, size: 56, color: kNavy),
      const SizedBox(height: 8),
      Text(L.t('حساب المكاتب ومديري العقارات', 'Letting agents & property managers'),
          textAlign: TextAlign.center, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: kNavy)),
      const SizedBox(height: 6),
      Text(L.t('سجّل دخول مرة وحدة، واطلب تنظيف لشققك المحفوظة بثواني.', 'Log in once, then order a clean for your saved flats in seconds.'),
          textAlign: TextAlign.center, style: const TextStyle(color: Colors.black54)),
      const SizedBox(height: 20),
      TextField(controller: _who, keyboardType: TextInputType.emailAddress, decoration: InputDecoration(labelText: L.t('الهاتف أو الإيميل', 'Phone or e-mail'), prefixIcon: const Icon(Icons.person))),
      const SizedBox(height: 10),
      TextField(
        controller: _pin,
        obscureText: !_show,
        onSubmitted: (_) => _go(),
        decoration: InputDecoration(
          labelText: L.t('كلمة السر', 'Password'),
          prefixIcon: const Icon(Icons.lock),
          suffixIcon: IconButton(icon: Icon(_show ? Icons.visibility_off : Icons.visibility), onPressed: () => setState(() => _show = !_show)),
        ),
      ),
      const SizedBox(height: 14),
      FilledButton(onPressed: _busy ? null : _go, child: _busy ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : Text(L.t('دخول', 'Log in'))),
      if (_failed) TextButton(onPressed: _forgot, child: Text(L.t('نسيت كلمة السر؟', 'Forgot password?'))),
      const SizedBox(height: 18),
      const Divider(),
      const SizedBox(height: 6),
      Text(L.t('ما عندك حساب؟', 'No account yet?'), textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w700)),
      const SizedBox(height: 6),
      OutlinedButton.icon(onPressed: () => openUrl(site), icon: const Icon(Icons.open_in_new), label: Text(L.t('افتح حساب مكتب', 'Open an agent account'))),
    ]);
  }
}

class OfficeHome extends StatefulWidget {
  const OfficeHome({super.key, required this.cfg, required this.onOut});
  final Map<String, dynamic>? cfg;
  final VoidCallback onOut;
  @override
  State<OfficeHome> createState() => _OfficeHomeState();
}

class _OfficeHomeState extends State<OfficeHome> {
  Map<String, dynamic>? _d;
  String _flat = '', _day = 'asap', _type = '';
  DateTime? _date;
  TimeOfDay? _time;
  final _note = TextEditingController();
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final d = (await Api.i.get('omy') as Map).cast<String, dynamic>();
      if (!mounted) return;
      setState(() {
        _d = d;
        final f = (d['flats'] as List? ?? []);
        if (f.length == 1) _flat = '${f[0]['id']}';
      });
    } catch (e) {
      if (!mounted) return;
      if (!Api.i.loggedIn) {
        widget.onOut();
        return;
      }
      toast(context, '$e', err: true);
    }
  }

  List<String> get _types {
    final t = (widget.cfg?['types'] as List?) ?? const [];
    final l = t.isEmpty ? (L.ar ? typesAr : typesEn) : [for (final x in t) '${(x as List)[L.ar ? 1 : 0]}'];
    return l.sublist(0, l.length - 1); // no "Other": the note says it
  }

  /// English name is saved on the job (managers and cleaners read the same words).
  String _typeEn(String shown) {
    final t = (widget.cfg?['types'] as List?) ?? const [];
    for (final x in t) {
      if ('${(x as List)[1]}' == shown || '${x[0]}' == shown) return '${x[0]}';
    }
    return shown;
  }

  String two(int x) => x.toString().padLeft(2, '0');

  Future<void> _order() async {
    if (_flat.isEmpty) {
      toast(context, L.t('اختار الشقة', 'Choose the flat'), err: true);
      return;
    }
    String date = _day;
    final now = DateTime.now();
    if (_day == 'today') date = ymd(now);
    if (_day == 'tomorrow') date = ymd(now.add(const Duration(days: 1)));
    if (_day == 'date') {
      if (_date == null) {
        toast(context, L.t('اختار التاريخ', 'Choose the date'), err: true);
        return;
      }
      date = ymd(_date!);
    }
    final timed = _day == 'today' || _day == 'tomorrow' || _day == 'date';
    setState(() => _busy = true);
    try {
      final r = await Api.i.post('oorder', {
        'flat': _flat,
        'date': date,
        'time': timed && _time != null ? '${two(_time!.hour)}:${two(_time!.minute)}' : '',
        'type': _typeEn(_type.isEmpty ? _types.first : _type),
        'notes': _note.text.trim(),
      }) as Map;
      _note.clear();
      if (mounted) {
        toast(context, L.t('✅ وصل طلبك رقم #${r['id']}', '✅ Order #${r['id']} received'));
        setState(() {
          _day = 'asap';
          _date = null;
          _time = null;
        });
      }
      await _load();
    } catch (e) {
      if (mounted) toast(context, '$e', err: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _flatDialog([Map? f]) async {
    final label = TextEditingController(text: '${f?['label'] ?? ''}'), addr = TextEditingController(text: '${f?['addr'] ?? ''}');
    final pc = TextEditingController(text: '${f?['pc'] ?? ''}'), notes = TextEditingController(text: '${f?['notes'] ?? ''}');
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(f == null ? L.t('أضف شقة', 'Add a flat') : L.t('عدّل الشقة', 'Edit flat')),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: label, decoration: InputDecoration(labelText: L.t('اسم قصير (مثل Flat 4)', 'Short name (e.g. Flat 4)'))),
            const SizedBox(height: 8),
            TextField(controller: addr, decoration: InputDecoration(labelText: L.t('العنوان', 'Address'))),
            const SizedBox(height: 8),
            TextField(controller: pc, textCapitalization: TextCapitalization.characters, decoration: InputDecoration(labelText: L.t('الرمز البريدي', 'Postcode'))),
            const SizedBox(height: 8),
            TextField(controller: notes, maxLines: 3, decoration: InputDecoration(labelText: L.t('المفتاح، رمز الباب، ملاحظات', 'Key, door code, notes'))),
          ]),
        ),
        actions: [
          if (f != null)
            TextButton(
              onPressed: () async {
                await run(c, () async => Api.i.post('oflat', {'id': f['id'], 'del': 1}));
                if (c.mounted) Navigator.pop(c, true);
              },
              child: Text(L.t('احذف', 'Delete'), style: const TextStyle(color: Colors.red)),
            ),
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(L.t('إلغاء', 'Cancel'))),
          FilledButton(
            onPressed: () async {
              final good = await run(c, () async => Api.i.post('oflat', {'id': f?['id'] ?? '', 'label': label.text.trim(), 'addr': addr.text.trim(), 'pc': pc.text.trim(), 'notes': notes.text.trim()}));
              if (good && c.mounted) Navigator.pop(c, true);
            },
            child: Text(L.t('احفظ', 'Save')),
          ),
        ],
      ),
    );
    if (ok == true) _load();
  }

  Future<void> _cancel(Map j) async {
    final y = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(L.t('إلغاء الطلب #${j['id']}؟', 'Cancel order #${j['id']}?')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(L.t('لا', 'No'))),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(L.t('نعم، ألغِ', 'Yes, cancel'))),
        ],
      ),
    );
    if (y != true || !mounted) return;
    if (await run(context, () async => Api.i.post('ocancel', {'id': j['id']}), ok: L.t('تم الإلغاء', 'Cancelled'))) _load();
  }

  Widget _chip(String k, String label, {bool red = false}) => ChoiceChip(
        label: Text(label),
        selected: _day == k,
        selectedColor: red ? Colors.red.shade100 : kGoldLight,
        onSelected: (_) => setState(() => _day = k),
      );

  @override
  Widget build(BuildContext context) {
    final d = _d;
    if (d == null) return const Center(child: CircularProgressIndicator());
    final flats = (d['flats'] as List? ?? []).cast<Map>();
    final jobs = (d['jobs'] as List? ?? []).cast<Map>();
    final acct = d['acct'] as Map?;
    final extra = (d['extra'] as Map?) ?? {};
    final types = _types;
    if (_type.isNotEmpty && !types.contains(_type)) _type = '';
    final timed = _day == 'today' || _day == 'tomorrow' || _day == 'date';
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(padding: const EdgeInsets.only(bottom: 30), children: [
        Container(
          color: kNavy,
          padding: const EdgeInsets.fromLTRB(16, 14, 8, 14),
          child: Row(children: [
            const Icon(Icons.apartment, color: kGoldLight),
            const SizedBox(width: 10),
            Expanded(child: Text('${d['name'] ?? ''}', style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w700))),
            TextButton(
              onPressed: () async {
                await Api.i.logout();
                widget.onOut();
              },
              child: Text(L.t('خروج', 'Log out'), style: const TextStyle(color: kGoldLight)),
            ),
          ]),
        ),
        if (widget.cfg?['soon'] is Map) SoonCard(widget.cfg!['soon'] as Map),
        if (acct != null && ((acct['owed'] as num?) ?? 0) > 0)
          Card(
            color: const Color(0xFFFFF7E0),
            margin: const EdgeInsets.fromLTRB(12, 10, 12, 0),
            child: ListTile(
              leading: const Icon(Icons.receipt_long, color: kNavy),
              title: Text(L.t('حسابك: £${acct['owed']} للدفع', 'Your account: £${acct['owed']} to pay')),
              subtitle: Text(L.t('شكراً لتعاملك ويانا 🌟 التفاصيل والفواتير بصفحة المكاتب على الموقع.', 'Thank you for working with us 🌟 Invoices are on the agents page of the website.')),
              onTap: () => openUrl('https://${Api.i.host}/office'),
            ),
          ),
        Section(L.t('🧹 طلب تنظيف جديد', '🧹 New clean'), [
          if (flats.isEmpty) Text(L.t('أضف شقتك الأولى حتى تطلب لها تنظيف.', 'Add your first flat to order a clean.'), style: const TextStyle(color: Colors.black54)),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final f in flats)
              InputChip(
                label: Text('${(f['label'] ?? '').toString().isNotEmpty ? f['label'] : f['addr']}'),
                selected: _flat == '${f['id']}',
                selectedColor: kGoldLight,
                onPressed: () => setState(() => _flat = '${f['id']}'),
                onDeleted: () => _flatDialog(f),
                deleteIcon: const Icon(Icons.edit, size: 16),
              ),
            ActionChip(avatar: const Icon(Icons.add, size: 18), label: Text(L.t('شقة', 'Flat')), onPressed: () => _flatDialog()),
          ]),
          const SizedBox(height: 14),
          Text(L.t('متى؟', 'When?'), style: const TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          Wrap(spacing: 8, runSpacing: 8, children: [
            _chip('urgent', L.t('🚨 مستعجل: المستأجر ينتظر', '🚨 Urgent: next tenant waiting'), red: true),
            _chip('asap', L.t('⚡ بأقرب وقت', '⚡ As soon as possible')),
            _chip('today', L.t('اليوم', 'Today')),
            _chip('tomorrow', L.t('باچر', 'Tomorrow')),
            _chip('date', _date == null || _day != 'date' ? L.t('📅 تاريخ آخر', '📅 Other date') : ukD(ymd(_date!))),
          ]),
          if (_day == 'urgent' && '${extra['urgent'] ?? ''}'.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text(L.t('مبلغ إضافي للمستعجل: ${extra['urgent']}', 'Urgent extra charge: ${extra['urgent']}'), style: const TextStyle(color: Colors.red))),
          if (_day == 'asap' && '${extra['asap'] ?? ''}'.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text(L.t('مبلغ إضافي لأقرب وقت: ${extra['asap']}', 'As-soon-as-possible extra: ${extra['asap']}'), style: const TextStyle(color: Colors.black54))),
          if (_day == 'date')
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: OutlinedButton.icon(
                icon: const Icon(Icons.event),
                label: Text(_date == null ? L.t('اختار التاريخ', 'Pick the date') : ukD(ymd(_date!))),
                onPressed: () async {
                  final n = DateTime.now();
                  final p = await showDatePicker(context: context, initialDate: _date ?? n, firstDate: n, lastDate: n.add(const Duration(days: 365)));
                  if (p != null) setState(() => _date = p);
                },
              ),
            ),
          if (timed)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: OutlinedButton.icon(
                icon: const Icon(Icons.schedule),
                label: Text(_time == null ? L.t('الوقت (اختياري)', 'Time (optional)') : '${two(_time!.hour)}:${two(_time!.minute)}'),
                onPressed: () async {
                  final p = await showTimePicker(context: context, initialTime: _time ?? const TimeOfDay(hour: 11, minute: 0));
                  if (p != null) setState(() => _time = p);
                },
              ),
            ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            key: ValueKey('${types.length}${L.ar}'),
            initialValue: _type.isEmpty ? types.first : _type,
            isExpanded: true,
            decoration: InputDecoration(labelText: L.t('نوع التنظيف', 'Type of clean')),
            items: [for (final t in types) DropdownMenuItem(value: t, child: Text(t))],
            onChanged: (v) => setState(() => _type = v ?? ''),
          ),
          const SizedBox(height: 10),
          TextField(controller: _note, maxLines: 2, decoration: InputDecoration(labelText: L.t('ملاحظة لهذا التنظيف (اختياري)', 'Note for this clean (optional)'))),
          const SizedBox(height: 12),
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: _day == 'urgent' ? Colors.red.shade700 : kNavy2),
            onPressed: _busy || flats.isEmpty ? null : _order,
            icon: const Icon(Icons.send),
            label: Text(L.t('أرسل الطلب', 'Send order')),
          ),
        ]),
        Section(L.t('📋 طلباتي', '📋 My orders'), [
          if (jobs.isEmpty) Text(L.t('ماكو طلبات بعد.', 'No orders yet.'), style: const TextStyle(color: Colors.black54)),
          for (final j in jobs)
            Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                onTap: () {
                  final url = '${j['url'] ?? ''}';
                  if (!url.contains('/s/')) return;
                  Navigator.push(context, MaterialPageRoute(builder: (_) => StatusPage(token: url.split('/s/').last.replaceAll('/', ''))));
                },
                title: Text('#${j['id']} · ${j['flat'] ?? j['addr'] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${ukD(j['date'])} ${j['time'] ?? ''} · ${j['type'] ?? ''}'),
                  if ('${j['cleaner'] ?? ''}'.isNotEmpty) Text('🧹 ${j['cleaner']}'),
                  const SizedBox(height: 4),
                  StatusChip('${j['st']}'),
                ]),
                trailing: ['new', 'sent', 'accepted'].contains('${j['st']}')
                    ? IconButton(icon: const Icon(Icons.close, color: Colors.red), tooltip: L.t('إلغاء', 'Cancel'), onPressed: () => _cancel(j))
                    : null,
              ),
            ),
        ]),
      ]),
    );
  }
}
