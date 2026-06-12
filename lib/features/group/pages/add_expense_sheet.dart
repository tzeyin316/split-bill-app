import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../../../core/theme/app_theme.dart';

// ── Constants ──────────────────────────────────────────────────────────────────

const _kCategories = [
  'Food & Beverages',
  'Transport & Petrol',
  'Shopping',
  'Entertainment',
  'Groceries',
  'Utilities',
  'Medical & Health',
  'Travel',
  'Others',
];

const _kSplitMethods = ['equal', 'amount', 'item'];
const _kSplitMethodLabels = ['Equally', 'By Amount', 'By Item'];

const _kIncomeTaxCategories = <String>[
  'Medical (Self/Spouse/Child)',
  'Education Fees (Self)',
  'Lifestyle (Books/Sports/Internet)',
  'Child Care',
  'Breastfeeding Equipment',
  'Disabled Equipment',
  'EV Charging Facility',
  'Others',
];

const _kCurrencies = [
  'MYR',
  'USD',
  'EUR',
  'GBP',
  'SGD',
  'CHF',
  'CAD',
  'AUD',
  'BND',
  'CNY',
  'JPY',
  'KRW',
  'THB',
  'IDR',
  'VND',
  'HKD',
  'TWD',
  'INR',
  'PHP',
  'PKR',
  'SAR',
  'NPR',
  'AED',
  'MMK',
  'KHR',
  'EGP',
  'NZD',
  'SDR',
];

const _kMonths = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

// ── Data Models ────────────────────────────────────────────────────────────────

class _ItemRow {
  final String id;
  final TextEditingController nameCtrl;
  final TextEditingController qtyCtrl;
  final TextEditingController priceCtrl;
  String? nameError;
  String? qtyError;
  String? priceError;

  _ItemRow({required this.id})
      : nameCtrl = TextEditingController(),
        qtyCtrl = TextEditingController(text: ''), // Keep empty by default
        priceCtrl = TextEditingController(text: ''); // Keep empty by default

  double get subtotal {
    final q = double.tryParse(qtyCtrl.text) ?? 0;
    final p = double.tryParse(priceCtrl.text) ?? 0;
    return q * p;
  }

  void dispose() {
    nameCtrl.dispose();
    qtyCtrl.dispose();
    priceCtrl.dispose();
  }
}

class _TaxRow {
  final String id;
  final TextEditingController nameCtrl;
  final TextEditingController rateCtrl;

  _TaxRow({required this.id})
      : nameCtrl = TextEditingController(),
        rateCtrl = TextEditingController(text: ''); // Keep empty by default

  void dispose() {
    nameCtrl.dispose();
    rateCtrl.dispose();
  }
}

class _SplitMember {
  final String memberId;
  final String displayName;
  bool included;
  final TextEditingController amountCtrl;

  // Dynamic Item Breakdown Assignment: Map<ItemId, AssignedQuantity>
  Map<String, TextEditingController> itemAssignments = {};

  _SplitMember({
    required this.memberId,
    required this.displayName,
    this.included = true,
  }) : amountCtrl = TextEditingController(text: ''); // Keep empty by default

  void dispose() {
    amountCtrl.dispose();
    for (var ctrl in itemAssignments.values) {
      ctrl.dispose();
    }
  }
}

// ── Main Widget ────────────────────────────────────────────────────────────────

class AddExpenseSheet extends StatefulWidget {
  final String groupId;
  final String baseCurrency;
  final String entryType; // 'manual' | 'upload' | 'camera'
  final VoidCallback onSaved;

  const AddExpenseSheet({
    super.key,
    required this.groupId,
    required this.baseCurrency,
    required this.entryType,
    required this.onSaved,
  });

  @override
  State<AddExpenseSheet> createState() => _AddExpenseSheetState();
}

class _AddExpenseSheetState extends State<AddExpenseSheet> {
  final _client = Supabase.instance.client;
  static const _uuid = Uuid();

  // ── Wizard Step ────────────────────────────────────────────────────────────
  int _step = 0;
  late final PageController _pageCtrl;

  // ── Step 1 Validation Triggers ─────────────────────────────────────────────
  String? _descError;
  String? _totalAmountError;
  bool _attemptedStep1 = false;

  // ── Step 2 Validation Triggers ─────────────────────────────────────────────
  bool _attemptedStep2 = false;
  String? _paidByError;
  Map<String, String> _itemSumErrors = {}; // ItemId -> Error Message

  // ── Step 1 State Fields ────────────────────────────────────────────────────
  final _descCtrl = TextEditingController();
  DateTime _date = DateTime.now();
  String _category = 'Food & Beverages';
  String _currency = 'MYR';
  final _exchangeRateCtrl = TextEditingController(text: '1.00');

  bool _useTotal = false;
  final _totalAmountCtrl =
      TextEditingController(text: ''); // Keep empty by default

  final List<_ItemRow> _items = [];
  final List<_TaxRow> _taxes = [];

  final _discountCtrl =
      TextEditingController(text: ''); // Keep empty by default
  final _roundingCtrl =
      TextEditingController(text: ''); // Keep empty by default

  // ── Step 2 State Fields ────────────────────────────────────────────────────
  List<Map<String, dynamic>> _members = [];
  bool _loadingMembers = true;
  String? _paidByMemberId;
  String _splitMethod = 'equal';
  List<_SplitMember> _splits = [];

  // ── Step 3 State Fields ────────────────────────────────────────────────────
  String? _incomeTaxCategory;
  String? _incomeTaxMemberId;
  File? _receiptFile;
  String? _receiptLocalPath;

  // ── Misc ───────────────────────────────────────────────────────────────────
  bool _saving = false;
  String? _generalError;

  // ── Derived Parameters ─────────────────────────────────────────────────────

  double get _itemsSubtotal {
    if (_useTotal) return double.tryParse(_totalAmountCtrl.text) ?? 0;
    return _items.fold(0.0, (sum, r) => sum + r.subtotal);
  }

  double get _taxesTotal {
    final base = _itemsSubtotal;
    return _taxes.fold(0.0, (sum, t) {
      final rate = double.tryParse(t.rateCtrl.text) ?? 0;
      return sum + base * rate / 100;
    });
  }

  double get _discount => double.tryParse(_discountCtrl.text) ?? 0;
  double get _rounding => double.tryParse(_roundingCtrl.text) ?? 0;
  double get _grandTotal =>
      _itemsSubtotal + _taxesTotal - _discount + _rounding;

  bool get _isSameCurrency => _currency == widget.baseCurrency;

  @override
  void initState() {
    super.initState();
    _pageCtrl = PageController();
    _currency = widget.baseCurrency;
    _addItem();
    _loadMembers();
  }

  @override
  void dispose() {
    _pageCtrl.dispose();
    _descCtrl.dispose();
    _totalAmountCtrl.dispose();
    _exchangeRateCtrl.dispose();
    _discountCtrl.dispose();
    _roundingCtrl.dispose();
    for (final r in _items) r.dispose();
    for (final t in _taxes) t.dispose();
    for (final s in _splits) s.dispose();
    super.dispose();
  }

  // ── Member Initialization ──────────────────────────────────────────────────

