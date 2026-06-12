import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import '../../../core/theme/app_theme.dart';

class AddPaymentSheet extends StatefulWidget {
  final String groupId;
  final String baseCurrency;
  final VoidCallback onSaved;

  const AddPaymentSheet({
    super.key,
    required this.groupId,
    required this.baseCurrency,
    required this.onSaved,
  });

  @override
  State<AddPaymentSheet> createState() => _AddPaymentSheetState();
}

class _AddPaymentSheetState extends State<AddPaymentSheet> {
  final _client = Supabase.instance.client;
  static const _uuid = Uuid();

  final _amountCtrl = TextEditingController();
  final _descCtrl = TextEditingController();
  String? _fromMemberId;
  String? _toMemberId;
  DateTime _date = DateTime.now();
  bool _saving = false;
  String? _error;

  List<Map<String, dynamic>> _members = [];
  bool _loadingMembers = true;

  @override
  void initState() {
    super.initState();
    _loadMembers();
  }

  Future<void> _loadMembers() async {
    try {
      final rows = await _client
          .from('member')
          .select('member_id, display_name, user_id')
          .eq('group_id', widget.groupId)
          .eq('status', 'active');
      final list = List<Map<String, dynamic>>.from(rows as List);

      // Pre-select current user as "from"
      final myId = _client.auth.currentUser?.id;
      String? myMemberId;
      for (final m in list) {
        if ((m['user_id'] as String?) == myId) {
          myMemberId = m['member_id'] as String;
          break;
        }
      }
      if (mounted) {
        setState(() {
          _members = list;
          _fromMemberId = myMemberId ?? (list.isNotEmpty ? list[0]['member_id'] as String : null);
          _loadingMembers = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loadingMembers = false);
    }
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    _descCtrl.dispose();
    super.dispose();
  }

  String _memberName(String? id) {
    if (id == null) return '';
    for (final m in _members) {
      if (m['member_id'] == id) return m['display_name'] as String? ?? '';
    }
    return '';
  }

  Future<void> _save() async {
    final amount = double.tryParse(_amountCtrl.text.trim());
    if (amount == null || amount <= 0) {
      setState(() => _error = 'Please enter a valid amount.');
      return;
    }
    if (_fromMemberId == null) {
      setState(() => _error = 'Please select who is paying.');
      return;
    }
    if (_toMemberId == null) {
      setState(() => _error = 'Please select who receives the payment.');
      return;
    }
    if (_fromMemberId == _toMemberId) {
      setState(() => _error = 'Payer and receiver must be different people.');
      return;
    }

    setState(() { _saving = true; _error = null; });

    try {
      await _client.from('payment').insert({
        'payment_id': _uuid.v4(),
        'from_user_id': _fromMemberId,
        'to_user_id': _toMemberId,
        'group_id': widget.groupId,
        'description': _descCtrl.text.trim().isEmpty ? null : _descCtrl.text.trim(),
        'amount': amount,
        'currency': widget.baseCurrency,
        'payment_date': _date.toUtc().toIso8601String(),
      });

      if (mounted) {
        Navigator.pop(context);
        widget.onSaved();
      }
    } catch (e) {
      if (mounted) setState(() { _saving = false; _error = 'Could not save. Please try again.'; });
    }
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
      builder: (ctx, child) => Theme(
        data: Theme.of(ctx).copyWith(
          colorScheme: const ColorScheme.light(primary: AppColors.primary),
        ),
        child: child!,
      ),
    );
    if (picked != null) setState(() => _date = picked);
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.of(context).viewInsets.bottom;
    return Container(
      margin: EdgeInsets.fromLTRB(12, 0, 12, 12 + bottom),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(20),
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Container(
                  width: 36, height: 4,
                  decoration: BoxDecoration(
                      color: AppColors.border,
                      borderRadius: BorderRadius.circular(2)),
                ),
              ),
            ),
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 14, 20, 16),
              child: Text('Record Payment',
                  style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary)),
            ),

            if (_loadingMembers)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator(
                    color: AppColors.primary, strokeWidth: 2)),
              )
            else ...[
              // Amount
              _SheetLabel('Amount (${widget.baseCurrency})'),
              _SheetPad(
                child: TextField(
                  controller: _amountCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}'))],
                  style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700, color: AppColors.textPrimary),
                  decoration: InputDecoration(
                    hintText: '0.00',
                    hintStyle: const TextStyle(fontSize: 24, fontWeight: FontWeight.w300, color: AppColors.textHint),
                    prefixText: '${widget.baseCurrency} ',
                    prefixStyle: const TextStyle(fontSize: 16, color: AppColors.textSecondary, fontWeight: FontWeight.w500),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: AppColors.border)),
                    enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: AppColors.border)),
                    focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: AppColors.charcoal, width: 1.5)),
                    filled: true, fillColor: AppColors.surface,
                  ),
                ),
              ),

              // From → To visual row
              _SheetLabel('From → To'),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 0),
                child: Row(
                  children: [
                    Expanded(child: _MemberDropdown(
                      label: 'Payer',
                      value: _fromMemberId,
                      members: _members,
                      onChanged: (v) => setState(() => _fromMemberId = v),
                    )),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: Container(
                        width: 30, height: 30,
                        decoration: BoxDecoration(
                          color: AppColors.surfaceVariant,
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(Icons.arrow_forward_rounded,
                            size: 14, color: AppColors.textSecondary),
                      ),
                    ),
                    Expanded(child: _MemberDropdown(
                      label: 'Receiver',
                      value: _toMemberId,
                      members: _members.where((m) => m['member_id'] != _fromMemberId).toList(),
                      onChanged: (v) => setState(() => _toMemberId = v),
                    )),
                  ],
                ),
              ),

              // Description (optional)
              _SheetLabel('Description (optional)'),
              _SheetPad(
                child: TextField(
                  controller: _descCtrl,
                  style: const TextStyle(fontSize: 14, color: AppColors.textPrimary),
                  decoration: InputDecoration(
                    hintText: 'e.g. Settling dinner bill',
                    hintStyle: const TextStyle(color: AppColors.textHint, fontSize: 14),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: AppColors.border)),
                    enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: AppColors.border)),
                    focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: AppColors.charcoal, width: 1.5)),
                    filled: true, fillColor: AppColors.surface,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  ),
                ),
              ),

              // Date
              _SheetLabel('Date'),
              _SheetPad(
                child: GestureDetector(
                  onTap: _pickDate,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.calendar_today_rounded, size: 16, color: AppColors.textSecondary),
                        const SizedBox(width: 10),
                        Text(
                          '${_kMonths[_date.month - 1]} ${_date.day}, ${_date.year}',
                          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: AppColors.textPrimary),
                        ),
                      ],
                    ),
                  ),
                ),
              ),

              if (_error != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                  child: _ErrorBanner(message: _error!),
                ),

              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
                child: _SaveButton(label: 'Save Payment', loading: _saving, onTap: _save),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

