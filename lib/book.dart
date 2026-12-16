import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';

import 'api.dart';
import 'company.dart';
import 'office_book.dart';
import 'push.dart';
import 'ui.dart';

/// Customer's bookings are remembered on the phone by their status token (no account needed).
class Bookings {
  /// Bookings are kept per company website (the default company keeps the old key).
  static String get _k => Api.i.isDefaultHost ? 'bookings' : 'bookings@${Api.i.host}';

  static List<Map<String, dynamic>> all() {
    final s = Api.i.prefs.getString(_k);
    if (s == null) return [];
    return List<Map<String, dynamic>>.from((jsonDecode(s) as List).map((x) => (x as Map).cast<String, dynamic>()));
  }

  static Future<void> add(String token, [Map<String, dynamic>? info]) async {
    final l = all()..removeWhere((x) => x['t'] == token);
    l.insert(0, {'t': token, ...?info});
    await Api.i.prefs.setString(_k, jsonEncode(l.take(30).toList()));
    Push.register(bookings: [token]);
  }

  static Future<void> remove(String token) async {
    final l = all()..removeWhere((x) => x['t'] == token);
    await Api.i.prefs.setString(_k, jsonEncode(l));
  }

  /// Name, phone, address of the last booking, to fill the next one.
  static Map<String, dynamic> me() {
    final s = Api.i.prefs.getString('me_book');
    return s == null ? {} : (jsonDecode(s) as Map).cast<String, dynamic>();
  }

  static Future<void> saveMe(Map<String, dynamic> m) => Api.i.prefs.setString('me_book', jsonEncode(m));
}

class BookHome extends StatefulWidget {
  const BookHome({super.key, required this.onLang});
  final VoidCallback onLang;
  @override
  State<BookHome> createState() => _BookHomeState();
}

class _BookHomeState extends State<BookHome> {
  int _tab = 0;
  Map<String, dynamic>? _cfg;

  @override
  void initState() {
    super.initState();
    _loadCfg();
    if (Bookings.all().isNotEmpty) _tab = 1;
    if (Api.i.isOffice) _tab = 2;
  }

  Future<void> _loadCfg() async {
    try {
      final c = (await Api.i.get('cfg') as Map).cast<String, dynamic>();
      if (c['company'] != null) await Api.i.prefs.setString('company', '${c['company']}');
      if (mounted) setState(() => _cfg = c);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final wa = '${_cfg?['wa'] ?? ''}';
    return Scaffold(
      appBar: AppBar(
        title: Text('${_cfg?['company'] ?? L.t('اطلب تنظيفًا', 'Book a clean')}'),
        actions: [
          if (wa.isNotEmpty) IconButton(icon: const Icon(Icons.chat), tooltip: 'WhatsApp', onPressed: () => openUrl('https://wa.me/$wa')),
          IconButton(
            icon: const Icon(Icons.business),
            tooltip: L.t('شركة التنظيف', 'Cleaning company'),
            onPressed: () async {
              final r = await showCompanySheet(context, allowLink: false);
              if (r == null || !mounted) return;
              setState(() {
                _cfg = null;
                _tab = Bookings.all().isNotEmpty ? 1 : 0;
              });
              _loadCfg();
            },
          ),
          LangButton(onChanged: () {
            setState(() {});
            widget.onLang();
          }),
        ],
      ),
      body: _tab == 0
          ? BookForm(cfg: _cfg, onBooked: (t) async {
              setState(() => _tab = 1);
              await Navigator.push(context, MaterialPageRoute(builder: (_) => StatusPage(token: t)));
              if (mounted) setState(() {});
            })
          : _tab == 1
              ? _MyBookings(onChanged: () => setState(() {}))
              : OfficeTab(cfg: _cfg),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: [
          NavigationDestination(icon: const Icon(Icons.add_circle), label: L.t('حجز جديد', 'New booking')),
          NavigationDestination(icon: const Icon(Icons.list_alt), label: L.t('حجوزاتي', 'My bookings')),
          NavigationDestination(icon: const Icon(Icons.apartment), label: L.t('للمكاتب', 'Agents')),
        ],
      ),
    );
  }
}

class BookForm extends StatefulWidget {
  const BookForm({super.key, required this.cfg, required this.onBooked});
  final Map<String, dynamic>? cfg;
  final void Function(String token) onBooked;
  @override
  State<BookForm> createState() => _BookFormState();
}