  Future<void> _loadMembers() async {
    try {
      final rows = await _client
          .from('member')
          .select('member_id, display_name, user_id')
          .eq('group_id', widget.groupId)
          .eq('status', 'active');
      final list = List<Map<String, dynamic>>.from(rows as List);
      final myId = _client.auth.currentUser?.id;
      String? myMemberId;
      for (final m in list) {
        if ((m['user_id'] as String?) == myId) {
          myMemberId = m['member_id'] as String;
        }
      }
      final splits = list
          .map((m) => _SplitMember(
                memberId: m['member_id'] as String,
                displayName: m['display_name'] as String? ?? 'Unknown',
              ))
          .toList();
      if (mounted) {
        setState(() {
          _members = list;
          _paidByMemberId = myMemberId ??
              (list.isNotEmpty ? list[0]['member_id'] as String : null);
          _incomeTaxMemberId = _paidByMemberId;
          _splits = splits;
          _loadingMembers = false;
        });
        _syncItemControllers();
        _recalcSplits();
      }
    } catch (_) {
      if (mounted) setState(() => _loadingMembers = false);
    }
  }

  void _syncItemControllers() {
    for (final s in _splits) {
      for (final item in _items) {
        if (!s.itemAssignments.containsKey(item.id)) {
          s.itemAssignments[item.id] =
              TextEditingController(text: ''); // Keep empty by default
        }
      }
    }
  }

  // ── Item Row Helpers ───────────────────────────────────────────────────────

  void _addItem() {
    setState(() {
      _items.add(_ItemRow(id: _uuid.v4()));
      _syncItemControllers();
    });
  }

  void _removeItem(int i) {
    final id = _items[i].id;
    _items[i].dispose();
    setState(() {
      _items.removeAt(i);
      for (final s in _splits) {
        s.itemAssignments.remove(id);
      }
    });
  }

  void _addTax() => setState(() => _taxes.add(_TaxRow(id: _uuid.v4())));

  void _removeTax(int i) {
    _taxes[i].dispose();
    setState(() => _taxes.removeAt(i));
  }

  // ── Split Calculation Logic ────────────────────────────────────────────────

  void _recalcSplits() {
    if (_splitMethod == 'equal') {
      final included = _splits.where((s) => s.included).toList();
      if (included.isEmpty) return;
      final perHead = _grandTotal / included.length;
      for (final s in _splits) {
        s.amountCtrl.text = s.included ? perHead.toStringAsFixed(2) : '';
      }
    } else if (_splitMethod == 'item' && !_useTotal) {
      // Pro-rata computation of overall dynamic itemized pricing weight sums
      double calculatedSubtotalSum = 0;
      Map<String, double> memberItemSubtotals = {};

      for (final s in _splits) {
        memberItemSubtotals[s.memberId] = 0.0;
      }

      for (final item in _items) {
        final itemPrice = double.tryParse(item.priceCtrl.text) ?? 0.0;
        for (final s in _splits) {
          final assignedQty =
              double.tryParse(s.itemAssignments[item.id]?.text ?? '') ?? 0.0;
          final itemAllocatedCost = assignedQty * itemPrice;
          memberItemSubtotals[s.memberId] =
              (memberItemSubtotals[s.memberId] ?? 0.0) + itemAllocatedCost;
          calculatedSubtotalSum += itemAllocatedCost;
        }
      }

      // Pro-rate dynamic taxes, discounts, and rounding across allocations safely
      for (final s in _splits) {
        if (calculatedSubtotalSum > 0) {
          final structuralRatio =
              memberItemSubtotals[s.memberId]! / calculatedSubtotalSum;
          final memberFinalShare = structuralRatio * _grandTotal;
          s.amountCtrl.text = memberFinalShare.toStringAsFixed(2);
        } else {
          s.amountCtrl.text = '';
        }
      }
    }
    if (mounted) setState(() {});
  }

  // ── Navigation Control ─────────────────────────────────────────────────────

  void _goNext() {
    if (_step == 0) {
      setState(() => _attemptedStep1 = true);
      if (!_validateStep1()) return;
    }
    if (_step == 1) {
      setState(() => _attemptedStep2 = true);
      if (!_validateStep2()) return;
    }
    if (_step < 2) {
      setState(() {
        _step++;
        _generalError = null;
      });
      _pageCtrl.animateToPage(_step,
          duration: const Duration(milliseconds: 320), curve: Curves.easeInOut);
      if (_step == 1) _recalcSplits();
    } else {
      _submit();
    }
  }

  void _goBack() {
    if (_step > 0) {
      setState(() {
        _step--;
        _generalError = null;
      });
      _pageCtrl.animateToPage(_step,
          duration: const Duration(milliseconds: 320), curve: Curves.easeInOut);
    }
  }

  // ── Field Validations ──────────────────────────────────────────────────────

  bool _validateStep1() {
    bool valid = true;

    if (_descCtrl.text.trim().isEmpty) {
      _descError = 'Description is required';
      valid = false;
    } else {
      _descError = null;
    }

    if (_useTotal) {
      final totalVal = double.tryParse(_totalAmountCtrl.text) ?? 0;
      if (_totalAmountCtrl.text.trim().isEmpty || totalVal <= 0) {
        _totalAmountError = 'Enter a valid total amount';
        valid = false;
      } else {
        _totalAmountError = null;
      }
    } else {
      _totalAmountError = null;
      for (final item in _items) {
        if (item.nameCtrl.text.trim().isEmpty) {
          item.nameError = 'Name required';
          valid = false;
        } else {
          item.nameError = null;
        }

        final qtyVal = double.tryParse(item.qtyCtrl.text) ?? 0;
        if (item.qtyCtrl.text.trim().isEmpty || qtyVal <= 0) {
          item.qtyError = 'Quantity required';
          valid = false;
        } else {
          item.qtyError = null;
        }

        final priceVal = double.tryParse(item.priceCtrl.text) ?? 0;
        if (item.priceCtrl.text.trim().isEmpty || priceVal <= 0) {
          item.priceError = 'Invalid price';
          valid = false;
        } else {
          item.priceError = null;
        }
      }
    }
    setState(() {});
    return valid;
  }

  bool _validateStep2() {
    bool valid = true;
    _itemSumErrors.clear();

    if (_paidByMemberId == null) {
      _paidByError = 'Please specify who paid';
      valid = false;
    } else {
      _paidByError = null;
    }

    if (_splitMethod == 'amount') {
      double totalAssigned = 0;
      for (final s in _splits) {
        if (s.included) {
          totalAssigned += double.tryParse(s.amountCtrl.text) ?? 0;
        }
      }
      if ((totalAssigned - _grandTotal).abs() > 0.02) {
        _generalError =
            'Assigned sum (${totalAssigned.toStringAsFixed(2)}) mismatch from grand total (${_grandTotal.toStringAsFixed(2)})';
        valid = false;
      }
    }

    if (_splitMethod == 'item' && !_useTotal) {
      for (final item in _items) {
        final targetQty = double.tryParse(item.qtyCtrl.text) ?? 0.0;
        double inputQtySum = 0.0;
        for (final s in _splits) {
          inputQtySum +=
              double.tryParse(s.itemAssignments[item.id]?.text ?? '') ?? 0.0;
        }
        if ((inputQtySum - targetQty).abs() > 0.001) {
          _itemSumErrors[item.id] =
              'Sum ($inputQtySum) must match target ($targetQty)';
          valid = false;
        }
      }
    }

    setState(() {});
    return valid;
  }

