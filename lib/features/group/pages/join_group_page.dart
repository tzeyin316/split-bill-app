import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:tutorial_coach_mark/tutorial_coach_mark.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/info_tooltip.dart';
import '../../onboarding/controllers/coach_mark_controller.dart';
import '../../onboarding/widgets/coach_mark_content.dart';
import '../controllers/group_controller.dart';

class JoinGroupPage extends StatefulWidget {
  const JoinGroupPage({super.key});

  @override
  State<JoinGroupPage> createState() => _JoinGroupPageState();
}

class _JoinGroupPageState extends State<JoinGroupPage> {
  final _codeCtrl = TextEditingController();

  bool _lookingUp = false;
  bool _joining = false;
  String? _errorMessage;

  // After a valid code lookup
  Map<String, dynamic>? _groupData;
  List<dynamic> _allMembers = [];
  List<dynamic> _unclaimedMembers = [];
  String? _selectedMemberId;

  // Coach mark target — see _maybeShowCoachMark().
  final _memberPickerKey = GlobalKey();

  @override
  void dispose() {
    _codeCtrl.dispose();
    super.dispose();
  }

  Future<void> _onLookup() async {
    FocusScope.of(context).unfocus();
    final code = _codeCtrl.text.trim();
    setState(() {
      _lookingUp = true;
      _errorMessage = null;
      _groupData = null;
      _unclaimedMembers = [];
      _selectedMemberId = null;
    });

    final result = await GroupController.instance.lookupGroupCode(code);

    if (!mounted) return;
    setState(() => _lookingUp = false);

    if (result.success) {
      final data = result.data as Map<String, dynamic>;
      setState(() {
        _groupData = data['group'] as Map<String, dynamic>;
        _allMembers = data['all_members'] as List<dynamic>;
        _unclaimedMembers = data['unclaimed_members'] as List<dynamic>;
      });
      if (_unclaimedMembers.isNotEmpty) _maybeShowCoachMark();
    } else {
      setState(() => _errorMessage = result.errorMessage);
    }
  }

