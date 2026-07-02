import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import '../../../data/services/currency_api.dart';
import '../../../models/receipt_scan_result_model.dart';
import '../../../core/theme/app_theme.dart';
import '../widgets/expense_form_widgets.dart';

// ── Edit-mode seed data ────────────────────────────────────────────────────────
//
// Pass an [ExpenseEditSeed] to [AddExpensePage] to open in edit mode.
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

// ── Main Widget ────────────────────────────────────────────────────────────────

/// Full-screen wizard page for adding or editing an expense.
///
/// **Add mode**: push with [Navigator.push] and no [editSeed].
/// **Edit mode**: push with [Navigator.push] and a populated [editSeed] —
/// all fields are pre-filled and the save button calls [_update] instead of
/// [_insert].
///
/// Replacing the former [AddExpenseSheet] bottom-sheet; callers should switch
/// to `Navigator.push(context, MaterialPageRoute(builder: (_) => AddExpensePage(...)))`.
class AddExpensePage extends StatefulWidget {
  final String groupId;
  final String baseCurrency;
  final String entryType; // 'manual' | 'upload' | 'camera'
  final VoidCallback onSaved;

  /// When non-null, the page opens in **edit mode** and pre-fills all fields
  /// from this seed. The save button will call [_update] instead of [_insert].
  final ExpenseEditSeed? editSeed;

  /// When non-null (add mode only), pre-fills Step 1/3 fields from an
  /// already-completed Gemini scan — the caller now does the picking and
  /// scanning itself (on the activity page, before navigating here) rather
  /// than this page doing it. Ignored if [editSeed] is set.
  final ReceiptScanResult? initialScan;

  /// Local path of the image the caller already picked/captured, whether or
  /// not [initialScan] succeeded — this still needs to be attached so
  /// [_writeChildren]'s existing storage-upload logic picks it up on save.
  final String? initialReceiptPath;

  const AddExpensePage({
    super.key,
    required this.groupId,
    required this.baseCurrency,
    required this.entryType,
    required this.onSaved,
    this.editSeed,
    this.initialScan,
    this.initialReceiptPath,
  });

  bool get isEditing => editSeed != null;

  @override
  State<AddExpensePage> createState() => _AddExpensePageState();
}

class _AddExpensePageState extends State<AddExpensePage> {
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
  final List<ExpenseItemRow> _items = [];
  final List<ExpenseTaxRow> _taxes = [];
  final _discountCtrl = TextEditingController();
  final _roundingCtrl = TextEditingController();

