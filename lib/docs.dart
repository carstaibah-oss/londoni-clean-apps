// Cleaner papers: right to work, ID, insurance, DBS. Optional (manager switches it on);
// the manager can make some REQUIRED: a cleaner without them is locked (no jobs) until she uploads.
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import 'api.dart';
import 'ui.dart';

const docKinds = ['rtw', 'id', 'ins', 'dbs', 'other'];
String docName(String k) => switch (k) {
      'rtw' => L.t('حق العمل', 'Right to work'),
      'id' => L.t('الهوية / الجواز', 'ID / Passport'),
      'ins' => L.t('التأمين', 'Insurance'),
      'dbs' => L.t('فحص DBS', 'DBS check'),
      _ => L.t('ورقة أخرى', 'Other paper'),
    };
String docIcon(String k) => switch (k) { 'rtw' => '🛂', 'id' => '🪪', 'ins' => '🛡️', 'dbs' => '✅', _ => '📄' };

/// Status line and colour of one paper.
(String, Color) docState(Map? d) {
  if (d == null) return (L.t('غير مرفوعة', 'Not uploaded'), Colors.black45);
  final left = d['left'];
  if (left is int && left < 0) return (L.t('منتهية ${d['exp']}', 'Expired ${d['exp']}'), const Color(0xFFC62828));
  if (left is int && left <= 30) return (L.t('تنتهي بعد $left يوم', 'Expires in $left days'), const Color(0xFFE67E22));
  if (left is int) return (L.t('صالحة لغاية ${d['exp']}', 'Valid until ${d['exp']}'), const Color(0xFF2E9E5B));
  return (d['photo'] == true ? L.t('مرفوعة ✓', 'Uploaded ✓') : L.t('بلا صورة', 'No photo'), const Color(0xFF2E9E5B));
}

/// Big red card on the cleaner home when papers are missing.
class LockedCard extends StatelessWidget {
  const LockedCard({super.key, required this.missing, required this.onTap});
  final List missing;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Card(
        color: const Color(0xFFFFEBEE),
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(L.t('🔒 حسابك مقفول', '🔒 Your account is locked'), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: Color(0xFFC62828))),
              const SizedBox(height: 6),
              Text(L.t('ارفع هذه الأوراق حتى يوصلك شغل:', 'Upload these papers to get jobs:'), style: const TextStyle(fontSize: 16)),
              Text(missing.join(' · '), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
              const SizedBox(height: 10),
              FilledButton.icon(style: FilledButton.styleFrom(backgroundColor: const Color(0xFFC62828), minimumSize: const Size.fromHeight(52)), onPressed: onTap, icon: const Icon(Icons.photo_camera), label: Text(L.t('ارفع أوراقي', 'Upload my papers'), style: const TextStyle(fontSize: 17))),
            ]),
          ),
        ),
      );
}

/// The papers page. Cleaner: her own (uid null). Manager: a cleaner's (uid set).
class DocsPage extends StatefulWidget {
  const DocsPage({super.key, required this.docs, required this.required, this.uid, this.reload});
  final List docs;
  final List required; // kinds the manager made required
  final int? uid;
  final Future<void> Function({bool quiet})? reload;
  @override
  State<DocsPage> createState() => _DocsPageState();
}

class _DocsPageState extends State<DocsPage> {
  late List docs = widget.docs;
  Map<String, String> get _who => widget.uid == null ? {} : {'uid': '${widget.uid}'};

