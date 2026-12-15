import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'api.dart';
import 'push.dart';
import 'login.dart';
import 'ui.dart';

/// Manager app: board, cleaners, settings.
class ManagerHome extends StatefulWidget {
  const ManagerHome({super.key, required this.onLogout, required this.onLang});
  final VoidCallback onLogout;
  final VoidCallback onLang;
  @override
  State<ManagerHome> createState() => _ManagerHomeState();
}

class _ManagerHomeState extends State<ManagerHome> with WidgetsBindingObserver {
  Map<String, dynamic>? _d;
  String? _err;
  Timer? _t;
  StreamSubscription<Map<String, dynamic>>? _ps;
  int _tab = 0;
  String _filter = 'open';
  Set<String> _seen = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    load();
    _t = Timer.periodic(const Duration(seconds: 30), (_) => load(quiet: true));
    _ps = Push.events.listen((_) => load(quiet: true));
    _os = Push.opens.listen((_) => _openPending());
  }

  StreamSubscription<int>? _os;
  bool _opening = false;

  /// A tapped notification about a job opens that job straight away.
  Future<void> _openPending() async {
    if (_opening || Push.pendingJob == null) return;
    if (_d == null) return; // opened after the first load
    final id = Push.takeJob()!;
    _opening = true;
    if (job(id) == null) await load(quiet: true);
    _opening = false;
    if (!mounted || job(id) == null) return;
    setState(() => _tab = 0);
    Navigator.of(context).popUntil((r) => r.isFirst);
    await Navigator.push(context, MaterialPageRoute(builder: (_) => ManagerJob(id: id, board: this)));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) load(quiet: true);
  }

  @override
  void dispose() {
    _t?.cancel();
    _ps?.cancel();
    _os?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> load({bool quiet = false}) async {
    try {
      final d = (await Api.i.get('board') as Map).cast<String, dynamic>();
      // Beep for new bookings and for jobs waiting for a check (also when sent again).
      final keys = <String>{
        for (final j in d['jobs'] as List)
          if (j['st'] == 'new' || j['st'] == 'check') '${j['id']}:${j['st']}:${(j['fix'] as List? ?? []).length}',
      };
      if (_d != null && keys.difference(_seen).isNotEmpty) {
        SystemSound.play(SystemSoundType.alert);
        HapticFeedback.heavyImpact();
      }
      _seen = keys;
      if (mounted) setState(() {
        _d = d;
        _err = null;
      });
      if (Push.pendingJob != null) Future.microtask(_openPending);
    } catch (e) {
      if (e is ApiError && e.status == 401) {
        widget.onLogout();
        return;
      }
      if (e is ApiError && e.status == 403) {
        if (mounted) setState(() => _err = L.t('هذا الحساب ليس حساب مدير', 'This account is not a manager'));
        return;
      }
      if (!quiet && mounted) setState(() => _err = '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final titles = [L.t('اللوحة', 'Board'), L.t('المنظفون', 'Cleaners'), L.t('الإعدادات', 'Settings')];
    Widget body;
    if (_d == null) {
      body = Center(
        child: _err == null
            ? const CircularProgressIndicator()
            : Column(mainAxisSize: MainAxisSize.min, children: [
                Padding(padding: const EdgeInsets.all(16), child: Text(_err!, textAlign: TextAlign.center)),
                TextButton(onPressed: load, child: Text(L.t('أعد المحاولة', 'Retry'))),
                TextButton(onPressed: () async {
                  await Api.i.logout();
                  widget.onLogout();
                }, child: Text(L.t('تسجيل الخروج', 'Log out'))),
              ]),
      );
    } else {
      body = [_board(), CleanersTab(d: _d!, reload: load), SettingsTab(d: _d!, reload: load)][_tab];
    }
    return Scaffold(
      appBar: AppBar(
        title: Text(_tab == 0 ? '${_d?['company'] ?? titles[0]}' : titles[_tab]),
        actions: [
          LangButton(onChanged: () {
            setState(() {});
            widget.onLang();
          }),
          IconButton(icon: const Icon(Icons.account_circle), onPressed: () => showModalBottomSheet(context: context, isScrollControlled: true, builder: (_) => AccountSheet(onLogout: widget.onLogout))),
        ],
      ),
      body: body,
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: [
          NavigationDestination(icon: const Icon(Icons.dashboard), label: titles[0]),
          NavigationDestination(icon: Badge(isLabelVisible: _pendN > 0, label: Text('$_pendN'), child: const Icon(Icons.people)), label: titles[1]),
          NavigationDestination(icon: const Icon(Icons.settings), label: titles[2]),
        ],
      ),
    );
  }

  int get _pendN => ((_d?['pending'] as List?) ?? const []).length;

  Widget _board() {
    final jobs = List<Map>.from(_d!['jobs'] as List);
    final cls = List<Map>.from(_d!['cleaners'] as List);
    final count = <String, int>{};
    for (final j in jobs) {
      count['${j['st']}'] = (count['${j['st']}'] ?? 0) + 1;
    }
    bool open(Map j) => !['done', 'cancelled'].contains(j['st']);
    final shown = jobs.where((j) => _filter == 'open' ? open(j) : (_filter == 'all' ? true : j['st'] == _filter)).toList()
      ..sort((a, b) {
        if (_filter == 'open') {
          final p = St.order.indexOf('${a['st']}').compareTo(St.order.indexOf('${b['st']}'));
          if (p != 0) return p;
          return '${a['date']} ${a['time']}'.compareTo('${b['date']} ${b['time']}');
        }
        return '${b['date']} ${b['time']}'.compareTo('${a['date']} ${a['time']}');
      });
    // Cleaners now: who is busy (started) / booked (accepted) today.
    final today = '${_d!['today']}';
    final busy = <int, String>{};
    for (final j in jobs) {
      if (j['date'] == today && (j['st'] == 'started' || j['st'] == 'check')) busy[j['cl'] as int] = 'started';
      if (j['date'] == today && j['st'] == 'accepted' && !busy.containsKey(j['cl'])) busy[j['cl'] as int] = 'accepted';
    }
    final away = '${_d!['settings']['away']}' == '1';
    return RefreshIndicator(
      onRefresh: load,
      child: ListView(padding: const EdgeInsets.only(bottom: 24), children: [
        if (_pendN > 0)
          Card(
            color: const Color(0xFFFFF4D6),
            margin: const EdgeInsets.fromLTRB(12, 10, 12, 0),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: const BorderSide(color: kGold, width: 2)),
            child: ListTile(
              leading: const Icon(Icons.person_add, color: kNavy),
              title: Text(L.t('🆕 $_pendN منظّف جديد ينتظر موافقتك', '🆕 $_pendN new cleaner(s) waiting for your OK'), style: const TextStyle(fontWeight: FontWeight.bold)),
              trailing: FilledButton(onPressed: () => setState(() => _tab = 1), child: Text(L.t('افتح', 'Open'))),
              onTap: () => setState(() => _tab = 1),
            ),
          ),
        if (away)
          Container(
            color: const Color(0xFFFFF4D6),
            padding: const EdgeInsets.all(10),
            child: Text(L.t('وضع «غائب» مفعّل: الطلبات توزَّع تلقائيًا', '"Away" is on: jobs are dispatched automatically'), textAlign: TextAlign.center),
          ),
        SizedBox(
          height: 52,
          child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8), children: [
            _chip('open', L.t('المفتوحة', 'Open'), jobs.where(open).length, kNavy),
            for (final s in St.order) if ((count[s] ?? 0) > 0) _chip(s, St.name(s), count[s]!, St.color(s)),
            _chip('all', L.t('الكل', 'All'), jobs.length, Colors.blueGrey),
          ]),
        ),
        if (cls.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
              Text(L.t('المنظفون الآن:', 'Cleaners now:'), style: const TextStyle(fontWeight: FontWeight.bold)),
              for (final c in cls)
                Chip(
                  visualDensity: VisualDensity.compact,
                  avatar: CircleAvatar(backgroundColor: (c['off'] as List).contains(today) ? Colors.grey : (busy[c['id']] == 'started' ? St.color('started') : (busy[c['id']] == 'accepted' ? St.color('accepted') : St.color('done'))), radius: 6),
                  label: Text('${c['name']}', style: const TextStyle(fontSize: 12)),
                ),
            ]),
          ),
        if (shown.isEmpty) Empty(L.t('لا توجد طلبات هنا', 'No jobs here')),
        for (final j in shown) _JobTile(j: j, onTap: () => _open(j)),
      ]),
    );
  }

  Widget _chip(String key, String label, int n, Color c) => Padding(
        padding: const EdgeInsetsDirectional.only(end: 6),
        child: ChoiceChip(
          selected: _filter == key,
          selectedColor: c,
          labelStyle: TextStyle(color: _filter == key ? Colors.white : c, fontWeight: FontWeight.bold),
          side: BorderSide(color: c),
          showCheckmark: false,
          label: Text('$label $n'),
          onSelected: (_) => setState(() => _filter = key),
        ),
      );

  Future<void> _open(Map j) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => ManagerJob(id: j['id'] as int, board: this)));
    load(quiet: true);
  }

  Map<String, dynamic>? job(int id) {
    for (final j in (_d?['jobs'] as List? ?? [])) {
      if (j['id'] == id) return (j as Map).cast<String, dynamic>();
    }
    return null;
  }
}

