import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import 'api.dart';
import 'push.dart';
import 'login.dart';
import 'ui.dart';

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
      final sent = {for (final j in d['jobs'] as List) if (j['st'] == 'sent') j['id'] as int};
      if (_d != null && sent.difference(_seenSent).isNotEmpty) {
        SystemSound.play(SystemSoundType.alert);
        HapticFeedback.heavyImpact();
      }
      _seenSent = sent;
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
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: Text('${_d?['me'] ?? L.t('أعمالي', 'My jobs')}'),
          actions: [
            LangButton(onChanged: () {
              setState(() {});
              widget.onLang();
            }),
            IconButton(icon: const Icon(Icons.event_busy), tooltip: L.t('أيام الإجازة', 'Days off'), onPressed: _daysOff),
            IconButton(icon: const Icon(Icons.account_circle), onPressed: () => showModalBottomSheet(context: context, isScrollControlled: true, builder: (_) => AccountSheet(onLogout: widget.onLogout)).then((_) => setState(() {}))),
          ],
          bottom: TabBar(labelColor: kGold, unselectedLabelColor: Colors.white70, indicatorColor: kGold, tabs: [
            Tab(text: L.t('أعمالي (${active.length})', 'My jobs (${active.length})')),
            Tab(text: L.t('السجل', 'History')),
          ]),
        ),
        body: _d == null
            ? Center(child: _err == null ? const CircularProgressIndicator() : Column(mainAxisSize: MainAxisSize.min, children: [Text(_err!), TextButton(onPressed: _load, child: Text(L.t('أعد المحاولة', 'Retry')))]))
            : TabBarView(children: [
                RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(children: [
                    if (Api.i.me?['pin'] != true)
                      Card(
                        color: const Color(0xFFFFF4D6),
                        margin: const EdgeInsets.all(12),
                        child: ListTile(
                          leading: const Icon(Icons.lock_outline),
                          title: Text(L.t('اختر كلمة سر لتدخل بها لاحقًا', 'Choose a password for next time')),
                          onTap: () => showModalBottomSheet(context: context, isScrollControlled: true, builder: (_) => AccountSheet(onLogout: widget.onLogout)).then((_) => setState(() {})),
                        ),
                      ),
                    if (active.isEmpty) Empty(L.t('لا توجد أعمال الآن. سيصلك تنبيه عند وصول عمل جديد.', 'No jobs right now. You will be alerted when a new job arrives.')),
                    for (final j in active) _JobCard(j: j, today: today, onTap: () => _open(j)),
                  ]),
                ),
                RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(children: [
                    if (done.isEmpty) Empty(L.t('لا يوجد سجل بعد', 'No history yet')),
                    for (final j in done) _JobCard(j: j, today: today, onTap: () => _open(j)),
                  ]),
                ),
              ]),
      ),
    );
  }

  Future<void> _open(Map j) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => CleanerJob(id: j['id'] as int, initial: j.cast<String, dynamic>(), officeWa: '${_d?['office_wa'] ?? ''}')));
    _load(quiet: true);
  }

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
                    final r = await Api.i.post('off', {'date': d, 'do': 'remove'});
                    set(() => off..clear()..addAll(List<String>.from(r['off'] as List)));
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
                final r = await Api.i.post('off', {'date': d});
                set(() => off..clear()..addAll(List<String>.from(r['off'] as List)));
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
    final why = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(L.t('رفض العمل', 'Reject job')),
        content: TextField(controller: c, decoration: InputDecoration(labelText: L.t('السبب (اختياري)', 'Reason (optional)'))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(L.t('إلغاء', 'Cancel'))),
          FilledButton(style: FilledButton.styleFrom(backgroundColor: Colors.red.shade700), onPressed: () => Navigator.pop(ctx, c.text), child: Text(L.t('رفض', 'Reject'))),
        ],
      ),
    );
    if (why == null) return;
    await _act('rej', extra: {'why': why});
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
            SegmentedButton<String>(
              segments: [
                ButtonSegment(value: 'damage', label: Text(L.t('كسر/ضرر', 'Damage'))),
                ButtonSegment(value: 'supplies', label: Text(L.t('مستلزمات', 'Supplies'))),
                ButtonSegment(value: 'other', label: Text(L.t('أخرى', 'Other'))),
              ],
              selected: {kind},
              onSelectionChanged: (s) => set(() => kind = s.first),
            ),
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

  @override
  Widget build(BuildContext context) {
    final st = '${j['st']}';
    final before = (j['before'] as List?) ?? [];
    final after = (j['after'] as List?) ?? [];
    final fix = (j['fix'] as List?) ?? [];
    final checks = L.ar ? checksAr : checksEn;
    final addr = '${j['addr'] ?? ''} ${j['pc'] ?? ''}'.trim();
    return Scaffold(
      appBar: AppBar(title: Text('#${widget.id}'), actions: [Padding(padding: const EdgeInsets.all(12), child: StatusChip(st))]),
      body: Stack(children: [
        RefreshIndicator(
          onRefresh: _reload,
          child: ListView(padding: const EdgeInsets.only(bottom: 40), children: [
            Section(L.t('تفاصيل العمل', 'Job details'), [
              JobInfo(j),
              const SizedBox(height: 8),
              Wrap(spacing: 8, runSpacing: 8, children: [
                if (addr.isNotEmpty) OutlinedButton.icon(onPressed: () => maps(addr), icon: const Icon(Icons.directions), label: Text(L.t('الاتجاهات', 'Directions'))),
                if ('${j['phone'] ?? ''}'.isNotEmpty) OutlinedButton.icon(onPressed: () => call('${j['phone']}'), icon: const Icon(Icons.call), label: Text(L.t('اتصال', 'Call'))),
                if ('${j['wa'] ?? ''}'.isNotEmpty) OutlinedButton.icon(onPressed: () => wa('${j['wa']}'), icon: const Icon(Icons.chat), label: const Text('WhatsApp')),
                if (widget.officeWa.isNotEmpty) OutlinedButton.icon(onPressed: () => wa(widget.officeWa, 'Job #${widget.id}'), icon: const Icon(Icons.support_agent), label: Text(L.t('المكتب', 'Office'))),
              ]),
            ]),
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
                  OutlinedButton.icon(onPressed: _busy ? null : () => _photos('before'), icon: const Icon(Icons.add_a_photo), label: Text(L.t('أضف صور قبل', 'Add BEFORE photos'))),
                  const SizedBox(height: 8),
                  FilledButton.icon(
                    onPressed: _busy || before.isEmpty ? null : () => _act('start', ok: L.t('بدأ العمل', 'Started')),
                    icon: const Icon(Icons.play_arrow),
                    label: Text(before.isEmpty ? L.t('أضف صورة قبل أولًا', 'Add a BEFORE photo first') : L.t('ابدأ العمل', 'Start the job')),
                  ),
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
                child: TextButton.icon(onPressed: _issue, icon: const Icon(Icons.report_problem, color: Colors.deepOrange), label: Text(L.t('⚠ الإبلاغ عن مشكلة', '⚠ Report a problem'))),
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
    );
  }
}
