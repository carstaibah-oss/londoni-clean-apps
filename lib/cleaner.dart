import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import 'api.dart';
import 'inbox.dart';
import 'push.dart';
import 'login.dart';
import 'ui.dart';
import 'cleaner_extra.dart';
import 'docs.dart';

/// Cleaner app: my jobs.
class CleanerHome extends StatefulWidget {
  const CleanerHome({super.key, required this.onLogout, required this.onLang});
  final VoidCallback onLogout;
  final VoidCallback onLang;
  @override
  State<CleanerHome> createState() => _CleanerHomeState();
}

class _CleanerHomeState extends State<CleanerHome> with WidgetsBindingObserver {
  Map<String, dynamic>? _d;
  String? _err;
  Timer? _t;
  StreamSubscription<Map<String, dynamic>>? _ps;
  Set<int> _seenSent = {};

  @override
  void initState() {
    super.initState();
    St.cleaner = true;
    WidgetsBinding.instance.addObserver(this);
    _load();
    _t = Timer.periodic(const Duration(seconds: 60), (_) => _load(quiet: true));
    _ps = Push.events.listen((_) => _load(quiet: true));
    _os = Push.opens.listen((_) => _openPending());
  }

  StreamSubscription<int>? _os;

  /// A tapped notification about a job opens that job straight away.
  Future<void> _openPending() async {
    if (_d == null || Push.pendingJob == null) return;
    final id = Push.takeJob()!;
    Map? j;
    for (final x in _d!['jobs'] as List) {
      if (x['id'] == id) j = x as Map;
    }
    if (j == null) {
      await _load(quiet: true);
      for (final x in _d!['jobs'] as List) {
        if (x['id'] == id) j = x as Map;
      }
    }
    if (!mounted || j == null) return;
    Navigator.of(context).popUntil((r) => r.isFirst);
    await _open(j);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) _load(quiet: true);
  }

  @override
  void dispose() {
    _t?.cancel();
    _ps?.cancel();
    _os?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _load({bool quiet = false}) async {
    try {
      final d = (await Api.i.get('my') as Map).cast<String, dynamic>();
      Rules.r = (d['rules'] as Map?) ?? {};
      final sent = {for (final j in (d['jobs'] as List?) ?? []) if (j['st'] == 'sent') toInt(j['id'])};
      if (_d != null && sent.difference(_seenSent).isNotEmpty) {
        SystemSound.play(SystemSoundType.alert);
        HapticFeedback.heavyImpact();
      }
      _seenSent = sent;
      _data.value = d;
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
      if (!quiet && mounted) setState(() => _err = '$e');
    }
  }

  List get _jobs => (_d?['jobs'] as List?) ?? [];

  @override
  Widget build(BuildContext context) {
    final today = '${_d?['today'] ?? ''}';
    final active = _jobs.where((j) => j['st'] != 'done').toList()
      ..sort((a, b) => '${a['date']} ${a['time']}'.compareTo('${b['date']} ${b['time']}'));
    final done = _jobs.where((j) => j['st'] == 'done').toList()
      ..sort((a, b) => '${b['date']} ${b['time']}'.compareTo('${a['date']} ${a['time']}'));
    final todayJobs = active.where((j) => j['date'] == today || j['time'] == 'URGENT').toList();
    final coming = active.where((j) => !todayJobs.contains(j)).toList();
    final wk = weekWork(_jobs);
    final next = todayJobs.isNotEmpty ? todayJobs.first : (coming.isNotEmpty ? coming.first : null);
    final newN = active.where((j) => j['st'] == 'sent').length;
    return Scaffold(
      appBar: AppBar(
        title: Text('${_d?['company'] ?? 'London Cleaning Service'}'),
        actions: [
          LangButton(onChanged: () {
            setState(() {});
            widget.onLang();
          }),
          InboxButton(unread: _d?['inbox'] as int? ?? 0, onClosed: () => _load(quiet: true)),
          IconButton(icon: const Icon(Icons.account_circle), onPressed: _account),
        ],
      ),
      body: _d == null
          ? Center(child: _err == null ? const CircularProgressIndicator() : Column(mainAxisSize: MainAxisSize.min, children: [Text(_err!), TextButton(onPressed: _load, child: Text(L.t('أعد المحاولة', 'Retry')))]))
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(padding: const EdgeInsets.fromLTRB(14, 14, 14, 30), children: [
                Text(L.t('أهلًا ${_d?['me'] ?? ''} 👋', 'Hello ${_d?['me'] ?? ''} 👋'), style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: kNavy)),
                const SizedBox(height: 10),
                if (Api.i.me?['pin'] != true)
                  Card(
                    color: const Color(0xFFFFF4D6),
                    child: ListTile(leading: const Icon(Icons.lock_outline), title: Text(L.t('اختر كلمة سر لتدخل بها لاحقًا', 'Choose a password for next time')), onTap: _account),
                  ),
                Card(
                  color: kNavy,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Text(next == null ? L.t('لا أعمال الآن', 'No jobs right now') : L.t('عملك القادم', 'Your next job'), style: const TextStyle(color: Colors.white70)),
                      const SizedBox(height: 6),
                      if (next == null)
                        Text(L.t('سيصلك تنبيه عند وصول عمل جديد.', 'You will be alerted when a new job arrives.'), style: const TextStyle(color: Colors.white, fontSize: 16))
                      else
                        InkWell(
                          onTap: () => _open(next),
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text('${next['addr'] ?? ''}', style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w700)),
                            const SizedBox(height: 4),
                            Text('${next['date'] == today ? L.t('اليوم', 'Today') : ukD(next['date'])}  ${next['time'] ?? ''}  ·  ${St.name('${next['st']}')}', style: const TextStyle(color: kGoldLight, fontSize: 15)),
                          ]),
                        ),
                      const Divider(color: Colors.white24, height: 22),
                      Row(children: [
                        const Icon(Icons.timer_outlined, color: kGoldLight, size: 20),
                        const SizedBox(width: 8),
                        Expanded(child: Text(L.t('هذا الأسبوع', 'This week'), style: const TextStyle(color: Colors.white70))),
                        Text(L.t('${wk.$1} عمل · ${hrs(wk.$2)}', '${wk.$1} jobs · ${hrs(wk.$2)}'), style: const TextStyle(color: kGoldLight, fontWeight: FontWeight.bold)),
                      ]),
                    ]),
                  ),
                ),
                const SizedBox(height: 8),
                if (((_d?['locked'] as List?) ?? []).isNotEmpty) LockedCard(missing: _d!['locked'] as List, onTap: _openDocs),
                GridView.count(
                  crossAxisCount: 2,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  mainAxisSpacing: 10,
                  crossAxisSpacing: 10,
                  childAspectRatio: 1.35,
                  children: [
                    HomeTile(icon: Icons.work_outline, label: L.t('أعمالي', 'My jobs'), badge: newN, sub: L.t('اليوم ${todayJobs.length} · القادمة ${coming.length}', 'Today ${todayJobs.length} · Coming ${coming.length}'), onTap: () => _page(L.t('أعمالي', 'My jobs'), (d) => _jobsList(d, false))),
                    HomeTile(icon: Icons.history, label: L.t('الأعمال السابقة', 'Past jobs'), sub: L.t('${done.length} عمل', '${done.length} jobs'), onTap: () => _page(L.t('الأعمال السابقة', 'Past jobs'), (d) => _jobsList(d, true))),
                    HomeTile(icon: Icons.star_outline, label: L.t('أماكني', 'My places'), sub: L.t('${Places.all().length} محفوظ', '${Places.all().length} saved'), onTap: () => _page(L.t('أماكني', 'My places'), (d) => PlacesTab(jobs: (d['jobs'] as List?) ?? []))),
                    HomeTile(icon: Icons.support_agent, label: L.t('المكتب', 'Office'), sub: L.t('إجازة · تأخير · رسالة', 'Holiday · late · message'), onTap: () => _page(L.t('المكتب', 'Office'), (d) => OfficeTab(jobs: (d['jobs'] as List?) ?? [], officeWa: '${d['office_wa'] ?? ''}', daysOff: _daysOff))),
                    HomeTile(icon: Icons.payments_outlined, label: L.t('أجري وإيصالاتي', 'My pay & receipts'), sub: payText(_d?['pay'] as Map?), onTap: () => _page(L.t('أجري وإيصالاتي', 'My pay & receipts'), (d) => PayPage(d: d, reload: _load))),
                    if (_d?['docs_on'] == true) HomeTile(icon: Icons.badge_outlined, label: L.t('أوراقي', 'My papers'), badge: ((_d?['locked'] as List?) ?? []).length, sub: L.t('الهوية · حق العمل', 'ID · right to work'), onTap: _openDocs),
                    if (Rules.r['cleaner_fav'] == true && ((_d?['offices'] as List?) ?? []).isNotEmpty)
                      HomeTile(icon: Icons.favorite_border, label: L.t('مكاتبي المفضلة', 'Favourite offices'), sub: L.t('${((_d?['cfav'] as List?) ?? []).length} مختار', '${((_d?['cfav'] as List?) ?? []).length} chosen'), onTap: () => _page(L.t('مكاتبي المفضلة', 'Favourite offices'), (d) => FavOfficesPage(offices: (d['offices'] as List?) ?? [], chosen: (d['cfav'] as List?) ?? [], reload: _load))),
                    HomeTile(icon: Icons.event_busy, label: L.t('أيام إجازتي', 'My days off'), sub: L.t('${((_d?['off'] as List?) ?? []).length} يوم', '${((_d?['off'] as List?) ?? []).length} day(s)'), onTap: _daysOff),
                    HomeTile(icon: Icons.person_outline, label: L.t('حسابي', 'My account'), sub: L.t('كلمة السر · خروج', 'Password · log out'), onTap: _account),
                  ],
                ),
              ]),
            ),
    );
  }

  final _data = ValueNotifier<Map<String, dynamic>?>(null);

  /// Opens a sub-page (with the back arrow) that stays up to date with the home data.
  void _page(String title, Widget Function(Map<String, dynamic> d) body) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => Scaffold(
          appBar: AppBar(title: Text(title)),
          body: ValueListenableBuilder<Map<String, dynamic>?>(valueListenable: _data, builder: (_, d, _) => d == null ? const Center(child: CircularProgressIndicator()) : body(d)),
        ),
      ),
    ).then((_) => _load(quiet: true));
  }

  Widget _jobsList(Map<String, dynamic> d, bool past) {
    final today = '${d['today'] ?? ''}';
    final jobs = (d['jobs'] as List?) ?? [];
    final l = jobs.where((j) => past ? j['st'] == 'done' : j['st'] != 'done').toList()
      ..sort((a, b) => past ? '${b['date']} ${b['time']}'.compareTo('${a['date']} ${a['time']}') : '${a['date']} ${a['time']}'.compareTo('${b['date']} ${b['time']}'));
    Widget head(String t) => Padding(padding: const EdgeInsets.fromLTRB(16, 14, 16, 2), child: Text(t, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: kNavy)));
    final t = l.where((j) => j['date'] == today || j['time'] == 'URGENT').toList();
    final c = l.where((j) => !t.contains(j)).toList();
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(padding: const EdgeInsets.only(bottom: 30), children: [
        if (l.isEmpty) Empty(past ? L.t('لا يوجد سجل بعد', 'No history yet') : L.t('لا توجد أعمال الآن', 'No jobs right now')),
        if (past)
          for (final j in l) _JobCard(j: j, today: today, onTap: () => _open(j))
        else ...[
          if (t.isNotEmpty) head(L.t('اليوم', 'Today')),
          for (final j in t) _JobCard(j: j, today: today, onTap: () => _open(j)),
          if (c.isNotEmpty) head(L.t('القادمة', 'Coming up')),
          for (final j in c) _JobCard(j: j, today: today, onTap: () => _open(j)),
        ],
      ]),
    );
  }

  void _account() => showModalBottomSheet(context: context, isScrollControlled: true, builder: (_) => AccountSheet(onLogout: widget.onLogout)).then((_) => setState(() {}));

  Future<void> _open(Map j) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => CleanerJob(id: j['id'] as int, initial: j.cast<String, dynamic>(), officeWa: '${_d?['office_wa'] ?? ''}')));
    _load(quiet: true);
  }

  void _openDocs() => _page(L.t('أوراقي', 'My papers'), (d) => DocsPage(docs: (d['docs'] as List?) ?? [], required: ((d['docs_req'] as List?) ?? []), reload: _load));

  Future<void> _daysOff() async {
    final off = List<String>.from((_d?['off'] as List?) ?? []);
    await showModalBottomSheet(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, set) {
        return Padding(
          padding: const EdgeInsets.all(16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(L.t('أيام الإجازة', 'Days off'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            Text(L.t('لن يرسل لك المدير أعمالًا في هذه الأيام', 'The manager will not send you jobs on these days')),
            const SizedBox(height: 8),
            Wrap(spacing: 6, children: [
              for (final d in off)
                InputChip(
                  label: Text(ukD(d)),
                  onDeleted: () async {
                    dynamic r;
                    if (await run(ctx, () async => r = await Api.i.post('off', {'date': d, 'do': 'remove'}), ok: L.t('حُذف ✓', 'Removed ✓'))) set(() => off..clear()..addAll(List<String>.from(r['off'] as List)));
                  },
                ),
            ]),
            const SizedBox(height: 8),
            FilledButton.icon(
              icon: const Icon(Icons.add),
              onPressed: () async {
                final now = DateTime.now();
                final p = await showDatePicker(context: ctx, firstDate: now, lastDate: now.add(const Duration(days: 365)), initialDate: now);
                if (p == null) return;
                final d = '${p.year}-${p.month.toString().padLeft(2, '0')}-${p.day.toString().padLeft(2, '0')}';
                if (!ctx.mounted) return;
                dynamic r;
                if (await run(ctx, () async => r = await Api.i.post('off', {'date': d}), ok: L.t('حُفظ ✓', 'Saved ✓'))) set(() => off..clear()..addAll(List<String>.from(r['off'] as List)));
              },
              label: Text(L.t('أضف يوم إجازة', 'Add a day off')),
            ),
          ]),
        );
      }),
    );
    _load(quiet: true);
  }
}

