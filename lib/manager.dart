import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'api.dart';
import 'inbox.dart';
import 'push.dart';
import 'login.dart';
import 'ui.dart';
import 'docs.dart';
import 'manager_extra.dart';
import 'cleaner_extra.dart' show Ledger;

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
    _pg = Push.pages.listen((_) => _openPendingPage());
  }

  StreamSubscription<String>? _pg;

  /// A tapped notification about an office, a message, a receipt… opens that page.
  void _openPendingPage() {
    if (_d == null || !mounted || Push.pendingPage == null || Push.pendingJob != null) return;
    final p = Push.takePage();
    Navigator.of(context).popUntil((r) => r.isFirst);
    switch (p) {
      case 'clients':
        _openClients();
      case 'messages':
        _openMessages();
      case 'receipts':
        _openReceipts();
      case 'planner':
        _openPlanner();
      case 'cleaners':
        _openCleaners();
    }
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
    _pg?.cancel();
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
      if (Push.pendingPage != null) Future.microtask(_openPendingPage);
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

  // Sub-pages listen to this so they stay up to date (every setState here bumps it).
  final _tick = ValueNotifier<int>(0);
  @override
  void setState(VoidCallback fn) {
    super.setState(fn);
    _tick.value++;
  }

  /// Opens a page with the back arrow; its body is rebuilt whenever the home data changes.
  Future<void> _page(String title, Widget Function() body, {List<Widget> actions = const []}) => Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => Scaffold(
            appBar: AppBar(title: Text(title), actions: actions),
            body: ValueListenableBuilder<int>(valueListenable: _tick, builder: (_, _, _) => _d == null ? const Center(child: CircularProgressIndicator()) : body()),
          ),
        ),
      ).then((_) => load(quiet: true));

  void _account() => showModalBottomSheet(context: context, isScrollControlled: true, builder: (_) => AccountSheet(onLogout: widget.onLogout));

  Future<void> _newJob({Map? plan, Map? office, List offices = const []}) async {
    var offs = offices;
    if (offs.isEmpty) {
      try {
        offs = ((await Api.i.post('offices', {'do': 'list'}) as Map)['offices'] as List?) ?? [];
      } catch (_) {}
    }
    if (!mounted) return;
    final ok = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => NewJobPage(plan: plan, office: office, offices: offs)));
    if (ok == true) await load(quiet: true);
  }

  void _openBoard() => _page(L.t('الطلبات', 'Jobs'), _board, actions: [IconButton(tooltip: L.t('طلب جديد', 'New job'), icon: const Icon(Icons.add_circle_outline), onPressed: () => _newJob())]);
  void _openMessages() => _page(L.t('رسائل المنظفين', "Cleaners' messages"), () => MessagesPage(d: _d!, reload: load));
  void _openPlanner() => _page(L.t('📅 المخطط', '📅 Planner'), () => PlansPage(d: _d!, reload: load, newJob: (p) => _newJob(plan: p)));
  void _openClients() => _page(L.t('العملاء', 'Clients'), () => ClientsPage(cleaners: (_d!['cleaners'] as List?) ?? [], newJob: (o, l) => _newJob(office: o, offices: l)));
  void _openReceipts() => _page(L.t('الإيصالات', 'Receipts'), () => ReceiptsPage(d: _d!, reload: load));
  void _openCleaners() => _page(L.t('المنظفون', 'Cleaners'), () => CleanersTab(d: _d!, reload: load));

  @override
  Widget build(BuildContext context) {
    if (_d == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('London Cleaning Service')),
        body: Center(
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
        ),
      );
    }
    final jobs = List<Map>.from(_d!['jobs'] as List);
    final today = '${_d!['today']}';
    int n(String st) => jobs.where((j) => j['st'] == st).length;
    final todayN = jobs.where((j) => j['date'] == today && !['cancelled'].contains(j['st'])).length;
    final unread = ((_d!['msgs'] as List?) ?? []).where((m) => '${m['read']}' != '1').length;
    final plans = ((_d!['plans'] as List?) ?? []).where((p) => '${p['done']}' != '1').toList();
    final duePlans = plans.where((p) => '${p['date']}'.compareTo(today) <= 0).length;
    final unpaid = ((_d!['expenses'] as List?) ?? []).where((x) => '${x['paid']}' == '0').length;
    final urgent = jobs.where((j) => '${j['urgent']}' == '1' && !['done', 'cancelled'].contains(j['st'])).length;
    final safety = jobs.where((j) => ((j['issues'] as List?) ?? []).any((i) => i['kind'] == 'safety') && j['st'] != 'done').length;
    final away = '${_d!['settings']['away']}' == '1';
    Widget alert(Color c, String t, VoidCallback onTap) => Card(
          color: c,
          margin: const EdgeInsets.only(bottom: 8),
          child: ListTile(title: Text(t, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)), trailing: const Icon(Icons.chevron_right, color: Colors.white), onTap: onTap),
        );
    return Scaffold(
      appBar: AppBar(
        title: Text('${_d?['company'] ?? 'London Cleaning Service'}'),
        actions: [
          LangButton(onChanged: () {
            setState(() {});
            widget.onLang();
          }),
          InboxButton(unread: _d?['inbox'] as int? ?? 0, onClosed: () => load(quiet: true)),
          IconButton(icon: const Icon(Icons.account_circle), onPressed: _account),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(onPressed: () => _newJob(), icon: const Icon(Icons.add), label: Text(L.t('طلب جديد', 'New job'))),
      body: RefreshIndicator(
        onRefresh: load,
        child: ListView(padding: const EdgeInsets.fromLTRB(14, 14, 14, 90), children: [
          if (safety > 0) alert(const Color(0xFFC53030), L.t('🆘 بلاغ أمان من منظفة ($safety)', '🆘 Safety report from a cleaner ($safety)'), () => Navigator.push(context, MaterialPageRoute(builder: (_) => ManagerJob(id: toInt(jobs.firstWhere((j) => ((j['issues'] as List?) ?? []).any((i) => i['kind'] == 'safety') && j['st'] != 'done')['id']), board: this)))),
          if (urgent > 0) alert(const Color(0xFFE0533D), L.t('🚨 طلبات مستعجلة ($urgent)', '🚨 Urgent jobs ($urgent)'), _openBoard),
          if (_pendN > 0) alert(kNavy2, L.t('🆕 منظفون جدد بانتظار موافقتك ($_pendN)', '🆕 New cleaners waiting for your OK ($_pendN)'), _openCleaners),
          if (away) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(L.t('وضع «غائب» مفعّل: الطلبات توزَّع تلقائيًا', '"Away" is on: jobs are dispatched automatically'), style: const TextStyle(color: Colors.deepOrange))),
          Card(
            color: kNavy,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(children: [
                _big(L.t('اليوم', 'Today'), '$todayN'),
                _big(L.t('جديدة', 'New'), '${n('new')}'),
                _big(L.t('بانتظار الرد', 'Waiting'), '${n('sent')}'),
                _big(L.t('قيد التنفيذ', 'Working'), '${n('accepted') + n('started')}'),
                _big(L.t('للمراجعة', 'To check'), '${n('check')}'),
              ]),
            ),
          ),
          const SizedBox(height: 8),
          GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            childAspectRatio: 1.35,
            children: [
              HomeTile(icon: Icons.dashboard_outlined, label: L.t('الطلبات', 'Jobs'), badge: n('new') + n('check'), sub: L.t('أرسل، راجع، ادفع', 'Send, check, payment'), onTap: _openBoard),
              HomeTile(icon: Icons.people_outline, label: L.t('المنظفون', 'Cleaners'), badge: _pendN, sub: L.t('الساعات والأجر', 'Hours and pay'), onTap: _openCleaners),
              HomeTile(icon: Icons.mark_email_unread_outlined, label: L.t('الرسائل', 'Messages'), badge: unread, sub: L.t('إجازات وتأخير', 'Holidays, late'), onTap: _openMessages),
              HomeTile(icon: Icons.event_note, label: L.t('المخطط', 'Planner'), badge: duePlans, sub: L.t('${plans.length} قادم', '${plans.length} coming'), onTap: _openPlanner),
              HomeTile(icon: Icons.apartment, label: L.t('العملاء', 'Clients'), sub: L.t('فنادق ومكاتب', 'Hotels and offices'), onTap: _openClients),
              HomeTile(icon: Icons.receipt_long, label: L.t('الإيصالات', 'Receipts'), badge: unpaid, sub: L.t('مشتريات المنظفين', "Cleaners' shopping"), onTap: _openReceipts),
              HomeTile(icon: Icons.savings_outlined, label: L.t('الربح', 'Profit'), sub: L.t('هذا الشهر', 'This month'), onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => Scaffold(appBar: AppBar(title: Text(L.t('💷 الربح', '💷 Profit'))), body: const ProfitPage())))),
              HomeTile(icon: Icons.settings_outlined, label: L.t('الإعدادات', 'Settings'), sub: L.t('التوزيع والأسعار', 'Dispatch and prices'), onTap: () => _page(L.t('الإعدادات', 'Settings'), () => SettingsTab(d: _d!, reload: load))),
              HomeTile(icon: Icons.person_outline, label: L.t('حسابي', 'My account'), sub: L.t('كلمة السر · خروج', 'Password · log out'), onTap: _account),
            ],
          ),
        ]),
      ),
    );
  }

  Widget _big(String a, String b) => Expanded(
        child: Column(children: [
          Text(b, style: const TextStyle(color: kGoldLight, fontSize: 22, fontWeight: FontWeight.w700)),
          Text(a, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70, fontSize: 11)),
        ]),
      );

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
      if (j['date'] == today && (j['st'] == 'started' || j['st'] == 'check')) busy[toInt(j['cl'])] = 'started';
      if (j['date'] == today && j['st'] == 'accepted' && !busy.containsKey(toInt(j['cl']))) busy[toInt(j['cl'])] = 'accepted';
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
              trailing: FilledButton(onPressed: _openCleaners, child: Text(L.t('افتح', 'Open'))),
              onTap: _openCleaners,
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

  Future<void> _shop() async {
    final t = TextEditingController(text: '${j?['buy'] ?? ''}'), m = TextEditingController(text: '${j?['buy_max'] ?? ''}');
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(L.t('🛒 تشتري المنظفة قبل التنظيف', '🛒 Cleaner buys before cleaning')),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: t, maxLines: 3, autofocus: true, decoration: InputDecoration(hintText: L.t('مثلًا: شراشف لسرير مزدوج + مناشف', 'e.g. sheets for a double bed + towels'))),
          const SizedBox(height: 8),
          TextField(controller: m, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(labelText: L.t('الحد الأقصى £ (اختياري)', 'Up to £ (optional)'))),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(L.t('إلغاء', 'Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(L.t('حفظ وأرسل لها', 'Save and tell the cleaner'))),
        ],
      ),
    );
    if (ok == true) await _do(() => Api.i.post('jobbuy', {'id': widget.id, 'buy': t.text.trim(), 'budget': m.text.trim()}), ok: L.t('حُفظ ✓', 'Saved ✓'));
  }

  Future<void> _travelFee() async {
    final t = TextEditingController(text: '${j?['travel'] ?? ''}');
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(L.t('🚌 أجرة مواصلات للمنظفة', '🚌 Travel fee for the cleaner')),
        content: TextField(controller: t, autofocus: true, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(prefixText: '£ ')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(L.t('إلغاء', 'Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(L.t('حفظ', 'Save'))),
        ],
      ),
    );
    if (ok == true) await _do(() => Api.i.post('jobbuy', {'id': widget.id, 'travel': t.text.trim().isEmpty ? '0' : t.text.trim()}), ok: L.t('حُفظ ✓', 'Saved ✓'));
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
                if (((c['off'] as List?) ?? []).contains(job['date'])) warn.add(L.t('في إجازة', 'day off'));
                if (((job['rej'] as List?) ?? []).contains(c['id'])) warn.add(L.t('رفضه سابقًا', 'rejected before'));
                final same = jobs.where((x) => x['cl'] == c['id'] && x['date'] == job['date'] && x['id'] != job['id'] && !['cancelled', 'done'].contains(x['st'])).toList();
                if (same.isNotEmpty) warn.add(L.t('لديه ${same.length} عمل في نفس اليوم', '${same.length} job(s) same day'));
                return ListTile(
                  leading: CircleAvatar(backgroundColor: warn.isEmpty ? St.color('done') : Colors.orange, child: const Icon(Icons.person, color: Colors.white)),
                  title: Text('${c['name']}'),
                  subtitle: warn.isEmpty ? Text(L.t('متاح', 'free')) : Text(warn.join(' · '), style: const TextStyle(color: Colors.deepOrange)),
                  trailing: Text(toInt(c['push']) > 0 ? '🔔' : '🔕'),
                  onTap: () => Navigator.pop(ctx, toInt(c['id'])),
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
      appBar: AppBar(title: Text('#${widget.id}'), actions: [
        if (!['done', 'cancelled'].contains(st))
          IconButton(
            tooltip: L.t('تعديل', 'Edit'),
            icon: const Icon(Icons.edit_outlined),
            onPressed: () async {
              final ok = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => NewJobPage(job: job)));
              if (ok == true) await widget.board.load(quiet: true);
              if (mounted) setState(() {});
            },
          ),
        Padding(padding: const EdgeInsets.all(12), child: StatusChip(st)),
      ]),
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
              if (job['cinv'] is Map && '${job['office'] ?? ''}'.isEmpty && '${job['price'] ?? ''}'.isNotEmpty) ...[
                OutlinedButton.icon(
                  onPressed: () => run(context, () async {
                    final r = await Api.i.post('cinv', {'id': job['id']}) as Map;
                    await _refresh();
                    if (mounted) toast(context, r['sent'] == true ? L.t('🧾 انرسلت الفاتورة ${r['no']} للزبون', '🧾 Invoice ${r['no']} e-mailed to the customer') : L.t('🧾 الفاتورة ${r['no']} جاهزة (ماكو إيميل للزبون)', '🧾 Invoice ${r['no']} ready (customer has no e-mail)'));
                  }),
                  icon: const Icon(Icons.receipt_long),
                  label: Text('${(job['cinv'] as Map)['no'] ?? ''}'.isEmpty ? L.t('أرسل فاتورة', 'Send invoice') : L.t('أعد إرسال ${(job['cinv'] as Map)['no']}', 'Resend ${(job['cinv'] as Map)['no']}')),
                ),
                if ('${(job['cinv'] as Map)['url'] ?? ''}'.isNotEmpty) OutlinedButton.icon(onPressed: () => openUrl('${(job['cinv'] as Map)['url']}'), icon: const Icon(Icons.open_in_new), label: Text(L.t('افتح الفاتورة', 'Open invoice'))),
              ],
            ]),
          ]),
          // Shopping list, travel fee, receipts
          if (st != 'cancelled')
            Section(L.t('🛒 مشتريات ومواصلات', '🛒 Shopping and travel'), [
              if ('${job['buy'] ?? ''}'.isNotEmpty) Text('🛒 ${job['buy']}'),
              if ('${job['travel'] ?? ''}'.isNotEmpty) Text(L.t('🚌 أجرة مواصلات £${job['travel']}', '🚌 Travel fee £${job['travel']}')),
              for (final e in ((job['exp'] as List?) ?? []))
                InkWell(
                  onTap: '${e['url'] ?? ''}'.isEmpty ? null : () => openUrl('${e['url']}'),
                  child: Padding(padding: const EdgeInsets.symmetric(vertical: 2), child: Text('🧾 £${e['amt']} ${e['what'] ?? ''}  ${'${e['url'] ?? ''}'.isEmpty ? '' : L.t('(صورة)', '(photo)')}', style: const TextStyle(color: kNavy2))),
                ),
              const SizedBox(height: 6),
              Wrap(spacing: 8, runSpacing: 6, children: [
                OutlinedButton.icon(onPressed: _busy ? null : _shop, icon: const Icon(Icons.shopping_cart_outlined), label: Text(L.t('قائمة شراء', 'Shopping list'))),
                OutlinedButton.icon(onPressed: _busy ? null : _travelFee, icon: const Icon(Icons.directions_bus_outlined), label: Text(L.t('أجرة مواصلات', 'Travel fee'))),
              ]),
            ]),
          // Dispatch
          if (st == 'new' || st == 'sent' || st == 'accepted')
            Section(st == 'new' ? L.t('أرسله إلى منظّف', 'Send to a cleaner') : st == 'accepted' ? L.t('مقبول من ${job['clname']}', 'Accepted by ${job['clname']}') : '${L.t('أُرسل إلى', 'Sent to')} ${job['clname']} · ${hm(toInt(job['sent_at']))}', [
              if ((job['noone'] as int? ?? 0) > 0) Text(L.t('لم يجد التوزيع التلقائي منظّفًا متاحًا', 'Auto dispatch found nobody free'), style: const TextStyle(color: Colors.deepOrange)),
              FilledButton.icon(onPressed: _busy ? null : _dispatch, icon: const Icon(Icons.send), label: Text(st == 'new' ? L.t('اختر منظّفًا', 'Choose a cleaner') : st == 'accepted' ? L.t('أعطه لمنظّف آخر (مريضة / ما تگدر)', 'Give to another cleaner (sick / can\'t go)') : L.t('أرسله لمنظّف آخر', 'Send to another cleaner'))),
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
            if ('${job['rate_hr'] ?? ''}'.isNotEmpty) Text(L.t('⏱ £${job['rate_hr']} بالساعة${'${job['hours_done'] ?? ''}'.isNotEmpty ? ' · ${job['hours_done']} ساعة' : ' · يُحسب عند النهاية'}', '⏱ £${job['rate_hr']} per hour${'${job['hours_done'] ?? ''}'.isNotEmpty ? ' · ${job['hours_done']} h' : ' · worked out at the end'}'), style: const TextStyle(color: Colors.black54)),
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
          JobNotices(job: widget.id),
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

  Future<void> _pay(BuildContext ctx, Map c) async {
    final p = Map<String, dynamic>.from((c['pay'] as Map?) ?? {});
    var type = '${p['type'] ?? 'piece'}', period = '${p['period'] ?? 'week'}';
    var payday = (p['payday'] as num?)?.toInt() ?? 5;
    final rate = TextEditingController(text: '${p['rate'] ?? ''}');
    const wd = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    const wdAr = ['الاثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة', 'السبت', 'الأحد'];
    final ok = await showDialog<bool>(
      context: ctx,
      builder: (dc) => StatefulBuilder(
        builder: (dc, set) => AlertDialog(
          title: Text(L.t('💷 أجر ${c['name']}', '💷 Pay for ${c['name']}')),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Wrap(spacing: 6, children: [
                for (final t in [['piece', L.t('بالقطعة (لكل عمل)', 'Per job')], ['hour', L.t('بالساعة', 'Per hour')], ['salary', L.t('راتب', 'Salary')]])
                  ChoiceChip(label: Text(t[1]), selected: type == t[0], onSelected: (_) => set(() => type = t[0])),
              ]),
              const SizedBox(height: 10),
              TextField(controller: rate, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(labelText: type == 'hour' ? L.t('£ للساعة', '£ per hour') : (type == 'salary' ? L.t('£ الراتب', '£ salary') : L.t('£ لكل عمل', '£ per job')))),
              if (type == 'salary') ...[
                const SizedBox(height: 10),
                Wrap(spacing: 6, children: [
                  ChoiceChip(label: Text(L.t('أسبوعي', 'Weekly')), selected: period == 'week', onSelected: (_) => set(() {
                    period = 'week';
                    if (payday > 7) payday = 5;
                  })),
                  ChoiceChip(label: Text(L.t('شهري', 'Monthly')), selected: period == 'month', onSelected: (_) => set(() => period = 'month')),
                ]),
                const SizedBox(height: 10),
                Text(L.t('يوم القبض', 'Pay day'), style: const TextStyle(fontWeight: FontWeight.w600)),
                if (period == 'week')
                  Wrap(spacing: 4, children: [for (var i = 1; i <= 7; i++) ChoiceChip(label: Text(L.ar ? wdAr[i - 1] : wd[i - 1]), selected: payday == i, onSelected: (_) => set(() => payday = i))])
                else
                  DropdownButton<int>(value: payday.clamp(1, 28), items: [for (var i = 1; i <= 28; i++) DropdownMenuItem(value: i, child: Text(L.t('يوم $i', 'Day $i')))], onChanged: (v) => set(() => payday = v ?? payday)),
              ],
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dc, false), child: Text(L.t('إلغاء', 'Cancel'))),
            FilledButton(onPressed: () => Navigator.pop(dc, true), child: Text(L.t('حفظ', 'Save'))),
          ],
        ),
      ),
    );
    if (ok != true || !ctx.mounted) return;
    final saved = await run(ctx, () => Api.i.post('cleaners', {'do': 'pay', 'id': c['id'], 'type': type, 'rate': rate.text.trim(), 'period': period, 'payday': payday}), ok: L.t('حُفظ ✓', 'Saved ✓'));
    if (saved) await reload(quiet: true);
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
                onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => _CleanerPay(c: c, d: d, reload: reload))),
                title: Text('${c['name']}'),
                subtitle: Text([
                  L.t('هذا الأسبوع ${weekWork(d['jobs'] as List, cleaner: c['id'] as int).$1} عمل · ${hrs(weekWork(d['jobs'] as List, cleaner: c['id'] as int).$2)}', 'This week ${weekWork(d['jobs'] as List, cleaner: c['id'] as int).$1} jobs · ${hrs(weekWork(d['jobs'] as List, cleaner: c['id'] as int).$2)}'),
                  if (((c['drops'] as List?) ?? []).where((x) => x['ok'] != 1).isNotEmpty) L.t('⚠ ${((c['drops'] as List).where((x) => x['ok'] != 1)).length} إرجاع متأخر', '⚠ ${((c['drops'] as List).where((x) => x['ok'] != 1)).length} late give-back(s)'),
                  if (((c['locked'] as List?) ?? []).isNotEmpty) L.t('🔒 مقفول: ناقص ${(c['locked'] as List).join(', ')}', '🔒 Locked: missing ${(c['locked'] as List).join(', ')}'),
                  if (((c['docs'] as List?) ?? []).any((x) => x['left'] is int && (x['left'] as int) <= 30)) L.t('📄 ورقة تنتهي قريبًا', '📄 paper expiring'),
                  '💷 ${payText(c['pay'] as Map?)}',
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
                    if (v == 'msg' && context.mounted) await messageCleaner(context, to: '${c['id']}', name: '${c['name']}', reload: reload);
                    if (v == 'pay' && context.mounted) await _pay(context, c);
                    if (v == 'drops' && context.mounted) {
                      await showDialog(
                        context: context,
                        builder: (x) => AlertDialog(
                          title: Text(L.t('إرجاع متأخر: ${c['name']}', 'Late give-backs: ${c['name']}')),
                          content: SizedBox(
                            width: 400,
                            child: ListView(shrinkWrap: true, children: [
                              for (final dr in (c['drops'] as List? ?? []))
                                ListTile(
                                  contentPadding: EdgeInsets.zero,
                                  title: Text('#${dr['job']} · ${ukD(DateTime.fromMillisecondsSinceEpoch(toInt(dr['t']) * 1000).toIso8601String().substring(0, 10))}${dr['emerg'] == 1 ? ' · 🚑' : ''}'),
                                  subtitle: Text('${dr['why'] ?? ''}'.isEmpty ? L.t('بلا سبب', 'no reason') : '${dr['why']}'),
                                  trailing: dr['ok'] == 1
                                      ? Text(L.t('معذورة ✓', 'Excused ✓'))
                                      : TextButton(
                                          onPressed: () async {
                                            Navigator.pop(x);
                                            await run(context, () => Api.i.post('cleaners', {'do': 'excuse', 'id': c['id'], 't': dr['t'], 'job': dr['job']}), ok: L.t('تم العذر ✓', 'Excused ✓'));
                                            await reload(quiet: true);
                                          },
                                          child: Text(L.t('اعذرها', 'Excuse'))),
                                ),
                            ]),
                          ),
                          actions: [TextButton(onPressed: () => Navigator.pop(x), child: Text(L.t('إغلاق', 'Close')))],
                        ),
                      );
                    }
                    if (v == 'docs' && context.mounted) {
                      await Navigator.push(context, MaterialPageRoute(builder: (_) => Scaffold(appBar: AppBar(title: Text(L.t('أوراق ${c['name']}', "${c['name']}'s papers"))), body: DocsPage(docs: (c['docs'] as List?) ?? [], required: '${d['settings']['docs_req'] ?? ''}'.split(','), uid: c['id'] as int, reload: reload))));
                    }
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
                    PopupMenuItem(value: 'msg', child: Text(L.t('💬 أرسل رسالة', '💬 Send a message'))),
                    PopupMenuItem(value: 'pay', child: Text(L.t('💷 الأجر (راتب / ساعة / قطعة)', '💷 Pay (salary / hour / per job)'))),
                    if (((c['drops'] as List?) ?? []).isNotEmpty) PopupMenuItem(value: 'drops', child: Text(L.t('⚠ الإرجاع المتأخر', '⚠ Late give-backs'))),
                    if ('${d['settings']['docs']}' == '1') PopupMenuItem(value: 'docs', child: Text(L.t('📄 الأوراق (هوية، حق العمل...)', '📄 Papers (ID, right to work...)'))),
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
  late bool _docs = '${s['docs']}' == '1';
  late bool _rcpt = '${s['receipt_photo']}' == '1';
  late final Set<String> _docsReq = '${s['docs_req'] ?? ''}'.split(',').where((x) => x.isNotEmpty).toSet();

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
        'docs': _docs ? '1' : '',
        'receipt_photo': _rcpt ? '1' : '',
        'docs_req': _docsReq.join(','),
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
      Section(L.t('أوراق المنظفين (اختياري)', "Cleaners' papers (optional)"), [
        SwitchListTile(contentPadding: EdgeInsets.zero, value: _docs, onChanged: (v) => setState(() => _docs = v), title: Text(L.t('اطلب أوراق المنظفين (هوية، حق العمل، تأمين...)', 'Ask cleaners for papers (ID, right to work, insurance...)')), subtitle: Text(L.t('تذكير قبل انتهاء الصلاحية بـ30 يوم', 'Reminder 30 days before expiry'))),
        if (_docs) ...[
          Text(L.t('إلزامية: بدونها ما يوصل المنظف شغل', 'Required: without them the cleaner gets no jobs'), style: const TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          Wrap(spacing: 8, runSpacing: 6, children: [
            for (final k in docKinds.where((k) => k != 'other'))
              FilterChip(label: Text('${docIcon(k)} ${docName(k)}'), selected: _docsReq.contains(k), onSelected: (v) => setState(() => v ? _docsReq.add(k) : _docsReq.remove(k))),
          ]),
        ],
      ]),
      Section(L.t('المراجعة والدفع', 'Review and payment'), [
        SwitchListTile(contentPadding: EdgeInsets.zero, value: _review, onChanged: (v) => setState(() => _review = v), title: Text(L.t('أراجع الصور قبل إنهاء العمل', 'I check the photos before a job is done'))),
        if (_review) f(_reviewMin, L.t('موافقة تلقائية بعد (دقائق)', 'Auto-approve after (minutes)'), num: true),
        SwitchListTile(contentPadding: EdgeInsets.zero, value: _rcpt, onChanged: (v) => setState(() => _rcpt = v), title: Text(L.t('صورة الإيصال إلزامية', 'Receipt photo is required'))),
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


/// One cleaner: pay register (jobs not paid yet, past payments) and "Record a payment".
class _CleanerPay extends StatefulWidget {
  const _CleanerPay({required this.c, required this.d, required this.reload});
  final Map c;
  final Map<String, dynamic> d;
  final Future<void> Function({bool quiet}) reload;
  @override
  State<_CleanerPay> createState() => _CleanerPayState();
}

class _CleanerPayState extends State<_CleanerPay> {
  late Map<String, dynamic> d = widget.d;

  Future<void> _refresh() async {
    await widget.reload(quiet: true);
    try {
      final b = (await Api.i.get('board') as Map).cast<String, dynamic>();
      if (mounted) setState(() => d = b);
    } catch (_) {}
  }

  Map get c => ((d['cleaners'] as List?) ?? []).firstWhere((x) => x['id'] == widget.c['id'], orElse: () => widget.c) as Map;

  Future<void> _record(List<int> jobs, double total, double rec) async {
    final amt = TextEditingController(text: (total + rec).toStringAsFixed(2)), note = TextEditingController();
    final emp = (c['emp'] as Map?) ?? {};
    final tc = TextEditingController(text: '${emp['tax_code'] ?? ''}'), nino = TextEditingController(text: '${emp['ni_no'] ?? ''}');
    final tax = TextEditingController(), ni = TextEditingController(), pen = TextEditingController();
    var withRec = rec > 0;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dc) => StatefulBuilder(
        builder: (dc, set) => AlertDialog(
          title: Text(L.t('💷 دفعة لـ ${c['name']}', '💷 Payment to ${c['name']}')),
          content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(L.t('تغلق ${jobs.length} عمل', 'Settles ${jobs.length} job(s)')),
            if (rec > 0) CheckboxListTile(contentPadding: EdgeInsets.zero, value: withRec, onChanged: (v) => set(() {
                  withRec = v ?? false;
                  amt.text = (total + (withRec ? rec : 0)).toStringAsFixed(2);
                }), title: Text(L.t('مع الإيصالات £${rec.toStringAsFixed(2)}', 'Include receipts £${rec.toStringAsFixed(2)}'))),
            TextField(controller: amt, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(prefixText: '£ ')),
            const SizedBox(height: 8),
            TextField(controller: note, decoration: InputDecoration(labelText: L.t('ملاحظة (نقدًا، تحويل...)', 'Note (cash, bank transfer...)'))),
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: Text(L.t('🧾 تفاصيل قسيمة الراتب (اختياري)', '🧾 Payslip details (optional)'), style: const TextStyle(fontSize: 14)),
              children: [
                Row(children: [
                  Expanded(child: TextField(controller: tc, textCapitalization: TextCapitalization.characters, decoration: InputDecoration(labelText: L.t('رمز الضريبة', 'Tax code')))),
                  const SizedBox(width: 8),
                  Expanded(child: TextField(controller: nino, textCapitalization: TextCapitalization.characters, decoration: InputDecoration(labelText: L.t('رقم NI', 'NI number')))),
                ]),
                const SizedBox(height: 8),
                Row(children: [
                  Expanded(child: TextField(controller: tax, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(labelText: L.t('ضريبة £', 'Tax £')))),
                  const SizedBox(width: 6),
                  Expanded(child: TextField(controller: ni, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'NI £'))),
                  const SizedBox(width: 6),
                  Expanded(child: TextField(controller: pen, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(labelText: L.t('تقاعد £', 'Pension £')))),
                ]),
                Padding(padding: const EdgeInsets.only(top: 6), child: Text(L.t('المبلغ فوق = الصافي اللي دفعته.', 'The amount above = net pay you paid.'), style: const TextStyle(fontSize: 12, color: Colors.black54))),
              ],
            ),
          ])),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dc, false), child: Text(L.t('إلغاء', 'Cancel'))),
            FilledButton(onPressed: () => Navigator.pop(dc, true), child: Text(L.t('سجّل', 'Record'))),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;
    final done = await run(context, () => Api.i.post('paid', {'id': c['id'], 'amount': amt.text.trim(), 'jobs': jobs, 'receipts': withRec ? '1' : '0', 'note': note.text.trim(), 'tc': tc.text.trim(), 'nino': nino.text.trim(), 'tax': tax.text.trim(), 'ni': ni.text.trim(), 'pen': pen.text.trim()}), ok: L.t('سُجّلت الدفعة. ترى المنظفة نفس السجل ✓', 'Payment recorded. The cleaner sees the same register ✓'));
    if (done) await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final wk = weekWork(d['jobs'] as List, cleaner: c['id'] as int);
    return Scaffold(
      appBar: AppBar(title: Text('${c['name']}')),
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: ListView(padding: const EdgeInsets.fromLTRB(14, 14, 14, 40), children: [
          Card(
            child: ListTile(
              leading: const Icon(Icons.payments_outlined),
              title: Text(payText(c['pay'] as Map?)),
              subtitle: Text(L.t('هذا الأسبوع ${wk.$1} عمل · ${hrs(wk.$2)}', 'This week ${wk.$1} jobs · ${hrs(wk.$2)}')),
            ),
          ),
          const SizedBox(height: 8),
          Ledger(
            jobs: (d['jobs'] as List?) ?? [],
            cleaner: c['id'] as int,
            pay: (c['pay'] as Map?) ?? {},
            payments: (c['payments'] as List?) ?? [],
            expenses: (d['expenses'] as List?) ?? [],
            onPay: _record,
          ),
        ]),
      ),
    );
  }
}