  // ── Database Submission ────────────────────────────────────────────────────

  Future<void> _submit() async {
    setState(() {
      _saving = true;
      _generalError = null;
    });
    try {
      final expenseId = _uuid.v4();
      final exchangeRate = _isSameCurrency
          ? 1.0
          : (double.tryParse(_exchangeRateCtrl.text) ?? 1.0);
      final convertedAmount =
          !_isSameCurrency ? _grandTotal * exchangeRate : null;

      String? incomeTaxUserId;
      if (_incomeTaxMemberId != null) {
        final m = _members.firstWhere(
          (m) => m['member_id'] == _incomeTaxMemberId,
          orElse: () => {},
        );
        incomeTaxUserId = m['user_id'] as String?;
      }

      await _client.from('expense').insert({
        'expense_id': expenseId,
        'group_id': widget.groupId,
        'date': _date.toUtc().toIso8601String(),
        if (_descCtrl.text.trim().isNotEmpty)
          'description': _descCtrl.text.trim(),
        'category': _category,
        'total_amount': _grandTotal,
        'currency': _currency,
        if (convertedAmount != null) 'converted_amount': convertedAmount,
        'split_method': _splitMethod,
        'paid_by': _paidByMemberId,
        if (_incomeTaxCategory != null)
          'income_tax_category': _incomeTaxCategory,
        if (incomeTaxUserId != null) 'income_tax_user_id': incomeTaxUserId,
      });

      if (!_useTotal) {
        for (final item in _items) {
          await _client.from('item').insert({
            'item_id': item.id,
            'expense_id': expenseId,
            'item_name': item.nameCtrl.text.trim(),
            'quantity': double.tryParse(item.qtyCtrl.text) ?? 0.0,
            'unit_price': double.tryParse(item.priceCtrl.text) ?? 0.0,
          });
        }
      }

      for (final tax in _taxes) {
        final rate = double.tryParse(tax.rateCtrl.text) ?? 0.0;
        await _client.from('tax').insert({
          'tax_id': _uuid.v4(),
          'expense_id': expenseId,
          'tax_name': tax.nameCtrl.text.trim(),
          'tax_rate': rate,
          'tax_amount': _itemsSubtotal * rate / 100,
        });
      }

      for (final split in _splits) {
        if (_splitMethod == 'equal' || _splitMethod == 'amount') {
          if (split.included) {
            await _client.from('split').insert({
              'split_id': _uuid.v4(),
              'expense_id': expenseId,
              'debtor_id': split.memberId,
              'creditor_id': _paidByMemberId,
              'amount_owed': double.tryParse(split.amountCtrl.text) ?? 0.0,
            });
          }
        } else if (_splitMethod == 'item' && !_useTotal) {
          final dynamicShareAmount =
              double.tryParse(split.amountCtrl.text) ?? 0.0;
          if (dynamicShareAmount > 0) {
            await _client.from('split').insert({
              'split_id': _uuid.v4(),
              'expense_id': expenseId,
              'debtor_id': split.memberId,
              'creditor_id': _paidByMemberId,
              'amount_owed': dynamicShareAmount,
            });
          }
        }
      }

      if (_receiptLocalPath != null) {
        await _client.from('receipt').insert({
          'receipt_id': _uuid.v4(),
          'expense_id': expenseId,
          'local_path': _receiptLocalPath,
          'online_path': null,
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
          _generalError = 'Could not save expense record. Please try again.';
        });
      }
    }
  }

  // ── Selection Handlers ─────────────────────────────────────────────────────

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

  Future<void> _pickReceipt() async {
    final picker = ImagePicker();
    final file = await picker.pickImage(
      source: widget.entryType == 'camera'
          ? ImageSource.camera
          : ImageSource.gallery,
      imageQuality: 85,
    );
    if (file != null && mounted) {
      setState(() {
        _receiptFile = File(file.path);
        _receiptLocalPath = file.path;
      });
    }
  }