class _BookFormState extends State<BookForm> {
  final _me = Bookings.me();
  late final _name = TextEditingController(text: '${_me['name'] ?? ''}');
  late final _phone = TextEditingController(text: '${_me['phone'] ?? ''}');
  late final _email = TextEditingController(text: '${_me['email'] ?? ''}');
  late final _addr = TextEditingController(text: '${_me['addr'] ?? ''}');
  late final _pc = TextEditingController(text: '${_me['pc'] ?? ''}');
  final _notes = TextEditingController();
  final _other = TextEditingController();
  DateTime? _date;
  TimeOfDay _time = const TimeOfDay(hour: 10, minute: 0);
  int _si = 1, _ti = 0;
  bool _busy = false;
  bool _wa = true;

  /// Cleaning types come from the company's website (plugin setting), else the built-in list.
  List get _ty => (widget.cfg?['types'] as List?) ?? const [];
  List<String> get _types => _ty.isEmpty ? (L.ar ? typesAr : typesEn) : [for (final x in _ty) '${(x as List)[L.ar ? 1 : 0]}'];
  bool get _deep => _ty.isEmpty ? (_ti == 1 || _ti == 3) : (_ti < _ty.length && (_ty[_ti] as List)[2] == true);

  String? get _est {
    final p = (widget.cfg?['prices'] as List?) ?? [];
    if (_si >= p.length) return null;
    var x = (p[_si] as num).toDouble();
    if (x <= 0) return null;
    if (_deep) x *= 1 + ((widget.cfg?['deep'] as num?) ?? 0) / 100;
    return x.round().toString();
  }

  String two(int x) => x.toString().padLeft(2, '0');

