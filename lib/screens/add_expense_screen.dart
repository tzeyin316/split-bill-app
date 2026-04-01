import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../models/expense.dart';
import '../services/database_service.dart';

class AddExpenseScreen extends StatefulWidget {
  final Expense? prefill;
  final List<String> members;

  const AddExpenseScreen({super.key, this.prefill, required this.members});

  @override
  State<AddExpenseScreen> createState() => _AddExpenseScreenState();
}

class _AddExpenseScreenState extends State<AddExpenseScreen> {
  final _formKey = GlobalKey<FormState>();
  final _db = DatabaseService();

  // Controllers
  final _descriptionController = TextEditingController();
  final _categoryController =
      TextEditingController(); // Changed back to Controller
  final _discountController = TextEditingController(text: '0.00');
  final _roundingController = TextEditingController(text: '0.00');
  final _totalAmountController = TextEditingController(text: '0.00');

  // Selection State
  DateTime? _selectedDate;
  String _selectedCurrency = 'MYR';
  String? _incomeTaxCategory;

  List<ItemControllers> _itemRows = [];
  List<TaxControllers> _taxRows = [];

  final List<String> _currencies = ['MYR', 'USD', 'SGD', 'EUR', 'GBP'];

  @override
  void initState() {
    super.initState();
    _initializeData();

    // Listeners for UI refresh (Validation)
    _descriptionController.addListener(() => setState(() {}));
    _categoryController.addListener(() => setState(() {}));
    _totalAmountController.addListener(() => setState(() {}));

    _discountController.addListener(_calculateTotals);
    _roundingController.addListener(_calculateTotals);
  }

  void _initializeData() {
    if (widget.prefill != null) {
      final p = widget.prefill!;
      _descriptionController.text = p.description;
      _categoryController.text = p.category; // Prefill directly from OCR/Data
      _selectedCurrency = _currencies.contains(p.currency) ? p.currency : 'MYR';
      _discountController.text = (p.discount ?? 0).toStringAsFixed(2);
      _roundingController.text = (p.rounding ?? 0).toStringAsFixed(2);
      _incomeTaxCategory =
          (p.incomeTaxCategory == 'null' || p.incomeTaxCategory == null)
          ? null
          : p.incomeTaxCategory;
      try {
        _selectedDate = DateFormat("dd/MM/yyyy").parse(p.date);
      } catch (_) {
        _selectedDate = DateTime.now();
      }
      for (var item in p.items) {
        _addNewItemRow(item: item);
      }
      for (var tax in p.taxes) {
        _addNewTaxRow(tax: tax);
      }
    } else {
      _selectedDate = DateTime.now();
      _addNewItemRow();
    }
    _calculateTotals();
  }

  // ─── Logic ────────────────────────────────────────────────────────────────

  bool get _isFormValid {
    final double? total = double.tryParse(_totalAmountController.text);
    return _descriptionController.text.trim().isNotEmpty &&
        _categoryController.text.trim().isNotEmpty &&
        _selectedDate != null &&
        total != null &&
        total > 0;
  }

  void _calculateTotals() {
    double subtotal = 0;
    for (var row in _itemRows) {
      double q = double.tryParse(row.qty.text) ?? 0;
      double p = double.tryParse(row.price.text) ?? 0;
      double rowTotal = q * p;
      row.total.text = rowTotal.toStringAsFixed(2);
      subtotal += rowTotal;
    }

    double taxesTotal = _taxRows.fold(
      0,
      (sum, row) => sum + (double.tryParse(row.amount.text) ?? 0),
    );
    double disc = double.tryParse(_discountController.text) ?? 0;
    double round = double.tryParse(_roundingController.text) ?? 0;

    _totalAmountController.text = (subtotal + taxesTotal - disc + round)
        .toStringAsFixed(2);
    setState(() {});
  }

  void _onTaxRateChanged(TaxControllers row) {
    double subtotal = _itemRows.fold(
      0,
      (sum, r) => sum + (double.tryParse(r.total.text) ?? 0),
    );
    double rate = double.tryParse(row.rate.text) ?? 0;
    row.amount.text = (subtotal * (rate / 100)).toStringAsFixed(2);
    _calculateTotals();
  }

  void _onTaxAmountChanged(TaxControllers row) {
    double subtotal = _itemRows.fold(
      0,
      (sum, r) => sum + (double.tryParse(r.total.text) ?? 0),
    );
    double amount = double.tryParse(row.amount.text) ?? 0;
    if (subtotal > 0) {
      row.rate.text = ((amount / subtotal) * 100).toStringAsFixed(1);
    }
    _calculateTotals();
  }

  // ─── UI Helpers ────────────────────────────────────────────────────────────