  Future<void> _viewReceipt() async {
    if (_receiptFile == null) return;
    await showDialog(
      context: context,
      builder: (_) => Dialog(
        backgroundColor: Colors.black,
        insetPadding: const EdgeInsets.all(16),
        child: Stack(
          children: [
            InteractiveViewer(
              child: Image.file(_receiptFile!, fit: BoxFit.contain),
            ),
            Positioned(
              top: 8,
              right: 8,
              child: GestureDetector(
                onTap: () => Navigator.pop(context),
                child: Container(
                  width: 32,
                  height: 32,
                  decoration: const BoxDecoration(
                      color: Colors.black54, shape: BoxShape.circle),
                  child: const Icon(Icons.close_rounded,
                      color: Colors.white, size: 18),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── Build Method ───────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final safeBottom = MediaQuery.of(context).padding.bottom;

    return Scaffold(
      backgroundColor: Colors.transparent,
      resizeToAvoidBottomInset: true,
      body: Container(
        margin: EdgeInsets.fromLTRB(12, 56, 12, 12 + safeBottom),
        decoration: BoxDecoration(
          color: AppColors.background,
          borderRadius: BorderRadius.circular(28),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(28),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 10, bottom: 4),
                child: Center(
                  child: Container(
                    width: 32,
                    height: 3,
                    decoration: BoxDecoration(
                      color: AppColors.border,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
              ),
              Expanded(
                child: PageView(
                  controller: _pageCtrl,
                  physics: const NeverScrollableScrollPhysics(),
                  children: [
                    _WizardCard(
                      step: 0,
                      title: 'Fill In The Details',
                      stepLabel: 'Step 1',
                      onBack: _goBack,
                      onNext: _goNext,
                      isLast: false,
                      error: _step == 0 ? _generalError : null,
                      onClose: () => Navigator.pop(context),
                      child: _buildStep1(),
                    ),
                    _WizardCard(
                      step: 1,
                      title: 'Split The Bill',
                      stepLabel: 'Step 2',
                      onBack: _goBack,
                      onNext: _goNext,
                      isLast: false,
                      error: _step == 1 ? _generalError : null,
                      onClose: () => Navigator.pop(context),
                      child: _buildStep2(),
                    ),
                    _WizardCard(
                      step: 2,
                      title: 'Income Tax Relief',
                      stepLabel: 'Step 3',
                      onBack: _goBack,
                      onNext: _goNext,
                      isLast: true,
                      saving: _saving,
                      error: _step == 2 ? _generalError : null,
                      onClose: () => Navigator.pop(context),
                      child: _buildStep3(),
                    ),
                  ],
                ),
              ),
              _BottomNavBar(
                step: _step,
                isLast: _step == 2,
                saving: _saving,
                onBack: _step > 0 ? _goBack : null,
                onNext: _goNext,
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ── Step 1 Layout View ─────────────────────────────────────────────────────

  Widget _buildStep1() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _FieldLabel('Description'),
        _Pad(
          child: _Field(
            controller: _descCtrl,
            hint: 'e.g. Starbucks Coffee',
            errorText: _attemptedStep1 ? _descError : null,
            onChanged: (_) {
              if (_attemptedStep1) _validateStep1();
            },
          ),
        ),
        _FieldLabel('Date & Category'),
        _Pad(
          child: Row(children: [
            Expanded(
              child: GestureDetector(
                onTap: _pickDate,
                child: _Tile(
                  child: Row(children: [
                    const Icon(Icons.calendar_today_rounded,
                        size: 14, color: AppColors.textSecondary),
                    const SizedBox(width: 6),
                    Text(
                      '${_kMonths[_date.month - 1]} ${_date.day}',
                      style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                          color: AppColors.textPrimary),
                    ),
                  ]),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              flex: 2,
              child: _Dropdown<String>(
                value: _category,
                items: _kCategories,
                labelOf: (v) => v,
                onChanged: (v) => setState(() => _category = v!),
              ),
            ),
          ]),
        ),
        _FieldLabel('Currency & Rate'),
        _Pad(
          child: Row(children: [
            SizedBox(
              width: 88,
              child: _Dropdown<String>(
                value: _currency,
                items: _kCurrencies,
                labelOf: (v) => v,
                onChanged: (v) {
                  setState(() {
                    _currency = v!;
                    if (_isSameCurrency) {
                      _exchangeRateCtrl.text = '1.00';
                    }
                  });
                },
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _Field(
                controller: _exchangeRateCtrl,
                hint: '1.00',
                prefix: '1 $_currency = ',
                enabled: !_isSameCurrency,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d*'))
                ],
              ),
            ),
          ]),
        ),
        const SizedBox(height: 14),
        const _SectionDivider(),
        _Pad(
          child: Padding(
            padding: const EdgeInsets.only(top: 14, bottom: 2),
            child: Container(
              height: 38,
              decoration: BoxDecoration(
                color: AppColors.surfaceVariant,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.border),
              ),
              child: Row(children: [
                _ModeChip(
                  label: 'Enter Total',
                  selected: _useTotal,
                  onTap: () {
                    setState(() {
                      _useTotal = true;
                      if (_splitMethod == 'item') _splitMethod = 'equal';
                    });
                    _recalcSplits();
                  },
                ),
                _ModeChip(
                  label: 'Add Items',
                  selected: !_useTotal,
                  onTap: () {
                    setState(() => _useTotal = false);
                    if (_items.isEmpty) _addItem();
                    _recalcSplits();
                  },
                ),
              ]),
            ),
          ),
        ),
        if (_useTotal) ...[
          _FieldLabel('Total Amount'),
          _Pad(
            child: _Field(
              controller: _totalAmountCtrl,
              hint: '0.00',
              prefix: '$_currency ',
              errorText: _attemptedStep1 ? _totalAmountError : null,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d*'))
              ],
              onChanged: (_) {
                if (_attemptedStep1) _validateStep1();
                _recalcSplits();
              },
              large: true,
            ),
          ),
        ],
        if (!_useTotal) ...[
          _SectionHeader(label: 'ITEMS', onAdd: _addItem),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
            child: Row(children: const [
              Expanded(flex: 4, child: _ColHeader('Item')),
              SizedBox(width: 4),
              SizedBox(width: 40, child: _ColHeader('Qty', center: true)),
              SizedBox(width: 4),
              Expanded(flex: 3, child: _ColHeader('Price', center: true)),
              SizedBox(width: 4),
              Expanded(flex: 3, child: _ColHeader('Sub', center: true)),
              SizedBox(width: 28),
            ]),
          ),
          for (var i = 0; i < _items.length; i++)
            _ItemRowWidget(
              row: _items[i],
              onRemove: _items.length > 1 ? () => _removeItem(i) : null,
              attemptedValidation: _attemptedStep1,
              onChanged: () {
                if (_attemptedStep1) _validateStep1();
                _recalcSplits();
              },
            ),
        ],
        const SizedBox(height: 14),
        const _SectionDivider(),
        _SectionHeader(label: 'TAXES', onAdd: _addTax),
        if (_taxes.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
            child: Row(children: const [
              Expanded(flex: 4, child: _ColHeader('Tax Name')),
              SizedBox(width: 4),
              Expanded(flex: 2, child: _ColHeader('Rate %', center: true)),
              SizedBox(width: 4),
              Expanded(flex: 3, child: _ColHeader('Amount', center: true)),
              SizedBox(width: 28),
            ]),
          ),
          for (var i = 0; i < _taxes.length; i++)
            _TaxRowWidget(
              row: _taxes[i],
              baseAmount: _itemsSubtotal,
              onRemove: () => _removeTax(i),
              onChanged: () {
                setState(() {});
                _recalcSplits();
              },
            ),
        ] else
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text('No taxes — tap + to add',
                style: TextStyle(fontSize: 12, color: AppColors.textHint)),
          ),
        const SizedBox(height: 14),
        const _SectionDivider(),
        const SizedBox(height: 6),
        _TotalsBlock(
          itemsSubtotal: _itemsSubtotal,
          taxesTotal: _taxesTotal,
          discountCtrl: _discountCtrl,
          roundingCtrl: _roundingCtrl,
          grandTotal: _grandTotal,
          currency: _currency,
          onChanged: () {
            setState(() {});
            _recalcSplits();
          },
        ),
        const SizedBox(height: 8),
      ],
    );
  }

  // ── Step 2 Layout View ─────────────────────────────────────────────────────

  Widget _buildStep2() {
    if (_loadingMembers) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(48),
          child: CircularProgressIndicator(
              color: AppColors.primary, strokeWidth: 2),
        ),
      );
    }

    final filteredSplitMethods = _useTotal
        ? _kSplitMethods.where((m) => m != 'item').toList()
        : _kSplitMethods;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _FieldLabel('Paid By'),
        _Pad(
          child: DropdownButtonFormField<String>(
            value: _paidByMemberId,
            items: _members.map((m) {
              return DropdownMenuItem<String>(
                value: m['member_id'] as String,
                child: Text(m['display_name'] as String? ?? 'Unknown'),
              );
            }).toList(),
            onChanged: (v) {
              setState(() => _paidByMemberId = v);
              if (_incomeTaxMemberId == _paidByMemberId ||
                  _incomeTaxMemberId == null) {
                setState(() => _incomeTaxMemberId = v);
              }
              if (_attemptedStep2) _validateStep2();
            },
            decoration: InputDecoration(
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              filled: true,
              fillColor: AppColors.surface,
              errorText: _attemptedStep2 ? _paidByError : null,
              border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: AppColors.border)),
              enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: AppColors.border)),
              errorBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide:
                      const BorderSide(color: AppColors.error, width: 1.5)),
              focusedErrorBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide:
                      const BorderSide(color: AppColors.error, width: 2.0)),
            ),
          ),
        ),

        const SizedBox(height: 20),
        _FieldLabel('Split'),
        _Pad(
          child: _Dropdown<String>(
            value: _splitMethod,
            items: filteredSplitMethods,
            labelOf: (v) {
              final idx = _kSplitMethods.indexOf(v);
              return idx >= 0 ? _kSplitMethodLabels[idx] : v;
            },
            onChanged: (v) {
              setState(() => _splitMethod = v!);
              _recalcSplits();
              if (_attemptedStep2) _validateStep2();
            },
          ),
        ),

        const SizedBox(height: 16),

        _Pad(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color:
                  const Color(0xFFE8F5E9), // Light sage green tone background
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFFC8E6C9), width: 1),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'Total To Split',
                  style: TextStyle(
                      fontSize: 13,
                      color: Color(0xFF2E7D32),
                      fontWeight: FontWeight.w600),
                ),
                Text(
                  '$_currency ${_grandTotal.toStringAsFixed(2)}',
                  style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF1B5E20)),
                ),
              ],
            ),
          ),
        ),

        const SizedBox(height: 16),

        // Dynamic Split Mechanics Allocation Engine View Routing
        if (_splitMethod == 'item' && !_useTotal) ...[
          _buildItemizedSplitMatrix()
        ] else ...[
          _Pad(
            child: Container(
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.border, width: 0.8),
              ),
              child: Column(
                children: [
                  for (var i = 0; i < _splits.length; i++) ...[
                    if (i > 0)
                      const Divider(
                          height: 1,
                          thickness: 0.6,
                          indent: 16,
                          endIndent: 16,
                          color: AppColors.border),
                    _SplitMemberTile(
                      split: _splits[i],
                      splitMethod: _splitMethod,
                      currency: _currency,
                      onToggle: (val) {
                        setState(() => _splits[i].included = val);
                        _recalcSplits();
                      },
                      onAmountChanged: () {
                        setState(() {});
                        if (_attemptedStep2) _validateStep2();
                      },
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
        const SizedBox(height: 12),
      ],
    );
  }

  // ── Step 2 Dynamic Item Allocation Matrix ──────────────────────────────────

  Widget _buildItemizedSplitMatrix() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Text(
            'Assign Items to Members',
            style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: AppColors.textSecondary),
          ),
        ),
        for (final item in _items) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 2),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceVariant,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: _itemSumErrors.containsKey(item.id)
                          ? AppColors.error
                          : AppColors.border,
                      width: _itemSumErrors.containsKey(item.id) ? 1.5 : 1.0,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Text(
                              '${item.nameCtrl.text.isNotEmpty ? item.nameCtrl.text : "Unnamed Item"} ($_currency ${item.subtotal.toStringAsFixed(2)})',
                              style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.textPrimary),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            'Target Qty: ${item.qtyCtrl.text.isEmpty ? "0" : item.qtyCtrl.text}',
                            style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: AppColors.textSecondary),
                          ),
                        ],
                      ),
                      const Divider(height: 16, thickness: 0.5),
                      // Loop through members inside this item container block layout
                      for (final s in _splits) ...[
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(s.displayName,
                                    style: const TextStyle(fontSize: 13)),
                              ),
                              SizedBox(
                                width: 70,
                                child: TextField(
                                  controller: s.itemAssignments[item.id],
                                  keyboardType:
                                      const TextInputType.numberWithOptions(
                                          decimal: true),
                                  inputFormatters: [
                                    FilteringTextInputFormatter.allow(
                                        RegExp(r'^\d*\.?\d*'))
                                  ],
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(fontSize: 12),
                                  onChanged: (_) {
                                    _recalcSplits();
                                    if (_attemptedStep2) _validateStep2();
                                  },
                                  decoration: InputDecoration(
                                    hintText: '0',
                                    hintStyle: const TextStyle(
                                        fontSize: 12,
                                        color: AppColors.textHint),
                                    contentPadding: const EdgeInsets.symmetric(
                                        horizontal: 4, vertical: 4),
                                    isDense: true,
                                    filled: true,
                                    fillColor: AppColors.surface,
                                    border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(6),
                                        borderSide: const BorderSide(
                                            color: AppColors.border)),
                                    enabledBorder: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(6),
                                        borderSide: const BorderSide(
                                            color: AppColors.border)),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ]
                    ],
                  ),
                ),
                // Validation error labels are positioned cleanly below the gray container card box
                if (_itemSumErrors.containsKey(item.id))
                  Padding(
                    padding: const EdgeInsets.only(left: 8, top: 4, bottom: 2),
                    child: Text(
                      _itemSumErrors[item.id]!,
                      style: const TextStyle(
                          fontSize: 11,
                          color: AppColors.error,
                          fontWeight: FontWeight.w500),
                    ),
                  ),
              ],
            ),
          ),
        ],
        // Item Allocation Payable Settlement Summaries Dashboard panel display baseline
        const SizedBox(height: 16),
        _FieldLabel('Split Summary (per Person)'),
        _Pad(
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.charcoal,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              children: [
                for (final s in _splits)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(s.displayName,
                            style: const TextStyle(
                                color: Colors.white, fontSize: 13)),
                        Text(
                          '$_currency ${s.amountCtrl.text.isEmpty ? "0.00" : s.amountCtrl.text}',
                          style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w700,
                              fontSize: 13),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  // ── Step 3 Layout View ─────────────────────────────────────────────────────

  Widget _buildStep3() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _FieldLabel('Income Tax Relief Category'),
        _Pad(
          child: _Dropdown<String>(
            value: _incomeTaxCategory,
            hint: 'Select Category (Optional)',
            items: _kIncomeTaxCategories,
            labelOf: (v) => v,
            onChanged: (v) => setState(() => _incomeTaxCategory = v),
            nullable: true,
          ),
        ),
        _FieldLabel('Claimed Under'),
        _Pad(
          child: _members.isEmpty
              ? _Tile(
                  child: Text('No members in this group.',
                      style:
                          TextStyle(fontSize: 13, color: AppColors.textHint)),
                )
              : _Dropdown<String>(
                  value: _incomeTaxMemberId,
                  hint: 'Select Member (Optional)',
                  items: _members.map((m) => m['member_id'] as String).toList(),
                  labelOf: (v) {
                    final m = _members.firstWhere((m) => m['member_id'] == v,
                        orElse: () => {'display_name': v});
                    return m['display_name'] as String? ?? v;
                  },
                  onChanged: (v) => setState(() => _incomeTaxMemberId = v),
                  nullable: true,
                ),
        ),
        _FieldLabel('Receipt'),
        _Pad(
          child: _ReceiptPicker(
            file: _receiptFile,
            onPick: _pickReceipt,
            onView: _viewReceipt,
            onRemove: () => setState(() {
              _receiptFile = null;
              _receiptLocalPath = null;
            }),
          ),
        ),
        const SizedBox(height: 8),
      ],
    );
  }
}