  Future<void> _maybeShowCoachMark() async {
    final seen = await CoachMarkController.instance
        .hasSeen(CoachMarkController.joinGroup);
    if (seen || !mounted) return;

    // The member-picker list only exists in the tree once a lookup has
    // succeeded, so this can only run from here (not initState).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      TutorialCoachMark(
        targets: [
          TargetFocus(
            identify: 'member_picker',
            keyTarget: _memberPickerKey,
            shape: ShapeLightFocus.RRect,
            radius: 14,
            contents: [
              TargetContent(
                align: ContentAlign.top,
                child: const CoachMarkContent(
                  title: 'Claim your name',
                  description:
                      'This list only shows names not yet claimed by anyone '
                      'else. Pick the one the group creator added for you.',
                ),
              ),
            ],
          ),
        ],
        colorShadow: Colors.black,
        opacityShadow: 0.8,
        onFinish: () => CoachMarkController.instance
            .markSeen(CoachMarkController.joinGroup),
        onSkip: () {
          CoachMarkController.instance.markSeen(CoachMarkController.joinGroup);
          return true;
        },
      ).show(context: context);
    });
  }

  Future<void> _onJoin() async {
    if (_selectedMemberId == null) {
      setState(
          () => _errorMessage = 'Please select who you are in this group.');
      return;
    }

    final userId = Supabase.instance.client.auth.currentUser?.id ?? '';
    // _joining stays true for the entire operation: Supabase write +
    // full group pull. The loading overlay covers the screen until done.
    setState(() {
      _joining = true;
      _errorMessage = null;
    });

    final result = await GroupController.instance.claimMemberSlot(
      groupId: _groupData!['group_id'] as String,
      memberId: _selectedMemberId!,
      userId: userId,
      groupData: _groupData!,
      allMembers: _allMembers,
    );

    if (!mounted) return;
    setState(() => _joining = false);

    if (result.success) {
      Navigator.pop(context);
    } else {
      setState(() => _errorMessage = result.errorMessage);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Scaffold(
          backgroundColor: AppColors.background,
          appBar: AppBar(
            backgroundColor: AppColors.surface,
            elevation: 0,
            surfaceTintColor: Colors.transparent,
            leading: IconButton(
              icon: const Icon(Icons.arrow_back_rounded,
                  color: AppColors.textPrimary),
              onPressed: _joining ? null : () => Navigator.pop(context),
            ),
            title: const Text('Join Group',
                style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textPrimary)),
          ),
          body: _buildBody(),
        ),

        // Full-screen loading overlay shown during the Supabase write +
        // group data pull. Blocks interaction so the user can't navigate
        // away mid-pull.
        if (_joining)
          Container(
            color: Colors.black.withValues(alpha: 0.45),
            child: Center(
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const CircularProgressIndicator(
                        color: AppColors.primary, strokeWidth: 2.5),
                    const SizedBox(height: 16),
                    const Text(
                      'Joining group…',
                      style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textPrimary),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Fetching group data, please wait.',
                      style: TextStyle(
                          fontSize: 12, color: AppColors.textSecondary),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildBody() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 12),

          // ── Code input ───────────────────────────────────────────────
          Row(
            children: [
              const Text(
                'Please insert the group code',
                style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    color: AppColors.textSecondary),
              ),
              const SizedBox(width: 6),
              const InfoTooltip(
                message:
                    'Looking up a group code requires an internet connection.',
              ),
            ],
          ),
          const SizedBox(height: 14),

          TextField(
            controller: _codeCtrl,
            keyboardType: TextInputType.number,
            textAlign: TextAlign.center,
            maxLength: 6,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            style: const TextStyle(
              fontSize: 28,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary,
              letterSpacing: 8,
            ),
            decoration: InputDecoration(
              counterText: '',
              hintText: '000000',
              hintStyle: const TextStyle(
                fontSize: 28,
                fontWeight: FontWeight.w300,
                color: AppColors.textHint,
                letterSpacing: 8,
              ),
              filled: true,
              fillColor: AppColors.surface,
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
              border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: AppColors.border)),
              enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: AppColors.border)),
              focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide:
                      const BorderSide(color: AppColors.charcoal, width: 1.5)),
            ),
            onChanged: (_) {
              // Reset lookup result when code changes
              if (_groupData != null) {
                setState(() {
                  _groupData = null;
                  _unclaimedMembers = [];
                  _selectedMemberId = null;
                  _errorMessage = null;
                });
              }
            },
          ),

          const SizedBox(height: 20),

          // ── Error ────────────────────────────────────────────────────
          if (_errorMessage != null) ...[
            _ErrorBanner(message: _errorMessage!),
            const SizedBox(height: 16),
          ],

          // ── Lookup result ────────────────────────────────────────────
          if (_groupData != null) ...[
            // Group found banner
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: AppColors.success.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(10),
                border:
                    Border.all(color: AppColors.success.withValues(alpha: 0.3)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.check_circle_outline_rounded,
                      size: 16, color: AppColors.success),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Group found: ${_groupData!['group_name']}',
                      style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: AppColors.success),
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 24),

            // Member picker
            Column(
              key: _memberPickerKey,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Join as who?',
                  style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary),
                ),
                const SizedBox(height: 4),
                const Text(
                  'Select your name from the list below.',
                  style:
                      TextStyle(fontSize: 12, color: AppColors.textSecondary),
                ),
                const SizedBox(height: 12),
                if (_unclaimedMembers.isEmpty)
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: const Text(
                      'All member slots in this group have been claimed.',
                      style: TextStyle(
                          fontSize: 13, color: AppColors.textSecondary),
                    ),
                  )
                else
                  Container(
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: AppColors.border, width: 0.8),
                    ),
                    child: Column(
                      children: List.generate(_unclaimedMembers.length, (i) {
                        final m = _unclaimedMembers[i];
                        final mId = m['member_id'] as String;
                        final name = m['display_name'] as String? ?? 'Member';
                        final selected = mId == _selectedMemberId;

                        return Column(
                          children: [
                            Material(
                              color: Colors.transparent,
                              child: InkWell(
                                borderRadius: BorderRadius.only(
                                  topLeft: Radius.circular(i == 0 ? 14 : 0),
                                  topRight: Radius.circular(i == 0 ? 14 : 0),
                                  bottomLeft: Radius.circular(
                                      i == _unclaimedMembers.length - 1
                                          ? 14
                                          : 0),
                                  bottomRight: Radius.circular(
                                      i == _unclaimedMembers.length - 1
                                          ? 14
                                          : 0),
                                ),
                                onTap: () =>
                                    setState(() => _selectedMemberId = mId),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 16, vertical: 14),
                                  child: Row(
                                    children: [
                                      // Avatar
                                      Container(
                                        width: 34,
                                        height: 34,
                                        decoration: BoxDecoration(
                                          color: selected
                                              ? AppColors.primary
                                                  .withValues(alpha: 0.15)
                                              : AppColors.surfaceVariant,
                                          shape: BoxShape.circle,
                                        ),
                                        child: Center(
                                          child: Text(
                                            name.isNotEmpty
                                                ? name[0].toUpperCase()
                                                : '?',
                                            style: TextStyle(
                                              fontSize: 14,
                                              fontWeight: FontWeight.w600,
                                              color: selected
                                                  ? AppColors.primary
                                                  : AppColors.textSecondary,
                                            ),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Text(name,
                                            style: TextStyle(
                                              fontSize: 14,
                                              fontWeight: selected
                                                  ? FontWeight.w600
                                                  : FontWeight.w400,
                                              color: AppColors.textPrimary,
                                            )),
                                      ),
                                      if (selected)
                                        const Icon(Icons.check_circle_rounded,
                                            color: AppColors.primary, size: 18),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            if (i < _unclaimedMembers.length - 1)
                              const Divider(
                                  height: 1,
                                  thickness: 0.8,
                                  indent: 16,
                                  endIndent: 16,
                                  color: AppColors.border),
                          ],
                        );
                      }),
                    ),
                  ),
              ],
            ),

            const SizedBox(height: 24),

            if (_unclaimedMembers.isNotEmpty)
              _PrimaryButton(
                label: 'Join Group',
                loading: _joining,
                onTap: _onJoin,
              ),
          ] else ...[
            // Lookup button (shown before a valid group is found)
            _PrimaryButton(
              label: _lookingUp ? '' : 'Find Group',
              loading: _lookingUp,
              onTap: _onLookup,
            ),
          ],

          const SizedBox(height: 32),
        ],
      ),
    );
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
