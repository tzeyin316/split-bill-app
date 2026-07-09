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
  "Food & Dining",
  "Groceries",
  "Transport",
  "Accommodation",
  "Utilities",
  "Shopping",
  "Personal & Household",
  "Medical & Health",
  "Entertainment",
  "Gifts & Donations",
  "Others"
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

// ── Tax relief entries ────────────────────────────────────────────────────────

class TaxReliefEntry {
  /// Display title — no leading number (e.g. 'Parents & grandparents').
  final String label;

  /// Category code (e.g. '2.1', '5.3') — used as the stored value and
  /// shown as the number prefix in add/edit mode: "2.1 – Medical / Carer".
  final String code;

  /// True for parent-group header rows that are not selectable.
  final bool isHeader;

  const TaxReliefEntry(this.label, this.code, {this.isHeader = false});

  /// Full display string for add/edit picker: "code – label".
  String get numbered => '$code \u2013 $label';
}

/// All YA 2025 receipt-backed tax relief categories.
/// Excludes status-based reliefs (1, 4, 15, 16a/b/c) — those require no
/// receipt and are declared directly in e-Filing.
const kTaxReliefEntries = <TaxReliefEntry>[
  TaxReliefEntry('Parents & grandparents', '2', isHeader: true),
  TaxReliefEntry('Medical / Carer', '2.1'),
  TaxReliefEntry('Medical Exam', '2.2'),
  TaxReliefEntry('Basic supporting equipment for disabled', '3'),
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
  TaxReliefEntry('Complete Medical Exam', '7.1'),
  TaxReliefEntry('COVID Test / Kit', '7.2'),
  TaxReliefEntry('Mental Health Consultation', '7.3'),
  TaxReliefEntry('Self-health Monitoring Equipment', '7.4'),
  TaxReliefEntry('Disease Detection Tests', '7.5'),
  TaxReliefEntry('Child < 18 disability', '8', isHeader: true),
  TaxReliefEntry('Disability Diagnosis', '8.1'),
  TaxReliefEntry('Early Intervention / Rehabilitation', '8.2'),
  TaxReliefEntry('Lifestyle (Books/Computer/Smartphone/Internet)', '9'),
  TaxReliefEntry('Lifestyle (Sports/Gym/Competition)', '10'),
  TaxReliefEntry('Breastfeeding equipment', '11'),
  TaxReliefEntry('Child care fees (Registered, child ≤ 6)', '12'),
  TaxReliefEntry('Net deposit in SSPN', '13'),
  TaxReliefEntry('Husband / Wife / Alimony', '14'),
  TaxReliefEntry('Life insurance & EPF', '17', isHeader: true),
  TaxReliefEntry('Mandatory / Voluntary EPF', '17.1'),
  TaxReliefEntry('Life Insurance / Takaful', '17.2'),
  TaxReliefEntry('PRS / Deferred Annuity', '18'),
  TaxReliefEntry('Education and medical insurance', '19'),
  TaxReliefEntry('SOCSO / PERKESO', '20'),
  TaxReliefEntry('EV charging / Food waste machine', '21'),
  TaxReliefEntry('Housing loan interest', '22'),
];

/// Selectable (non-header) entries only — used in the expense form picker.
final kSelectableTaxRelief =
    kTaxReliefEntries.where((e) => !e.isHeader).toList();

// ── Tax relief caps ───────────────────────────────────────────────────────────

/// Defines the YA 2025 cap rules for one logical relief group.
///
/// [capGroup]   — unique identifier for this cap group.
/// [codes]      — all category codes that fall under this shared cap.
/// [totalCap]   — maximum claimable across all [codes] combined.
/// [subCaps]    — optional per-code inner caps applied before the outer cap.
///               Special keys '7' and '8' cap the entire sub-group subtotal.
class TaxReliefCap {
  final String capGroup;
  final List<String> codes;
  final double totalCap;
  final Map<String, double>? subCaps;

  const TaxReliefCap({
    required this.capGroup,
    required this.codes,
    required this.totalCap,
    this.subCaps,
  });
}