  // ── Step 2 State ────────────────────────────────────────────────────────────
  List<Map<String, dynamic>> _members = [];
  bool _loadingMembers = true;
  String? _paidByMemberId;
  String _splitMethod = 'equal';
  List<ExpenseSplitMember> _splits = [];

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
    if (_useTotal) {
      // In enter-subtotal mode the entered value IS the pre-tax subtotal.
      return double.tryParse(_totalAmountCtrl.text) ?? 0;
    }
    return _items.fold(0.0, (sum, r) => sum + r.subtotal);
  }

  /// The stored amount for one tax row — rounded to the cent *here*, once,
  /// so this is the single source of truth both for the live grand total
  /// and for what actually gets written to the `tax` table in
  /// [_writeChildren]. Previously those two call sites each ran
  /// `_itemsSubtotal * rate / 100` independently: [_taxesTotal] summed the
  /// raw (unrounded) amounts while the save path rounded each row before
  /// storing it. With 2+ taxes, "round each then sum" (what's actually in
  /// the `tax` table) can land a cent away from "sum then round once"
  /// (what `total_amount` used to become) — that's where the -0.01 came
  /// from. Routing both through this one method removes the discrepancy
  /// instead of just narrowing it.
  double _taxAmountFor(ExpenseTaxRow tax) {
    final rate = double.tryParse(tax.rateCtrl.text) ?? 0.0;
    return expenseRound2(_itemsSubtotal * rate / 100);
  }

  double get _taxesTotal =>
      _taxes.fold(0.0, (sum, t) => sum + _taxAmountFor(t));

  double get _discount => double.tryParse(_discountCtrl.text) ?? 0;
  double get _rounding => double.tryParse(_roundingCtrl.text) ?? 0;
  double get _grandTotal {
    // Both modes: grand total = subtotal + taxes - discount + rounding.
    return _itemsSubtotal + _taxesTotal - _discount + _rounding;
  }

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
      if (widget.initialReceiptPath != null) {
        _receiptFile = File(widget.initialReceiptPath!);
        _receiptLocalPath = widget.initialReceiptPath;
      }
      if (widget.initialScan != null) {
        _populateFromScan(widget.initialScan!);
      }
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
      _items.add(ExpenseItemRow(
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
      _taxes.add(ExpenseTaxRow(
        id: tax.taxId,
        name: tax.name,
        rate: _formatRate(tax.rate),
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
          final member = ExpenseSplitMember(
            memberId: memberId,
            displayName: displayName,
            amount: amount,
            included: existing != null,
          );
          return member;
        }

        return ExpenseSplitMember(memberId: memberId, displayName: displayName);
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
      _items.add(ExpenseItemRow(id: _uuid.v4()));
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

  void _addTax() => setState(() => _taxes.add(ExpenseTaxRow(id: _uuid.v4())));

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
    } catch (e, st) {
      _logSaveError('insert', e, st);
      if (mounted) {
        setState(() {
          _saving = false;
          _generalError = _saveErrorMessage('Save');
        });
      }
    }
  }

  // ── Update (edit mode) ──────────────────────────────────────────────────────

  Future<void> _update() async {
    setState(() {
      _saving = true;
      _generalError = null;
    });
    try {
      final expenseId = widget.editSeed!.expenseId;
      final exchangeRate = _exchangeRate;
      final totalAmount = expenseRound2(_grandTotal);
      final convertedAmount = _isSameCurrency
          ? totalAmount
          : expenseRound2(_grandTotal * exchangeRate);
      final myrAmount = await _computeMyrAmount(
        totalAmount: totalAmount,
        convertedAmount: convertedAmount,
      );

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
        'discount': expenseRound2(_discount),
        'rounding': expenseRound2(_rounding),
        'income_tax_category': _incomeTaxCategory,
        'income_tax_member_id': _incomeTaxMemberId,
        'myr_amount': myrAmount,
      }).eq('expense_id', expenseId);

      // Wipe and re-insert child rows.
      // item_assignment has no direct expense_id column (its PK is
      // item_id + member_id), so first look up which item_ids belong to
      // this expense, then delete their assignment rows before the items
      // themselves are deleted — otherwise we'd hit the item_assignment →
      // item foreign-key constraint.
      final existingItemRows = await _client
          .from('item')
          .select('item_id')
          .eq('expense_id', expenseId);
      final existingItemIds =
          List<Map<String, dynamic>>.from(existingItemRows as List)
              .map((r) => r['item_id'] as String)
              .toList();
      if (existingItemIds.isNotEmpty) {
        await _client
            .from('item_assignment')
            .delete()
            .inFilter('item_id', existingItemIds);
      }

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
    } catch (e, st) {
      _logSaveError('update', e, st);
      if (mounted) {
        setState(() {
          _saving = false;
          _generalError = _saveErrorMessage('Update');
        });
      }
    }
  }

  // ── Save error reporting ────────────────────────────────────────────────────

  /// Always logs the *real* exception to the terminal — PostgrestException's
  /// message/code/details/hint specifically, since those are what actually
  /// point at the broken column/constraint/RLS policy, plus the stack trace.
  /// Previously this was swallowed entirely into a generic "Save failed."
  /// with nothing printed anywhere.
  void _logSaveError(String op, Object e, StackTrace st) {
    if (e is PostgrestException) {
      debugPrint('[expense_sheet] $op failed — PostgrestException: '
          'message="${e.message}", code=${e.code}, '
          'details=${e.details}, hint=${e.hint}');
    } else {
      debugPrint('[expense_sheet] $op failed: $e');
    }
    debugPrint('[expense_sheet] $op stack trace:\n$st');
  }

  /// The app's UI only ever shows this generic message — raw Supabase
  /// errors (column names, constraint names, error codes) aren't something
  /// to show end users, in debug builds or otherwise. [_logSaveError]
  /// above is where the real detail goes, terminal-only.
  String _saveErrorMessage(String verb) => '$verb failed. Please try again.';

  // ── Shared write helpers ────────────────────────────────────────────────────

  Future<void> _writeExpense(String expenseId) async {
    final exchangeRate = _exchangeRate;
    final totalAmount = expenseRound2(_grandTotal);
    final convertedAmount = _isSameCurrency
        ? totalAmount
        : expenseRound2(_grandTotal * exchangeRate);
    final myrAmount = await _computeMyrAmount(
      totalAmount: totalAmount,
      convertedAmount: convertedAmount,
    );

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
      'discount': expenseRound2(_discount),
      'rounding': expenseRound2(_rounding),
      'myr_amount': myrAmount,
      if (_incomeTaxCategory != null) 'income_tax_category': _incomeTaxCategory,
      if (_incomeTaxMemberId != null)
        'income_tax_member_id': _incomeTaxMemberId,
    });

    await _writeChildren(expenseId);
  }

  Future<void> _writeChildren(String expenseId) async {
    final exchangeRate = _exchangeRate;

    // Items
    if (!_useTotal) {
      for (final item in _items) {
        final unitPrice =
            expenseRound2(double.tryParse(item.priceCtrl.text) ?? 0.0);
        final convertedPrice = _isSameCurrency
            ? unitPrice
            : expenseRound2(unitPrice * exchangeRate);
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
      // `rate` is the percentage form (10 for 10%) — what rateCtrl holds
      // and what _taxAmountFor's live calc divides by 100 to use. The
      // `tax_rate` column is numeric(5,4): a decimal-fraction rate
      // (0.1000 for 10%), max magnitude <10. Writing the raw percentage
      // straight in (as this line always did, pre-scan-feature too) only
      // overflows once a rate hits double digits — that's the 22003.
      final rate = double.tryParse(tax.rateCtrl.text) ?? 0.0;
      final taxAmount = _taxAmountFor(tax);
      final convertedTaxAmt =
          _isSameCurrency ? taxAmount : expenseRound2(taxAmount * exchangeRate);
      await _client.from('tax').insert({
        'tax_id': taxId,
        'expense_id': expenseId,
        'tax_name': tax.nameCtrl.text.trim(),
        'tax_rate': rate / 100,
        'tax_amount': taxAmount,
        'converted_tax_amt': convertedTaxAmt,
      });
    }

    // Splits
    for (final split in _splits) {
      if (_splitMethod == 'equal' || _splitMethod == 'amount') {
        if (split.included) {
          final amountOwed =
              expenseRound2(double.tryParse(split.amountCtrl.text) ?? 0.0);
          final convertedAmtOwed = _isSameCurrency
              ? amountOwed
              : expenseRound2(amountOwed * exchangeRate);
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
            expenseRound2(double.tryParse(split.amountCtrl.text) ?? 0.0);
        if (dynamicShare > 0) {
          final convertedAmtOwed = _isSameCurrency
              ? dynamicShare
              : expenseRound2(dynamicShare * exchangeRate);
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

    // Item assignments — only relevant when splitting by item.
    // One row per (item, member) pair with a positive assigned quantity;
    // item_assignment.quantity_assigned has a CHECK (> 0), so zero/blank
    // assignments are skipped rather than inserted.
    if (_splitMethod == 'item' && !_useTotal) {
      for (final item in _items) {
        for (final split in _splits) {
          final assignedQty =
              double.tryParse(split.itemAssignments[item.id]?.text ?? '') ??
                  0.0;
          if (assignedQty > 0) {
            await _client.from('item_assignment').insert({
              'item_id': item.id,
              'member_id': split.memberId,
              'quantity_assigned': assignedQty,
            });
          }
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

  // ── MYR amount ───────────────────────────────────────────────────────────────

  /// Returns the expense total normalised to MYR for tax relief aggregation.
  ///
  ///   1. Expense currency is MYR              → totalAmount (exact)
  ///   2. Group base currency is MYR           → convertedAmount (already MYR)
  ///   3. Neither is MYR                       → fetch currency → MYR middle
  ///                                             rate from BNM; falls back to
  ///                                             0.00 if unavailable so the
  ///                                             save is never blocked.
  Future<double> _computeMyrAmount({
    required double totalAmount,
    required double convertedAmount,
  }) async {
    if (_currency == 'MYR') return totalAmount;
    if (widget.baseCurrency == 'MYR') return convertedAmount;

    // Case 3 — group base is also non-MYR; need a separate currency → MYR rate.
    try {
      final myrRate = await CurrencyApi.fetchMiddleRate(
        currencyCode: _currency,
        date: _date,
      );
      return expenseRound2(totalAmount * myrRate);
    } catch (e) {
      debugPrint('[expense_sheet] MYR rate fetch failed: $e. myr_amount = 0');
      return 0.0;
    }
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

  // ── AI receipt scan result (populated by the caller) ────────────────────────

  /// Formats a tax rate for display: whole numbers show with no decimal
  /// point ("6" not "6.00"), and otherwise trailing zeros are trimmed
  /// ("6.15" not "6.1500"). Capped at 2dp — the `tax_rate` column is
  /// numeric(5,4) *as a fraction* (0.1234 max), which is exactly 2dp once
  /// converted to the percentage form this field displays (0.1234 → 12.34).
  /// Anything past 2dp can never survive the save regardless of how much
  /// client-side precision this method keeps, so there's no point holding
  /// more (this used to keep 6dp "for headroom" — headroom that the column
  /// itself doesn't have).
  String _formatRate(double value) {
    var s = value.toStringAsFixed(2);
    if (s.contains('.')) {
      s = s.replaceFirst(RegExp(r'0+$'), '');
      s = s.replaceFirst(RegExp(r'\.$'), '');
    }
    return s;
  }

  /// Prefills fields from a scan completed *before* this page was pushed
  /// (see [AddExpensePage.initialScan]). Runs during initState, before the
  /// first build — so, like [_populateFromSeed], it mutates fields directly
  /// rather than going through setState.
  void _populateFromScan(ReceiptScanResult r) {
    _mapScanResultOntoState(r);
  }

  /// Maps a [ReceiptScanResult] onto the wizard's local state. No setState
  /// call — this only ever runs from [_populateFromScan] during initState,
  /// before the first build.
  ///
  /// Two subtleties worth knowing:
  ///  - [ExpenseTaxRow] only stores a percentage `rate`, not a fixed
  ///    amount — the amount is derived via [_taxAmountFor], always from
  ///    whatever rate is currently in the field, so `tax_amount` is
  ///    internally consistent with the stored rate by construction. If
  ///    Gemini didn't return `tax_rate`, this back-calculates one from
  ///    `tax_amount ÷ pre-tax subtotal`, capped at 2dp by [_formatRate]
  ///    (the `tax_rate` DB column can't hold more anyway — see
  ///    [_formatRate]'s doc). If the receipt's true rate needed more than
  ///    2dp to land on its exact printed cent value, the saved amount can
  ///    be a cent off from the receipt; that's an accepted trade-off of
  ///    the column's precision, not a bug to chase further.
  ///  - Currency/category are only applied if they're valid values from
  ///    [kGroupCurrencies]/[kExpenseCategories] — otherwise the existing
  ///    default is left in place rather than risking a dropdown crash.
  void _mapScanResultOntoState(ReceiptScanResult r) {
    if (r.description.isNotEmpty) _descCtrl.text = r.description;
    if (r.date != null) _date = r.date!;

    final validCurrencies = kGroupCurrencies.map((c) => c.$2).toSet();
    if (validCurrencies.contains(r.currency)) {
      _currency = r.currency;
    }
    if (kExpenseCategories.contains(r.category)) {
      _category = r.category;
    }

    // Pre-tax subtotal — used both to seed the item rows / flat total and
    // to convert Gemini's absolute tax amounts into this form's % rate.
    final itemsSubtotal = r.items.isNotEmpty
        ? r.items.fold<double>(0, (s, i) => s + i.total)
        : null;
    final knownTax = r.taxes.fold<double>(0, (s, t) => s + t.taxAmount);
    final rawBase = r.totalAmount - knownTax + r.discount - r.rounding;
    final preTaxBase = itemsSubtotal ?? (rawBase < 0 ? 0.0 : rawBase);

    for (final row in _items) {
      row.dispose();
    }
    _items.clear();
    if (r.items.isNotEmpty) {
      _useTotal = false;
      for (final item in r.items) {
        _items.add(ExpenseItemRow(
          id: _uuid.v4(),
          name: item.name,
          qty: item.quantity % 1 == 0
              ? item.quantity.toInt().toString()
              : item.quantity.toStringAsFixed(2),
          price: item.price.toStringAsFixed(2),
        ));
      }
    } else {
      _useTotal = true;
      _totalAmountCtrl.text = preTaxBase.toStringAsFixed(2);
    }

    for (final row in _taxes) {
      row.dispose();
    }
    _taxes.clear();
    for (final tax in r.taxes) {
      final rawRatePercent = tax.taxRate != null
          ? tax.taxRate! * 100
          : (preTaxBase > 0 ? (tax.taxAmount / preTaxBase * 100) : 0.0);

      // Sanity clamp: a real combined tax rate on a receipt is never
      // remotely close to 100%. Without this, two things can blow this
      // number up — (a) the division above, if preTaxBase ends up small
      // relative to taxAmount because Gemini's total_amount didn't line
      // up cleanly with items/discount/rounding, or (b) Gemini returning
      // tax_rate as a whole percent ("6") instead of the schema's decimal
      // ("0.06"), which the *100 above then turns into 600. Either one
      // writes a number into `tax_rate` far beyond that column's numeric
      // precision — Postgres rejects it with a 22003 (numeric value out
      // of range), which is what killed the save. Treating an implausible
      // rate as untrustworthy and zeroing it is safer than writing a
      // number that's guaranteed to either overflow or silently corrupt
      // the row.
      final ratePercent = (rawRatePercent.isFinite &&
              rawRatePercent >= 0 &&
              rawRatePercent <= 100)
          ? rawRatePercent
          : 0.0;

      _taxes.add(ExpenseTaxRow(
        id: _uuid.v4(),
        name: tax.taxType,
        // 2dp is the most this column can preserve either way — see
        // _formatRate's doc — while still trimming to display cleanly
        // ("6" instead of "6.00" when it's a whole number).
        rate: _formatRate(ratePercent),
      ));
    }

    _discountCtrl.text = r.discount.toStringAsFixed(2);
    _roundingCtrl.text = r.rounding.toStringAsFixed(2);
    _incomeTaxCategory = r.incomeTaxCategory;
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
    final title = widget.isEditing ? 'Edit Expense' : 'Add Expense';

    return Scaffold(
      backgroundColor: AppColors.background,
      resizeToAvoidBottomInset: true,
      // ── App Bar ────────────────────────────────────────────────────────────
      appBar: AppBar(
        backgroundColor: AppColors.background,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded,
              color: AppColors.textPrimary),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          title,
          style: const TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary),
        ),
        centerTitle: false,
      ),
      // ── Page body ──────────────────────────────────────────────────────────
      body: PageView(
        controller: _pageCtrl,
        physics: const NeverScrollableScrollPhysics(),
        children: [
          ExpenseWizardCard(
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
          ExpenseWizardCard(
            step: 1,
            title: 'Split The Bill',
            stepLabel: 'Step 2',
            isEditing: widget.isEditing,
            onBack: _goBack,
            onNext: _goNext,
            isLast: false,
            error:
                (_step == 1 && _splitMethod != 'amount') ? _generalError : null,
            onClose: () => Navigator.pop(context),
            child: _buildStep2(),
          ),
          ExpenseWizardCard(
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
      // ── Sticky bottom nav bar ──────────────────────────────────────────────
      bottomNavigationBar: ExpenseBottomNavBar(
        step: _step,
        isLast: _step == 2,
        saving: _saving,
        isEditing: widget.isEditing,
        onBack: _step > 0 ? _goBack : null,
        onNext: _goNext,
      ),
    );
  }

  // ── Step 1 ───────────────────────────────────────────────────────────────────

  Widget _buildStep1() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const ExpenseFieldLabel('Description'),
        ExpensePad(
          child: ExpenseField(
            controller: _descCtrl,
            hint: 'e.g. Starbucks Coffee',
            errorText: _attemptedStep1 ? _descError : null,
            onChanged: (_) {
              if (_attemptedStep1) _validateStep1();
            },
          ),
        ),
        const ExpenseFieldLabel('Date & Category'),
        ExpensePad(
          child: Row(children: [
            Expanded(
              child: GestureDetector(
                onTap: _pickDate,
                child: ExpenseTile(
                  child: Row(children: [
                    const Icon(Icons.calendar_today_rounded,
                        size: 14, color: AppColors.textSecondary),
                    const SizedBox(width: 6),
                    Text(
                      '${kExpenseMonths[_date.month - 1]} ${_date.day}',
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
              child: ExpenseDropdown<String>(
                value: _category,
                items: kExpenseCategories,
                labelOf: (v) => v,
                onChanged: (v) => setState(() => _category = v!),
              ),
            ),
          ]),
        ),
        ExpenseFieldLabel(
          'Currency & Rate',
          hint: _isSameCurrency
              ? null
              : '(1 $_currency = ? ${widget.baseCurrency})',
        ),
        ExpensePad(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 88,
                child: ExpenseDropdown<String>(
                  value: _currency,
                  items: kGroupCurrencies.map((c) => c.$2).toList(),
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
                child: ExpenseField(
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
        const ExpenseSectionDivider(),
        ExpensePad(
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
                ExpenseModeChip(
                  label: 'Enter Subtotal',
                  selected: _useTotal,
                  onTap: () {
                    setState(() {
                      _useTotal = true;
                      if (_splitMethod == 'item') _splitMethod = 'equal';
                    });
                    _recalcSplits();
                  },
                ),
                ExpenseModeChip(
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
          const ExpenseFieldLabel('Enter Subtotal'),
          ExpensePad(
            child: ExpenseField(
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
          ExpenseSectionHeader(label: 'ITEMS', onAdd: _addItem),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
            child: Row(children: const [
              Expanded(flex: 4, child: ExpenseColHeader('Item')),
              SizedBox(width: 4),
              SizedBox(width: 40, child: ExpenseColHeader('Qty', center: true)),
              SizedBox(width: 4),
              Expanded(flex: 3, child: ExpenseColHeader('Price', center: true)),
              SizedBox(width: 4),
              Expanded(flex: 3, child: ExpenseColHeader('Sub', center: true)),
              SizedBox(width: 28),
            ]),
          ),
          for (var i = 0; i < _items.length; i++)
            ExpenseItemRowWidget(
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
        const ExpenseSectionDivider(),
        ExpenseSectionHeader(label: 'TAXES', onAdd: _addTax),
        if (_taxes.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
            child: Row(children: const [
              Expanded(flex: 4, child: ExpenseColHeader('Tax Name')),
              SizedBox(width: 4),
              Expanded(
                  flex: 2, child: ExpenseColHeader('Rate %', center: true)),
              SizedBox(width: 4),
              Expanded(
                  flex: 3, child: ExpenseColHeader('Amount', center: true)),
              SizedBox(width: 28),
            ]),
          ),
          for (var i = 0; i < _taxes.length; i++)
            ExpenseTaxRowWidget(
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
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text('No taxes — tap + to add',
                style: TextStyle(fontSize: 12, color: AppColors.textHint)),
          ),
        const SizedBox(height: 14),
        const ExpenseSectionDivider(),
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 16, 16, 4),
          child: Text(
            'BILL SUMMARY',
            style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w700,
                color: AppColors.textSecondary,
                letterSpacing: 1.2),
          ),
        ),
        ExpenseTotalsBlock(
          itemsSubtotal: _itemsSubtotal,
          taxesTotal: _taxesTotal,
          discountCtrl: _discountCtrl,
          roundingCtrl: _roundingCtrl,
          grandTotal: _grandTotal,
          currency: _currency,
          useTotal: _useTotal,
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
        ? kExpenseSplitMethods.where((m) => m != 'item').toList()
        : kExpenseSplitMethods;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const ExpenseFieldLabel('Paid By'),
        ExpensePad(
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
        const ExpenseFieldLabel('Split'),
        ExpensePad(
          child: ExpenseDropdown<String>(
            value: _splitMethod,
            items: filteredSplitMethods,
            labelOf: (v) {
              final idx = kExpenseSplitMethods.indexOf(v);
              return idx >= 0 ? kExpenseSplitMethodLabels[idx] : v;
            },
            onChanged: (v) {
              setState(() => _splitMethod = v!);
              _recalcSplits();
              if (_attemptedStep2) _validateStep2();
            },
          ),
        ),
        const SizedBox(height: 16),
        ExpensePad(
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
          ExpensePad(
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
                    ExpenseSplitMemberTile(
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
            ExpensePad(
              child: Padding(
                padding: const EdgeInsets.only(top: 6),
                child: ExpenseErrorBanner(message: _generalError!),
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
        const ExpenseFieldLabel('Split Summary (per Person)'),
        ExpensePad(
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
        const ExpenseFieldLabel('Income Tax Relief Category'),
        ExpensePad(
          child: TaxReliefPickerField(
            selectedCode: _incomeTaxCategory,
            onChanged: (code) => setState(() {
              _incomeTaxCategory = code;
              if (code == null) _incomeTaxMemberId = null;
            }),
          ),
        ),
        const ExpenseFieldLabel('Claimed Under'),
        ExpensePad(
          child: Opacity(
            opacity: taxCategoryChosen ? 1.0 : 0.38,
            child: AbsorbPointer(
              absorbing: !taxCategoryChosen,
              child: _members.isEmpty
                  ? ExpenseTile(
                      child: Text('No members in this group.',
                          style: TextStyle(
                              fontSize: 13, color: AppColors.textHint)),
                    )
                  : ExpenseDropdown<String>(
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
        const ExpenseFieldLabel('Receipt'),
        ExpensePad(
          child: ExpenseReceiptPicker(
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