// ── Wizard Card Shell Container Layout ────────────────────────────────────────

class _WizardCard extends StatelessWidget {
  final int step;
  final String stepLabel;
  final String title;
  final VoidCallback onBack;
  final VoidCallback onNext;
  final bool isLast;
  final bool saving;
  final String? error;
  final VoidCallback onClose;
  final Widget child;

  const _WizardCard({
    required this.step,
    required this.stepLabel,
    required this.title,
    required this.onBack,
    required this.onNext,
    required this.isLast,
    this.saving = false,
    this.error,
    required this.onClose,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const SizedBox(width: 36),
                _StepDots(current: step),
                GestureDetector(
                  onTap: onClose,
                  child: Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: AppColors.surfaceVariant,
                      border: Border.all(color: AppColors.border, width: 1),
                    ),
                    child: const Icon(Icons.close_rounded,
                        size: 18, color: AppColors.textPrimary),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  stepLabel.toUpperCase(),
                  style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: AppColors.primary,
                      letterSpacing: 0.8),
                ),
                const SizedBox(height: 2),
                Text(
                  title,
                  style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                      color: AppColors.textPrimary,
                      letterSpacing: -0.4),
                ),
              ],
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.only(bottom: 8),
              child: child,
            ),
          ),
          if (error != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
              child: _ErrorBanner(message: error!),
            ),
        ],
      ),
    );
  }
}

