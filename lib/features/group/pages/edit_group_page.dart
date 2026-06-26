import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import '../../../core/theme/app_theme.dart';

const _kCurrencies = [
  ('Malaysian Ringgit', 'MYR'),
  ('US Dollar', 'USD'),
  ('Euro', 'EUR'),
  ('British Pound', 'GBP'),
  ('Singapore Dollar', 'SGD'),
  ('Swiss Franc', 'CHF'),
  ('Canadian Dollar', 'CAD'),
  ('Australian Dollar', 'AUD'),
  ('Brunei Dollar', 'BND'),
  ('Chinese Yuan', 'CNY'),
  ('Japanese Yen', 'JPY'),
  ('South Korean Won', 'KRW'),
  ('Thai Baht', 'THB'),
  ('Indonesian Rupiah', 'IDR'),
  ('Vietnamese Dong', 'VND'),
  ('Hong Kong Dollar', 'HKD'),
  ('New Taiwan Dollar', 'TWD'),
  ('Indian Rupee', 'INR'),
  ('Philippine Peso', 'PHP'),
  ('Pakistani Rupee', 'PKR'),
  ('Saudi Riyal', 'SAR'),
  ('Nepalese Rupee', 'NPR'),
  ('UAE Dirham', 'AED'),
  ('Myanmar Kyat', 'MMK'),
  ('Cambodian Riel', 'KHR'),
  ('Egyptian Pound', 'EGP'),
  ('New Zealand Dollar', 'NZD'),
  ('Special Drawing Rights', 'SDR'),
];

class EditGroupPage extends StatefulWidget {
  final String groupId;
  final String groupName;
  final String baseCurrency;
  final VoidCallback onSaved;

  const EditGroupPage({
    super.key,
    required this.groupId,
    required this.groupName,
    required this.baseCurrency,
    required this.onSaved,
  });

  @override
  State<EditGroupPage> createState() => _EditGroupPageState();
}

class _EditGroupPageState extends State<EditGroupPage> {
  final _client = Supabase.instance.client;
  static const _uuid = Uuid();

  final _titleCtrl = TextEditingController();
  String _selectedCurrency = 'MYR';

  // Existing members loaded from DB — kept separate so we can track renames
  List<_MemberEntry> _existingMembers = [];

  // New members added during this edit session
  final List<TextEditingController> _newMemberCtrls = [];