/// YA 2025 cap rules. Order matches the LHDNM table.
///
/// Key rule: categories 6 + 7 + 8 share a single RM10,000 outer cap,
/// with inner sub-caps: vaccination (6.3) RM1,000, dental (6.4) RM1,000,
/// all of group 7 combined RM1,000, all of group 8 combined RM6,000.
const kTaxReliefCaps = <TaxReliefCap>[
  TaxReliefCap(
    capGroup: '2',
    codes: ['2.1', '2.2'],
    totalCap: 8000,
    subCaps: {'2.2': 1000},
  ),
  TaxReliefCap(
    capGroup: '3',
    codes: ['3'],
    totalCap: 6000,
  ),
  TaxReliefCap(
    capGroup: '5',
    codes: ['5.1', '5.2', '5.3'],
    totalCap: 7000,
    subCaps: {'5.3': 2000},
  ),
  // 6 + 7 + 8 share RM10,000. Sub-caps applied first:
  //   6.3 (vaccination)  → RM1,000
  //   6.4 (dental)       → RM1,000
  //   all of 7.*         → RM1,000 combined  (key '7')
  //   all of 8.*         → RM6,000 combined  (key '8')
  TaxReliefCap(
    capGroup: '6_7_8',
    codes: [
      '6.1',
      '6.2',
      '6.3',
      '6.4',
      '7.1',
      '7.2',
      '7.3',
      '7.4',
      '7.5',
      '8.1',
      '8.2'
    ],
    totalCap: 10000,
    subCaps: {
      '6.3': 1000,
      '6.4': 1000,
      '7': 1000, // group subtotal key
      '8': 6000, // group subtotal key
    },
  ),
  TaxReliefCap(
    capGroup: '9',
    codes: ['9'],
    totalCap: 2500,
  ),
  TaxReliefCap(
    capGroup: '10',
    codes: ['10'],
    totalCap: 1000,
  ),
  TaxReliefCap(
    capGroup: '11',
    codes: ['11'],
    totalCap: 1000,
  ),
  TaxReliefCap(
    capGroup: '12',
    codes: ['12'],
    totalCap: 3000,
  ),
  TaxReliefCap(
    capGroup: '13',
    codes: ['13'],
    totalCap: 8000,
  ),
  TaxReliefCap(
    capGroup: '14',
    codes: ['14'],
    totalCap: 4000,
  ),
  TaxReliefCap(
    capGroup: '17',
    codes: ['17.1', '17.2'],
    totalCap: 7000,
    subCaps: {'17.1': 4000, '17.2': 3000},
  ),
  TaxReliefCap(
    capGroup: '18',
    codes: ['18'],
    totalCap: 3000,
  ),
  TaxReliefCap(
    capGroup: '19',
    codes: ['19'],
    totalCap: 4000,
  ),
  TaxReliefCap(
    capGroup: '20',
    codes: ['20'],
    totalCap: 350,
  ),
  TaxReliefCap(
    capGroup: '21',
    codes: ['21'],
    totalCap: 2500,
  ),
  // Cap depends on house price tier — defaults to RM7,000 (≤ RM500k).
  // The controller adjusts this if the user selects the higher tier.
  TaxReliefCap(
    capGroup: '22',
    codes: ['22'],
    totalCap: 7000,
  ),
];

// ── Pooled cap helper ─────────────────────────────────────────────────────────

/// Returns the leaf-code prefixes sharing [capGroup]'s cap, e.g.
/// '6_7_8' → ['6', '7', '8']. A cap whose codes all share one prefix
/// (e.g. '5' → ['5.1', '5.2', '5.3']) returns a single-item list ['5'].
/// A length > 1 result means this cap pools multiple distinct LHDN
/// categories under one combined limit. Falls back to [capGroup] itself
/// if no matching cap is found.
List<String> mainCategoryCodesFor(String capGroup) {
  final cap = kTaxReliefCaps.where((c) => c.capGroup == capGroup).firstOrNull;
  if (cap == null || cap.codes.isEmpty) return [capGroup];
  final prefixes = cap.codes.map((c) => c.split('.').first).toSet().toList()
    ..sort();
  return prefixes;
}

// ── Cap calculation ───────────────────────────────────────────────────────────

/// Applies YA 2025 cap rules to [rawTotals] and returns a map of
/// claimable amounts per category code.
///
/// [rawTotals]  — `Map<categoryCode, totalSpent>` in the group's base currency.
/// [cap22Tier]  — optional override for relief #22 cap:
///               pass 5000 if house price exceeds RM500k up to RM750k.
Map<String, double> applyReliefCaps(
  Map<String, double> rawTotals, {
  double cap22Tier = 7000,
}) {
  final claimable = <String, double>{};

  for (final cap in kTaxReliefCaps) {
    // Override cap22 tier if needed
    final effectiveTotalCap = cap.capGroup == '22' ? cap22Tier : cap.totalCap;

    // Step 1 — apply individual code sub-caps
    final afterSubCap = <String, double>{};
    for (final code in cap.codes) {
      double amt = rawTotals[code] ?? 0.0;
      final individualSubCap = cap.subCaps?[code];
      if (individualSubCap != null) {
        amt = amt.clamp(0.0, individualSubCap);
      }
      afterSubCap[code] = amt;
    }

    // Step 2 — apply group-level sub-caps (special '7' and '8' keys for 6_7_8)
    if (cap.capGroup == '6_7_8') {
      _applyGroupSubCap(
        afterSubCap,
        codes: ['7.1', '7.2', '7.3', '7.4', '7.5'],
        groupCap: cap.subCaps?['7'] ?? 1000,
      );
      _applyGroupSubCap(
        afterSubCap,
        codes: ['8.1', '8.2'],
        groupCap: cap.subCaps?['8'] ?? 6000,
      );
    }

    // Step 3 — apply outer total cap across all codes in this group
    final groupTotal = afterSubCap.values.fold(0.0, (sum, v) => sum + v);

    final scaleFactor = (groupTotal > effectiveTotalCap && groupTotal > 0)
        ? effectiveTotalCap / groupTotal
        : 1.0;

    for (final code in cap.codes) {
      claimable[code] = double.parse(
          ((afterSubCap[code] ?? 0.0) * scaleFactor).toStringAsFixed(2));
    }
  }

  return claimable;
}

/// Proportionally scales amounts for [codes] inside [map] so their
/// combined total does not exceed [groupCap].
void _applyGroupSubCap(
  Map<String, double> map, {
  required List<String> codes,
  required double groupCap,
}) {
  final subtotal = codes.fold(0.0, (s, c) => s + (map[c] ?? 0.0));
  if (subtotal > groupCap && subtotal > 0) {
    final scale = groupCap / subtotal;
    for (final c in codes) {
      map[c] = (map[c] ?? 0.0) * scale;
    }
  }
}