// ── Fixed Navigation Bar Controller panel ────────────────────────────────────

class _BottomNavBar extends StatelessWidget {
  final int step;
  final bool isLast;
  final bool saving;
  final VoidCallback? onBack;
  final VoidCallback onNext;

  const _BottomNavBar({
    required this.step,
    required this.isLast,
    required this.saving,
    this.onBack,
    required this.onNext,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      color: AppColors.surface,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          GestureDetector(
            onTap: onBack,
            child: Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: onBack != null
                    ? AppColors.surfaceVariant
                    : AppColors.surfaceVariant.withOpacity(0.4),
                border: Border.all(color: AppColors.border, width: 1),
              ),
              child: Icon(
                Icons.chevron_left_rounded,
                size: 24,
                color:
                    onBack != null ? AppColors.textPrimary : AppColors.textHint,
              ),
            ),
          ),
          GestureDetector(
            onTap: saving ? null : onNext,
            child: Container(
              height: 44,
              padding: const EdgeInsets.symmetric(horizontal: 24),
              decoration: BoxDecoration(
                  color: AppColors.primary,
                  borderRadius: BorderRadius.circular(22)),
              child: saving
                  ? const Center(
                      child: SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                              color: Colors.white, strokeWidth: 2)),
                    )
                  : Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          isLast ? 'Save Record' : 'Continue',
                          style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: Colors.white),
                        ),
                        const SizedBox(width: 6),
                        Icon(
                            isLast
                                ? Icons.check_rounded
                                : Icons.chevron_right_rounded,
                            size: 18,
                            color: Colors.white),
                      ],
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

// ── Separation Dividers ──────────────────────────────────────────────────────

class _SectionDivider extends StatelessWidget {
  const _SectionDivider();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.symmetric(horizontal: 16),
      child: Divider(thickness: 1, height: 1, color: AppColors.border),
    );
  }
}

// ── Progress Tracker Dots ────────────────────────────────────────────────────

class _StepDots extends StatelessWidget {
  final int current;
  const _StepDots({required this.current});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: List.generate(3, (i) {
        final active = i == current;
        final done = i < current;
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (i > 0)
              Container(
                width: 20,
                height: 1.5,
                color: done ? AppColors.charcoal : AppColors.border,
              ),
            AnimatedContainer(
              duration: const Duration(milliseconds: 250),
              width: active ? 24 : 18,
              height: active ? 24 : 18,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: active
                    ? AppColors.primary
                    : done
                        ? AppColors.charcoal
                        : Colors.transparent,
                border: Border.all(
                    color: active
                        ? AppColors.primary
                        : done
                            ? AppColors.charcoal
                            : AppColors.border,
                    width: 1.5),
              ),
              child: Center(
                child: done
                    ? const Icon(Icons.check_rounded,
                        size: 11, color: Colors.white)
                    : Text(
                        '${i + 1}',
                        style: TextStyle(
                            fontSize: active ? 10 : 9,
                            fontWeight: FontWeight.w700,
                            color: active ? Colors.white : AppColors.textHint),
                      ),
              ),
            ),
          ],
        );
      }),
    );
  }
}

// ── Segmented Selection Chips ────────────────────────────────────────────────

class _ModeChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _ModeChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          margin: const EdgeInsets.all(3),
          decoration: BoxDecoration(
              color: selected ? AppColors.charcoal : Colors.transparent,
              borderRadius: BorderRadius.circular(9)),
          alignment: Alignment.center,
          child: Text(
            label,
            style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: selected ? Colors.white : AppColors.textSecondary),
          ),
        ),
      ),
    );
  }
}

// ── Itemized Row Widget Module ───────────────────────────────────────────────

class _ItemRowWidget extends StatelessWidget {
  final _ItemRow row;
  final VoidCallback? onRemove;
  final VoidCallback onChanged;
  final bool attemptedValidation;

  const _ItemRowWidget({
    required this.row,
    required this.onRemove,
    required this.onChanged,
    required this.attemptedValidation,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: 4,
                child: _InlineField(
                  controller: row.nameCtrl,
                  hint: 'Item Name',
                  hasError: attemptedValidation && row.nameError != null,
                  onChanged: (_) => onChanged(),
                ),
              ),
              const SizedBox(width: 4),
              SizedBox(
                width: 40,
                child: _InlineField(
                  controller: row.qtyCtrl,
                  hint: '0',
                  textAlign: TextAlign.center,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  hasError: attemptedValidation && row.qtyError != null,
                  onChanged: (_) => onChanged(),
                ),
              ),
              const SizedBox(width: 4),
              Expanded(
                flex: 3,
                child: _InlineField(
                  controller: row.priceCtrl,
                  hint: '0.00',
                  textAlign: TextAlign.right,
                  hasError: attemptedValidation && row.priceError != null,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d*'))
                  ],
                  onChanged: (_) => onChanged(),
                ),
              ),
              const SizedBox(width: 4),
              Expanded(
                flex: 3,
                child: _InlineField(
                  controller: TextEditingController(
                      text: row.subtotal == 0
                          ? ''
                          : row.subtotal.toStringAsFixed(2)),
                  hint: '0.00',
                  textAlign: TextAlign.right,
                  enabled: false,
                ),
              ),
              const SizedBox(width: 4),
              if (onRemove != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: GestureDetector(
                    onTap: onRemove,
                    child: Container(
                      width: 24,
                      height: 24,
                      decoration: BoxDecoration(
                          color: AppColors.error.withOpacity(0.10),
                          shape: BoxShape.circle),
                      child: const Icon(Icons.remove_rounded,
                          size: 13, color: AppColors.error),
                    ),
                  ),
                )
              else
                const SizedBox(width: 24),
            ],
          ),
          if (attemptedValidation &&
              (row.nameError != null ||
                  row.qtyError != null ||
                  row.priceError != null))
            Padding(
              padding: const EdgeInsets.only(left: 4, top: 4, bottom: 4),
              child: Text(
                row.nameError ?? row.qtyError ?? row.priceError ?? '',
                style: const TextStyle(
                    fontSize: 10,
                    color: AppColors.error,
                    fontWeight: FontWeight.w500),
              ),
            ),
        ],
      ),
    );
  }
}

// ── Tax Row Builder Layout Component ─────────────────────────────────────────

class _TaxRowWidget extends StatelessWidget {
  final _TaxRow row;
  final double baseAmount;
  final VoidCallback onRemove;
  final VoidCallback onChanged;

  const _TaxRowWidget({
    required this.row,
    required this.baseAmount,
    required this.onRemove,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final rate = double.tryParse(row.rateCtrl.text) ?? 0.0;
    final taxAmt = baseAmount * rate / 100;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 2, 16, 2),
      child: Row(children: [
        Expanded(
          flex: 4,
          child: _InlineField(
            controller: row.nameCtrl,
            hint: 'e.g. SST',
            onChanged: (_) => onChanged(),
          ),
        ),
        const SizedBox(width: 4),
        Expanded(
          flex: 2,
          child: _InlineField(
            controller: row.rateCtrl,
            hint: '0',
            suffix: '%',
            textAlign: TextAlign.center,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d*'))
            ],
            onChanged: (_) => onChanged(),
          ),
        ),
        const SizedBox(width: 4),
        Expanded(
          flex: 3,
          child: _InlineField(
            controller: TextEditingController(
                text: taxAmt == 0 ? '' : taxAmt.toStringAsFixed(2)),
            hint: '0.00',
            textAlign: TextAlign.right,
            enabled: false,
          ),
        ),
        const SizedBox(width: 4),
        GestureDetector(
          onTap: onRemove,
          child: Container(
            width: 24,
            height: 24,
            decoration: BoxDecoration(
                color: AppColors.error.withOpacity(0.10),
                shape: BoxShape.circle),
            child: const Icon(Icons.remove_rounded,
                size: 13, color: AppColors.error),
          ),
        ),
      ]),
    );
  }
}

