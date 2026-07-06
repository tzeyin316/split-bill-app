import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:tutorial_coach_mark/tutorial_coach_mark.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/expense_utils.dart';
import '../../../core/widgets/info_tooltip.dart';
import '../../onboarding/controllers/coach_mark_controller.dart';
import '../../onboarding/widgets/coach_mark_content.dart';
import '../../profile/controllers/profile_controller.dart';
import '../controllers/group_controller.dart';

class CreateGroupPage extends StatefulWidget {
  final bool showTutorial;
  const CreateGroupPage({super.key, this.showTutorial = false});

  @override
  State<CreateGroupPage> createState() => _CreateGroupPageState();
}

class _CreateGroupPageState extends State<CreateGroupPage> {
  final _titleCtrl = TextEditingController();
  String _selectedCurrency = 'MYR';

  final List<TextEditingController> _memberCtrls = [];

  bool _loading = false;
  String? _errorMessage;

  // Coach mark targets — see _maybeShowCoachMark().
  final _titleKey = GlobalKey();
  final _currencyKey = GlobalKey();
  final _participantsKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    _setupInitialCurrentUser();
  }

  Future<void> _setupInitialCurrentUser() async {
    final userId = Supabase.instance.client.auth.currentUser?.id ?? '';
    String initialName = 'Me';

    if (userId.isNotEmpty) {
      // Local-first, same as everywhere else in the app — no manual remote
      // fallback here; if the profile hasn't synced locally yet, this just
      // falls back to 'Me' below, and SyncService's background pull fills
      // it in for next time.
      await ProfileController.instance.loadProfile();
      final username = ProfileController.instance.username.value;
      if (username != null && username.isNotEmpty) {
        initialName = username;
      }
    }

    if (mounted) {
      setState(() {
        _memberCtrls.add(TextEditingController(text: initialName));
      });
      _maybeShowCoachMark();
    }
  }

  Future<void> _maybeShowCoachMark() async {
    if (!mounted) return;
    // Arriving from the group-list guided tour always shows this tutorial,
    // regardless of whether it's been seen before — keeps the connected
    // tour feeling continuous even on a repeat visitor.
    if (widget.showTutorial) {
      _showCoachMarkTutorial();
      return;
    }
    final seen = await CoachMarkController.instance
        .hasSeen(CoachMarkController.createGroup);
    if (seen || !mounted) return;
    _showCoachMarkTutorial();
  }

  void _showCoachMarkTutorial() {
    // Wait for the frame after setState so the GlobalKeys below are
    // actually attached to laid-out widgets before TutorialCoachMark
    // tries to measure them.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      TutorialCoachMark(
        targets: [
          TargetFocus(
            identify: 'title',
            keyTarget: _titleKey,
            shape: ShapeLightFocus.RRect,
            radius: 10,
            contents: [
              TargetContent(
                align: ContentAlign.bottom,
                child: const CoachMarkContent(
                  step: 1,
                  totalSteps: 3,
                  title: 'Name your group',
                  description:
                      'Give the group a short, recognizable title — like a '
                      'trip name or household name.',
                ),
              ),
            ],
          ),
          TargetFocus(
            identify: 'currency',
            keyTarget: _currencyKey,
            shape: ShapeLightFocus.RRect,
            radius: 10,
            contents: [
              TargetContent(
                align: ContentAlign.bottom,
                child: const CoachMarkContent(
                  step: 2,
                  totalSteps: 3,
                  title: 'Base currency',
                  description:
                      'Pick the currency this group tracks expenses in. '
                      'Anything paid in another currency gets converted to '
                      'this one for splitting and reports.',
                ),
              ),
            ],
          ),
          TargetFocus(
            identify: 'participants',
            keyTarget: _participantsKey,
            shape: ShapeLightFocus.RRect,
            radius: 14,
            contents: [
              TargetContent(
                align: ContentAlign.top,
                child: const CoachMarkContent(
                  step: 3,
                  totalSteps: 3,
                  title: 'Add everyone in the group',
                  description:
                      'The first field is already filled in with your own '
                      'name. Tap "+ Add" below it to add each other '
                      'person — even if they haven\'t signed up yet, they '
                      'can claim their name later using the group code.',
                ),
              ),
            ],
          ),
        ],
        colorShadow: Colors.black,
        opacityShadow: 0.8,
        onFinish: () => CoachMarkController.instance
            .markSeen(CoachMarkController.createGroup),
        onSkip: () {
          CoachMarkController.instance
              .markSeen(CoachMarkController.createGroup);
          return true;
        },
      ).show(context: context);
    });
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    for (final c in _memberCtrls) c.dispose();
    super.dispose();
  }

  void _addMember() {
    setState(() => _memberCtrls.add(TextEditingController()));
  }

  void _removeMember(int i) {
    if (_memberCtrls.length <= 1) return;
    setState(() {
      _memberCtrls[i].dispose();
      _memberCtrls.removeAt(i);
    });
  }

  Future<void> _onCreate() async {
    final title = _titleCtrl.text.trim();
    if (title.isEmpty) {
      setState(() => _errorMessage = 'Please enter a group title.');
      return;
    }

    final names = _memberCtrls
        .map((c) => c.text.trim())
        .where((n) => n.isNotEmpty)
        .toList();

    if (names.isEmpty) {
      setState(() => _errorMessage = 'Add at least one participant.');
      return;
    }

    final userId = Supabase.instance.client.auth.currentUser?.id ?? '';
    setState(() {
      _loading = true;
      _errorMessage = null;
    });

    final result = await GroupController.instance.createGroup(
      groupName: title,
      baseCurrency: _selectedCurrency,
      memberNames: names,
      createdByUserId: userId,
    );

    if (!mounted) return;
    setState(() => _loading = false);

    if (result.success) {
      Navigator.pop(context);
    } else {
      setState(() => _errorMessage = result.errorMessage);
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
        title: const Text('New Group',
            style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary)),
      ),
      body: _memberCtrls.isEmpty
          ? const Center(
              child: CircularProgressIndicator(
                  color: AppColors.primary, strokeWidth: 2))
          : SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // ── Title ────────────────────────────────────────────────────
                  const _Label('Title'),
                  const SizedBox(height: 8),
                  Container(
                    key: _titleKey,
                    child: TextField(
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
                  ),

                  const SizedBox(height: 24),

                  // ── Currency ─────────────────────────────────────────────────
                  Row(
                    children: [
                      const _Label('Currency'),
                      const SizedBox(width: 6),
                      const InfoTooltip(
                        message:
                            'Expenses paid in other currencies are converted '
                            'to this one for splitting and reports.',
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Container(
                    key: _currencyKey,
                    child: _CurrencyDropdown(
                      value: _selectedCurrency,
                      onChanged: (v) => setState(() => _selectedCurrency = v!),
                    ),
                  ),

                  const SizedBox(height: 24),

                  // ── Participants ─────────────────────────────────────────────
                  const _Label('Participants'),
                  const SizedBox(height: 8),
                  Container(
                    key: _participantsKey,
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: AppColors.border, width: 0.8),
                    ),
                    child: Column(
                      children: [
                        ...List.generate(_memberCtrls.length, (i) {
                          return Column(
                            children: [
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 14, vertical: 4),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: TextField(
                                        controller: _memberCtrls[i],
                                        textInputAction: TextInputAction.next,
                                        style: const TextStyle(
                                            fontSize: 14,
                                            color: AppColors.textPrimary),
                                        decoration: InputDecoration(
                                          hintText: i == 0
                                              ? 'Your Name'
                                              : 'Person ${i + 1}',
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
                                    if (i > 0)
                                      GestureDetector(
                                        onTap: () => _removeMember(i),
                                        child: const Padding(
                                          padding: EdgeInsets.all(6),
                                          child: Icon(
                                              Icons
                                                  .remove_circle_outline_rounded,
                                              size: 18,
                                              color: Color(0xFFE57373)),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              if (i < _memberCtrls.length - 1)
                                const Divider(
                                    height: 1,
                                    thickness: 0.8,
                                    indent: 14,
                                    endIndent: 14,
                                    color: AppColors.border),
                            ],
                          );
                        }),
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
                            onTap: _addMember,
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

                  // ── Error ─────────────────────────────────────────────────────
                  if (_errorMessage != null) ...[
                    _ErrorBanner(message: _errorMessage!),
                    const SizedBox(height: 16),
                  ],

                  // ── Create Button ─────────────────────────────────────────────
                  _PrimaryButton(
                    label: 'Create New Group',
                    loading: _loading,
                    onTap: _onCreate,
                  ),

                  const SizedBox(height: 32),
                ],
              ),
            ),
    );
  }
}

class _CurrencyDropdown extends StatelessWidget {
  final String value;
  final ValueChanged<String?> onChanged;
  const _CurrencyDropdown({required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.border),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: value,
          isExpanded: true,
          icon: const Icon(Icons.keyboard_arrow_down_rounded,
              color: AppColors.textSecondary, size: 20),
          style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w500,
              color: AppColors.textPrimary),
          dropdownColor: AppColors.surface,
          items: kGroupCurrencies.map((c) {
            return DropdownMenuItem<String>(
              value: c.$2,
              child: Text('${c.$1} (${c.$2})'),
            );
          }).toList(),
          onChanged: onChanged,
        ),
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