class _JobTile extends StatelessWidget {
  const _JobTile({required this.j, required this.onTap});
  final Map j;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final st = '${j['st']}';
    final urg = '${j['urgent']}' == '1' && st != 'done' && st != 'cancelled';
    return Card(
      color: urg ? const Color(0xFFFFF1F1) : null,
      margin: const EdgeInsets.fromLTRB(12, 5, 12, 5),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: urg ? const Color(0xFFC53030) : St.color(st), width: urg ? 3 : 2)),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Text('#${j['id']}', style: const TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(width: 8),
              Expanded(child: Text('${ukD(j['date'])} ${j['time'] ?? ''}', overflow: TextOverflow.ellipsis)),
              StatusChip(st),
            ]),
            if (urg) const UrgentTag(),
            const SizedBox(height: 4),
            Text('${j['addr'] ?? ''} ${j['pc'] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis),
            Text([j['size'], j['type'], if ('${j['clname']}'.isNotEmpty) '👤 ${j['clname']}', if ('${j['price']}'.isNotEmpty) '£${j['price']}${'${j['paid']}'.isNotEmpty ? ' ✓' : ''}'].where((x) => x != null && '$x'.isNotEmpty).join(' · '),
                style: const TextStyle(color: Colors.black54, fontSize: 13)),
            if ((j['issues'] as List? ?? []).isNotEmpty) Text('⚠ ${L.t('بلاغ', 'report')} (${(j['issues'] as List).length})', style: const TextStyle(color: Colors.deepOrange)),
          ]),
        ),
      ),
    );
  }
}

/// One job: dispatch, review, price, payment, cancel, history.
class ManagerJob extends StatefulWidget {
  const ManagerJob({super.key, required this.id, required this.board});
  final int id;
  final _ManagerHomeState board;
  @override
  State<ManagerJob> createState() => _ManagerJobState();
}

