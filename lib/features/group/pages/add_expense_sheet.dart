import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import '../../../data/services/currency_api.dart';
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

// Sentinel for "None / Not Applicable" selection returned from the tax picker.
const String _kNoneTaxCode = '__none__';

double _round2(double value) => double.parse(value.toStringAsFixed(2));

// ── Tax Relief Entries ─────────────────────────────────────────────────────────

class _TaxReliefEntry {
  final String label;
  final String code;
  final bool isHeader;
  const _TaxReliefEntry(this.label, this.code, {this.isHeader = false});
}

const _kTaxReliefEntries = <_TaxReliefEntry>[
  _TaxReliefEntry('1 – Individual & dependent relatives', '1'),
  _TaxReliefEntry('2 – Parents & grandparents', '2', isHeader: true),
  _TaxReliefEntry('  2.1 – Medical / Carer', '2.1'),
  _TaxReliefEntry('  2.2 – Medical Exam', '2.2'),
  _TaxReliefEntry('3 – Basic supporting equipment for disabled', '3'),
  _TaxReliefEntry('4 – Disabled individual', '4'),
  _TaxReliefEntry('5 – Education fees (Self)', '5', isHeader: true),
  _TaxReliefEntry('  5.1 – Technical/vocational/law/accounting/science', '5.1'),
  _TaxReliefEntry('  5.2 – Masters / PhD', '5.2'),
  _TaxReliefEntry('  5.3 – Upskilling', '5.3'),
  _TaxReliefEntry('6 – Medical expenses', '6', isHeader: true),
  _TaxReliefEntry('  6.1 – Serious diseases (Self/Spouse/Child)', '6.1'),
  _TaxReliefEntry('  6.2 – Fertility treatment (Self/Spouse)', '6.2'),
  _TaxReliefEntry('  6.3 – Vaccination (Self/Spouse/Child)', '6.3'),
  _TaxReliefEntry('  6.4 – Dental examination and treatment', '6.4'),
  _TaxReliefEntry('7 – Restricted Medical', '7', isHeader: true),
  _TaxReliefEntry('  7.1 – Exam', '7.1'),
  _TaxReliefEntry('  7.2 – COVID', '7.2'),
  _TaxReliefEntry('  7.3 – Mental Health', '7.3'),
  _TaxReliefEntry('  7.4 – Equipment', '7.4'),
  _TaxReliefEntry('  7.5 – Tests', '7.5'),
  _TaxReliefEntry('8 – Child < 18 disability', '8', isHeader: true),
  _TaxReliefEntry('  8.1 – Diagnosis', '8.1'),
  _TaxReliefEntry('  8.2 – Early intervention', '8.2'),
  _TaxReliefEntry('9 – Lifestyle (Books/Computer/Smartphone/Internet)', '9'),
  _TaxReliefEntry('10 – Lifestyle (Sports/Gym/Competition)', '10'),
  _TaxReliefEntry('11 – Breastfeeding equipment', '11'),
  _TaxReliefEntry('12 – Child care fees (Registered, child ≤ 6)', '12'),
  _TaxReliefEntry('13 – Net deposit in SSPN', '13'),
  _TaxReliefEntry('14 – Husband / Wife / Alimony', '14'),
  _TaxReliefEntry('15 – Disabled husband / wife', '15'),
  _TaxReliefEntry('16a – Unmarried child (< 18)', '16a'),
  _TaxReliefEntry('16b – Unmarried child (18+ in Education)', '16b'),
  _TaxReliefEntry('16c – Disabled child', '16c'),
  _TaxReliefEntry('17 – Life insurance & EPF', '17', isHeader: true),
  _TaxReliefEntry('  17.1 – Mandatory/Voluntary EPF', '17.1'),
  _TaxReliefEntry('  17.2 – Life Insurance / Takaful', '17.2'),
  _TaxReliefEntry('18 – PRS / Deferred Annuity', '18'),
  _TaxReliefEntry('19 – Education and medical insurance', '19'),
  _TaxReliefEntry('20 – SOCSO / PERKESO', '20'),
  _TaxReliefEntry('21 – EV charging / Food waste machine', '21'),
  _TaxReliefEntry('22 – Housing loan interest', '22'),
];

final _kSelectableTaxRelief =
    _kTaxReliefEntries.where((e) => !e.isHeader).toList();

// ── Edit-mode seed data ────────────────────────────────────────────────────────
//
// Pass an [ExpenseEditSeed] to [AddExpenseSheet] to open in edit mode.
// All fields are nullable; omit any you don't need to pre-populate.

class ExpenseEditSeed {
  final String expenseId;
  final String description;
  final DateTime date;
  final String category;
  final String currency;
  final double? exchangeRate;
  // true  → the original record used a flat total (no line items)
  // false → the original record has item rows
  final bool useTotal;
  final double? totalAmount;
  final List<ItemSeed> items;
  final List<TaxSeed> taxes;
  final double discount;
  final double rounding;
  final String? paidByMemberId;
  final String splitMethod;
  final List<SplitSeed> splits;
  final String? incomeTaxCategory;
  final String? incomeTaxMemberId;
  final String? receiptLocalPath;

  const ExpenseEditSeed({
    required this.expenseId,
    required this.description,
    required this.date,
    required this.category,
    required this.currency,
    this.exchangeRate,
    required this.useTotal,
    this.totalAmount,
    this.items = const [],
    this.taxes = const [],
    this.discount = 0,
    this.rounding = 0,
    this.paidByMemberId,
    required this.splitMethod,
    this.splits = const [],
    this.incomeTaxCategory,
    this.incomeTaxMemberId,
    this.receiptLocalPath,
  });
}