  Future<void> _send() async {
    final other = _si == sizesEn.length - 1 || _ti == _types.length - 1;
    if (_name.text.trim().isEmpty || _phone.text.trim().isEmpty || _addr.text.trim().isEmpty || _date == null) {
      toast(context, L.t('املأ الاسم والهاتف والعنوان والتاريخ', 'Please fill name, phone, address and date'), err: true);
      return;
    }
    if (other && _other.text.trim().isEmpty) {
      toast(context, L.t('اكتب نوع المكان أو التنظيف (أخرى)', 'Please describe "Other"'), err: true);
      return;
    }
    setState(() => _busy = true);
    final sizes = L.ar ? sizesAr : sizesEn, types = _types;
    final d = _date!;
    try {
      final r = await Api.i.post('book', {
        'name': _name.text.trim(),
        'phone': _phone.text.trim(),
        'email': _email.text.trim(),
        'addr': _addr.text.trim(),
        'pc': _pc.text.trim(),
        'date': '${d.year}-${two(d.month)}-${two(d.day)}',
        'time': '${two(_time.hour)}:${two(_time.minute)}',
        'size': _si == sizes.length - 1 ? '${sizes[_si]}: ${_other.text.trim()}' : sizes[_si],
        'type': _ti == types.length - 1 ? '${types[_ti]}: ${_other.text.trim()}' : types[_ti],
        'si': _si,
        'ti': _ti,
        'notes': _notes.text.trim(),
        'mkt': Push.offers ? '1' : '0',
        'wa': _wa ? '1' : '0',
      }) as Map;
      final url = '${r['url']}';
      final tok = url.split('/s/').last.replaceAll('/', '');
      await Bookings.saveMe({'name': _name.text.trim(), 'phone': _phone.text.trim(), 'email': _email.text.trim(), 'addr': _addr.text.trim(), 'pc': _pc.text.trim()});
      await Bookings.add(tok, {'id': r['id'], 'date': '${d.year}-${two(d.month)}-${two(d.day)}', 'addr': _addr.text.trim()});
      _notes.clear();
      _other.clear();
      setState(() => _date = null);
      widget.onBooked(tok);
    } catch (e) {
      if (mounted) toast(context, '$e', err: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final sizes = L.ar ? sizesAr : sizesEn, types = _types;
    final other = _si == sizes.length - 1 || _ti == types.length - 1;
    Widget gap() => const SizedBox(height: 10);
    final area = '${widget.cfg?['area'] ?? ''}';
    return ListView(padding: const EdgeInsets.only(bottom: 30), children: [
      if (widget.cfg?['soon'] is Map) SoonCard(widget.cfg!['soon'] as Map),
      Container(
        color: kNavy,
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 18),
        child: Column(children: [
          const Icon(Icons.cleaning_services, color: kGold, size: 44),
          Text(L.t('اطلب تنظيفًا في دقيقة', 'Book a clean in a minute'), style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold)),
          if (area.isNotEmpty) Text(area, style: const TextStyle(color: Colors.white70)),
        ]),
      ),
      Section(L.t('ماذا ننظّف؟', 'What do we clean?'), [
        DropdownButtonFormField<int>(
          initialValue: _si,
          isExpanded: true,
          decoration: InputDecoration(labelText: L.t('المكان', 'Place')),
          items: [for (var i = 0; i < sizes.length; i++) DropdownMenuItem(value: i, child: Text(sizes[i]))],
          onChanged: (v) => setState(() => _si = v ?? 0),
        ),
        gap(),
        DropdownButtonFormField<int>(
          key: ValueKey(types.length),
          initialValue: _ti,
          isExpanded: true,
          decoration: InputDecoration(labelText: L.t('نوع التنظيف', 'Type of clean')),
          items: [for (var i = 0; i < types.length; i++) DropdownMenuItem(value: i, child: Text(types[i]))],
          onChanged: (v) => setState(() => _ti = v ?? 0),
        ),
        if (other) ...[gap(), TextField(controller: _other, decoration: InputDecoration(labelText: L.t('حدّد (أخرى)', 'Please specify (Other)')))],
        if (_est != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(L.t('السعر التقديري: £$_est تقريبًا', 'Estimated price: about £$_est'), style: const TextStyle(fontWeight: FontWeight.bold, color: kNavy))),
      ]),
      Section(L.t('متى؟', 'When?'), [
        Row(children: [
          Expanded(
            child: OutlinedButton.icon(
              icon: const Icon(Icons.event),
              onPressed: () async {
                final now = DateTime.now();
                final p = await showDatePicker(context: context, firstDate: DateTime(now.year, now.month, now.day), lastDate: now.add(const Duration(days: 365)), initialDate: _date ?? now);
                if (p != null) setState(() => _date = p);
              },
              label: Text(_date == null ? L.t('اختر التاريخ', 'Choose date') : '${two(_date!.day)}/${two(_date!.month)}/${_date!.year}'),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: OutlinedButton.icon(
              icon: const Icon(Icons.schedule),
              onPressed: () async {
                final p = await showTimePicker(context: context, initialTime: _time);
                if (p != null) setState(() => _time = p);
              },
              label: Text('${two(_time.hour)}:${two(_time.minute)}'),
            ),
          ),
        ]),
      ]),
      Section(L.t('العنوان والتواصل', 'Address and contact'), [
        TextField(controller: _addr, decoration: InputDecoration(labelText: L.t('العنوان', 'Address'))),
        gap(),
        TextField(controller: _pc, textCapitalization: TextCapitalization.characters, decoration: InputDecoration(labelText: L.t('الرمز البريدي', 'Postcode'))),
        gap(),
        TextField(controller: _name, decoration: InputDecoration(labelText: L.t('الاسم', 'Name'))),
        gap(),
        TextField(controller: _phone, keyboardType: TextInputType.phone, textDirection: TextDirection.ltr, decoration: InputDecoration(labelText: L.t('رقم الهاتف', 'Phone number'))),
        gap(),
        TextField(controller: _email, keyboardType: TextInputType.emailAddress, textDirection: TextDirection.ltr, decoration: InputDecoration(labelText: L.t('البريد (اختياري)', 'Email (optional)'))),
        gap(),
        TextField(controller: _notes, maxLines: 3, decoration: InputDecoration(labelText: L.t('ملاحظات: المفتاح، الدخول، طلبات خاصة', 'Notes: key, access, special requests'))),
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          value: Push.offers,
          onChanged: (v) => Push.setOffers(v ?? true).then((_) => setState(() {})),
          title: Text(L.t('أرسلوا لي العروض والتهاني', 'Send me offers and greetings')),
          subtitle: Text(L.t('يمكنك الإيقاف في أي وقت', 'You can stop any time')),
        ),
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          value: _wa,
          onChanged: (v) => setState(() => _wa = v ?? true),
          title: Text(L.t('أرسلوا لي تحديثات الحجز على واتساب', 'Send me updates about this booking on WhatsApp')),
        ),
      ]),
      Padding(
        padding: const EdgeInsets.all(12),
        child: FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: kGold, foregroundColor: kNavy, minimumSize: const Size(0, 52)),
          onPressed: _busy ? null : _send,
          icon: _busy ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.check_circle),
          label: Text(L.t('أرسل الطلب', 'Send booking'), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
        ),
      ),
    ]);
  }
}