class _ManagerJobState extends State<ManagerJob> {
  bool _busy = false;
  Map<String, dynamic>? get j => widget.board.job(widget.id);
  Timer? _t;
  StreamSubscription? _ps;

  // Keep the open job up to date: what the cleaner does shows here without going back.
  Future<void> _refresh() async {
    await widget.board.load(quiet: true);
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    _refresh();
    _t = Timer.periodic(const Duration(seconds: 20), (_) => _refresh());
    _ps = Push.events.listen((_) => _refresh());
  }

  @override
  void dispose() {
    _t?.cancel();
    _ps?.cancel();
    super.dispose();
  }

  Future<void> _do(Future<void> Function() f, {String? ok}) async {
    setState(() => _busy = true);
    await run(context, () async {
      await f();
      await widget.board.load(quiet: true);
    }, ok: ok);
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _dispatch() async {
    final d = widget.board._d!;
    final cls = List<Map>.from(d['cleaners'] as List);
    final jobs = List<Map>.from(d['jobs'] as List);
    final job = j!;
    final c = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * .75),
          child: ListView(shrinkWrap: true, children: [
            Padding(padding: const EdgeInsets.all(16), child: Text(L.t('أرسل إلى منظّف', 'Send to a cleaner'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold))),
            if (cls.isEmpty) Empty(L.t('أضف منظفين أولًا من تبويب «المنظفون»', 'Add cleaners first in the Cleaners tab')),
            for (final c in cls)
              Builder(builder: (_) {
                final warn = <String>[];
                if ((c['off'] as List).contains(job['date'])) warn.add(L.t('في إجازة', 'day off'));
                if ((job['rej'] as List).contains(c['id'])) warn.add(L.t('رفضه سابقًا', 'rejected before'));
                final same = jobs.where((x) => x['cl'] == c['id'] && x['date'] == job['date'] && x['id'] != job['id'] && !['cancelled', 'done'].contains(x['st'])).toList();
                if (same.isNotEmpty) warn.add(L.t('لديه ${same.length} عمل في نفس اليوم', '${same.length} job(s) same day'));
                return ListTile(
                  leading: CircleAvatar(backgroundColor: warn.isEmpty ? St.color('done') : Colors.orange, child: const Icon(Icons.person, color: Colors.white)),
                  title: Text('${c['name']}'),
                  subtitle: warn.isEmpty ? Text(L.t('متاح', 'free')) : Text(warn.join(' · '), style: const TextStyle(color: Colors.deepOrange)),
                  trailing: Text(c['push'] as int > 0 ? '🔔' : '🔕'),
                  onTap: () => Navigator.pop(ctx, c['id'] as int),
                );
              }),
          ]),
        ),
      ),
    );
    if (c == null) return;
    await _do(() => Api.i.post('dispatch', {'id': widget.id, 'cl': c}), ok: L.t('أُرسل ✓', 'Sent ✓'));
    // Offer to tell the cleaner on WhatsApp too.
    final cl = cls.firstWhere((x) => x['id'] == c, orElse: () => {});
    if ('${cl['wa'] ?? ''}'.isNotEmpty && mounted) {
      final yes = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          content: Text(L.t('أرسل تنبيهًا للمنظّف على واتساب أيضًا؟', 'Also tell the cleaner on WhatsApp?')),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(L.t('لا', 'No'))),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('WhatsApp')),
          ],
        ),
      );
      if (yes == true) wa('${cl['wa']}', L.t('لديك عمل جديد #${widget.id} بتاريخ ${ukD(job['date'])} ${job['time']} في ${job['addr']}. افتح تطبيق المنظّف للقبول.', 'New job #${widget.id} on ${ukD(job['date'])} ${job['time']} at ${job['addr']}. Open the Cleaner app to accept.'));
    }
  }

  Future<String?> _ask(String title, {String initial = '', String label = '', bool number = false, int lines = 1}) {
    final c = TextEditingController(text: initial);
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(controller: c, maxLines: lines, autofocus: true, keyboardType: number ? const TextInputType.numberWithOptions(decimal: true) : null, decoration: InputDecoration(labelText: label)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(L.t('إلغاء', 'Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text), child: Text(L.t('حفظ', 'Save'))),
        ],
      ),
    );
  }

  Future<bool> _sure(String q) async =>
      (await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(content: Text(q), actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(L.t('لا', 'No'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(L.t('نعم', 'Yes'))),
        ]),
      )) ==
      true;

  @override
  Widget build(BuildContext context) {
    final job = j;
    if (job == null) {
      return Scaffold(appBar: AppBar(), body: Empty(L.t('الطلب غير موجود', 'Job not found')));
    }
    final st = '${job['st']}';
    final ts = (job['ts'] as Map?) ?? {};
    final fix = (job['fix'] as List?) ?? [];
    final issues = (job['issues'] as List?) ?? [];
    final paid = '${job['paid'] ?? ''}'.isNotEmpty;
    final settings = widget.board._d!['settings'] as Map;
    final addr = '${job['addr'] ?? ''} ${job['pc'] ?? ''}'.trim();
    return Scaffold(
      appBar: AppBar(title: Text('#${widget.id}'), actions: [Padding(padding: const EdgeInsets.all(12), child: StatusChip(st))]),
      body: Stack(children: [
        RefreshIndicator(onRefresh: _refresh, child: ListView(padding: const EdgeInsets.only(bottom: 40), children: [
          Section(L.t('الطلب', 'Booking'), [
            JobInfo(job),
            if ('${job['email'] ?? ''}'.isNotEmpty) Text('✉ ${job['email']}'),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: [
              if ('${job['phone'] ?? ''}'.isNotEmpty) OutlinedButton.icon(onPressed: () => call('${job['phone']}'), icon: const Icon(Icons.call), label: Text(L.t('اتصل بالعميل', 'Call customer'))),
              if ('${job['phone'] ?? ''}'.isNotEmpty) OutlinedButton.icon(onPressed: () => wa('${job['phone']}'.replaceAll(RegExp(r'\D'), '').replaceFirst(RegExp(r'^0'), '44'), L.t('تابع طلبك: ${job['status_url']}', 'Follow your booking: ${job['status_url']}')), icon: const Icon(Icons.chat), label: Text(L.t('رابط المتابعة', 'Status link'))),
              if (addr.isNotEmpty) OutlinedButton.icon(onPressed: () => maps(addr), icon: const Icon(Icons.directions), label: Text(L.t('الخريطة', 'Map'))),
            ]),
          ]),
          // Dispatch
          if (st == 'new' || st == 'sent')
            Section(st == 'new' ? L.t('أرسله إلى منظّف', 'Send to a cleaner') : '${L.t('أُرسل إلى', 'Sent to')} ${job['clname']} · ${hm(job['sent_at'] as int? ?? 0)}', [
              if ((job['noone'] as int? ?? 0) > 0) Text(L.t('لم يجد التوزيع التلقائي منظّفًا متاحًا', 'Auto dispatch found nobody free'), style: const TextStyle(color: Colors.deepOrange)),
              FilledButton.icon(onPressed: _busy ? null : _dispatch, icon: const Icon(Icons.send), label: Text(st == 'new' ? L.t('اختر منظّفًا', 'Choose a cleaner') : L.t('أرسله لمنظّف آخر', 'Send to another cleaner'))),
            ]),
          // Review
          if (st == 'check')
            Section(L.t('🟣 راجع الصور ووافق', '🟣 Check the photos and approve'), [
              Text(L.t('يوافَق تلقائيًا بعد ${settings['review_min']} دقائق', 'Approved automatically after ${settings['review_min']} minutes')),
              const SizedBox(height: 6),
              PhotoRow((job['after'] as List?) ?? []),
              const SizedBox(height: 8),
              Row(children: [
                Expanded(child: FilledButton.icon(style: FilledButton.styleFrom(backgroundColor: const Color(0xFF2E9E5B)), onPressed: _busy ? null : () => _do(() => Api.i.post('review', {'id': widget.id, 'do': 'ok'}), ok: L.t('تمت الموافقة ✓', 'Approved ✓')), icon: const Icon(Icons.verified), label: Text(L.t('موافقة', 'Approve')))),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _busy
                        ? null
                        : () async {
                            final n = await _ask(L.t('ماذا يجب تحسينه؟', 'What needs fixing?'), lines: 3);
                            if (n != null && n.trim().isNotEmpty) await _do(() => Api.i.post('review', {'id': widget.id, 'do': 'fix', 'note': n.trim()}), ok: L.t('أُرسل للمنظّف', 'Sent to the cleaner'));
                          },
                    icon: const Icon(Icons.undo),
                    label: Text(L.t('اطلب تحسينًا', 'Ask for a fix')),
                  ),
                ),
              ]),
            ]),
          // Photos
          if (((job['before'] as List?) ?? []).isNotEmpty || ((job['after'] as List?) ?? []).isNotEmpty)
            Section(L.t('الصور', 'Photos'), [
              if (((job['before'] as List?) ?? []).isNotEmpty) ...[Text(L.t('قبل', 'Before')), PhotoRow(job['before'] as List), const SizedBox(height: 8)],
              if (((job['after'] as List?) ?? []).isNotEmpty) ...[Text(L.t('بعد', 'After')), PhotoRow(job['after'] as List)],
            ]),
          if (fix.isNotEmpty)
            Section(L.t('طلبات التحسين', 'Fix requests'), [
              for (final f in fix) Padding(padding: const EdgeInsets.only(bottom: 6), child: Text('↩ ${hm(f['t'] as int? ?? 0)} ${f['by']}: ${f['note']}${'${f['reply'] ?? ''}'.isNotEmpty ? '\n   💬 ${f['reply']}' : ''}')),
            ]),
          if (issues.isNotEmpty)
            Section(L.t('⚠ بلاغات', '⚠ Reports'), [
              for (final i in issues) ...[Text('${i['t']} · ${i['by']} · ${i['kind']}\n${i['text']}'), PhotoRow((i['ph'] as List?) ?? []), const Divider()],
            ]),
          // Money
          Section(L.t('السعر والدفع', 'Price and payment'), [
            Text(paid ? '£${job['price']} ✓ ${L.t('مدفوع', 'paid')} (${job['paid']})' : ('${job['price']}'.isNotEmpty ? '£${job['price']} · ${L.t('غير مدفوع', 'not paid')}' : L.t('لم يحدَّد السعر', 'No price set'))),
            if (!paid) ...[
              const SizedBox(height: 8),
              Wrap(spacing: 8, runSpacing: 8, children: [
                OutlinedButton.icon(
                  onPressed: _busy
                      ? null
                      : () async {
                          final p = await _ask(L.t('سعر هذا الطلب (£)', 'Price for this job (£)'), initial: '${job['price'] ?? job['est'] ?? ''}', number: true);
                          if (p != null) await _do(() => Api.i.post('price', {'id': widget.id, 'price': p}), ok: L.t('حُفظ السعر', 'Price saved'));
                        },
                  icon: const Icon(Icons.edit),
                  label: Text(L.t('حدّد السعر', 'Set price')),
                ),
                OutlinedButton.icon(onPressed: _busy ? null : () async {
                  if (await _sure(L.t('استلمت المبلغ نقدًا؟', 'Received the money in cash?'))) await _do(() => Api.i.post('cash', {'id': widget.id, 'how': 'cash'}), ok: '✓');
                }, icon: const Icon(Icons.payments), label: Text(L.t('استلمت نقدًا', 'Got cash'))),
                if ('${settings['pp_me'] ?? ''}'.isNotEmpty || settings['pp_sec'] == true)
                  OutlinedButton.icon(onPressed: _busy ? null : () async {
                    if (await _sure(L.t('استلمت المبلغ عبر PayPal؟', 'Received it by PayPal?'))) await _do(() => Api.i.post('cash', {'id': widget.id, 'how': 'paypal'}), ok: '✓');
                  }, icon: const Icon(Icons.account_balance_wallet), label: Text(L.t('استلمت PayPal', 'Got PayPal'))),
              ]),
            ],
          ]),
          if ((job['rate'] as int? ?? 0) > 0) Section(L.t('تقييم العميل', 'Customer rating'), [Text('${'★' * (job['rate'] as int)} ${job['rtext'] ?? ''}', style: const TextStyle(color: kGold, fontSize: 18))]),
          // Timeline + log
          Section(L.t('السجل', 'History'), [
            for (final s in St.order) if ((ts[s] as int? ?? 0) > 0) Row(children: [CircleAvatar(radius: 5, backgroundColor: St.color(s)), const SizedBox(width: 8), Text('${St.name(s)} · ${hm(ts[s] as int)}')]),
            const Divider(),
            for (final l in ((job['log'] as List?) ?? []).reversed) logLine(l),
          ]),
          if (st != 'done' && st != 'cancelled')
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: TextButton.icon(
                onPressed: _busy ? null : () async {
                  if (await _sure(L.t('إلغاء هذا الطلب؟', 'Cancel this job?'))) await _do(() => Api.i.post('cancel', {'id': widget.id}), ok: L.t('أُلغي', 'Cancelled'));
                },
                icon: const Icon(Icons.cancel, color: Colors.red),
                label: Text(L.t('إلغاء الطلب', 'Cancel job'), style: const TextStyle(color: Colors.red)),
              ),
            ),
        ])),
        if (_busy) Container(color: Colors.black12, alignment: Alignment.center, child: const CircularProgressIndicator()),
      ]),
    );
  }
}