  bool _loading = true;
  bool _saving = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _titleCtrl.text = widget.groupName;
    _selectedCurrency = widget.baseCurrency;
    _loadMembers();
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    for (final m in _existingMembers) m.ctrl.dispose();
    for (final c in _newMemberCtrls) c.dispose();
    super.dispose();
  }

  Future<void> _loadMembers() async {
    try {
      final rows = await _client
          .from('member')
          .select('member_id, display_name, status')
          .eq('group_id', widget.groupId)
          .eq('status', 'active');

      if (mounted) {
        setState(() {
          _existingMembers = (rows as List)
              .map((r) => _MemberEntry(
                    memberId: r['member_id'] as String,
                    ctrl: TextEditingController(
                        text: r['display_name'] as String? ?? ''),
                    originalName: r['display_name'] as String? ?? '',
                  ))
              .toList();
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _addNewMember() {
    setState(() => _newMemberCtrls.add(TextEditingController()));
  }

  void _removeNewMember(int i) {
    setState(() {
      _newMemberCtrls[i].dispose();
      _newMemberCtrls.removeAt(i);
    });
  }

  void _confirmRemoveExisting(_MemberEntry entry) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (_) => _RemoveConfirmSheet(
        memberName: entry.ctrl.text.trim().isEmpty
            ? entry.originalName
            : entry.ctrl.text.trim(),
        onConfirm: () async {
          Navigator.pop(context);
          await _removeExistingMember(entry);
        },
      ),
    );
  }

  Future<void> _removeExistingMember(_MemberEntry entry) async {
    try {
      await _client
          .from('member')
          .update({'status': 'left'}).eq('member_id', entry.memberId);
      entry.ctrl.dispose();
      setState(() => _existingMembers.remove(entry));
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not remove member: ${e.toString()}')),
        );
      }
    }
  }

  Future<void> _onSave() async {
    final title = _titleCtrl.text.trim();
    if (title.isEmpty) {
      setState(() => _errorMessage = 'Please enter a group title.');
      return;
    }

    final allActive = _existingMembers.isNotEmpty ||
        _newMemberCtrls.any((c) => c.text.trim().isNotEmpty);
    if (!allActive) {
      setState(() =>
          _errorMessage = 'The group must have at least one participant.');
      return;
    }

    setState(() {
      _saving = true;
      _errorMessage = null;
    });

    try {
      // 1. Update group name — 'group' is a reserved SQL word; use the
      //    double-quoted form so Supabase/PostgREST targets the right table.
      await _client
          .schema('public') // Explicitly call the public schema
          .from('group')
          .update({
        'group_name': title,
      }).eq('group_id', widget.groupId);

      // 2. Rename existing members whose display_name changed
      for (final m in _existingMembers) {
        final newName = m.ctrl.text.trim();
        if (newName.isNotEmpty && newName != m.originalName) {
          await _client
              .from('member')
              .update({'display_name': newName}).eq('member_id', m.memberId);
        }
      }

      // 3. Insert new members
      for (final ctrl in _newMemberCtrls) {
        final name = ctrl.text.trim();
        if (name.isEmpty) continue;
        await _client.from('member').insert({
          'member_id': _uuid.v4(),
          'group_id': widget.groupId,
          'display_name': name,
          'user_id': null,
          'status': 'active',
        });
      }

      if (mounted) {
        Navigator.pop(context);
        widget.onSaved();
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _errorMessage =
              'Something went wrong: ${e.toString()}. Check your connection and try again.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded,
              color: AppColors.textPrimary),
          onPressed: () => Navigator.pop(context),
        ),
        title: const Text(
          'Edit Group',
          style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w600,
              color: AppColors.textPrimary),
        ),
      ),
      body: _loading
          ? const Center(
              child: CircularProgressIndicator(
                  color: AppColors.primary, strokeWidth: 2))
          : SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // ── Title ───────────────────────────────────────────────
                  const _Label('Title'),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _titleCtrl,
                    textInputAction: TextInputAction.done,
                    style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                        color: AppColors.textPrimary),
                    decoration: InputDecoration(
                      hintText: 'E.g. KL Trip',
                      hintStyle: const TextStyle(
                          color: AppColors.textHint, fontSize: 14),
                      filled: true,
                      fillColor: AppColors.surface,
                      contentPadding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 14),
                      border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide:
                              const BorderSide(color: AppColors.border)),
                      enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide:
                              const BorderSide(color: AppColors.border)),
                      focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: const BorderSide(
                              color: AppColors.charcoal, width: 1.5)),
                    ),
                  ),

                  const SizedBox(height: 24),

                  // ── Currency (read-only) ─────────────────────────────────
                  const _Label('Currency'),
                  const SizedBox(height: 8),
                  _CurrencyReadOnly(value: _selectedCurrency),

                  const SizedBox(height: 24),

                  // ── Participants ──────────────────────────────────────────
                  const _Label('Participants'),
                  const SizedBox(height: 8),
                  Container(
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: AppColors.border, width: 0.8),
                    ),
                    child: Column(
                      children: [
                        // Existing members
                        ..._existingMembers.asMap().entries.map((e) {
                          final i = e.key;
                          final m = e.value;
                          final isLastExisting =
                              i == _existingMembers.length - 1 &&
                                  _newMemberCtrls.isEmpty;
                          return Column(
                            children: [
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 14, vertical: 4),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: TextField(
                                        controller: m.ctrl,
                                        textInputAction: TextInputAction.next,
                                        style: const TextStyle(
                                            fontSize: 14,
                                            color: AppColors.textPrimary),
                                        decoration: InputDecoration(
                                          hintText: m.originalName,
                                          hintStyle: const TextStyle(
                                              color: AppColors.textHint,
                                              fontSize: 14),
                                          border: InputBorder.none,
                                          enabledBorder: InputBorder.none,
                                          focusedBorder: InputBorder.none,
                                          contentPadding:
                                              const EdgeInsets.symmetric(
                                                  vertical: 12),
                                        ),
                                      ),
                                    ),
                                    // Only allow removing if more than 1 active member
                                    if (_existingMembers.length +
                                            _newMemberCtrls.length >
                                        1)
                                      GestureDetector(
                                        onTap: () => _confirmRemoveExisting(m),
                                        child: const Padding(
                                          padding: EdgeInsets.all(6),
                                          child: Icon(
                                            Icons.remove_circle_outline_rounded,
                                            size: 18,
                                            color: Color(0xFFE57373),
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              if (!isLastExisting)
                                const Divider(
                                    height: 1,
                                    thickness: 0.8,
                                    indent: 14,
                                    endIndent: 14,
                                    color: AppColors.border),
                            ],
                          );
                        }),

                        // New members
                        ..._newMemberCtrls.asMap().entries.map((e) {
                          final i = e.key;
                          final ctrl = e.value;
                          final memberIndex = _existingMembers.length + i + 1;
                          return Column(
                            children: [
                              const Divider(
                                  height: 1,
                                  thickness: 0.8,
                                  indent: 14,
                                  endIndent: 14,
                                  color: AppColors.border),
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 14, vertical: 4),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: TextField(
                                        controller: ctrl,
                                        textInputAction: TextInputAction.next,
                                        style: const TextStyle(
                                            fontSize: 14,
                                            color: AppColors.textPrimary),
                                        decoration: InputDecoration(
                                          hintText: 'Person $memberIndex',
                                          hintStyle: const TextStyle(
                                              color: AppColors.textHint,
                                              fontSize: 14),
                                          border: InputBorder.none,
                                          enabledBorder: InputBorder.none,
                                          focusedBorder: InputBorder.none,
                                          contentPadding:
                                              const EdgeInsets.symmetric(
                                                  vertical: 12),
                                        ),
                                      ),
                                    ),
                                    GestureDetector(
                                      onTap: () => _removeNewMember(i),
                                      child: const Padding(
                                        padding: EdgeInsets.all(6),
                                        child: Icon(
                                          Icons.remove_circle_outline_rounded,
                                          size: 18,
                                          color: Color(0xFFE57373),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          );
                        }),

                        // Add button
                        const Divider(
                            height: 1,
                            thickness: 0.8,
                            indent: 14,
                            endIndent: 14,
                            color: AppColors.border),
                        Material(
                          color: Colors.transparent,
                          child: InkWell(
                            borderRadius: const BorderRadius.vertical(
                                bottom: Radius.circular(14)),
                            onTap: _addNewMember,
                            child: const Padding(
                              padding: EdgeInsets.symmetric(
                                  horizontal: 14, vertical: 14),
                              child: Row(
                                children: [
                                  Icon(Icons.add_rounded,
                                      size: 16, color: AppColors.primary),
                                  SizedBox(width: 6),
                                  Text('Add',
                                      style: TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w500,
                                        color: AppColors.primary,
                                      )),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 24),

                  // ── Error ──────────────────────────────────────────────
                  if (_errorMessage != null) ...[
                    _ErrorBanner(message: _errorMessage!),
                    const SizedBox(height: 16),
                  ],

                  // ── Save button ─────────────────────────────────────────
                  _PrimaryButton(
                    label: 'Save Changes',
                    loading: _saving,
                    onTap: _onSave,
                  ),

                  const SizedBox(height: 32),
                ],
              ),
            ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Data model
// ─────────────────────────────────────────────────────────────────────────────

class _MemberEntry {
  final String memberId;
  final TextEditingController ctrl;
  final String originalName;

  _MemberEntry({
    required this.memberId,
    required this.ctrl,
    required this.originalName,
  });
}

// ─────────────────────────────────────────────────────────────────────────────
// Remove confirmation sheet
// ─────────────────────────────────────────────────────────────────────────────

class _RemoveConfirmSheet extends StatelessWidget {
  final String memberName;
  final VoidCallback onConfirm;
  const _RemoveConfirmSheet(
      {required this.memberName, required this.onConfirm});

  @override
  Widget build(BuildContext context) {
    final safeBottom = MediaQuery.of(context).padding.bottom;
    return Container(
      margin: EdgeInsets.fromLTRB(12, 0, 12, 12 + safeBottom),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 14),
            decoration: BoxDecoration(
              color: const Color(0xFFDEDEDE),
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(20)),
            ),
            child: Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColors.background,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
            child: Column(
              children: [
                Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    color: AppColors.error.withValues(alpha: 0.10),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.person_remove_outlined,
                      color: AppColors.error, size: 24),
                ),
                const SizedBox(height: 14),
                Text(
                  'Remove $memberName?',
                  style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary),
                ),
                const SizedBox(height: 8),
                Text(
                  '$memberName will no longer be able to add or be assigned new expenses in this group.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                      fontSize: 13, color: AppColors.textSecondary),
                ),
                const SizedBox(height: 24),
                Row(
                  children: [
                    Expanded(
                      child: _OutlineBtn(
                        label: 'Cancel',
                        onTap: () => Navigator.pop(context),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _SolidBtn(
                        label: 'Remove',
                        color: AppColors.error,
                        onTap: onConfirm,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Shared form widgets
// ─────────────────────────────────────────────────────────────────────────────

class _CurrencyReadOnly extends StatelessWidget {
  final String value;
  const _CurrencyReadOnly({required this.value});

  @override
  Widget build(BuildContext context) {
    final label = _kCurrencies
        .firstWhere((c) => c.$2 == value, orElse: () => (value, value))
        .$1;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              '$label ($value)',
              style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                  color: AppColors.textSecondary),
            ),
          ),
          const Icon(Icons.lock_outline_rounded,
              size: 16, color: AppColors.textHint),
        ],
      ),
    );
  }
}

class _Label extends StatelessWidget {
  final String text;
  const _Label(this.text);

  @override
  Widget build(BuildContext context) {
    return Text(text,
        style: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: AppColors.textSecondary));
  }
}

class _PrimaryButton extends StatelessWidget {
  final String label;
  final bool loading;
  final VoidCallback onTap;
  const _PrimaryButton(
      {required this.label, required this.loading, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: loading ? null : onTap,
      child: Container(
        width: double.infinity,
        height: 52,
        decoration: BoxDecoration(
          color: AppColors.primary,
          borderRadius: BorderRadius.circular(12),
        ),
        alignment: Alignment.center,
        child: loading
            ? const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(
                    color: Colors.white, strokeWidth: 2))
            : Text(label,
                style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                    letterSpacing: 0.2)),
      ),
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  final String message;
  const _ErrorBanner({required this.message});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: AppColors.error.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.error.withValues(alpha: 0.25)),
      ),
      child: Row(
        children: [
          const Icon(Icons.info_outline_rounded,
              size: 16, color: AppColors.error),
          const SizedBox(width: 8),
          Expanded(
            child: Text(message,
                style: const TextStyle(
                    fontSize: 13,
                    color: AppColors.error,
                    fontWeight: FontWeight.w500)),
          ),
        ],
      ),
    );
  }
}

class _OutlineBtn extends StatelessWidget {
  final String label;
  final VoidCallback onTap;
  const _OutlineBtn({required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        height: 48,
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.border, width: 1),
        ),
        alignment: Alignment.center,
        child: Text(label,
            style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary)),
      ),
    );
  }
}

class _SolidBtn extends StatelessWidget {
  final String label;
  final Color color;
  final VoidCallback onTap;
  const _SolidBtn(
      {required this.label, required this.color, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        height: 48,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(12),
        ),
        alignment: Alignment.center,
        child: Text(label,
            style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: Colors.white)),
      ),
    );
  }
}
