// supabase/functions/parse-receipt/index.ts
//
// Receives a base64-encoded receipt image from the Flutter app, sends it to
// Gemini with a strict JSON schema, and returns the parsed receipt data.
// GEMINI_API_KEY is read from a Supabase secret and never reaches the client.
//
// Deploy:
//   supabase functions deploy parse-receipt
//   supabase secrets set GEMINI_API_KEY=your-key-here
//
// Auth: verify_jwt defaults to true for Supabase Edge Functions, so
// unauthenticated requests are rejected before this code ever runs. Don't
// deploy with --no-verify-jwt for this function.

const GEMINI_MODEL = Deno.env.get("GEMINI_MODEL") ?? "gemini-3.1-flash-lite";
const GEMINI_API_KEY = Deno.env.get("GEMINI_API_KEY");

const CORS_HEADERS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
};

// ── Category enum ────────────────────────────────────────────────────────
// ⚠️ PLACEHOLDER — MUST be replaced with the exact contents of
// `kExpenseCategories` from lib/core/utils/expense_utils.dart (same
// spelling/casing, same order doesn't matter). Your form's default category
// is 'Food & Beverages', which doesn't match 'Food & Dining' below — fix
// this list before relying on category autofill.
const EXPENSE_CATEGORIES = [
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
  "Others",
];

// ── Tax relief lookup ────────────────────────────────────────────────────
// Keep these codes in sync with kTaxReliefEntries in expense_utils.dart.
const TAX_RELIEF_CODES = [
  "2.1", "2.2", "3", "5.1", "5.2", "5.3",
  "6.1", "6.2", "6.3", "6.4", "7.1", "7.2", "7.3", "7.4", "7.5",
  "8.1", "8.2", "9", "10", "11", "12", "13", "14",
  "17.1", "17.2", "18", "19", "20", "21", "22",
];

const TAX_RELIEF_LOOKUP = `
TAX RELIEF LOOKUP TABLE:
2. Parents & grandparents
  2.1: Medical/Carer
  2.2: Medical Exam
3: Basic supporting equipment for disabled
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
12: Child care fees (Registered, child <= 6)
13: Net deposit in SSPN
14: Husband / wife / Alimony
17. Life insurance & EPF
  17.1: Mandatory/Voluntary EPF
  17.2: Life Insurance/Takaful
18: PRS / Deferred Annuity
19: Education and medical insurance
20: SOCSO / PERKESO
21: EV charging / Food waste machine
22: Housing loan interest
`;

const SYSTEM_INSTRUCTION = `
Your task:
1. Extract receipt details into the required JSON schema.
2. Keep all text fields short and concise.
   - Item name: remove IDs, sizes, promo text, packaging, advertisements, and unnecessary words.
   - Description: use only the merchant name or a simple title.
3. If no items or taxes are found, return an empty array.
4. Assign income_tax_category using this lookup table: ${TAX_RELIEF_LOOKUP}
   - Return the matching subcategory ID if available.
   - Otherwise return the matching main category ID.
   - The selected category must satisfy the category requirements.
   - If no suitable category exists, return null.
5. If an item contains multiple languages, merge them into one clean item name without duplication.
   - Do not translate.
   - Do not split into separate items.
`;

const RESPONSE_SCHEMA = {
  type: "object",
  required: [
    "description",
    "date",
    "currency",
    "category",
    "items",
    "taxes",
    "rounding",
    "discount",
    "total_amount",
    "income_tax_category",
  ],
  properties: {
    description: {
      type: "string",
      description: "Merchant name or simple title only",
    },
    date: {
      type: "string",
      nullable: true,
      description: "DD/MM/YYYY format",
    },
    currency: {
      type: "string",
      description: "Standard ISO currency code (e.g., MYR, USD)",
    },
    category: { type: "string", enum: EXPENSE_CATEGORIES },
    items: {
      type: "array",
      items: {
        type: "object",
        required: ["name", "price", "quantity", "total"],
        properties: {
          name: { type: "string" },
          quantity: { type: "number" },
          price: { type: "number", description: "Item unit price" },
          total: {
            type: "number",
            description: "item subtotal (unit price * quantity)",
          },
        },
      },
    },
    taxes: {
      type: "array",
      items: {
        type: "object",
        required: ["tax_type", "tax_amount"],
        properties: {
          tax_type: {
            type: "string",
            description: "SST, Service Tax, GST etc.",
          },
          tax_amount: { type: "number" },
          tax_rate: {
            type: "number",
            description: "tax rate in decimals, e.g. 0.06 for 6%",
          },
        },
      },
    },
    discount: { type: "number", minimum: 0 },
    rounding: { type: "number", minimum: 0 },
    total_amount: { type: "number", minimum: 0 },
    income_tax_category: {
      type: "string",
      nullable: true,
      enum: TAX_RELIEF_CODES,
      description:
        "Map based on TAX RELIEF LOOKUP TABLE. Return the matching id string. If none apply, return null.",
    },
  },
};