// ── Subtotal Settlement Summary Block ────────────────────────────────────────

class _TotalsBlock extends StatelessWidget {
  final double itemsSubtotal;
  final double taxesTotal;
  final TextEditingController discountCtrl;
  final TextEditingController roundingCtrl;
  final double grandTotal;
  final String currency;
  final VoidCallback onChanged;

  const _TotalsBlock({
    required this.itemsSubtotal,
    required this.taxesTotal,
    required this.discountCtrl,
    required this.roundingCtrl,
    required this.grandTotal,
    required this.currency,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
        decoration: BoxDecoration(
          color: AppColors.surfaceVariant,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppColors.border),
        ),
        child: Column(
          children: [
            _TotalLine(
                label: 'Subtotal',
                value: '$currency ${itemsSubtotal.toStringAsFixed(2)}'),
            if (taxesTotal > 0)
              _TotalLine(
                  label: 'Taxes',
                  value: '+ $currency ${taxesTotal.toStringAsFixed(2)}'),
            const SizedBox(height: 8),
            Row(children: [
              const Expanded(
                  flex: 3,
                  child: Text('Discount (−)',
                      style: TextStyle(
                          fontSize: 12, color: AppColors.textSecondary))),
              Expanded(
                flex: 3,
                child: _InlineField(
                  controller: discountCtrl,
                  hint: '0.00',
                  textAlign: TextAlign.right,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d*'))
                  ],
                  onChanged: (_) => onChanged(),
                ),
              ),
            ]),
            const SizedBox(height: 6),
            Row(children: [
              const Expanded(
                  flex: 3,
                  child: Text('Rounding (±)',
                      style: TextStyle(
                          fontSize: 12, color: AppColors.textSecondary))),
              Expanded(
                flex: 3,
                child: _InlineField(
                  controller: roundingCtrl,
                  hint: '0.00',
                  textAlign: TextAlign.right,
                  keyboardType: const TextInputType.numberWithOptions(
                      decimal: true, signed: true),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'^-?\d*\.?\d*'))
                  ],
                  onChanged: (_) => onChanged(),
                ),
              ),
            ]),
            const SizedBox(height: 10),
            Container(height: 1, color: AppColors.border),
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('Grand Total',
                    style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary)),
                Text('$currency ${grandTotal.toStringAsFixed(2)}',
                    style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: AppColors.primary)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// ── Split Target Member Layout Tile ──────────────────────────────────────────

class _SplitMemberTile extends StatelessWidget {
  final _SplitMember split;
  final String splitMethod;
  final String currency;
  final ValueChanged<bool> onToggle;
  final VoidCallback onAmountChanged;

  const _SplitMemberTile({
    required this.split,
    required this.splitMethod,
    required this.currency,
    required this.onToggle,
    required this.onAmountChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(children: [
        GestureDetector(
          onTap: () => onToggle(!split.included),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            width: 22,
            height: 22,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: split.included ? AppColors.primary : Colors.transparent,
              border: Border.all(
                  color: split.included ? AppColors.primary : AppColors.border,
                  width: 1.5),
            ),
            child: split.included
                ? const Icon(Icons.check_rounded, size: 13, color: Colors.white)
                : null,
          ),
        ),
        const SizedBox(width: 12),
        Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: split.included
                ? AppColors.primary.withOpacity(0.12)
                : AppColors.surfaceVariant,
          ),
          child: Center(
            child: Text(
              split.displayName.isNotEmpty
                  ? split.displayName[0].toUpperCase()
                  : '?',
              style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color:
                      split.included ? AppColors.primary : AppColors.textHint),
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            split.displayName,
            style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w500,
                color: split.included
                    ? AppColors.textPrimary
                    : AppColors.textHint),
          ),
        ),
        SizedBox(
          width: 88,
          child: splitMethod == 'equal'
              ? Text(
                  split.amountCtrl.text.isEmpty
                      ? '0.00'
                      : split.amountCtrl.text,
                  textAlign: TextAlign.right,
                  style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: split.included
                          ? AppColors.textPrimary
                          : AppColors.textHint),
                )
              : _InlineField(
                  controller: split.amountCtrl,
                  hint: '0.00',
                  textAlign: TextAlign.right,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d*'))
                  ],
                  onChanged: (_) => onAmountChanged(),
                  enabled: split.included,
                ),
        ),
      ]),
    );
  }
}

// ── Attachment Document Picker Module ────────────────────────────────────────

class _ReceiptPicker extends StatelessWidget {
  final File? file;
  final VoidCallback onPick;
  final VoidCallback onView;
  final VoidCallback onRemove;

  const _ReceiptPicker({
    required this.file,
    required this.onPick,
    required this.onView,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final hasFile = file != null;
    final fileName = hasFile ? file!.path.split('/').last : null;

    if (!hasFile) {
      return GestureDetector(
        onTap: onPick,
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(vertical: 16),
          decoration: BoxDecoration(
            color: AppColors.primary.withOpacity(0.06),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
                color: AppColors.primary.withOpacity(0.25), width: 1.5),
          ),
          child: Column(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                    color: AppColors.primary.withOpacity(0.12),
                    shape: BoxShape.circle),
                child: const Icon(Icons.upload_rounded,
                    size: 22, color: AppColors.primary),
              ),
              const SizedBox(height: 8),
              const Text('Upload Receipt',
                  style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: AppColors.primary)),
              const SizedBox(height: 2),
              Text('Tap to choose from gallery',
                  style: TextStyle(fontSize: 11, color: AppColors.textHint)),
            ],
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
          color: AppColors.surfaceVariant,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppColors.border)),
      child: Row(children: [
        Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
              color: AppColors.primary.withOpacity(0.10),
              borderRadius: BorderRadius.circular(10)),
          child: const Icon(Icons.receipt_long_rounded,
              size: 20, color: AppColors.primary),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: GestureDetector(
            onTap: onView,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  fileName ?? '',
                  style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: AppColors.primary,
                      decoration: TextDecoration.underline),
                  overflow: TextOverflow.ellipsis,
                ),
                Text('Tap to preview',
                    style: TextStyle(fontSize: 11, color: AppColors.textHint)),
              ],
            ),
          ),
        ),
        GestureDetector(
          onTap: onRemove,
          child: Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(
                color: AppColors.error.withOpacity(0.10),
                shape: BoxShape.circle),
            child: const Icon(Icons.close_rounded,
                size: 14, color: AppColors.error),
          ),
        ),
      ]),
    );
  }
}

// ── Generic Atomized Structural Layout Blocks ────────────────────────────────

class _FieldLabel extends StatelessWidget {
  final String text;
  const _FieldLabel(this.text);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 5),
        child: Text(
          text,
          style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: AppColors.textSecondary,
              letterSpacing: 0.4),
        ),
      );
}