/// Cleaners: add (name + phone), WhatsApp login link, remove.
class CleanersTab extends StatelessWidget {
  const CleanersTab({super.key, required this.d, required this.reload});
  final Map<String, dynamic> d;
  final Future<void> Function({bool quiet}) reload;

  Future<void> _link(BuildContext ctx, Map c) async {
    try {
      final r = await Api.i.post('cleaners', {'do': 'link', 'id': c['id']});
      final link = '${r['link']}';
      final digits = '${r['wa'] ?? ''}';
      final msg = L.t('مرحبًا ${c['name']}، هذا رابط دخولك إلى تطبيق المنظّف (يعمل مرة واحدة خلال 7 أيام): $link', 'Hi ${c['name']}, here is your login link for the Cleaner app (works once, within 7 days): $link');
      if (digits.isNotEmpty) {
        wa(digits, msg);
      } else {
        await Clipboard.setData(ClipboardData(text: msg));
        if (ctx.mounted) toast(ctx, L.t('نُسخ الرابط', 'Link copied'));
      }
    } catch (e) {
      if (ctx.mounted) toast(ctx, '$e', err: true);
    }
  }

  Future<void> _add(BuildContext ctx) async {
    final name = TextEditingController(), phone = TextEditingController(), email = TextEditingController(), pin = TextEditingController();
    final ok = await showDialog<bool>(
      context: ctx,
      builder: (c) => AlertDialog(
        title: Text(L.t('أضف منظّفًا', 'Add a cleaner')),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: name, decoration: InputDecoration(labelText: L.t('الاسم', 'Name'))),
          const SizedBox(height: 8),
          TextField(controller: phone, keyboardType: TextInputType.phone, textDirection: TextDirection.ltr, decoration: InputDecoration(labelText: L.t('رقم الهاتف', 'Phone number'))),
          const SizedBox(height: 8),
          TextField(controller: pin, textDirection: TextDirection.ltr, decoration: InputDecoration(labelText: L.t('رقم سري لها (4 إلى 6 أرقام)', 'PIN for them (4 to 6 digits)'), helperText: L.t('تدخل بالرقم وهذه الكلمة، بدون رابط', 'They log in with phone + this, no link needed'))),
          const SizedBox(height: 8),
          TextField(controller: email, keyboardType: TextInputType.emailAddress, textDirection: TextDirection.ltr, decoration: InputDecoration(labelText: L.t('البريد (اختياري)', 'Email (optional)'))),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(L.t('إلغاء', 'Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(L.t('إضافة', 'Add'))),
        ],
      ),
    );
    if (ok != true) return;
    try {
      final r = await Api.i.post('cleaners', {'do': 'add', 'name': name.text.trim(), 'phone': phone.text.trim(), 'email': email.text.trim(), if (pin.text.trim().isNotEmpty) 'pin': pin.text.trim()});
      await reload(quiet: true);
      if (pin.text.trim().isNotEmpty && ctx.mounted) {
        toast(ctx, L.t('أُضيفت ✓ تدخل الآن برقمها وكلمة السر', 'Added ✓ They can log in now with phone + password'));
      } else if (r['link'] != null && ctx.mounted) {
        wa('${r['wa']}', L.t('مرحبًا ${name.text.trim()}، هذا رابط دخولك إلى تطبيق المنظّف (يعمل مرة واحدة خلال 7 أيام): ${r['link']}', 'Hi ${name.text.trim()}, here is your login link for the Cleaner app (works once, within 7 days): ${r['link']}'));
      } else if (ctx.mounted) {
        toast(ctx, L.t('أُضيف ✓', 'Added ✓'));
      }
    } catch (e) {
      if (ctx.mounted) toast(ctx, '$e', err: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cls = List<Map>.from(d['cleaners'] as List);
    final pend = List<Map>.from((d['pending'] as List?) ?? []);
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(backgroundColor: kGold, onPressed: () => _add(context), icon: const Icon(Icons.person_add), label: Text(L.t('أضف منظّفًا', 'Add cleaner'))),
      body: RefreshIndicator(
        onRefresh: () => reload(),
        child: ListView(padding: const EdgeInsets.only(bottom: 90), children: [
          if (pend.isNotEmpty)
            Card(
              margin: const EdgeInsets.fromLTRB(12, 10, 12, 5),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: const BorderSide(color: kGold, width: 2)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Padding(padding: const EdgeInsets.fromLTRB(16, 12, 16, 4), child: Text('🆕 ${L.t('طلبات انضمام جديدة', 'New sign-ups')}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16))),
                for (final c in pend)
                  ListTile(
                    title: Text('${c['name']}'),
                    subtitle: Text('${c['phone'] ?? ''}', textDirection: TextDirection.ltr),
                    trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                      OutlinedButton(
                        style: OutlinedButton.styleFrom(foregroundColor: Colors.red, side: const BorderSide(color: Colors.red)),
                        onPressed: () async {
                          final yes = await showDialog<bool>(
                            context: context,
                            builder: (dc) => AlertDialog(
                              content: Text(L.t('ترفض ${c['name']}؟ يُحذف طلبه.', 'Decline ${c['name']}? The sign-up is deleted.')),
                              actions: [
                                TextButton(onPressed: () => Navigator.pop(dc, false), child: Text(L.t('لا', 'No'))),
                                TextButton(onPressed: () => Navigator.pop(dc, true), child: Text(L.t('رفض', 'Decline'), style: const TextStyle(color: Colors.red))),
                              ],
                            ),
                          );
                          if (yes != true || !context.mounted) return;
                          await run(context, () => Api.i.post('cleaners', {'do': 'decline', 'id': c['id']}));
                          await reload(quiet: true);
                        },
                        child: Text(L.t('رفض', 'Decline')),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(
                        onPressed: () async {
                          final ok = await run(context, () => Api.i.post('cleaners', {'do': 'approve', 'id': c['id']}),
                              ok: L.t('تم القبول. يدخل الآن برقمه وكلمة سرّه.', 'Approved. They can log in now with their phone and password.'));
                          if (ok) await reload(quiet: true);
                        },
                        child: Text(L.t('قبول', 'Approve')),
                      ),
                    ]),
                  ),
              ]),
            ),
          if (cls.isEmpty) Empty(L.t('لا يوجد منظفون بعد', 'No cleaners yet')),
          for (final c in cls)
            Card(
              margin: const EdgeInsets.fromLTRB(12, 5, 12, 5),
              child: ListTile(
                title: Text('${c['name']} ${c['push'] as int > 0 ? '🔔' : '🔕'}'),
                subtitle: Text([
                  '${c['phone'] ?? ''}',
                  c['pin'] == true ? L.t('لديه كلمة سر', 'has password') : L.t('بلا كلمة سر', 'no password'),
                  if (c['reset'] == true) L.t('🔑 نسي كلمة السر', '🔑 forgot password'),
                  if ((c['off'] as List).isNotEmpty) '${L.t('إجازة', 'off')}: ${(c['off'] as List).map((x) => ukD('$x')).join(', ')}',
                ].where((x) => x.isNotEmpty).join(' · ')),
                trailing: PopupMenuButton<String>(
                  onSelected: (v) async {
                    if (v == 'link') await _link(context, c);
                    if (v == 'pin' && context.mounted) {
                      final t = TextEditingController();
                      final p = await showDialog<String>(
                        context: context,
                        builder: (x) => AlertDialog(
                          title: Text(L.t('كلمة سر جديدة لـ ${c['name']}', 'New password for ${c['name']}')),
                          content: TextField(controller: t, autofocus: true, textDirection: TextDirection.ltr, decoration: InputDecoration(labelText: L.t('4 إلى 6 أرقام', '4 to 6 digits'))),
                          actions: [
                            TextButton(onPressed: () => Navigator.pop(x), child: Text(L.t('إلغاء', 'Cancel'))),
                            FilledButton(onPressed: () => Navigator.pop(x, t.text.trim()), child: Text(L.t('حفظ', 'Save'))),
                          ],
                        ),
                      );
                      if (p != null && p.isNotEmpty && context.mounted) {
                        await run(context, () => Api.i.post('cleaners', {'do': 'pin', 'id': c['id'], 'pin': p}), ok: L.t('حُفظت. أخبرها بكلمة السر الجديدة.', 'Saved. Tell them the new password.'));
                        await reload(quiet: true);
                      }
                    }
                    if (v == 'call') call('${c['phone']}');
                    if (v == 'remove' && context.mounted) {
                      final yes = await showDialog<bool>(
                        context: context,
                        builder: (x) => AlertDialog(content: Text(L.t('إزالة ${c['name']} من المنظفين؟', 'Remove ${c['name']} from cleaners?')), actions: [
                          TextButton(onPressed: () => Navigator.pop(x, false), child: Text(L.t('لا', 'No'))),
                          FilledButton(onPressed: () => Navigator.pop(x, true), child: Text(L.t('إزالة', 'Remove'))),
                        ]),
                      );
                      if (yes == true && context.mounted) {
                        await run(context, () => Api.i.post('cleaners', {'do': 'remove', 'id': c['id']}));
                        await reload(quiet: true);
                      }
                    }
                  },
                  itemBuilder: (_) => [
                    PopupMenuItem(value: 'pin', child: Text(L.t('🔑 ضع كلمة سر', '🔑 Set a password'))),
                    PopupMenuItem(value: 'link', child: Text(L.t('📲 أرسل رابط الدخول بواتساب', '📲 Send login link on WhatsApp'))),
                    if ('${c['phone'] ?? ''}'.isNotEmpty) PopupMenuItem(value: 'call', child: Text(L.t('📞 اتصال', '📞 Call'))),
                    PopupMenuItem(value: 'remove', child: Text(L.t('🗑 إزالة', '🗑 Remove'))),
                  ],
                ),
              ),
            ),
        ]),
      ),
    );
  }
}