class ItemSeed {
  final String itemId;
  final String name;
  final double quantity;
  final double unitPrice;
  const ItemSeed({
    required this.itemId,
    required this.name,
    required this.quantity,
    required this.unitPrice,
  });
}

class TaxSeed {
  final String taxId;
  final String name;
  final double rate;
  const TaxSeed({
    required this.taxId,
    required this.name,
    required this.rate,
  });
}

class SplitSeed {
  final String memberId;
  final double amountOwed;
  // item assignments: Map<itemId, assignedQty>
  final Map<String, double> itemAssignments;
  const SplitSeed({
    required this.memberId,
    required this.amountOwed,
    this.itemAssignments = const {},
  });
}

// ── Data Models ────────────────────────────────────────────────────────────────

class _ItemRow {
  final String id;
  final TextEditingController nameCtrl;
  final TextEditingController qtyCtrl;
  final TextEditingController priceCtrl;
  String? nameError;
  String? qtyError;
  String? priceError;

  _ItemRow(
      {required this.id, String name = '', String qty = '', String price = ''})
      : nameCtrl = TextEditingController(text: name),
        qtyCtrl = TextEditingController(text: qty),
        priceCtrl = TextEditingController(text: price);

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
  String? nameError;
  String? rateError;

  _TaxRow({required this.id, String name = '', String rate = ''})
      : nameCtrl = TextEditingController(text: name),
        rateCtrl = TextEditingController(text: rate);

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
  Map<String, TextEditingController> itemAssignments = {};

  _SplitMember({
    required this.memberId,
    required this.displayName,
    this.included = true,
    String amount = '',
  }) : amountCtrl = TextEditingController(text: amount);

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

  /// When non-null, the sheet opens in **edit mode** and pre-fills all fields
  /// from this seed. The save button will call [_update] instead of [_insert].
  final ExpenseEditSeed? editSeed;

  const AddExpenseSheet({
    super.key,
    required this.groupId,
    required this.baseCurrency,
    required this.entryType,
    required this.onSaved,
    this.editSeed,
  });

  bool get isEditing => editSeed != null;

  @override
  State<AddExpenseSheet> createState() => _AddExpenseSheetState();
}

class _AddExpenseSheetState extends State<AddExpenseSheet> {
  final _client = Supabase.instance.client;
  static const _uuid = Uuid();

  // ── Wizard Step ─────────────────────────────────────────────────────────────
  int _step = 0;
  late final PageController _pageCtrl;

  // ── Step 1 Validation ───────────────────────────────────────────────────────
  String? _descError;
  String? _totalAmountError;
  bool _attemptedStep1 = false;

  // ── Step 2 Validation ───────────────────────────────────────────────────────
  bool _attemptedStep2 = false;
  String? _paidByError;
  Map<String, String> _itemSumErrors = {};

  // ── Step 1 State ────────────────────────────────────────────────────────────
  final _descCtrl = TextEditingController();
  DateTime _date = DateTime.now();
  String _category = 'Food & Beverages';
  String _currency = 'MYR';
  final _exchangeRateCtrl = TextEditingController();
  bool _useTotal = false;
  final _totalAmountCtrl = TextEditingController();
  final List<_ItemRow> _items = [];
  final List<_TaxRow> _taxes = [];
  final _discountCtrl = TextEditingController();
  final _roundingCtrl = TextEditingController();

  // ── Step 2 State ────────────────────────────────────────────────────────────
  List<Map<String, dynamic>> _members = [];
  bool _loadingMembers = true;
  String? _paidByMemberId;
  String _splitMethod = 'equal';
  List<_SplitMember> _splits = [];

  // ── Step 3 State ────────────────────────────────────────────────────────────
  String? _incomeTaxCategory;
  String? _incomeTaxMemberId;
  File? _receiptFile;
  String? _receiptLocalPath;

  // ── Misc ────────────────────────────────────────────────────────────────────
  bool _saving = false;
  String? _generalError;
  bool _fetchingRate = false;

  // ── Derived ─────────────────────────────────────────────────────────────────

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
  double get _exchangeRate =>
      _isSameCurrency ? 1.0 : (double.tryParse(_exchangeRateCtrl.text) ?? 1.0);

  // ── Lifecycle ───────────────────────────────────────────────────────────────