  Widget _label(String text) => Padding(
    padding: const EdgeInsets.only(bottom: 6, top: 4),
    child: Text(
      text,
      style: const TextStyle(
        color: Colors.white70,
        fontSize: 11,
        fontWeight: FontWeight.bold,
      ),
    ),
  );

  Widget _inputField(
    TextEditingController ctrl,
    String hint, {
    bool isNum = false,
    Function(String)? onChanged,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF1C1C1E),
        borderRadius: BorderRadius.circular(8),
      ),
      child: TextField(
        controller: ctrl,
        keyboardType: isNum
            ? const TextInputType.numberWithOptions(decimal: true)
            : TextInputType.text,
        style: const TextStyle(color: Colors.white, fontSize: 13),
        onTap: () {
          if (isNum && (ctrl.text == "0.00" || ctrl.text == "0")) ctrl.clear();
        },
        onChanged: (val) {
          if (onChanged != null) onChanged(val);
          _calculateTotals();
        },
        decoration: InputDecoration(
          hintText: hint,
          hintStyle: const TextStyle(color: Colors.white24),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 12,
          ),
          border: InputBorder.none,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        title: const Text("Expense Details"),
        backgroundColor: Colors.black,
        elevation: 0,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _label("DESCRIPTION *"),
              _inputField(_descriptionController, "e.g. Starbucks Coffee"),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [_label("DATE *"), _datePickerTile()],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _label("CURRENCY *"),
                        _buildCurrencyDropdown(),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              _label("CATEGORY *"),
              _inputField(_categoryController, "e.g. Food, Medical, etc."),
              const Divider(color: Colors.white10, height: 40),

              _sectionHeader("Items", onAdd: _addNewItemRow),
              ..._itemRows.asMap().entries.map(
                (e) => _buildItemRow(e.key, e.value),
              ),

              const SizedBox(height: 20),
              _sectionHeader("Taxes", onAdd: _addNewTaxRow),
              ..._taxRows.asMap().entries.map(
                (e) => _buildTaxRow(e.key, e.value),
              ),

              const SizedBox(height: 20),
              _label("ADJUSTMENTS"),
              _buildAdjustmentsCard(),

              const SizedBox(height: 16),
              _label("LHDN TAX RELIEF (MALAYSIA)"),
              _buildTaxReliefSelector(),
              const SizedBox(height: 120),
            ],
          ),
        ),
      ),
      bottomSheet: _buildSaveBar(),
    );
  }

  Widget _buildItemRow(int index, ItemControllers row) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Expanded(flex: 3, child: _inputField(row.name, "Item name")),
          const SizedBox(width: 4),
          Expanded(flex: 1, child: _inputField(row.qty, "Qty", isNum: true)),
          const SizedBox(width: 4),
          Expanded(
            flex: 2,
            child: _inputField(row.price, "Price", isNum: true),
          ),
          IconButton(
            icon: const Icon(
              Icons.remove_circle_outline,
              color: Colors.redAccent,
              size: 20,
            ),
            onPressed: () => setState(() {
              _itemRows.removeAt(index);
              _calculateTotals();
            }),
          ),
        ],
      ),
    );
  }

  Widget _buildTaxRow(int index, TaxControllers row) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Expanded(flex: 2, child: _inputField(row.type, "Tax (SST/SC)")),
          const SizedBox(width: 4),
          Expanded(
            flex: 1,
            child: _inputField(
              row.rate,
              "%",
              isNum: true,
              onChanged: (_) => _onTaxRateChanged(row),
            ),
          ),
          const SizedBox(width: 4),
          Expanded(
            flex: 2,
            child: _inputField(
              row.amount,
              "Amount",
              isNum: true,
              onChanged: (_) => _onTaxAmountChanged(row),
            ),
          ),
          IconButton(
            icon: const Icon(
              Icons.remove_circle_outline,
              color: Colors.redAccent,
              size: 20,
            ),
            onPressed: () => setState(() {
              _taxRows.removeAt(index);
              _calculateTotals();
            }),
          ),
        ],
      ),
    );
  }

  // ─── Dropdowns & Selectors ────────────────────────────────────────────────

  Widget _buildCurrencyDropdown() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: const Color(0xFF1C1C1E),
        borderRadius: BorderRadius.circular(8),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: _selectedCurrency,
          isExpanded: true,
          dropdownColor: const Color(0xFF1C1C1E),
          style: const TextStyle(color: Colors.white, fontSize: 13),
          items: _currencies
              .map((c) => DropdownMenuItem(value: c, child: Text(c)))
              .toList(),
          onChanged: (v) => setState(() => _selectedCurrency = v!),
        ),
      ),
    );
  }

  Widget _buildTaxReliefSelector() {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF1C1C1E),
        borderRadius: BorderRadius.circular(8),
      ),
      child: DropdownButtonFormField<String>(
        value: _incomeTaxCategory,
        isExpanded: true,
        dropdownColor: const Color(0xFF1C1C1E),
        hint: const Text(
          "None / Not Applicable",
          style: TextStyle(color: Colors.white24, fontSize: 12),
        ),
        style: const TextStyle(color: Colors.white, fontSize: 12),
        decoration: const InputDecoration(
          contentPadding: EdgeInsets.symmetric(horizontal: 12),
          border: InputBorder.none,
        ),
        items: [
          const DropdownMenuItem(
            value: null,
            child: Text("None / Not Applicable"),
          ),
          ..._getReliefItems(),
        ],
        onChanged: (val) => setState(() => _incomeTaxCategory = val),
      ),
    );
  }

  List<DropdownMenuItem<String>> _getReliefItems() {
    final List<Map<String, dynamic>> data = [
      {"id": "1", "label": "Individual & dependent relatives"},
      {
        "header": "2: Parents & grandparents",
        "subs": {"2.1": "Medical/Carer", "2.2": "Medical Exam"},
      },
      {"id": "3", "label": "Basic supporting equipment for disabled"},
      {"id": "4", "label": "Disabled individual"},
      {
        "header": "5: Education fees (Self)",
        "subs": {
          "5.1": "Law/Acc/Islamic/Vocational",
          "5.2": "Masters/PhD",
          "5.3": "Upskilling",
        },
      },
      {
        "header": "6: Medical expenses",
        "subs": {
          "6.1": "Serious diseases",
          "6.2": "Fertility",
          "6.3": "Vaccination",
          "6.4": "Dental",
        },
      },
      {
        "header": "7: Restricted Medical",
        "subs": {
          "7.1": "Exam",
          "7.2": "COVID",
          "7.3": "Mental Health",
          "7.4": "Equipment",
          "7.5": "Tests",
        },
      },
      {
        "header": "8: Child < 18 disability",
        "subs": {"8.1": "Diagnosis", "8.2": "Early intervention"},
      },
      {"id": "9", "label": "Lifestyle (Books/Computer/Smartphone/Internet)"},
      {"id": "10", "label": "Lifestyle (Sports/Gym/Competition)"},
      {"id": "11", "label": "Breastfeeding equipment"},
      {"id": "12", "label": "Child care fees (Registered, child <= 6)"},
      {"id": "13", "label": "Net deposit in SSPN"},
      {"id": "14", "label": "Husband / wife / Alimony"},
      {"id": "15", "label": "Disabled husband / wife"},
      {"id": "16a", "label": "Unmarried child (< 18)"},
      {"id": "16b", "label": "Unmarried child (18+ Education)"},
      {"id": "16c", "label": "Disabled child"},
      {
        "header": "17: Life insurance & EPF",
        "subs": {
          "17.1": "Mandatory/Voluntary EPF",
          "17.2": "Life Insurance/Takaful",
        },
      },
      {"id": "18", "label": "PRS / Deferred Annuity"},
      {"id": "19", "label": "Education and medical insurance"},
      {"id": "20", "label": "SOCSO / PERKESO"},
      {"id": "21", "label": "EV charging / Food waste machine"},
      {"id": "22", "label": "Housing loan interest"},
    ];

    List<DropdownMenuItem<String>> items = [];
    for (var item in data) {
      if (item.containsKey("header")) {
        items.add(
          DropdownMenuItem(
            enabled: false,
            value: "h_${item['header']}",
            child: Text(
              item['header'],
              style: const TextStyle(
                color: Color(0xFF5E5CE6),
                fontWeight: FontWeight.bold,
                fontSize: 12,
              ),
            ),
          ),
        );
        (item['subs'] as Map).forEach((k, v) {
          items.add(
            DropdownMenuItem(
              value: k,
              child: Padding(
                padding: const EdgeInsets.only(left: 12),
                child: Text("$k: $v", style: const TextStyle(fontSize: 12)),
              ),
            ),
          );
        });
      } else {
        items.add(
          DropdownMenuItem(
            value: item['id'],
            child: Text(
              "${item['id']}: ${item['label']}",
              style: const TextStyle(fontSize: 12),
            ),
          ),
        );
      }
    }
    return items;
  }

  // ─── Save Bar & Bottom Elements ───────────────────────────────────────────

  Widget _buildSaveBar() {
    bool valid = _isFormValid;
    return Container(
      padding: const EdgeInsets.all(20),
      color: const Color(0xFF1C1C1E),
      child: Row(
        children: [
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  "GRAND TOTAL *",
                  style: TextStyle(color: Colors.white54, fontSize: 10),
                ),
                Text(
                  "$_selectedCurrency ${_totalAmountController.text}",
                  style: TextStyle(
                    color: valid ? Colors.white : Colors.white24,
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: valid ? const Color(0xFF5E5CE6) : Colors.white10,
              padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 15),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            onPressed: valid ? _save : null,
            child: Text(
              "Add & Save",
              style: TextStyle(
                color: valid ? Colors.white : Colors.white38,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _datePickerTile() {
    return InkWell(
      onTap: () async {
        final date = await showDatePicker(
          context: context,
          initialDate: _selectedDate ?? DateTime.now(),
          firstDate: DateTime(2020),
          lastDate: DateTime(2100),
        );
        if (date != null) setState(() => _selectedDate = date);
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
        decoration: BoxDecoration(
          color: const Color(0xFF1C1C1E),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          _selectedDate == null
              ? "Select Date"
              : DateFormat('dd/MM/yyyy').format(_selectedDate!),
          style: TextStyle(
            color: _selectedDate == null ? Colors.white24 : Colors.white,
          ),
        ),
      ),
    );
  }

  Widget _buildAdjustmentsCard() {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF1C1C1E),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        children: [
          Row(
            children: [
              const Text(
                "Discount (-)",
                style: TextStyle(color: Colors.white54, fontSize: 12),
              ),
              const Spacer(),
              SizedBox(
                width: 100,
                child: _inputField(_discountController, "0.00", isNum: true),
              ),
            ],
          ),
          const Divider(color: Colors.white10),
          Row(
            children: [
              const Text(
                "Rounding (+/-)",
                style: TextStyle(color: Colors.white54, fontSize: 12),
              ),
              const Spacer(),
              SizedBox(
                width: 100,
                child: _inputField(_roundingController, "0.00", isNum: true),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _sectionHeader(String title, {required VoidCallback onAdd}) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          title,
          style: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.bold,
          ),
        ),
        IconButton(
          onPressed: onAdd,
          icon: const Icon(
            Icons.add_circle,
            color: Color(0xFF5E5CE6),
            size: 24,
          ),
        ),
      ],
    );
  }

  void _addNewItemRow({ExpenseItem? item}) {
    final row = ItemControllers(
      name: TextEditingController(text: item?.name ?? ''),
      qty: TextEditingController(text: item?.quantity.toString() ?? '1'),
      price: TextEditingController(
        text: item?.price.toStringAsFixed(2) ?? '0.00',
      ),
      total: TextEditingController(
        text: item?.total.toStringAsFixed(2) ?? '0.00',
      ),
    );
    row.addListener(_calculateTotals);
    setState(() => _itemRows.add(row));
  }

  void _addNewTaxRow({ExpenseTax? tax}) {
    final row = TaxControllers(
      type: TextEditingController(text: tax?.taxType ?? 'SST'),
      amount: TextEditingController(
        text: tax?.taxAmount.toStringAsFixed(2) ?? '0.00',
      ),
      rate: TextEditingController(text: tax?.taxRate.toString() ?? '0'),
    );
    row.amount.addListener(_calculateTotals);
    setState(() => _taxRows.add(row));
  }

  Future<void> _save() async {
    final expense = Expense(
      description: _descriptionController.text,
      date: DateFormat('dd/MM/yyyy').format(_selectedDate!),
      currency: _selectedCurrency,
      category: _categoryController.text,
      totalAmount: double.tryParse(_totalAmountController.text) ?? 0,
      discount: double.tryParse(_discountController.text),
      rounding: double.tryParse(_roundingController.text),
      incomeTaxCategory: _incomeTaxCategory ?? "null",
      items: _itemRows
          .map(
            (r) => ExpenseItem(
              name: r.name.text,
              quantity: double.tryParse(r.qty.text) ?? 0,
              price: double.tryParse(r.price.text) ?? 0,
              total: double.tryParse(r.total.text) ?? 0,
            ),
          )
          .toList(),
      taxes: _taxRows
          .map(
            (r) => ExpenseTax(
              taxType: r.type.text,
              taxAmount: double.tryParse(r.amount.text) ?? 0,
              taxRate: double.tryParse(r.rate.text) ?? 0,
            ),
          )
          .toList(),
      paidBy: 'Alex (me)',
      splitWith: [],
    );

    await _db.insertExpense(expense);
    if (mounted) Navigator.pop(context, true);
  }
}

class ItemControllers {
  final TextEditingController name, qty, price, total;
  ItemControllers({
    required this.name,
    required this.qty,
    required this.price,
    required this.total,
  });
  void addListener(VoidCallback l) {
    qty.addListener(l);
    price.addListener(l);
  }
}

class TaxControllers {
  final TextEditingController type, amount, rate;
  TaxControllers({
    required this.type,
    required this.amount,
    required this.rate,
  });
}