/// Settings the manager can change in the app (keys and payment accounts stay on the website).
class SettingsTab extends StatefulWidget {
  const SettingsTab({super.key, required this.d, required this.reload});
  final Map<String, dynamic> d;
  final Future<void> Function({bool quiet}) reload;
  @override
  State<SettingsTab> createState() => _SettingsTabState();
}

class _SettingsTabState extends State<SettingsTab> {
  late final Map s = widget.d['settings'] as Map;
  late final _company = TextEditingController(text: '${s['company'] ?? ''}');
  late final _email = TextEditingController(text: '${s['mgr_email'] ?? ''}');
  late final _wa = TextEditingController(text: '${s['wa'] ?? ''}');
  late final _area = TextEditingController(text: '${s['area'] ?? ''}');
  late final _deep = TextEditingController(text: '${s['deep'] ?? ''}');
  late final _autoMin = TextEditingController(text: '${s['auto_min'] ?? '15'}');
  late final _reviewMin = TextEditingController(text: '${s['review_min'] ?? '10'}');
  late final _ppMe = TextEditingController(text: '${s['pp_me'] ?? ''}');
  late final List<TextEditingController> _prices = () {
    final p = '${s['prices'] ?? ''}'.split(',');
    return List.generate(sizesEn.length, (i) => TextEditingController(text: i < p.length && p[i].trim() != '0' ? p[i].trim() : ''));
  }();
  late String _auto = '${s['auto'] ?? 'off'}';
  late bool _away = '${s['away']}' == '1';
  late bool _cash = '${s['pay_cash']}' != '0';
  late bool _review = '${s['review']}' != '0';