  @override
  void initState() {
    super.initState();
    _pageCtrl = PageController();
    _currency = widget.baseCurrency;

    if (widget.isEditing) {
      _populateFromSeed(widget.editSeed!);
    } else {
      _addItem();
    }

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

  // ── Seed population (edit mode) ─────────────────────────────────────────────

  void _populateFromSeed(ExpenseEditSeed seed) {
    _descCtrl.text = seed.description;
    _date = seed.date;
    _category = seed.category;
    _currency = seed.currency;
    _useTotal = seed.useTotal;
    _splitMethod = seed.splitMethod;
    _incomeTaxCategory = seed.incomeTaxCategory;
    _incomeTaxMemberId = seed.incomeTaxMemberId;
    _receiptLocalPath = seed.receiptLocalPath;
    if (seed.receiptLocalPath != null) {
      _receiptFile = File(seed.receiptLocalPath!);
    }

    if (seed.exchangeRate != null && seed.exchangeRate != 1.0) {
      _exchangeRateCtrl.text = seed.exchangeRate!.toStringAsFixed(4);
    }

    if (seed.useTotal && seed.totalAmount != null) {
      _totalAmountCtrl.text = seed.totalAmount!.toStringAsFixed(2);
    }

    if (seed.discount != 0) {
      _discountCtrl.text = seed.discount.toStringAsFixed(2);
    }
    if (seed.rounding != 0) {
      _roundingCtrl.text = seed.rounding.toStringAsFixed(2);
    }

    // Items
    for (final item in seed.items) {
      _items.add(_ItemRow(
        id: item.itemId,
        name: item.name,
        qty: item.quantity % 1 == 0
            ? item.quantity.toInt().toString()
            : item.quantity.toStringAsFixed(2),
        price: item.unitPrice.toStringAsFixed(2),
      ));
    }
    if (_items.isEmpty && !seed.useTotal) _addItem();

    // Taxes
    for (final tax in seed.taxes) {
      _taxes.add(_TaxRow(
        id: tax.taxId,
        name: tax.name,
        rate: tax.rate.toStringAsFixed(2),
      ));
    }

    // Splits — will be reconciled against _members once loaded
    _paidByMemberId = seed.paidByMemberId;
  }

  // ── Member loading ──────────────────────────────────────────────────────────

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
          myMemberId = (m['member_id'] as String).replaceAll(' ', '');
        }
      }

      final seed = widget.editSeed;
      final splits = list.map((m) {
        final memberId = (m['member_id'] as String).replaceAll(' ', '');
        final displayName = m['display_name'] as String? ?? 'Unknown';

        // In edit mode, restore existing split amounts from the seed
        if (seed != null) {
          final existing =
              seed.splits.where((s) => s.memberId == memberId).firstOrNull;
          final amount =
              existing != null ? existing.amountOwed.toStringAsFixed(2) : '';
          final member = _SplitMember(
            memberId: memberId,
            displayName: displayName,
            amount: amount,
            included: existing != null,
          );
          return member;
        }

        return _SplitMember(memberId: memberId, displayName: displayName);
      }).toList();

      if (mounted) {
        setState(() {
          _members = list;
          _paidByMemberId ??= (myMemberId ??
                  (list.isNotEmpty ? list[0]['member_id'] as String : null))
              ?.replaceAll(' ', '');
          _incomeTaxMemberId ??= _paidByMemberId;
          _splits = splits;
          _loadingMembers = false;
        });
        _syncItemControllers();

        // In edit mode, restore per-item assignments to split members
        if (seed != null) {
          _restoreItemAssignments(seed);
        } else {
          _recalcSplits();
        }
      }
    } catch (_) {
      if (mounted) setState(() => _loadingMembers = false);
    }
  }

  /// After splits and items are both ready, populate item assignment controllers
  /// from the seed data.
  void _restoreItemAssignments(ExpenseEditSeed seed) {
    for (final s in _splits) {
      for (final item in _items) {
        final seedSplit =
            seed.splits.where((ss) => ss.memberId == s.memberId).firstOrNull;
        final qty = seedSplit?.itemAssignments[item.id] ?? 0.0;
        s.itemAssignments[item.id] = TextEditingController(
          text: qty > 0
              ? (qty % 1 == 0 ? qty.toInt().toString() : qty.toStringAsFixed(2))
              : '',
        );
      }
    }
    setState(() {});
  }

  void _syncItemControllers() {
    for (final s in _splits) {
      for (final item in _items) {
        if (!s.itemAssignments.containsKey(item.id)) {
          s.itemAssignments[item.id] = TextEditingController();
        }
      }
    }
  }

  // ── Item/Tax helpers ────────────────────────────────────────────────────────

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
      for (final s in _splits) s.itemAssignments.remove(id);
    });
  }

  void _addTax() => setState(() => _taxes.add(_TaxRow(id: _uuid.v4())));

  void _removeTax(int i) {
    _taxes[i].dispose();
    setState(() => _taxes.removeAt(i));
  }

  // ── Split Calculation ───────────────────────────────────────────────────────

  void _recalcSplits() {
    if (_splitMethod == 'equal') {
      final included = _splits.where((s) => s.included).toList();
      if (included.isEmpty) return;
      final perHead = _grandTotal / included.length;
      for (final s in _splits) {
        s.amountCtrl.text = s.included ? perHead.toStringAsFixed(2) : '';
      }
    } else if (_splitMethod == 'item' && !_useTotal) {
      double calculatedSubtotalSum = 0;
      Map<String, double> memberItemSubtotals = {};
      for (final s in _splits) memberItemSubtotals[s.memberId] = 0.0;
      for (final item in _items) {
        final itemPrice = double.tryParse(item.priceCtrl.text) ?? 0.0;
        for (final s in _splits) {
          final assignedQty =
              double.tryParse(s.itemAssignments[item.id]?.text ?? '') ?? 0.0;
          final cost = assignedQty * itemPrice;
          memberItemSubtotals[s.memberId] =
              (memberItemSubtotals[s.memberId] ?? 0.0) + cost;
          calculatedSubtotalSum += cost;
        }
      }
      for (final s in _splits) {
        if (calculatedSubtotalSum > 0) {
          final ratio =
              memberItemSubtotals[s.memberId]! / calculatedSubtotalSum;
          s.amountCtrl.text = (ratio * _grandTotal).toStringAsFixed(2);
        } else {
          s.amountCtrl.text = '';
        }
      }
    }
    if (mounted) setState(() {});
  }

  // ── Navigation ──────────────────────────────────────────────────────────────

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
      widget.isEditing ? _update() : _insert();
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

  // ── Validation ──────────────────────────────────────────────────────────────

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

    for (final tax in _taxes) {
      if (tax.nameCtrl.text.trim().isEmpty) {
        tax.nameError = 'Tax name required';
        valid = false;
      } else {
        tax.nameError = null;
      }
      final rateVal = double.tryParse(tax.rateCtrl.text) ?? 0;
      if (tax.rateCtrl.text.trim().isEmpty || rateVal <= 0) {
        tax.rateError = 'Rate required';
        valid = false;
      } else {
        tax.rateError = null;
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
        if (s.included)
          totalAssigned += double.tryParse(s.amountCtrl.text) ?? 0;
      }
      final diff = _grandTotal - totalAssigned;
      if (diff.abs() > 0.02) {
        _generalError = diff > 0
            ? '$_currency ${diff.toStringAsFixed(2)} left to assign'
            : '$_currency ${(-diff).toStringAsFixed(2)} too much assigned';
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
        final diff = targetQty - inputQtySum;
        if (diff.abs() > 0.001) {
          String fmt(double v) =>
              v % 1 == 0 ? v.toInt().toString() : v.toStringAsFixed(2);
          _itemSumErrors[item.id] = diff > 0
              ? '${fmt(diff)} more to assign'
              : '${fmt(-diff)} too many assigned';
          valid = false;
        }
      }
    }

    setState(() {});
    return valid;
  }

  // ── Insert (add mode) ───────────────────────────────────────────────────────

  Future<void> _insert() async {
    setState(() {
      _saving = true;
      _generalError = null;
    });
    try {
      final expenseId = _uuid.v4();
      await _writeExpense(expenseId);
      if (mounted) {
        Navigator.pop(context);
        widget.onSaved();
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _generalError = 'Save failed. Please try again.';
        });
      }
    }
  }

  // ── Update (edit mode) ──────────────────────────────────────────────────────
  //
  // Strategy: delete all child rows for the existing expense_id, then re-insert
  // everything fresh. This avoids partial-update complexity while remaining safe
  // (the expense row itself is updated in-place to preserve any FK references
  // from other tables such as payment or activity).

  Future<void> _update() async {
    setState(() {
      _saving = true;
      _generalError = null;
    });
    try {
      final expenseId = widget.editSeed!.expenseId;
      final exchangeRate = _exchangeRate;
      final totalAmount = _round2(_grandTotal);
      final convertedAmount =
          _isSameCurrency ? totalAmount : _round2(_grandTotal * exchangeRate);

      // Update the parent expense row in-place
      await _client.from('expense').update({
        'date': _date.toUtc().toIso8601String(),
        'description': _descCtrl.text.trim(),
        'category': _category,
        'total_amount': totalAmount,
        'currency': _currency,
        'converted_amount': convertedAmount,
        'exchange_rate': exchangeRate,
        'split_method': _splitMethod,
        'paid_by': _paidByMemberId,
        'income_tax_category': _incomeTaxCategory,
        'income_tax_member_id': _incomeTaxMemberId,
      }).eq('expense_id', expenseId);

      // Wipe and re-insert child rows
      await Future.wait([
        _client.from('item').delete().eq('expense_id', expenseId),
        _client.from('tax').delete().eq('expense_id', expenseId),
        _client.from('split').delete().eq('expense_id', expenseId),
        _client.from('receipt').delete().eq('expense_id', expenseId),
      ]);

      await _writeChildren(expenseId);

      if (mounted) {
        Navigator.pop(context);
        widget.onSaved();
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _generalError = 'Update failed. Please try again.';
        });
      }
    }
  }

  // ── Shared write helpers ────────────────────────────────────────────────────

  /// Writes a brand-new expense row then all child rows.
  Future<void> _writeExpense(String expenseId) async {
    final exchangeRate = _exchangeRate;
    final totalAmount = _round2(_grandTotal);
    final convertedAmount =
        _isSameCurrency ? totalAmount : _round2(_grandTotal * exchangeRate);

    await _client.from('expense').insert({
      'expense_id': expenseId,
      'group_id': widget.groupId,
      'date': _date.toUtc().toIso8601String(),
      'description': _descCtrl.text.trim(),
      'category': _category,
      'total_amount': totalAmount,
      'currency': _currency,
      'converted_amount': convertedAmount,
      'exchange_rate': exchangeRate,
      'split_method': _splitMethod,
      'paid_by': _paidByMemberId,
      if (_incomeTaxCategory != null) 'income_tax_category': _incomeTaxCategory,
      if (_incomeTaxMemberId != null)
        'income_tax_member_id': _incomeTaxMemberId,
    });

    await _writeChildren(expenseId);
  }

  /// Writes items, taxes, splits and receipt for a given expense_id.
  /// Used both by [_insert] (via [_writeExpense]) and [_update].
  Future<void> _writeChildren(String expenseId) async {
    final exchangeRate = _exchangeRate;

    // Items
    if (!_useTotal) {
      for (final item in _items) {
        final unitPrice = _round2(double.tryParse(item.priceCtrl.text) ?? 0.0);
        final convertedPrice =
            _isSameCurrency ? unitPrice : _round2(unitPrice * exchangeRate);
        await _client.from('item').insert({
          'item_id': item.id,
          'expense_id': expenseId,
          'item_name': item.nameCtrl.text.trim(),
          'quantity': (double.tryParse(item.qtyCtrl.text) ?? 0.0).toInt(),
          'unit_price': unitPrice,
          'converted_price': convertedPrice,
        });
      }
    }

    // Taxes
    for (final tax in _taxes) {
      final taxId = _uuid.v4();
      final rate = double.tryParse(tax.rateCtrl.text) ?? 0.0;
      final taxAmount = _round2(_itemsSubtotal * rate / 100);
      final convertedTaxAmt =
          _isSameCurrency ? taxAmount : _round2(taxAmount * exchangeRate);
      await _client.from('tax').insert({
        'tax_id': taxId,
        'expense_id': expenseId,
        'tax_name': tax.nameCtrl.text.trim(),
        'tax_rate': rate,
        'tax_amount': taxAmount,
        'converted_tax_amt': convertedTaxAmt,
      });
    }

    // Splits
    for (final split in _splits) {
      if (_splitMethod == 'equal' || _splitMethod == 'amount') {
        if (split.included) {
          final amountOwed =
              _round2(double.tryParse(split.amountCtrl.text) ?? 0.0);
          final convertedAmtOwed =
              _isSameCurrency ? amountOwed : _round2(amountOwed * exchangeRate);
          await _client.from('split').insert({
            'split_id': _uuid.v4(),
            'expense_id': expenseId,
            'debtor_id': split.memberId,
            'creditor_id': _paidByMemberId,
            'amount_owed': amountOwed,
            'converted_amt_owed': convertedAmtOwed,
          });
        }
      } else if (_splitMethod == 'item' && !_useTotal) {
        final dynamicShare =
            _round2(double.tryParse(split.amountCtrl.text) ?? 0.0);
        if (dynamicShare > 0) {
          final convertedAmtOwed = _isSameCurrency
              ? dynamicShare
              : _round2(dynamicShare * exchangeRate);
          await _client.from('split').insert({
            'split_id': _uuid.v4(),
            'expense_id': expenseId,
            'debtor_id': split.memberId,
            'creditor_id': _paidByMemberId,
            'amount_owed': dynamicShare,
            'converted_amt_owed': convertedAmtOwed,
          });
        }
      }
    }

    // Receipt
    if (_receiptLocalPath != null && _receiptFile != null) {
      final receiptId = _uuid.v4();
      final fileExt = _receiptLocalPath!.split('.').last.toLowerCase();
      final storagePath = 'receipts/$expenseId/$receiptId.$fileExt';

      String? onlinePath;
      try {
        final bytes = await _receiptFile!.readAsBytes();
        await _client.storage.from('receipts').uploadBinary(
              storagePath,
              bytes,
              fileOptions:
                  FileOptions(contentType: 'image/$fileExt', upsert: false),
            );
        onlinePath = storagePath;
      } catch (_) {
        // Upload failed — still save locally
      }

      await _client.from('receipt').insert({
        'receipt_id': receiptId,
        'expense_id': expenseId,
        'local_path': _receiptLocalPath,
        'online_path': onlinePath,
      });
    }
  }

  // ── Misc handlers ────────────────────────────────────────────────────────────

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

  Future<void> _fetchExchangeRateFromBnm() async {
    if (_isSameCurrency || _fetchingRate) return;
    setState(() => _fetchingRate = true);
    try {
      double rate;
      if (widget.baseCurrency == 'MYR') {
        rate = await CurrencyApi.fetchMiddleRate(
          currencyCode: _currency,
          date: _date,
        );
      } else {
        rate = await CurrencyApi.fetchCrossRate(
          fromCurrency: _currency,
          toCurrency: widget.baseCurrency,
          date: _date,
        );
      }
      if (mounted) {
        setState(() => _exchangeRateCtrl.text = rate.toStringAsFixed(4));
        _recalcSplits();
      }
    } on CurrencyApiException catch (e) {
      _showRateFetchMessage(e.message);
    } catch (_) {
      _showRateFetchMessage(
          'Something went wrong fetching the rate. Please try again.');
    } finally {
      if (mounted) setState(() => _fetchingRate = false);
    }
  }

  void _showRateFetchMessage(String message) {
    debugPrint('[BNM exchange rate] $message');
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), duration: const Duration(seconds: 6)),
    );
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

  // ── Build ────────────────────────────────────────────────────────────────────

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
                      isEditing: widget.isEditing,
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
                      isEditing: widget.isEditing,
                      onBack: _goBack,
                      onNext: _goNext,
                      isLast: false,
                      error: (_step == 1 && _splitMethod != 'amount')
                          ? _generalError
                          : null,
                      onClose: () => Navigator.pop(context),
                      child: _buildStep2(),
                    ),
                    _WizardCard(
                      step: 2,
                      title: 'Income Tax Relief',
                      stepLabel: 'Step 3',
                      isEditing: widget.isEditing,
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
                isEditing: widget.isEditing,
                onBack: _step > 0 ? _goBack : null,
                onNext: _goNext,
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ── Step 1 ───────────────────────────────────────────────────────────────────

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
        _FieldLabel(
          'Currency & Rate',
          hint: _isSameCurrency
              ? null
              : '(1 $_currency = ? ${widget.baseCurrency})',
        ),
        _Pad(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 88,
                child: _Dropdown<String>(
                  value: _currency,
                  items: _kCurrencies,
                  labelOf: (v) => v,
                  onChanged: (v) {
                    setState(() {
                      _currency = v!;
                      _exchangeRateCtrl.clear();
                    });
                    _recalcSplits();
                  },
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _Field(
                  controller: _exchangeRateCtrl,
                  hint: _isSameCurrency ? '1.0000' : 'e.g. 4.06',
                  enabled: !_isSameCurrency,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d*'))
                  ],
                  onChanged: (_) {
                    setState(() {});
                    _recalcSplits();
                  },
                ),
              ),
              const SizedBox(width: 8),
              GestureDetector(
                onTap: (_isSameCurrency || _fetchingRate)
                    ? null
                    : _fetchExchangeRateFromBnm,
                child: Container(
                  width: 44,
                  height: 44,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: _isSameCurrency
                        ? AppColors.surfaceVariant
                        : AppColors.charcoal,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: _fetchingRate
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: Colors.white),
                        )
                      : Icon(
                          Icons.sync_rounded,
                          size: 20,
                          color: _isSameCurrency
                              ? AppColors.textHint
                              : Colors.white,
                        ),
                ),
              ),
            ],
          ),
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
              attemptedValidation: _attemptedStep1,
              onChanged: () {
                if (_attemptedStep1) _validateStep1();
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
          convertedGrandTotal:
              _isSameCurrency ? null : _grandTotal * _exchangeRate,
          baseCurrency: _isSameCurrency ? null : widget.baseCurrency,
        ),
        const SizedBox(height: 8),
      ],
    );
  }

  // ── Step 2 ───────────────────────────────────────────────────────────────────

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
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: (_attemptedStep2 && _paidByError != null)
                        ? AppColors.error
                        : AppColors.border,
                    width:
                        (_attemptedStep2 && _paidByError != null) ? 1.5 : 1.0,
                  ),
                ),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    value: _paidByMemberId,
                    isExpanded: true,
                    dropdownColor: AppColors.surface,
                    style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        color: AppColors.textPrimary),
                    icon: const Icon(Icons.keyboard_arrow_down_rounded,
                        size: 18, color: AppColors.textSecondary),
                    items: _members.map((m) {
                      return DropdownMenuItem<String>(
                        value: m['member_id'] as String,
                        child: Text(m['display_name'] as String? ?? 'Unknown',
                            overflow: TextOverflow.ellipsis),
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
                  ),
                ),
              ),
              if (_attemptedStep2 && _paidByError != null)
                Padding(
                  padding: const EdgeInsets.only(left: 6, top: 4),
                  child: Text(
                    _paidByError!,
                    style: const TextStyle(
                        fontSize: 11,
                        color: AppColors.error,
                        fontWeight: FontWeight.w500),
                  ),
                ),
            ],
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
              color: const Color(0xFFE8F5E9),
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
                        setState(() {
                          _splits[i].included = val;
                          if (!val && _splitMethod == 'amount') {
                            _splits[i].amountCtrl.text = '';
                          }
                        });
                        _recalcSplits();
                      },
                      onAmountChanged: () {
                        setState(() {});
                        if (_attemptedStep2) _validateStep2();
                      },
                      baseCurrency:
                          _isSameCurrency ? null : widget.baseCurrency,
                      exchangeRate: _exchangeRate,
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (_splitMethod == 'amount' &&
              _attemptedStep2 &&
              _generalError != null)
            _Pad(
              child: Padding(
                padding: const EdgeInsets.only(top: 6),
                child: _ErrorBanner(message: _generalError!),
              ),
            ),
        ],
        const SizedBox(height: 12),
      ],
    );
  }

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
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              '$_currency ${s.amountCtrl.text.isEmpty ? "0.00" : s.amountCtrl.text}',
                              style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13),
                            ),
                            if (!_isSameCurrency)
                              Text(
                                '≈ ${widget.baseCurrency} ${((double.tryParse(s.amountCtrl.text) ?? 0) * _exchangeRate).toStringAsFixed(2)}',
                                style: TextStyle(
                                    color: Colors.white.withValues(alpha: 0.6),
                                    fontSize: 10),
                              ),
                          ],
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

  // ── Step 3 ───────────────────────────────────────────────────────────────────

  Widget _buildStep3() {
    final bool taxCategoryChosen = _incomeTaxCategory != null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _FieldLabel('Income Tax Relief Category'),
        _Pad(
          child: _TaxReliefPickerField(
            selectedCode: _incomeTaxCategory,
            onChanged: (code) => setState(() {
              _incomeTaxCategory = code;
              if (code == null) _incomeTaxMemberId = null;
            }),
          ),
        ),
        _FieldLabel('Claimed Under'),
        _Pad(
          child: Opacity(
            opacity: taxCategoryChosen ? 1.0 : 0.38,
            child: AbsorbPointer(
              absorbing: !taxCategoryChosen,
              child: _members.isEmpty
                  ? _Tile(
                      child: Text('No members in this group.',
                          style: TextStyle(
                              fontSize: 13, color: AppColors.textHint)),
                    )
                  : _Dropdown<String>(
                      value: taxCategoryChosen ? _incomeTaxMemberId : null,
                      hint: taxCategoryChosen
                          ? 'Select Member (Optional)'
                          : 'Select a category first',
                      items: _members
                          .map((m) => m['member_id'] as String)
                          .toList(),
                      labelOf: (v) {
                        final m = _members.firstWhere(
                            (m) => m['member_id'] == v,
                            orElse: () => {'display_name': v});
                        return m['display_name'] as String? ?? v;
                      },
                      onChanged: (v) => setState(() => _incomeTaxMemberId = v),
                      nullable: true,
                    ),
            ),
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

// ── Wizard Card Shell ─────────────────────────────────────────────────────────

class _WizardCard extends StatelessWidget {
  final int step;
  final String stepLabel;
  final String title;
  final bool isEditing;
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
    required this.isEditing,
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
                Row(
                  children: [
                    Text(
                      stepLabel.toUpperCase(),
                      style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: AppColors.primary,
                          letterSpacing: 0.8),
                    ),
                    if (isEditing) ...[
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(
                          color: AppColors.primary.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: const Text(
                          'EDITING',
                          style: TextStyle(
                              fontSize: 9,
                              fontWeight: FontWeight.w800,
                              color: AppColors.primary,
                              letterSpacing: 0.6),
                        ),
                      ),
                    ],
                  ],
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

// ── Bottom Nav Bar ────────────────────────────────────────────────────────────

class _BottomNavBar extends StatelessWidget {
  final int step;
  final bool isLast;
  final bool saving;
  final bool isEditing;
  final VoidCallback? onBack;
  final VoidCallback onNext;

  const _BottomNavBar({
    required this.step,
    required this.isLast,
    required this.saving,
    required this.isEditing,
    this.onBack,
    required this.onNext,
  });

  @override
  Widget build(BuildContext context) {
    final saveLabel = isEditing ? 'Save Changes' : 'Save Record';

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
                    : AppColors.surfaceVariant.withValues(alpha: 0.4),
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
                          isLast ? saveLabel : 'Continue',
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

// ── Section Divider ───────────────────────────────────────────────────────────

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

// ── Step Progress Dots ────────────────────────────────────────────────────────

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

// ── Mode Chip ─────────────────────────────────────────────────────────────────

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

// ── Item Row Widget ───────────────────────────────────────────────────────────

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
                          color: AppColors.error.withValues(alpha: 0.10),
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

// ── Tax Row Widget ────────────────────────────────────────────────────────────

class _TaxRowWidget extends StatelessWidget {
  final _TaxRow row;
  final double baseAmount;
  final VoidCallback onRemove;
  final VoidCallback onChanged;
  final bool attemptedValidation;

  const _TaxRowWidget({
    required this.row,
    required this.baseAmount,
    required this.onRemove,
    required this.onChanged,
    this.attemptedValidation = false,
  });

  @override
  Widget build(BuildContext context) {
    final rate = double.tryParse(row.rateCtrl.text) ?? 0.0;
    final taxAmt = baseAmount * rate / 100;
    final hasNameError = attemptedValidation && row.nameError != null;
    final hasRateError = attemptedValidation && row.rateError != null;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 2, 16, 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Expanded(
              flex: 4,
              child: _InlineField(
                controller: row.nameCtrl,
                hint: 'e.g. SST',
                hasError: hasNameError,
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
                hasError: hasRateError,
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
                    color: AppColors.error.withValues(alpha: 0.10),
                    shape: BoxShape.circle),
                child: const Icon(Icons.remove_rounded,
                    size: 13, color: AppColors.error),
              ),
            ),
          ]),
          if (hasNameError || hasRateError)
            Padding(
              padding: const EdgeInsets.only(left: 4, top: 4, bottom: 2),
              child: Text(
                hasNameError ? row.nameError! : row.rateError!,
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

// ── Totals Block ──────────────────────────────────────────────────────────────

class _TotalsBlock extends StatelessWidget {
  final double itemsSubtotal;
  final double taxesTotal;
  final TextEditingController discountCtrl;
  final TextEditingController roundingCtrl;
  final double grandTotal;
  final String currency;
  final VoidCallback onChanged;
  final double? convertedGrandTotal;
  final String? baseCurrency;

  const _TotalsBlock({
    required this.itemsSubtotal,
    required this.taxesTotal,
    required this.discountCtrl,
    required this.roundingCtrl,
    required this.grandTotal,
    required this.currency,
    required this.onChanged,
    this.convertedGrandTotal,
    this.baseCurrency,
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
            if (convertedGrandTotal != null && baseCurrency != null) ...[
              const SizedBox(height: 6),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('≈ in $baseCurrency',
                      style: const TextStyle(
                          fontSize: 12, color: AppColors.textSecondary)),
                  Text(
                    '$baseCurrency ${convertedGrandTotal!.toStringAsFixed(2)}',
                    style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textSecondary),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

// ── Split Member Tile ─────────────────────────────────────────────────────────

class _SplitMemberTile extends StatelessWidget {
  final _SplitMember split;
  final String splitMethod;
  final String currency;
  final ValueChanged<bool> onToggle;
  final VoidCallback onAmountChanged;
  final String? baseCurrency;
  final double exchangeRate;

  const _SplitMemberTile({
    required this.split,
    required this.splitMethod,
    required this.currency,
    required this.onToggle,
    required this.onAmountChanged,
    this.baseCurrency,
    this.exchangeRate = 1.0,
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
                ? AppColors.primary.withValues(alpha: 0.12)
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
          width: 108,
          child: splitMethod == 'equal'
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      '$currency ${split.amountCtrl.text.isEmpty ? "0.00" : split.amountCtrl.text}',
                      textAlign: TextAlign.right,
                      style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: split.included
                              ? AppColors.textPrimary
                              : AppColors.textHint),
                    ),
                    if (baseCurrency != null && exchangeRate != 1.0)
                      Text(
                        '≈ $baseCurrency ${((double.tryParse(split.amountCtrl.text) ?? 0) * exchangeRate).toStringAsFixed(2)}',
                        textAlign: TextAlign.right,
                        style: TextStyle(
                            fontSize: 10,
                            color: split.included
                                ? AppColors.textSecondary
                                : AppColors.textHint),
                      ),
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    _InlineField(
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
                    if (baseCurrency != null && exchangeRate != 1.0)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          '≈ $baseCurrency ${((double.tryParse(split.amountCtrl.text) ?? 0) * exchangeRate).toStringAsFixed(2)}',
                          textAlign: TextAlign.right,
                          style: TextStyle(
                              fontSize: 10,
                              color: split.included
                                  ? AppColors.textSecondary
                                  : AppColors.textHint),
                        ),
                      ),
                  ],
                ),
        ),
      ]),
    );
  }
}

// ── Receipt Picker ────────────────────────────────────────────────────────────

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
            color: AppColors.primary.withValues(alpha: 0.06),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
                color: AppColors.primary.withValues(alpha: 0.25), width: 1.5),
          ),
          child: Column(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                    color: AppColors.primary.withValues(alpha: 0.12),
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
              color: AppColors.primary.withValues(alpha: 0.10),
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
                color: AppColors.error.withValues(alpha: 0.10),
                shape: BoxShape.circle),
            child: const Icon(Icons.close_rounded,
                size: 14, color: AppColors.error),
          ),
        ),
      ]),
    );
  }
}