const _kMonths = ['Jan','Feb','Mar','Apr','May','Jun','Jul','Aug','Sep','Oct','Nov','Dec'];

class _MemberDropdown extends StatelessWidget {
  final String label;
  final String? value;
  final List<Map<String, dynamic>> members;
  final ValueChanged<String?> onChanged;
  const _MemberDropdown({required this.label, required this.value, required this.members, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final safeValue = members.any((m) => m['member_id'] == value) ? value : null;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.border),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: safeValue,
          hint: Text(label, style: const TextStyle(fontSize: 13, color: AppColors.textHint)),
          isExpanded: true,
          dropdownColor: AppColors.surface,
          icon: const Icon(Icons.keyboard_arrow_down_rounded, color: AppColors.textSecondary, size: 18),
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: AppColors.textPrimary),
          items: members.map((m) => DropdownMenuItem<String>(
            value: m['member_id'] as String,
            child: Text(m['display_name'] as String? ?? '', overflow: TextOverflow.ellipsis),
          )).toList(),
          onChanged: onChanged,
        ),
      ),
    );
  }
}

class _SheetLabel extends StatelessWidget {
  final String text;
  const _SheetLabel(this.text);
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 12, 20, 6),
    child: Text(text, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.textSecondary, letterSpacing: 0.3)),
  );
}

class _SheetPad extends StatelessWidget {
  final Widget child;
  const _SheetPad({required this.child});
  @override
  Widget build(BuildContext context) => Padding(padding: const EdgeInsets.fromLTRB(20, 0, 20, 0), child: child);
}

class _SaveButton extends StatelessWidget {
  final String label;
  final bool loading;
  final VoidCallback onTap;
  const _SaveButton({required this.label, required this.loading, required this.onTap});
  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: loading ? null : onTap,
    child: Container(
      width: double.infinity, height: 52,
      decoration: BoxDecoration(color: AppColors.primary, borderRadius: BorderRadius.circular(12)),
      alignment: Alignment.center,
      child: loading
          ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
          : Text(label, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: Colors.white)),
    ),
  );
}

class _ErrorBanner extends StatelessWidget {
  final String message;
  const _ErrorBanner({required this.message});
  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
    decoration: BoxDecoration(
      color: AppColors.error.withValues(alpha: 0.08),
      borderRadius: BorderRadius.circular(10),
      border: Border.all(color: AppColors.error.withValues(alpha: 0.25)),
    ),
    child: Row(children: [
      const Icon(Icons.info_outline_rounded, size: 15, color: AppColors.error),
      const SizedBox(width: 8),
      Expanded(child: Text(message, style: const TextStyle(fontSize: 13, color: AppColors.error, fontWeight: FontWeight.w500))),
    ]),
  );
}