class _Pad extends StatelessWidget {
  final Widget child;
  const _Pad({required this.child});

  @override
  Widget build(BuildContext context) =>
      Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 0), child: child);
}

class _SectionHeader extends StatelessWidget {
  final String label;
  final VoidCallback onAdd;

  const _SectionHeader({required this.label, required this.onAdd});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 6),
      child: Row(children: [
        Text(label,
            style: const TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w700,
                color: AppColors.textSecondary,
                letterSpacing: 1.2)),
        const Spacer(),
        GestureDetector(
          onTap: onAdd,
          child: Container(
            width: 26,
            height: 26,
            decoration: const BoxDecoration(
                color: AppColors.charcoal, shape: BoxShape.circle),
            child: const Icon(Icons.add_rounded, size: 14, color: Colors.white),
          ),
        ),
      ]),
    );
  }
}

class _ColHeader extends StatelessWidget {
  final String text;
  final bool center;
  const _ColHeader(this.text, {this.center = false});

  @override
  Widget build(BuildContext context) => Text(
        text,
        textAlign: center ? TextAlign.center : TextAlign.start,
        style: const TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w600,
            color: AppColors.textHint,
            letterSpacing: 0.2),
      );
}

// ── Master Input Boxes With Embedded Validation Visual Helpers ────────────────

class _Field extends StatelessWidget {
  final TextEditingController controller;
  final String hint;
  final String? prefix;
  final String? errorText;
  final TextInputType? keyboardType;
  final List<TextInputFormatter>? inputFormatters;
  final ValueChanged<String>? onChanged;
  final bool large;
  final bool enabled;

  const _Field({
    required this.controller,
    required this.hint,
    this.prefix,
    this.errorText,
    this.keyboardType,
    this.inputFormatters,
    this.onChanged,
    this.large = false,
    this.enabled = true,
  });

  @override
  Widget build(BuildContext context) {
    final isInvalid = errorText != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: controller,
          keyboardType: keyboardType,
          inputFormatters: inputFormatters,
          onChanged: onChanged,
          enabled: enabled,
          style: TextStyle(
              fontSize: large ? 18 : 14,
              fontWeight: large ? FontWeight.w700 : FontWeight.w500,
              color: enabled ? AppColors.textPrimary : AppColors.textHint),
          decoration: InputDecoration(
            hintText: hint,
            prefixText: prefix,
            hintStyle:
                TextStyle(fontSize: large ? 16 : 14, color: AppColors.textHint),
            prefixStyle: TextStyle(
                fontSize: large ? 16 : 14,
                fontWeight: FontWeight.w500,
                color: AppColors.textSecondary),
            contentPadding:
                EdgeInsets.symmetric(horizontal: 14, vertical: large ? 14 : 12),
            border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(
                    color: isInvalid ? AppColors.error : AppColors.border,
                    width: isInvalid ? 1.5 : 1.0)),
            enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(
                    color: isInvalid ? AppColors.error : AppColors.border,
                    width: isInvalid ? 1.5 : 1.0)),
            disabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(color: AppColors.border)),
            focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(
                    color: isInvalid ? AppColors.error : AppColors.charcoal,
                    width: 1.8)),
            filled: true,
            fillColor: enabled ? AppColors.surface : AppColors.surfaceVariant,
          ),
        ),
        if (isInvalid)
          Padding(
            padding: const EdgeInsets.only(left: 6, top: 4),
            child: Text(
              errorText!,
              style: const TextStyle(
                  fontSize: 11,
                  color: AppColors.error,
                  fontWeight: FontWeight.w500),
            ),
          )
      ],
    );
  }
}

class _InlineField extends StatelessWidget {
  final TextEditingController controller;
  final String hint;
  final TextInputType? keyboardType;
  final List<TextInputFormatter>? inputFormatters;
  final ValueChanged<String>? onChanged;
  final TextAlign textAlign;
  final String? suffix;
  final bool enabled;
  final bool hasError;

  const _InlineField({
    required this.controller,
    required this.hint,
    this.keyboardType,
    this.inputFormatters,
    this.onChanged,
    this.textAlign = TextAlign.start,
    this.suffix,
    this.enabled = true,
    this.hasError = false,
  });

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      keyboardType: keyboardType,
      inputFormatters: inputFormatters,
      onChanged: onChanged,
      textAlign: textAlign,
      enabled: enabled,
      style: const TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w500,
          color: AppColors.textPrimary),
      decoration: InputDecoration(
        hintText: hint,
        suffixText: suffix,
        hintStyle: const TextStyle(fontSize: 11, color: AppColors.textHint),
        suffixStyle:
            const TextStyle(fontSize: 11, color: AppColors.textSecondary),
        contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
            borderSide: BorderSide(
                color: hasError ? AppColors.error : AppColors.border,
                width: hasError ? 1.2 : 1.0)),
        enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
            borderSide: BorderSide(
                color: hasError ? AppColors.error : AppColors.border,
                width: hasError ? 1.2 : 1.0)),
        disabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
            borderSide: const BorderSide(color: AppColors.border)),
        focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
            borderSide: BorderSide(
                color: hasError ? AppColors.error : AppColors.charcoal,
                width: 1.5)),
        filled: true,
        fillColor: enabled ? AppColors.surface : AppColors.surfaceVariant,
      ),
    );
  }
}

class _Dropdown<T> extends StatelessWidget {
  final T? value;
  final List<T> items;
  final String Function(T) labelOf;
  final ValueChanged<T?> onChanged;
  final String? hint;
  final bool nullable;

  const _Dropdown({
    required this.value,
    required this.items,
    required this.labelOf,
    required this.onChanged,
    this.hint,
    this.nullable = false,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<T>(
          value: value,
          isExpanded: true,
          dropdownColor: AppColors.surface,
          hint: hint != null
              ? Text(hint!,
                  style:
                      const TextStyle(fontSize: 13, color: AppColors.textHint))
              : null,
          style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: AppColors.textPrimary),
          icon: const Icon(Icons.keyboard_arrow_down_rounded,
              size: 18, color: AppColors.textSecondary),
          items: [
            if (nullable)
              DropdownMenuItem<T>(
                value: null,
                child: Text(hint ?? '—',
                    style: const TextStyle(
                        fontSize: 13, color: AppColors.textHint)),
              ),
            ...items.map((item) => DropdownMenuItem<T>(
                  value: item,
                  child: Text(labelOf(item), overflow: TextOverflow.ellipsis),
                )),
          ],
          onChanged: onChanged,
        ),
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  final Widget child;
  const _Tile({required this.child});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.border)),
      child: child,
    );
  }
}

class _TotalLine extends StatelessWidget {
  final String label;
  final String value;
  const _TotalLine({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label,
              style: const TextStyle(
                  fontSize: 12, color: AppColors.textSecondary)),
          Text(value,
              style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: AppColors.textPrimary)),
        ],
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
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.error.withOpacity(0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.error.withOpacity(0.25)),
      ),
      child: Row(children: [
        const Icon(Icons.info_outline_rounded,
            size: 15, color: AppColors.error),
        const SizedBox(width: 8),
        Expanded(
          child: Text(message,
              style: const TextStyle(
                  fontSize: 12,
                  color: AppColors.error,
                  fontWeight: FontWeight.w500)),
        ),
      ]),
    );
  }
}