  Future<void> _save() async {
    await run(context, () async {
      await Api.i.post('settings', {
        'company': _company.text.trim(),
        'mgr_email': _email.text.trim(),
        'wa': _wa.text.trim(),
        'area': _area.text.trim(),
        'deep': _deep.text.trim(),
        'prices': _prices.map((c) => c.text.trim()).join(','),
        'auto': _auto,
        'auto_min': _autoMin.text.trim(),
        'away': _away ? '1' : '',
        'pay_cash': _cash ? '1' : '0',
        'review': _review ? '1' : '0',
        'review_min': _reviewMin.text.trim(),
        'pp_me': _ppMe.text.trim(),
      });
      await widget.reload(quiet: true);
    }, ok: L.t('حُفظت الإعدادات ✓', 'Settings saved ✓'));
  }

  @override
  Widget build(BuildContext context) {
    Widget f(TextEditingController c, String label, {bool num = false}) => Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: TextField(controller: c, keyboardType: num ? TextInputType.number : null, decoration: InputDecoration(labelText: label)),
        );
    final sizes = L.ar ? sizesAr : sizesEn;
    return ListView(padding: const EdgeInsets.only(bottom: 30), children: [
      Section(L.t('الشركة', 'Company'), [
        f(_company, L.t('اسم الشركة', 'Company name')),
        f(_email, L.t('بريد المدير للتنبيهات', 'Manager email for alerts')),
        f(_wa, L.t('واتساب المكتب', 'Office WhatsApp')),
        f(_area, L.t('منطقة العمل', 'Area covered')),
      ]),
      Section(L.t('الأسعار التقديرية (£)', 'Estimated prices (£)'), [
        for (var i = 0; i < sizes.length - 1; i++) f(_prices[i], sizes[i], num: true),
        f(_deep, L.t('زيادة التنظيف العميق / نهاية العقد (%)', 'Deep / end of tenancy extra (%)'), num: true),
      ]),
      Section(L.t('التوزيع التلقائي', 'Auto dispatch'), [
        SegmentedButton<String>(
          segments: [
            ButtonSegment(value: 'off', label: Text(L.t('مطفأ', 'Off'))),
            ButtonSegment(value: 'late', label: Text(L.t('بعد مهلة', 'After a wait'))),
            ButtonSegment(value: 'now', label: Text(L.t('فورًا', 'At once'))),
          ],
          selected: {_auto},
          onSelectionChanged: (x) => setState(() => _auto = x.first),
        ),
        if (_auto == 'late') Padding(padding: const EdgeInsets.only(top: 10), child: f(_autoMin, L.t('المهلة بالدقائق', 'Wait (minutes)'), num: true)),
        SwitchListTile(contentPadding: EdgeInsets.zero, value: _away, onChanged: (v) => setState(() => _away = v), title: Text(L.t('أنا غائب (وزّع كل الطلبات تلقائيًا)', 'I am away (dispatch everything automatically)'))),
      ]),
      Section(L.t('المراجعة والدفع', 'Review and payment'), [
        SwitchListTile(contentPadding: EdgeInsets.zero, value: _review, onChanged: (v) => setState(() => _review = v), title: Text(L.t('أراجع الصور قبل إنهاء العمل', 'I check the photos before a job is done'))),
        if (_review) f(_reviewMin, L.t('موافقة تلقائية بعد (دقائق)', 'Auto-approve after (minutes)'), num: true),
        SwitchListTile(contentPadding: EdgeInsets.zero, value: _cash, onChanged: (v) => setState(() => _cash = v), title: Text(L.t('قبول الدفع نقدًا', 'Accept cash'))),
        f(_ppMe, L.t('اسم PayPal.me (اختياري)', 'PayPal.me name (optional)')),
        Text(L.t('مفاتيح Stripe وPayPal تُضبط من الموقع فقط.', 'Stripe and PayPal keys are set on the website only.'), style: const TextStyle(color: Colors.black54, fontSize: 12)),
      ]),
      Padding(padding: const EdgeInsets.all(12), child: FilledButton.icon(onPressed: _save, icon: const Icon(Icons.save), label: Text(L.t('حفظ الإعدادات', 'Save settings')))),
    ]);
  }
}