class _JobCard extends StatelessWidget {
  const _JobCard({required this.j, required this.today, required this.onTap});
  final Map j;
  final String today;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final st = '${j['st']}';
    final isToday = j['date'] == today;
    final urg = '${j['urgent']}' == '1' && st != 'done' && st != 'cancelled';
    return Card(
      color: urg ? const Color(0xFFFFF1F1) : null,
      margin: const EdgeInsets.fromLTRB(12, 6, 12, 6),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: urg ? const Color(0xFFC53030) : St.color(st), width: urg ? 3 : 2)),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Text('#${j['id']}', style: const TextStyle(fontWeight: FontWeight.bold)),
              if (isToday) Padding(padding: const EdgeInsetsDirectional.only(start: 8), child: Text(L.t('اليوم', 'Today'), style: const TextStyle(color: kGold, fontWeight: FontWeight.bold))),
              const Spacer(),
              StatusChip(st),
            ]),
            if (urg) const UrgentTag(),
            const SizedBox(height: 6),
            JobInfo(j, showCustomer: false),
            if (st == 'started' && (j['fix'] as List? ?? []).isNotEmpty)
              Text('↩ ${L.t('المدير يطلب تحسينًا', 'Manager asks for a fix')}', style: const TextStyle(color: Colors.deepOrange, fontWeight: FontWeight.bold)),
          ]),
        ),
      ),
    );
  }
}