// ── Atomic Layout Building Blocks ─────────────────────────────────────────────

class _FieldLabel extends StatelessWidget {
  final String text;
  final String? hint;
  const _FieldLabel(this.text, {this.hint});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 5),
        child: Row(
          children: [
            Text(
              text,
              style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textSecondary,
                  letterSpacing: 0.4),
            ),
            if (hint != null) ...[
              const SizedBox(width: 5),
              Text(
                hint!,
                style: const TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w400,
                    color: AppColors.textSecondary),
              ),
            ],
          ],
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
        color: AppColors.error.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.error.withValues(alpha: 0.25)),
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

// ── Field Widgets ─────────────────────────────────────────────────────────────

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

// ── Tax Relief Picker ─────────────────────────────────────────────────────────

class _TaxReliefPickerField extends StatelessWidget {
  final String? selectedCode;
  final ValueChanged<String?> onChanged;

  const _TaxReliefPickerField({
    required this.selectedCode,
    required this.onChanged,
  });

  String _labelFor(String? code) {
    if (code == null) return 'None / Not Applicable';
    try {
      return _kSelectableTaxRelief
          .firstWhere((e) => e.code == code)
          .label
          .trim();
    } catch (_) {
      return code;
    }
  }

  Future<void> _open(BuildContext context) async {
    final result = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _TaxReliefPickerSheet(selectedCode: selectedCode),
    );
    if (result != null) {
      onChanged(result == _kNoneTaxCode ? null : result);
    }
  }

  @override
  Widget build(BuildContext context) {
    final label = _labelFor(selectedCode);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => _open(context),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.border),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: selectedCode == null
                        ? AppColors.textHint
                        : AppColors.textPrimary,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              const Icon(Icons.keyboard_arrow_down_rounded,
                  size: 18, color: AppColors.textSecondary),
            ],
          ),
        ),
      ),
    );
  }
}