function jsonResponse(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...CORS_HEADERS, "Content-Type": "application/json" },
  });
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: CORS_HEADERS });
  }

  if (!GEMINI_API_KEY) {
    console.error("[parse-receipt] Missing GEMINI_API_KEY secret");
    return jsonResponse(
      {
        error:
          "Receipt scanning is not configured. Please enter details manually.",
      },
      500,
    );
  }

  let body: { image?: string; mimeType?: string };
  try {
    body = await req.json();
  } catch {
    return jsonResponse({ error: "Invalid request body." }, 400);
  }

  const { image, mimeType } = body;
  if (!image || !mimeType) {
    return jsonResponse({ error: "Missing image or mimeType." }, 400);
  }

  const allowedMimeTypes = ["image/jpeg", "image/png", "image/webp"];
  if (!allowedMimeTypes.includes(mimeType)) {
    return jsonResponse({ error: "Unsupported image type." }, 400);
  }

  const geminiUrl =
    `https://generativelanguage.googleapis.com/v1beta/models/${GEMINI_MODEL}:generateContent`;

  const geminiBody = {
    system_instruction: { parts: [{ text: SYSTEM_INSTRUCTION }] },
    contents: [
      {
        role: "user",
        parts: [
          { inline_data: { mime_type: mimeType, data: image } },
          {
            text:
              "Analyze this receipt image and format the output according to the requested JSON schema.",
          },
        ],
      },
    ],
    generationConfig: {
      temperature: 0.1,
      responseMimeType: "application/json",
      responseSchema: RESPONSE_SCHEMA,
    },
  };

  let geminiResponse: Response;
  try {
    geminiResponse = await fetch(geminiUrl, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        "x-goog-api-key": GEMINI_API_KEY,
      },
      body: JSON.stringify(geminiBody),
    });
  } catch (e) {
    console.error("[parse-receipt] Gemini fetch failed:", e);
    return jsonResponse(
      { error: "Could not reach the receipt scanner. Please try again." },
      502,
    );
  }

  if (!geminiResponse.ok) {
    const errText = await geminiResponse.text();
    console.error(
      "[parse-receipt] Gemini error:",
      geminiResponse.status,
      errText,
    );
    const status = geminiResponse.status === 429 ? 429 : 502;
    return jsonResponse(
      {
        error:
          status === 429
            ? "Too many scans right now — please try again shortly."
            : "Could not read that receipt. Please enter the details manually.",
      },
      status,
    );
  }

  let geminiJson: any;
  try {
    geminiJson = await geminiResponse.json();
  } catch (e) {
    console.error("[parse-receipt] Failed to parse Gemini response JSON:", e);
    return jsonResponse(
      {
        error: "Could not read that receipt. Please enter the details manually.",
      },
      502,
    );
  }

  const rawText: string | undefined =
    geminiJson?.candidates?.[0]?.content?.parts?.[0]?.text;

  if (!rawText) {
    console.error(
      "[parse-receipt] No text in Gemini response:",
      JSON.stringify(geminiJson),
    );
    return jsonResponse(
      {
        error: "Could not read that receipt. Please enter the details manually.",
      },
      502,
    );
  }

  let parsed: unknown;
  try {
    parsed = JSON.parse(rawText);
  } catch (e) {
    console.error("[parse-receipt] Gemini returned non-JSON text:", rawText);
    return jsonResponse(
      {
        error: "Could not read that receipt. Please enter the details manually.",
      },
      502,
    );
  }

  return jsonResponse({ data: parsed }, 200);
});
