import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/expense_utils.dart';
import '../../../core/widgets/confirm_delete_dialog.dart';
import '../controllers/group_controller.dart';

class EditGroupPage extends StatefulWidget {
  final String groupId;
  final String groupName;
  final String baseCurrency;

  /// Called after a successful save with the new group name, so the caller
  /// (GroupDetailPage's AppBar) can refresh its own display — it holds
  /// groupName as an immutable constructor parameter, so it has no other
  /// way to find out the name changed.
  final void Function(String newName) onSaved;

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
  final _titleCtrl = TextEditingController();
  String _selectedCurrency = 'MYR';

  // Existing members loaded from DB — kept separate so we can track renames
  List<_MemberEntry> _existingMembers = [];

  // member_ids removed from _existingMembers during this edit session but
  // not yet actually deleted — GroupController.removeMember is only called
  // for these in _onSave. If the user backs out without saving, this list
  // is simply discarded and nothing was ever removed.
  final List<String> _removedMemberIds = [];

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
    for (final m in _existingMembers) {
      m.ctrl.dispose();
    }
    for (final c in _newMemberCtrls) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _loadMembers() async {
    try {
      final rows =
          await GroupController.instance.getMembersByGroup(widget.groupId);

      // Pin the current user's own membership to the top of the list —
      // everyone else keeps whatever order getMembersByGroup returned them
      // in (alphabetical by display_name). Partitioning with .where()
      // preserves that relative order for both groups, unlike List.sort
      // (which isn't guaranteed stable), so this can't accidentally
      // reshuffle other members while pinning your own.
      final myId = _client.auth.currentUser?.id;
      final mine = rows.where((r) => r['user_id'] == myId);
      final others = rows.where((r) => r['user_id'] != myId);
      final ordered = [...mine, ...others];

      if (mounted) {
        setState(() {
          _existingMembers = ordered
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

  Future<void> _confirmRemoveExisting(_MemberEntry entry) async {
    final memberName = entry.ctrl.text.trim().isEmpty
        ? entry.originalName
        : entry.ctrl.text.trim();

    final confirmed = await ConfirmDeleteDialog.show(
      context,
      title: 'Remove $memberName?',
      message: '$memberName will no longer be able to add or be assigned new '
          'expenses in this group once you save.',
      confirmLabel: 'Remove',
    );

    if (confirmed) _removeExistingMember(entry);
  }

  /// Only stages the removal — takes the member out of the visible list and
  /// records its id so _onSave actually deletes it. Nothing is sent to
  /// GroupController/Supabase/SQLite here, so backing out of this page
  /// without tapping Save leaves every existing member untouched.
  void _removeExistingMember(_MemberEntry entry) {
    entry.ctrl.dispose();
    setState(() {
      _existingMembers.remove(entry);
      _removedMemberIds.add(entry.memberId);
    });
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
      // 1. Update group name — online-first; on failure the local row stays
      //    pending so GroupRepository's next push retries it.
      if (title != widget.groupName) {
        await GroupController.instance
            .updateGroupName(groupId: widget.groupId, groupName: title);
      }

      // 2. Remove members staged for deletion — deferred from tap-time (see
      //    _removeExistingMember) so this is the only place a removal
      //    actually reaches GroupController/Supabase/SQLite.
      for (final memberId in _removedMemberIds) {
        await GroupController.instance.removeMember(memberId);
      }

      // 3. Rename existing members whose display_name changed — same
      //    online-first-with-fallback pattern.
      for (final m in _existingMembers) {
        final newName = m.ctrl.text.trim();
        if (newName.isEmpty || newName == m.originalName) continue;
        await GroupController.instance
            .renameMember(memberId: m.memberId, displayName: newName);
      }

      // 4. Add new members — offline-first create: visible locally
      //    immediately (online or offline), then best-effort push.
      for (final ctrl in _newMemberCtrls) {
        final name = ctrl.text.trim();
        if (name.isEmpty) continue;
        await GroupController.instance
            .addMember(groupId: widget.groupId, displayName: name);
      }

      if (mounted) {
        Navigator.pop(context);
        widget.onSaved(title);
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
// Shared form widgets
// ─────────────────────────────────────────────────────────────────────────────

class _CurrencyReadOnly extends StatelessWidget {
  final String value;
  const _CurrencyReadOnly({required this.value});

  @override
  Widget build(BuildContext context) {
    final label = kGroupCurrencies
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