/// One job, with every step the cleaner can take.
class CleanerJob extends StatefulWidget {
  const CleanerJob({super.key, required this.id, required this.initial, required this.officeWa});
  final int id;
  final Map<String, dynamic> initial;
  final String officeWa;
  @override
  State<CleanerJob> createState() => _CleanerJobState();
}

class _CleanerJobState extends State<CleanerJob> {
  late Map<String, dynamic> j = widget.initial;
  final _picker = ImagePicker();
  final Set<int> _checks = {};
  final _reply = TextEditingController();
  bool _busy = false;
  String _upl = '';
  Timer? _rt;
  StreamSubscription? _rs;

  @override
  void initState() {
    super.initState();
    // the manager may ask for a fix or cancel: keep this page fresh
    _rt = Timer.periodic(const Duration(seconds: 25), (_) => _safeReload());
    _rs = Push.events.listen((_) => _safeReload());
  }

  @override
  void dispose() {
    _rt?.cancel();
    _rs?.cancel();
    super.dispose();
  }

  Future<void> _safeReload() async {
    if (_busy) return;
    try {
      await _reload();
    } catch (_) {}
  }

  Future<void> _reload() async {
    final d = await Api.i.get('my') as Map;
    for (final x in d['jobs'] as List) {
      if (x['id'] == widget.id) {
        if (mounted) setState(() => j = (x as Map).cast<String, dynamic>());
        return;
      }
    }
    if (mounted) Navigator.pop(context); // no longer mine (rejected / cancelled)
  }