class _TaxReliefPickerSheet extends StatefulWidget {
  final String? selectedCode;
  const _TaxReliefPickerSheet({required this.selectedCode});

  @override
  State<_TaxReliefPickerSheet> createState() => _TaxReliefPickerSheetState();
}

class _TaxReliefPickerSheetState extends State<_TaxReliefPickerSheet> {
  final _searchCtrl = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final query = _query.trim().toLowerCase();
    final isSearching = query.isNotEmpty;
    final matchedLeaves = isSearching
        ? _kSelectableTaxRelief
            .where((e) => e.label.toLowerCase().contains(query))
            .toList()
        : const <_TaxReliefEntry>[];

    return SafeArea(
      top: false,
      child: Container(
        height: MediaQuery.of(context).size.height * 0.82,
        decoration: const BoxDecoration(
          color: AppColors.background,
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
        child: Column(
          children: [
            const SizedBox(height: 10),
            Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: AppColors.border,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 16, 16, 0),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'Tax Relief Category',
                  style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: TextField(
                controller: _searchCtrl,
                autofocus: false,
                onChanged: (v) => setState(() => _query = v),
                style: const TextStyle(fontSize: 13),
                decoration: InputDecoration(
                  hintText: 'Search categories',
                  hintStyle:
                      const TextStyle(fontSize: 13, color: AppColors.textHint),
                  prefixIcon: const Icon(Icons.search_rounded,
                      size: 18, color: AppColors.textSecondary),
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(vertical: 12),
                  filled: true,
                  fillColor: AppColors.surface,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(color: AppColors.border),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(color: AppColors.border),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide:
                        const BorderSide(color: AppColors.charcoal, width: 1.5),
                  ),
                ),
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
                children: [
                  if (!isSearching)
                    _TaxPickerTile(
                      label: 'None / Not Applicable',
                      selected: widget.selectedCode == null,
                      onTap: () => Navigator.pop(context, _kNoneTaxCode),
                    ),
                  if (isSearching && matchedLeaves.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 40),
                      child: Center(
                        child: Text('No matching categories',
                            style: TextStyle(
                                fontSize: 13, color: AppColors.textHint)),
                      ),
                    ),
                  if (isSearching)
                    ...matchedLeaves.map((e) => _TaxPickerTile(
                          label: e.label.trim(),
                          selected: widget.selectedCode == e.code,
                          onTap: () => Navigator.pop(context, e.code),
                        ))
                  else
                    ..._kTaxReliefEntries.map((e) {
                      if (e.isHeader) {
                        return Padding(
                          padding: const EdgeInsets.fromLTRB(10, 16, 10, 6),
                          child: Text(
                            e.label.trim(),
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: AppColors.textSecondary,
                              letterSpacing: 0.4,
                            ),
                          ),
                        );
                      }
                      return _TaxPickerTile(
                        label: e.label.trim(),
                        selected: widget.selectedCode == e.code,
                        onTap: () => Navigator.pop(context, e.code),
                      );
                    }),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TaxPickerTile extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _TaxPickerTile({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 2),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          decoration: BoxDecoration(
            color: selected
                ? AppColors.charcoal.withValues(alpha: 0.06)
                : AppColors.surface,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: selected ? AppColors.charcoal : AppColors.border,
              width: selected ? 1.3 : 1.0,
            ),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
              if (selected)
                const Icon(Icons.check_circle_rounded,
                    size: 18, color: AppColors.charcoal),
            ],
          ),
        ),
      ),
    );
  }
}
