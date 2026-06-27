// expense_utils.dart
//
// All shared domain constants and helpers for expenses, currencies, and
// tax relief. UI files import from here directly; expense_form_widgets.dart
// re-exports for transitional callers.

// ── Helpers ───────────────────────────────────────────────────────────────────

/// Rounds a double to 2 decimal places using string conversion to avoid
/// floating-point drift (e.g. 1.005 → 1.01 correctly).
double expenseRound2(double value) => double.parse(value.toStringAsFixed(2));

// ── Month names ───────────────────────────────────────────────────────────────

const kExpenseMonths = [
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

// ── Expense categories ────────────────────────────────────────────────────────

const kExpenseCategories = [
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

// ── Currencies ────────────────────────────────────────────────────────────────

/// Full name + code tuples used in all currency dropdowns.
const kGroupCurrencies = [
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

// ── Tax relief ────────────────────────────────────────────────────────────────

class TaxReliefEntry {
  /// Display title — no leading number (e.g. 'Individual & dependent relatives').
  final String label;

  /// Category code (e.g. '1', '2.1', '16a') — used as the stored value and
  /// shown as the number prefix in add/edit mode: "1 – Individual & ...".
  final String code;

  /// True for parent-group header rows that are not selectable.
  final bool isHeader;

  const TaxReliefEntry(this.label, this.code, {this.isHeader = false});

  /// Full display string for add/edit picker: "code – label".
  String get numbered => '$code \u2013 $label';
}

const kTaxReliefEntries = <TaxReliefEntry>[
  TaxReliefEntry('Individual & dependent relatives', '1'),
  TaxReliefEntry('Parents & grandparents', '2', isHeader: true),
  TaxReliefEntry('Medical / Carer', '2.1'),
  TaxReliefEntry('Medical Exam', '2.2'),
  TaxReliefEntry('Basic supporting equipment for disabled', '3'),
  TaxReliefEntry('Disabled individual', '4'),
  TaxReliefEntry('Education fees (Self)', '5', isHeader: true),
  TaxReliefEntry('Technical/vocational/law/accounting/science', '5.1'),
  TaxReliefEntry('Masters / PhD', '5.2'),
  TaxReliefEntry('Upskilling', '5.3'),
  TaxReliefEntry('Medical expenses', '6', isHeader: true),
  TaxReliefEntry('Serious diseases (Self/Spouse/Child)', '6.1'),
  TaxReliefEntry('Fertility treatment (Self/Spouse)', '6.2'),
  TaxReliefEntry('Vaccination (Self/Spouse/Child)', '6.3'),
  TaxReliefEntry('Dental examination and treatment', '6.4'),
  TaxReliefEntry('Restricted Medical', '7', isHeader: true),
  TaxReliefEntry('Exam', '7.1'),
  TaxReliefEntry('COVID', '7.2'),
  TaxReliefEntry('Mental Health', '7.3'),
  TaxReliefEntry('Equipment', '7.4'),
  TaxReliefEntry('Tests', '7.5'),
  TaxReliefEntry('Child < 18 disability', '8', isHeader: true),
  TaxReliefEntry('Diagnosis', '8.1'),
  TaxReliefEntry('Early intervention', '8.2'),
  TaxReliefEntry('Lifestyle (Books/Computer/Smartphone/Internet)', '9'),
  TaxReliefEntry('Lifestyle (Sports/Gym/Competition)', '10'),
  TaxReliefEntry('Breastfeeding equipment', '11'),
  TaxReliefEntry('Child care fees (Registered, child ≤ 6)', '12'),
  TaxReliefEntry('Net deposit in SSPN', '13'),
  TaxReliefEntry('Husband / Wife / Alimony', '14'),
  TaxReliefEntry('Disabled husband / wife', '15'),
  TaxReliefEntry('Unmarried child (< 18)', '16a'),
  TaxReliefEntry('Unmarried child (18+ in Education)', '16b'),
  TaxReliefEntry('Disabled child', '16c'),
  TaxReliefEntry('Life insurance & EPF', '17', isHeader: true),
  TaxReliefEntry('Mandatory/Voluntary EPF', '17.1'),
  TaxReliefEntry('Life Insurance / Takaful', '17.2'),
  TaxReliefEntry('PRS / Deferred Annuity', '18'),
  TaxReliefEntry('Education and medical insurance', '19'),
  TaxReliefEntry('SOCSO / PERKESO', '20'),
  TaxReliefEntry('EV charging / Food waste machine', '21'),
  TaxReliefEntry('Housing loan interest', '22'),
];

/// Selectable (non-header) entries only.
final kSelectableTaxRelief =
    kTaxReliefEntries.where((e) => !e.isHeader).toList();