  Future<void> _add(String kind, [Map? old]) async {
    XFile? ph;
    DateTime? exp = old?['exp'] != null && '${old!['exp']}'.isNotEmpty ? DateTime.tryParse('${old['exp']}') : null;
    final name = TextEditingController(text: old?['name'] ?? '');
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => Padding(
          padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.of(ctx).viewInsets.bottom + 16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('${docIcon(kind)} ${docName(kind)}', style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
            const SizedBox(height: 12),
            if (kind == 'other') ...[TextField(controller: name, decoration: InputDecoration(labelText: L.t('اسم الورقة', 'Name of the paper'))), const SizedBox(height: 10)],
            FilledButton.icon(
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(54), backgroundColor: ph == null ? kNavy2 : const Color(0xFF2E9E5B)),
              onPressed: () async {
                final f = await ImagePicker().pickImage(source: ImageSource.camera, imageQuality: 80, maxWidth: 2200);
                if (f != null) set(() => ph = f);
              },
              icon: Icon(ph == null ? Icons.photo_camera : Icons.check),
              label: Text(ph == null ? L.t('صوّر الورقة', 'Take a photo') : L.t('تم التصوير ✓', 'Photo taken ✓'), style: const TextStyle(fontSize: 17)),
            ),
            TextButton.icon(
              onPressed: () async {
                final f = await ImagePicker().pickImage(source: ImageSource.gallery, imageQuality: 80, maxWidth: 2200);
                if (f != null) set(() => ph = f);
              },
              icon: const Icon(Icons.photo_library_outlined),
              label: Text(L.t('أو اختر من الصور', 'or choose from photos')),
            ),
            const SizedBox(height: 6),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50)),
              onPressed: () async {
                final n = DateTime.now();
                final p = await showDatePicker(context: ctx, initialDate: exp ?? n.add(const Duration(days: 365)), firstDate: n.subtract(const Duration(days: 365)), lastDate: DateTime(n.year + 30));
                if (p != null) set(() => exp = p);
              },
              icon: const Icon(Icons.event),
              label: Text(exp == null ? L.t('تاريخ الانتهاء (إذا موجود)', 'Expiry date (if any)') : L.t('تنتهي ${ymd(exp!)}', 'Expires ${ymd(exp!)}')),
            ),
            const SizedBox(height: 14),
            FilledButton(style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)), onPressed: ph == null && exp == null ? null : () => Navigator.pop(ctx, true), child: Text(L.t('احفظ', 'Save'), style: const TextStyle(fontSize: 17))),
          ]),
        ),
      ),
    );
    if (ok != true || !mounted) return;
    final f = {..._who, 'kind': kind, 'name': name.text.trim(), if (exp != null) 'exp': ymd(exp!)};
    dynamic r;
    final good = await run(context, () async => r = ph != null ? await Api.i.upload('doc', f, ph!.path) : await Api.i.post('doc', f), ok: L.t('حُفظت ✓', 'Saved ✓'));
    if (good && r is Map && mounted) setState(() => docs = (r['docs'] as List?) ?? docs);
    await widget.reload?.call(quiet: true);
  }

  Future<void> _del(Map d) async {
    final y = await showDialog<bool>(context: context, builder: (c) => AlertDialog(title: Text(L.t('حذف ${d['label']}؟', 'Delete ${d['label']}?')), actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: Text(L.t('لا', 'No'))), FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(L.t('احذف', 'Delete')))]));
    if (y != true || !mounted) return;
    dynamic r;
    final good = await run(context, () async => r = await Api.i.post('doc', {..._who, 'do': 'del', 'id': '${d['id']}'}));
    if (good && r is Map && mounted) setState(() => docs = (r['docs'] as List?) ?? docs);
    await widget.reload?.call(quiet: true);
  }

  void _view(Map d) {
    Navigator.push(context, MaterialPageRoute(builder: (_) => Scaffold(
          backgroundColor: Colors.black,
          appBar: AppBar(title: Text('${d['label']}')),
          body: InteractiveViewer(maxScale: 5, child: Center(child: Image.network(Api.i.uri('docfile', {..._who, 'id': '${d['id']}'}).toString(), headers: Api.i.authHeaders, errorBuilder: (_, _, _) => Text(L.t('ما انفتحت الصورة', 'Could not open the photo'), style: const TextStyle(color: Colors.white))))),
        )));
  }

  @override
  Widget build(BuildContext context) {
    Map? of(String k) => docs.cast<Map?>().firstWhere((d) => d?['kind'] == k, orElse: () => null);
    final others = docs.where((d) => d['kind'] == 'other').toList();
    Widget row(String k, Map? d) {
      final (txt, col) = docState(d);
      final req = widget.required.contains(k);
      return Card(
        child: ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          leading: Text(docIcon(k), style: const TextStyle(fontSize: 28)),
          title: Text(d?['label'] ?? docName(k), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
          subtitle: Text(req ? '$txt · ${L.t('مطلوبة', 'Required')}' : txt, style: TextStyle(color: col, fontWeight: FontWeight.w600)),
          onTap: () => d != null && d['photo'] == true ? _view(d) : _add(k, d),
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            IconButton(tooltip: L.t('صوّر جديدة', 'New photo'), icon: const Icon(Icons.photo_camera_outlined), onPressed: () => _add(k, d)),
            if (d != null) IconButton(tooltip: L.t('احذف', 'Delete'), icon: const Icon(Icons.delete_outline), onPressed: () => _del(d)),
          ]),
        ),
      );
    }

    return ListView(padding: const EdgeInsets.all(12), children: [
      Text(L.t('الصور محفوظة بشكل خاص: يشوفها المكتب بس.', 'Photos are kept private: only the office sees them.'), style: const TextStyle(color: Colors.black54)),
      const SizedBox(height: 8),
      for (final k in docKinds.where((k) => k != 'other')) row(k, of(k)),
      for (final d in others) row('other', d as Map),
      const SizedBox(height: 8),
      OutlinedButton.icon(onPressed: () => _add('other'), icon: const Icon(Icons.add), label: Text(L.t('ورقة أخرى', 'Another paper'))),
    ]);
  }
}