class _MyBookings extends StatelessWidget {
  const _MyBookings({required this.onChanged});
  final VoidCallback onChanged;
  @override
  Widget build(BuildContext context) {
    final l = Bookings.all();
    if (l.isEmpty) return Empty(L.t('لا توجد حجوزات بعد', 'No bookings yet'));
    return ListView(children: [
      StatefulBuilder(
        builder: (ctx, set) => SwitchListTile(
          secondary: const Icon(Icons.campaign, color: kGold),
          value: Push.offers,
          onChanged: (v) => Push.setOffers(v).then((_) => set(() {})),
          title: Text(L.t('العروض والتهاني', 'Offers and greetings')),
          subtitle: Text(L.t('إشعارات حجوزاتك تصلك دائمًا', 'Updates about your bookings always arrive')),
        ),
      ),
      for (final b in l)
        Card(
          margin: const EdgeInsets.fromLTRB(12, 6, 12, 6),
          child: ListTile(
            leading: const Icon(Icons.cleaning_services, color: kNavy),
            title: Text('#${b['id'] ?? ''} · ${ukD('${b['date'] ?? ''}')}'),
            subtitle: Text('${b['addr'] ?? ''}'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () async {
              await Navigator.push(context, MaterialPageRoute(builder: (_) => StatusPage(token: '${b['t']}')));
              onChanged();
            },
            onLongPress: () async {
              await Bookings.remove('${b['t']}');
              onChanged();
            },
          ),
        ),
    ]);
  }
}

/// Booking status with times, after photos, payment and rating.
class StatusPage extends StatefulWidget {
  const StatusPage({super.key, required this.token});
  final String token;
  @override
  State<StatusPage> createState() => _StatusPageState();
}

class _StatusPageState extends State<StatusPage> with WidgetsBindingObserver {
  Map<String, dynamic>? _s;
  String? _err;
  Timer? _t;
  StreamSubscription<Map<String, dynamic>>? _ps;
  int _stars = 0;
  final _rtext = TextEditingController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
    _t = Timer.periodic(const Duration(seconds: 60), (_) => _load());
    _ps = Push.events.listen((_) => _load());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) _load(); // back from paying in the browser
  }

  @override
  void dispose() {
    _t?.cancel();
    _ps?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final s = (await Api.i.get('status', {'t': widget.token}) as Map).cast<String, dynamic>();
      await Bookings.add(widget.token, {'id': s['id'], 'date': s['date'], 'addr': s['addr']});
      if (mounted) setState(() {
        _s = s;
        _err = null;
      });
    } catch (e) {
      if (mounted) setState(() => _err = '$e');
    }
  }

  Future<void> _pay(String path) async {
    await run(context, () async {
      final r = await Api.i.post(path, {'t': widget.token}) as Map;
      await openUrl('${r['url']}');
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = _s;
    return Scaffold(
      appBar: AppBar(title: Text(s == null ? L.t('حالة الطلب', 'Booking status') : '#${s['id']} · ${s['company']}')),
      body: s == null
          ? Center(child: _err == null ? const CircularProgressIndicator() : Text(_err!))
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(padding: const EdgeInsets.only(bottom: 30), children: [
                Section(L.t('حالة طلبك', 'Your booking'), [
                  Text('${ukD('${s['date']}')} ${s['time'] ?? ''} · ${s['addr'] ?? ''}'),
                  const SizedBox(height: 10),
                  ..._steps(s),
                  if ('${s['cleaner'] ?? ''}'.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text('👤 ${L.t('المنظّف', 'Cleaner')}: ${s['cleaner']}')),
                ]),
                if (((s['after'] as List?) ?? []).isNotEmpty) Section(L.t('صور بعد التنظيف', 'After photos'), [PhotoRow(s['after'] as List)]),
                _payBox(s),
                if (s['st'] == 'done') _rateBox(s),
                if ('${s['wa'] ?? ''}'.isNotEmpty)
                  Padding(padding: const EdgeInsets.all(12), child: OutlinedButton.icon(onPressed: () => wa('${s['wa']}', 'Booking #${s['id']}'), icon: const Icon(Icons.chat), label: Text(L.t('تواصل معنا على واتساب', 'Chat with us on WhatsApp')))),
              ]),
            ),
    );
  }

  List<Widget> _steps(Map s) {
    final ts = (s['ts'] as Map?) ?? {};
    final st = '${s['st']}';
    if (st == 'cancelled') return [StatusChip(st)];
    final steps = [
      ['new', L.t('استلمنا طلبك', 'Received')],
      ['sent', L.t('أُرسل إلى منظّف', 'Sent to a cleaner')],
      ['accepted', L.t('تم التأكيد', 'Confirmed')],
      ['started', L.t('بدأ التنظيف', 'Cleaning started')],
      ['done', L.t('انتهى التنظيف', 'Finished')],
    ];
    final cur = ['new', 'sent', 'accepted', 'started', 'done'].indexOf(st);
    return [
      for (var i = 0; i < steps.length; i++)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(children: [
            Icon(i <= cur ? Icons.check_circle : Icons.radio_button_unchecked, color: i <= cur ? St.color(steps[i][0]) : Colors.black26),
            const SizedBox(width: 8),
            Expanded(child: Text(steps[i][1], style: TextStyle(fontWeight: i == cur ? FontWeight.bold : FontWeight.normal, color: i <= cur ? Colors.black87 : Colors.black38))),
            if ((ts[steps[i][0]] as int? ?? 0) > 0 && i <= cur) Text(hm(ts[steps[i][0]] as int), style: const TextStyle(color: Colors.black54, fontSize: 12)),
          ]),
        ),
    ];
  }


  Widget _invBtn(Map s) => '${s['invoice'] ?? ''}'.isEmpty
      ? const SizedBox.shrink()
      : Padding(padding: const EdgeInsets.only(top: 8), child: OutlinedButton.icon(onPressed: () => openUrl('${s['invoice']}'), icon: const Icon(Icons.receipt_long), label: Text(L.t('🧾 الفاتورة', '🧾 Invoice'))));

  Widget _payBox(Map s) {
    final price = '${s['price'] ?? ''}';
    if ('${s['paid'] ?? ''}'.isNotEmpty) return Section(L.t('الدفع', 'Payment'), [Text('£$price ✓ ${L.t('تم الدفع، شكرًا', 'Paid, thank you')}', style: const TextStyle(color: Color(0xFF2E9E5B), fontWeight: FontWeight.bold)), _invBtn(s)]);
    if (price.isEmpty) {
      if ('${s['est'] ?? ''}'.isNotEmpty) return Section(L.t('السعر', 'Price'), [Text(L.t('تقديري £${s['est']}. سيؤكد المكتب السعر.', 'About £${s['est']}. The office will confirm the price.'))]);
      return const SizedBox.shrink();
    }
    return Section(L.t('الدفع', 'Payment'), [
      Text('£$price', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
      const SizedBox(height: 8),
      if (s['can_pay'] == true) FilledButton.icon(onPressed: () => _pay('pay'), icon: const Icon(Icons.credit_card), label: Text(L.t('ادفع بالبطاقة', 'Pay by card'))),
      if (s['can_pp'] == true) Padding(padding: const EdgeInsets.only(top: 8), child: OutlinedButton.icon(onPressed: () => _pay('pp'), icon: const Icon(Icons.account_balance_wallet), label: const Text('PayPal'))),
      if ('${s['ppme'] ?? ''}'.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: OutlinedButton.icon(onPressed: () => openUrl('${s['ppme']}'), icon: const Icon(Icons.account_balance_wallet), label: const Text('PayPal'))),
      if (s['cash'] == true) Padding(padding: const EdgeInsets.only(top: 8), child: Text(L.t('أو ادفع نقدًا للمنظّف', 'Or pay the cleaner in cash'), textAlign: TextAlign.center)),
      _invBtn(s),
    ]);
  }

  Widget _rateBox(Map s) {
    final r = s['rate'] as int? ?? 0;
    if (r > 0) return Section(L.t('تقييمك', 'Your rating'), [Text('★' * r, style: const TextStyle(color: kGold, fontSize: 26))]);
    return Section(L.t('كيف كان التنظيف؟', 'How was the cleaning?'), [
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        for (var i = 1; i <= 5; i++) IconButton(iconSize: 36, onPressed: () => setState(() => _stars = i), icon: Icon(i <= _stars ? Icons.star : Icons.star_border, color: kGold)),
      ]),
      TextField(controller: _rtext, maxLines: 2, decoration: InputDecoration(labelText: L.t('تعليق (اختياري)', 'Comment (optional)'))),
      const SizedBox(height: 8),
      FilledButton(
        onPressed: _stars == 0
            ? null
            : () async {
                await run(context, () => Api.i.post('rate', {'t': widget.token, 'stars': _stars, 'text': _rtext.text.trim()}), ok: L.t('شكرًا لتقييمك', 'Thank you for your rating'));
                _load();
              },
        child: Text(L.t('أرسل التقييم', 'Send rating')),
      ),
    ]);
  }
}