  Future<void> _act(String doIt, {Map<String, dynamic>? extra, String? ok}) async {
    setState(() => _busy = true);
    await run(context, () async {
      await Api.i.post('act', {'id': widget.id, 'do': doIt, ...?extra});
      await _reload();
    }, ok: ok);
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _photos(String kind) async {
    final src = await showModalBottomSheet<ImageSource>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(leading: const Icon(Icons.photo_camera), title: Text(L.t('الكاميرا', 'Camera')), onTap: () => Navigator.pop(ctx, ImageSource.camera)),
          ListTile(leading: const Icon(Icons.photo_library), title: Text(L.t('المعرض (عدة صور)', 'Gallery (several photos)')), onTap: () => Navigator.pop(ctx, ImageSource.gallery)),
        ]),
      ),
    );
    if (src == null) return;
    List<XFile> files;
    if (src == ImageSource.camera) {
      final f = await _picker.pickImage(source: ImageSource.camera, imageQuality: 72, maxWidth: 1800);
      files = f == null ? [] : [f];
    } else {
      files = await _picker.pickMultiImage(imageQuality: 72, maxWidth: 1800);
    }
    if (files.isEmpty) return;
    setState(() => _busy = true);
    var n = 0;
    for (final f in files) {
      n++;
      if (!mounted) return;
      setState(() => _upl = L.t('رفع الصورة $n من ${files.length}…', 'Uploading photo $n of ${files.length}…'));
      final ok = await run(context, () => Api.i.upload('photo', {'id': '${widget.id}', 'kind': kind}, f.path));
      if (!ok) break;
    }
    await _reload().catchError((_) {});
    if (mounted) setState(() {
      _busy = false;
      _upl = '';
    });
  }

  Future<void> _reject() async {
    final c = TextEditingController();
    final back = '${j['st']}' == 'accepted';
    final tm = RegExp(r'^\d{1,2}:\d{2}$').hasMatch('${j['time']}') ? '${j['time']}'.padLeft(5, '0') : '08:00';
    final at = DateTime.tryParse('${j['date']} $tm');
    final late = back && at != null && at.difference(DateTime.now()).inHours < 24;
    var emerg = false;
    final why = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, set) => AlertDialog(
        title: Text(back ? L.t('ما تگدر تروح؟', "Can't go?") : L.t('رفض العمل', 'Reject job')),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (back) Text(L.t('العمل يروح لمنظفة ثانية، وإنتِ تنزلين لآخر الدور.', 'The job goes to another cleaner, and you move to the end of the list.'), style: const TextStyle(color: Colors.black54)),
          if (late)
            Container(
              margin: const EdgeInsets.only(top: 8),
              padding: const EdgeInsets.all(10),
              color: const Color(0xFFFFEBEE),
              child: Text(L.t('⚠ العمل بعد أقل من 24 ساعة. الإرجاع المتأخر ينحسب عليك، وممكن تنشالين من التطبيق إلا إذا كان ظرف طارئ.', '⚠ The job is less than 24 hours away. Late give-backs are counted and can get you removed, unless it is an emergency.'), style: const TextStyle(color: Color(0xFFC62828), fontWeight: FontWeight.w600)),
            ),
          if (back) ...[
            const SizedBox(height: 8),
            Wrap(spacing: 8, children: [
              ChoiceChip(label: Text(L.t('🚑 ظرف طارئ ما بإيدي', '🚑 Emergency, not my fault')), selected: emerg, onSelected: (_) => set(() => emerg = true)),
              ChoiceChip(label: Text(L.t('سبب ثاني', 'Other reason')), selected: !emerg, onSelected: (_) => set(() => emerg = false)),
            ]),
          ],
          TextField(controller: c, decoration: InputDecoration(labelText: L.t('السبب (اختياري)', 'Reason (optional)'))),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(L.t('إلغاء', 'Cancel'))),
          FilledButton(style: FilledButton.styleFrom(backgroundColor: Colors.red.shade700), onPressed: () => Navigator.pop(ctx, c.text), child: Text(back ? L.t('أرجع العمل', 'Give it back') : L.t('رفض', 'Reject'))),
        ],
      )),
    );
    if (why == null) return;
    await _act('rej', extra: {'why': why, if (emerg) 'emerg': '1'});
  }

  /// Harassment or danger: leave, call 999, the office is alerted at once.
  Future<void> _sos() async {
    await showModalBottomSheet(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(L.t('🆘 سلامتك أولًا', '🆘 Your safety comes first'), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: Color(0xFFC53030))),
            const SizedBox(height: 6),
            Text(L.t('اخرج من المكان إذا شعرت بالخطر. لا تكمل العمل.', 'Leave the place if you feel in danger. Do not carry on working.')),
            const SizedBox(height: 12),
            FilledButton.icon(style: FilledButton.styleFrom(backgroundColor: const Color(0xFFC53030), minimumSize: const Size(0, 56)), onPressed: () => call('999'), icon: const Icon(Icons.local_police), label: Text(L.t('اتصل بالشرطة 999', 'Call police 999'), style: const TextStyle(fontSize: 17))),
            const SizedBox(height: 8),
            FilledButton.icon(
              style: FilledButton.styleFrom(minimumSize: const Size(0, 52)),
              onPressed: () async {
                Navigator.pop(ctx);
                await run(context, () => Api.i.post('issue', {'id': widget.id, 'kind': 'safety', 'text': ''}), ok: L.t('أُبلغ المدير فورًا', 'The manager has been alerted'));
              },
              icon: const Icon(Icons.campaign),
              label: Text(L.t('أبلغ المدير الآن', 'Alert the manager now')),
            ),
            if (widget.officeWa.isNotEmpty) ...[
              const SizedBox(height: 8),
              OutlinedButton.icon(onPressed: () => call('+${widget.officeWa}'), icon: const Icon(Icons.call), label: Text(L.t('اتصل بالمكتب', 'Call the office'))),
            ],
            const SizedBox(height: 8),
            TextButton(
              onPressed: () {
                Navigator.pop(ctx);
                _issue();
              },
              child: Text(L.t('اكتب ما حدث (تحرش، كلام، تهديد...)', 'Write what happened (harassment, threats...)')),
            ),
          ]),
        ),
      ),
    );
  }

  Future<void> _issue() async {
    String kind = 'damage';
    final txt = TextEditingController();
    XFile? ph;
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => Padding(
          padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.of(ctx).viewInsets.bottom + 16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(L.t('⚠ الإبلاغ عن مشكلة', '⚠ Report a problem'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final k in [
                ['damage', L.t('🔨 كسر أو ضرر', '🔨 Damage')],
                ['fault', L.t('🔧 عطل شاهدته (ماء، كهرباء، تدفئة...)', '🔧 Fault I saw (leak, power, heating...)')],
                ['lost', L.t('👜 غرض متروك أو مفقود', '👜 Item left / missing')],
                ['supplies', L.t('🧴 نقص مستلزمات', '🧴 Supplies')],
                ['safety', L.t('🆘 تحرش أو خطر', '🆘 Harassment / danger')],
                ['other', L.t('أخرى', 'Other')],
              ])
                ChoiceChip(label: Text(k[1]), selected: kind == k[0], onSelected: (_) => set(() => kind = k[0])),
            ]),
            const SizedBox(height: 8),
            TextField(controller: txt, maxLines: 3, decoration: InputDecoration(labelText: L.t('صف المشكلة', 'Describe the problem'))),
            TextButton.icon(
              icon: const Icon(Icons.photo_camera),
              onPressed: () async {
                final f = await _picker.pickImage(source: ImageSource.camera, imageQuality: 72, maxWidth: 1800);
                if (f != null) set(() => ph = f);
              },
              label: Text(ph == null ? L.t('📷 صورة (اختياري)', '📷 Photo (optional)') : L.t('✓ أُرفقت صورة', '✓ Photo attached')),
            ),
            FilledButton(
              onPressed: () async {
                final ok = await run(ctx, () async {
                  if (ph != null) {
                    await Api.i.upload('issue', {'id': '${widget.id}', 'kind': kind, 'text': txt.text}, ph!.path);
                  } else {
                    await Api.i.post('issue', {'id': widget.id, 'kind': kind, 'text': txt.text});
                  }
                }, ok: L.t('أُرسل البلاغ للمدير ✓', 'Report sent to the manager ✓'));
                if (ok && ctx.mounted) Navigator.pop(ctx);
              },
              child: Text(L.t('إرسال البلاغ', 'Send report')),
            ),
          ]),
        ),
      ),
    );
    _reload().catchError((_) {});
  }

  Future<void> _onMyWay() async {
    await _act('way', ok: L.t('أخبرنا الزبون ✓', 'Customer told ✓'));
    final w = '${j['wa'] ?? ''}';
    if (w.isEmpty || !mounted) return;
    final go = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        content: Text(L.t('ترسل له رسالة واتساب أيضًا؟', 'Also send the customer a WhatsApp message?')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(L.t('لا', 'No'))),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('WhatsApp')),
        ],
      ),
    );
    if (go == true) wa(w, "Hello, this is your cleaner from London Cleaning Service. I'm on my way to you now. / مرحبًا، أنا من فريق التنظيف وفي الطريق إليك الآن.");
  }

  @override
  Widget build(BuildContext context) {
    final st = '${j['st']}';
    final before = (j['before'] as List?) ?? [];
    final after = (j['after'] as List?) ?? [];
    final fix = (j['fix'] as List?) ?? [];
    final checks = L.ar ? checksAr : checksEn;
    final addr = '${j['addr'] ?? ''} ${j['pc'] ?? ''}'.trim();
    return PopScope(
      canPop: !_busy,
      onPopInvokedWithResult: (did, _) {
        if (!did) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(L.t('انتظر، الصور ترتفع…', 'Wait, photos are uploading…'))));
      },
      child: Scaffold(
      appBar: AppBar(title: Text('#${widget.id}'), actions: [
        IconButton(
          tooltip: L.t('احفظ المكان', 'Save this place'),
          icon: Icon(Places.has(j) ? Icons.star : Icons.star_border, color: kGoldLight),
          onPressed: () async {
            final had = Places.has(j);
            await Places.toggle(j);
            if (!mounted) return;
            setState(() {});
            toast(context, had ? L.t('أزيل من أماكني', 'Removed from My places') : L.t('حُفظ في أماكني ⭐', 'Saved to My places ⭐'));
          },
        ),
        Padding(padding: const EdgeInsets.all(12), child: StatusChip(st)),
      ]),
      body: Stack(children: [
        RefreshIndicator(
          onRefresh: _reload,
          child: ListView(padding: const EdgeInsets.only(bottom: 40), children: [
            JobNotices(job: widget.id),
            Section(L.t('تفاصيل العمل', 'Job details'), [
              JobInfo(j),
              const SizedBox(height: 8),
              Wrap(spacing: 8, runSpacing: 8, children: [
                if (addr.isNotEmpty) OutlinedButton.icon(onPressed: () => maps(addr), icon: const Icon(Icons.directions), label: Text(L.t('الاتجاهات', 'Directions'))),
                if ('${j['phone'] ?? ''}'.isNotEmpty) OutlinedButton.icon(onPressed: () => call('${j['phone']}'), icon: const Icon(Icons.call), label: Text(L.t('اتصال', 'Call'))),
                if ('${j['wa'] ?? ''}'.isNotEmpty) OutlinedButton.icon(onPressed: () => wa('${j['wa']}'), icon: const Icon(Icons.chat), label: const Text('WhatsApp')),
                if (widget.officeWa.isNotEmpty) OutlinedButton.icon(onPressed: () => wa(widget.officeWa, 'Job #${widget.id}'), icon: const Icon(Icons.support_agent), label: Text(L.t('المكتب', 'Office'))),
              ]),
              if ((double.tryParse('${j['travel'] ?? ''}') ?? 0) > 0)
                Padding(padding: const EdgeInsets.only(top: 8), child: Text(L.t('🚌 أجرة مواصلات لك: £${j['travel']}', '🚌 Travel fee for you: £${j['travel']}'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: Color(0xFF2E9E5B)))),
            ]),
            if ('${j['buy'] ?? ''}'.isNotEmpty && st != 'done')
              Card(
                color: const Color(0xFFFFF6DC),
                margin: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Text(L.t('🛒 اشترِ قبل التنظيف', '🛒 Buy before cleaning'), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 17, color: kNavy)),
                    const SizedBox(height: 4),
                    Text('${j['buy']}', style: const TextStyle(fontSize: 16)),
                    if ('${j['buy_max'] ?? ''}'.isNotEmpty) Text(L.t('الحد الأقصى £${j['buy_max']}', 'Up to £${j['buy_max']}')),
                    const SizedBox(height: 8),
                    FilledButton.icon(
                      onPressed: () async {
                        if (await addReceipt(context, widget.id)) _reload();
                      },
                      icon: const Icon(Icons.receipt_long),
                      label: Text(L.t('🧾 صوّر الإيصال وأرسله', '🧾 Photo the receipt and send')),
                    ),
                    for (final e in ((j['exp'] as List?) ?? [])) Text('✓ £${e['amt']} ${e['what'] ?? ''}', style: const TextStyle(color: Color(0xFF2E9E5B))),
                  ]),
                ),
              ),
            if (st == 'started' && fix.isNotEmpty)
              Card(
                color: const Color(0xFFFFF1E0),
                margin: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('↩ ${L.t('المدير يطلب تحسينًا', 'The manager asks for a fix')}', style: const TextStyle(color: Colors.deepOrange, fontWeight: FontWeight.bold, fontSize: 18)),
                    const SizedBox(height: 6),
                    Text('${fix.last['note']}', style: const TextStyle(fontSize: 17)),
                    const SizedBox(height: 8),
                    Text(L.t('١) التصليح  ٢) صور «بعد» جديدة  ٣) زر «صلّحته، أرسل للمدير»', '1) Fix it  2) Add new AFTER photos  3) Press "Fixed, send to the manager"')),
                  ]),
                ),
              ),
            if (st == 'sent')
              Section(L.t('عمل جديد لك', 'New job for you'), [
                Row(children: [
                  Expanded(child: FilledButton.icon(style: FilledButton.styleFrom(backgroundColor: const Color(0xFF2E9E5B)), onPressed: _busy ? null : () => _act('acc', ok: L.t('قبلت العمل ✓', 'Job accepted ✓')), icon: const Icon(Icons.check), label: Text(L.t('قبول', 'Accept')))),
                  const SizedBox(width: 10),
                  Expanded(child: OutlinedButton.icon(onPressed: _busy ? null : _reject, icon: const Icon(Icons.close), label: Text(L.t('رفض', 'Reject')))),
                ]),
              ]),
            if (st == 'accepted' || st == 'started' || st == 'check' || st == 'done')
              Section(L.t('صور قبل التنظيف', 'BEFORE photos'), [
                PhotoRow(before),
                if (st == 'accepted') ...[
                  const SizedBox(height: 8),
                  if ((j['way'] ?? 0) == 0)
                    FilledButton.icon(
                      style: FilledButton.styleFrom(backgroundColor: const Color(0xFF2F6FD6)),
                      onPressed: _busy ? null : _onMyWay,
                      icon: const Icon(Icons.directions_car),
                      label: Text(L.t('🚗 أنا في الطريق', "🚗 I'm on my way")),
                    )
                  else
                    Text(L.t('🚗 أخبرنا الزبون أنك في الطريق', '🚗 The customer knows you are on the way'), style: const TextStyle(color: Color(0xFF2F6FD6), fontWeight: FontWeight.w600)),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(onPressed: _busy ? null : () => _photos('before'), icon: const Icon(Icons.add_a_photo), label: Text(L.t('أضف صور قبل', 'Add BEFORE photos'))),
                  const SizedBox(height: 8),
                  FilledButton.icon(
                    onPressed: _busy || before.isEmpty ? null : () => _act('start', ok: L.t('بدأ العمل', 'Started')),
                    icon: const Icon(Icons.play_arrow),
                    label: Text(before.isEmpty ? L.t('أضف صورة قبل أولًا', 'Add a BEFORE photo first') : L.t('وصلت، ابدأ العمل', "I've arrived – start")),
                  ),
                  const SizedBox(height: 14),
                  TextButton.icon(style: TextButton.styleFrom(foregroundColor: Colors.red.shade700), onPressed: _busy ? null : _reject, icon: const Icon(Icons.undo), label: Text(L.t('ما أگدر أروح', "I can't go"))),
                ],
              ]),
            if (fix.isNotEmpty)
              Section(L.t('ملاحظات المدير', 'Manager notes'), [
                for (final f in fix)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Text('↩ ${f['note']}${'${f['reply'] ?? ''}'.isNotEmpty ? '\n   ${L.t('ردّك', 'Your reply')}: ${f['reply']}' : ''}'),
                  ),
              ]),
            if (st == 'started' || st == 'check' || st == 'done')
              Section(L.t('صور بعد التنظيف', 'AFTER photos'), [
                PhotoRow(after),
                if (st == 'started') ...[
                  const SizedBox(height: 8),
                  OutlinedButton.icon(onPressed: _busy ? null : () => _photos('after'), icon: const Icon(Icons.add_a_photo), label: Text(L.t('أضف صور بعد', 'Add AFTER photos'))),
                ],
              ]),
            if (st == 'started')
              Section(L.t('قائمة التحقق قبل الإنهاء', 'Checklist before finishing'), [
                for (var i = 0; i < checks.length; i++)
                  CheckboxListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    value: _checks.contains(i),
                    onChanged: (v) => setState(() => v == true ? _checks.add(i) : _checks.remove(i)),
                    title: Text(checks[i]),
                  ),
                if (fix.isNotEmpty) TextField(controller: _reply, decoration: InputDecoration(labelText: L.t('ردّك على المدير (اختياري)', 'Your reply to the manager (optional)'))),
                const SizedBox(height: 8),
                FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: const Color(0xFF2E9E5B)),
                  onPressed: _busy || after.isEmpty || _checks.length < checks.length
                      ? null
                      : () => _act('fin', extra: {'check': [for (final i in _checks) checksEn[i]], 'reply': _reply.text}, ok: L.t('أُرسل للمدير ✓', 'Sent to the manager ✓')),
                  icon: const Icon(Icons.done_all),
                  label: Text(after.isEmpty
                      ? L.t('أضف صورة بعد أولًا', 'Add an AFTER photo first')
                      : (_checks.length < checks.length
                          ? L.t('أكمل قائمة التحقق', 'Complete the checklist')
                          : (fix.isNotEmpty ? L.t('صلّحته، أرسل للمدير', 'Fixed, send to the manager') : L.t('انتهيت', 'Finish')))),
                ),
              ]),
            if (st == 'check')
              Section(L.t('بانتظار موافقة المدير', 'Waiting for the manager'), [
                Text(L.t('أرسلت الصور. سيوافق المدير أو يطلب تحسينًا.', 'You sent the photos. The manager will approve or ask for a fix.')),
              ]),
            if (st != 'done')
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  OutlinedButton.icon(onPressed: _issue, icon: const Icon(Icons.report_problem, color: Colors.deepOrange), label: Text(L.t('⚠ بلاغ: ضرر، عطل، غرض متروك، نقص', '⚠ Report: damage, fault, item left, supplies'))),
                  const SizedBox(height: 8),
                  FilledButton.icon(style: FilledButton.styleFrom(backgroundColor: const Color(0xFFC53030)), onPressed: _sos, icon: const Icon(Icons.sos), label: Text(L.t('🆘 لا أشعر بالأمان', "🆘 I don't feel safe"))),
                ]),
              ),
          ]),
        ),
        if (_busy)
          Container(
            color: Colors.black26,
            alignment: Alignment.center,
            child: Card(child: Padding(padding: const EdgeInsets.all(20), child: Column(mainAxisSize: MainAxisSize.min, children: [const CircularProgressIndicator(), if (_upl.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 12), child: Text(_upl))]))),
          ),
      ]),
    ));
  }
}