/// One history line in plain words: "03:01 · 15/12   Finished, waiting for your check: Sara".
Widget logLine(dynamic l) {
  var when = '', what = '$l';
  if (l is List && l.length >= 2) {
    when = '${l[0]}';
    what = '${l[1]}';
  }
  final m = RegExp(r'^\d{4}-(\d{2})-(\d{2}) (\d{2}:\d{2})').firstMatch(when);
  if (m != null) when = '${m[3]} · ${m[2]}/${m[1]}';
  return Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SizedBox(width: 86, child: Text(when, textDirection: TextDirection.ltr, style: const TextStyle(fontSize: 12, color: Colors.black45))),
      Expanded(child: Text(logWords(what), style: const TextStyle(fontSize: 13, color: Colors.black87))),
    ]),
  );
}

String logWords(String s) {
  String? g(String re, String Function(Match) f) {
    final m = RegExp(re).firstMatch(s);
    return m == null ? null : f(m);
  }

  return g(r'^ordered from the QR code inside the flat$', (_) => L.t('طلب من كود الشقة', 'Ordered from the flat QR code')) ??
      g(r'^booked by customer', (_) => L.t('حجز الزبون', 'Booked by the customer')) ??
      g(r'^ordered by office (.+)$', (m) => L.t('طلب من المكتب: ${m[1]}', 'Ordered by office: ${m[1]}')) ??
      g(r'^AUTO-sent to (.+)$', (m) => L.t('أُرسل تلقائيًا إلى ${m[1]}', 'Sent automatically to ${m[1]}')) ??
      g(r'^sent to (.+)$', (m) => L.t('أُرسل إلى ${m[1]}', 'Sent to ${m[1]}')) ??
      g(r'^auto: no free cleaner$', (_) => L.t('التوزيع التلقائي: لا يوجد منظف متاح', 'Auto dispatch: nobody free')) ??
      g(r'^no answer in (\d+) min from (.+)$', (m) => L.t('لم يرد ${m[2]} خلال ${m[1]} دقيقة', 'No answer from ${m[2]} in ${m[1]} min')) ??
      g(r'^accepted by (.+)$', (m) => L.t('قبل ${m[1]} العمل', 'Accepted by ${m[1]}')) ??
      g(r'^rejected by ([^:]+)(?:: (.*))?$', (m) => L.t('رفض ${m[1]}', 'Rejected by ${m[1]}') + (m[2] != null ? ' – ${m[2]}' : '')) ??
      g(r'^before photo added$', (_) => L.t('أضيفت صورة قبل', 'BEFORE photo added')) ??
      g(r'^after photo added$', (_) => L.t('أضيفت صورة بعد', 'AFTER photo added')) ??
      g(r'^started by (.+)$', (m) => L.t('بدأ ${m[1]} العمل', 'Started by ${m[1]}')) ??
      g(r'^finished, waiting for check: ([^(]+?)\s*(\(checklist.*)?$', (m) => L.t('انتهى ${m[1]}، بانتظار مراجعتك', '${m[1]} finished, waiting for your check')) ??
      g(r'^sent again for check by ([^(]+?)\s*(\(checklist.*)?$', (m) => L.t('أعاده ${m[1]} للمراجعة', 'Sent again for check by ${m[1]}')) ??
      g(r'^finished by ([^(]+?)\s*(\(checklist.*)?$', (m) => L.t('انتهى ${m[1]}', 'Finished by ${m[1]}')) ??
      g(r'^fix asked by ([^:]+): (.*)$', (m) => L.t('طلب ${m[1]} تحسينًا: ${m[2]}', '${m[1]} asked for a fix: ${m[2]}')) ??
      g(r'^approved by (.+)$', (m) => L.t('وافق ${m[1]}', 'Approved by ${m[1]}')) ??
      g(r'^cancelled by manager$', (_) => L.t('ألغاه المدير', 'Cancelled by the manager')) ??
      g(r'^cancelled by the office$', (_) => L.t('ألغاه المكتب', 'Cancelled by the office')) ??
      g(r'^price set £(.+)$', (m) => L.t('السعر £${m[1]}', 'Price set £${m[1]}')) ??
      g(r'^customer rated (.+)$', (m) => L.t('تقييم الزبون ${m[1]}', 'Customer rated ${m[1]}')) ??
      s;
}
