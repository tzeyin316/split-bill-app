// lib/services/nanonets_service.dart

import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import '../models/expense.dart';

class NanonetsService {
  static const String _apiKey = '1045b6ea-04e5-44ac-8fae-2b876cdd4a09';
  static const String _url =
      'https://extraction-api.nanonets.com/api/v1/extract/sync';

  static const String _lookupTable = """
TAX RELIEF LOOKUP TABLE:
1: Individual & dependent relatives
2. Parents & grandparents
  2.1: Medical/Carer
  2.2: Medical Exam
3: Basic supporting equipment for disabled
4: Disabled individual
5. Education fees (Self)
  5.1: Course of study in law, accounting, Islamic financing, technical, vocational, industrial, scientific or technology (do not include Master & PhD)
  5.2: Masters/PhD
  5.3: Upskilling
6. Medical expenses
  6.1: Serious diseases (Self, spouse, child)
  6.2: Fertility treatment (Self, spouse)
  6.3: Vaccination (Self, spouse, child)
  6.4: Dental examination and treatment
7. Restricted Medical
  7.1: Exam
  7.2: COVID
  7.3: Mental Health
  7.4: Equipment
  7.5: Tests
8. Child < 18 disability
  8.1: Diagnosis
  8.2: Early intervention
9: Lifestyle (Books/Computer/Smartphone/Internet)
10: Lifestyle (Sports/Gym/Competition)
11: Breastfeeding equipment
12: Child care fees (Registered, child ≤ 6)
13: Net deposit in SSPN
14: Husband / wife / Alimony
15: Disabled husband / wife
16a: Unmarried child (< 18)
16b: Unmarried child (18+ in Education)
16c: Disabled child
17. Life insurance & EPF
  17.1: Mandatory/Voluntary EPF
  17.2: Life Insurance/Takaful
18: PRS / Deferred Annuity
19: Education and medical insurance
20: SOCSO / PERKESO
21: EV charging / Food waste machine
22: Housing loan interest
""";

  static final Map<String, dynamic> _jsonSchema = {
    "type": "object",
    "required": [
      "description",
      "date",
      "currency",
      "category",
      "items",
      "total_amount",
    ],
    "properties": {
      "description": {"type": "string"},
      "date": {"type": "string", "description": "DD/MM/YYYY format"},
      "currency": {"type": "string", "default": "MYR"},
      "category": {
        "type": "string",
        "description": "General category (Food, Medical, etc)",
      },
      "items": {
        "type": "array",
        "items": {
          "type": "object",
          "required": ["name", "price", "quantity", "total"],
          "properties": {
            "name": {"type": "string"},
            "quantity": {"type": "number"},
            "price": {"type": "number", "description": "Item unit price"},
            "total": {
              "type": "number",
              "description": "item subtotal (unit price * quantity)",
            },
          },
        },
      },
      "taxes": {
        "type": "array",
        "items": {
          "type": "object",
          "required": ["tax_type", "tax_amount", "tax_rate"],
          "properties": {
            "tax_type": {"type": "string"},
            "tax_amount": {"type": "number"},
            "tax_rate": {"type": "number"},
          },
        },
      },
      "discount": {"type": "number"},
      "rounding": {"type": "number"},
      "total_amount": {"type": "number"},
      "income_tax_category": {
        "type": "string",
        "enum": [
          "null",
          "1",
          "2.1",
          "2.2",
          "3",
          "4",
          "5.1",
          "5.2",
          "5.3",
          "6.1",
          "6.2",
          "6.3",
          "6.4",
          "7.1",
          "7.2",
          "7.3",
          "7.4",
          "7.5",
          "8.1",
          "8.2",
          "9",
          "10",
          "11",
          "12",
          "13",
          "14",
          "15",
          "16a",
          "16b",
          "16c",
          "17.1",
          "17.2",
          "18",
          "19",
          "20",
          "21",
          "22",
        ],
        "description":
            "Map based on TAX RELIEF LOOKUP TABLE. Return the id if apply. Strictly follow the options in enum. Return null if none apply.",
      },
    },
  };

  Future<Expense?> extractFromFile(File imageFile) async {
    try {
      final instruction =
          """
1. Extract receipt details.
2. Map the income_tax_category using this table: $_lookupTable. Return the subcategory id if exist, if else the main category id.
3. The given category must fulfil the requirement of the selected category. If no category fits, return null for income_tax_category.
""";

      final request = http.MultipartRequest('POST', Uri.parse(_url));
      request.headers['Authorization'] = 'Bearer $_apiKey';
      request.fields['output_format'] = 'json';
      request.fields['file_url'] = '';
      request.fields['file_base64'] = '';
      request.fields['custom_instructions'] = instruction;
      request.fields['prompt_mode'] = 'append';
      request.fields['json_options'] = jsonEncode(_jsonSchema);
      request.fields['csv_options'] = '';
      request.fields['include_metadata'] = '';

      final filename = imageFile.path.split('/').last;
      request.files.add(
        await http.MultipartFile.fromPath(
          'file',
          imageFile.path,
          filename: filename,
        ),
      );

      final streamedResponse = await request.send();
      final responseBody = await streamedResponse.stream.bytesToString();
      final data = jsonDecode(responseBody);

      if (data['success'] == true) {
        final content = data['result']?['json']?['content'];
        if (content != null) {
          return Expense.fromJson(content);
        }
      }
      return null;
    } catch (e) {
      throw Exception('OCR extraction failed: $e');
    }
  }
}
