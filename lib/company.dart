import 'package:flutter/material.dart';

import 'api.dart';
import 'ui.dart';

/// What the user did in [CompanySheet]: the company the app is now connected to,
/// and the one-time login code if they pasted a WhatsApp login link.
class CompanyResult {
  CompanyResult(this.name, this.code);
  final String name;
  final String? code;
}

/// Small line that shows which company the app works with, with a "change" button.
class CompanyChip extends StatelessWidget {
  const CompanyChip({super.key, required this.onTap, this.dark = false});
  final VoidCallback onTap;
  final bool dark;
  @override
  Widget build(BuildContext context) {
    final c = dark ? Colors.white : kNavy;
    final name = Api.i.company.isNotEmpty ? Api.i.company : Api.i.host;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.business, size: 18, color: c),
          const SizedBox(width: 6),
          Flexible(child: Text(name, overflow: TextOverflow.ellipsis, style: TextStyle(color: c, fontWeight: FontWeight.w600))),
          const SizedBox(width: 6),
          Text(L.t('تغيير', 'Change'), style: TextStyle(color: dark ? kGold : Colors.blue.shade700, decoration: TextDecoration.underline)),
        ]),
      ),
    );
  }
}

/// Connect the app to a cleaning company: type its website (example.com)
/// or paste the WhatsApp login link the manager sent.
Future<CompanyResult?> showCompanySheet(BuildContext context, {bool allowLink = true}) =>
    showModalBottomSheet<CompanyResult>(context: context, isScrollControlled: true, builder: (_) => _CompanySheet(allowLink: allowLink));

class _CompanySheet extends StatefulWidget {
  const _CompanySheet({required this.allowLink});
  final bool allowLink;
  @override
  State<_CompanySheet> createState() => _CompanySheetState();
}

class _CompanySheetState extends State<_CompanySheet> {
  final _t = TextEditingController();
  bool _busy = false;
  String? _err;

  Future<void> _go([String? input]) async {
    final v = (input ?? _t.text).trim();
    if (v.isEmpty) return;
    setState(() {
      _busy = true;
      _err = null;
    });
    try {
      final name = await Api.i.connect(v);
      if (mounted) Navigator.pop(context, CompanyResult(name, widget.allowLink ? Api.linkCode(v) : null));
    } catch (e) {
      setState(() => _err = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final now = Api.i.company.isNotEmpty ? '${Api.i.company} · ${Api.i.host}' : Api.i.host;
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.of(context).viewInsets.bottom + 16),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(L.t('شركة التنظيف', 'Cleaning company'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
        const SizedBox(height: 4),
        Text(L.t('الآن: $now', 'Now: $now'), style: const TextStyle(color: Colors.black54)),
        const SizedBox(height: 12),
        TextField(
          controller: _t,
          autofocus: true,
          keyboardType: TextInputType.url,
          textDirection: TextDirection.ltr,
          onSubmitted: (_) => _go(),
          decoration: InputDecoration(
            labelText: widget.allowLink ? L.t('موقع الشركة أو رابط الواتساب', 'Company website or WhatsApp link') : L.t('موقع الشركة', 'Company website'),
            hintText: 'example.com',
            prefixIcon: const Icon(Icons.language),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          widget.allowLink
              ? L.t('اكتب اسم موقع شركتك (مثل example.com)، أو الصق رابط الدخول الذي وصلك على واتساب.', 'Type your company\'s website (like example.com), or paste the login link you got on WhatsApp.')
              : L.t('اكتب اسم موقع الشركة، مثل example.com', "Type the company's website, like example.com"),
          style: const TextStyle(color: Colors.black54, fontSize: 13),
        ),
        if (_err != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_err!, style: const TextStyle(color: Colors.red))),
        const SizedBox(height: 12),
        FilledButton(
          onPressed: _busy ? null : () => _go(),
          child: _busy ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : Text(L.t('اتصل', 'Connect')),
        ),
        if (!Api.i.isDefaultHost)
          TextButton(onPressed: _busy ? null : () => _go(kHost), child: Text(L.t('ارجع إلى London Cleaning Service', 'Back to London Cleaning Service'))),
        const VersionText(),
      ]),
    );
  }
}
