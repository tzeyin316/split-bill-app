// supabase/functions/parse-receipt/index.ts
//
// Receives a base64-encoded receipt image from the Flutter app, sends it to
// the selected provider (Gemini, Mistral, or Nanonets) with a shared strict
// JSON schema, and returns the parsed receipt data in a common shape.
// API keys are read from Supabase secrets and never reach the client.
//
// Deploy:
//   supabase functions deploy parse-receipt
//   supabase secrets set GEMINI_API_KEY=your-key-here
//   supabase secrets set MISTRAL_API_KEY=your-key-here
//   supabase secrets set NANONETS_API_KEY=your-key-here
//
// Request body: { image: string (base64), mimeType: string, provider?: "gemini" | "mistral" | "nanonets" }
// provider defaults to "gemini" if omitted, for back-compat with existing callers.
//
// Auth: verify_jwt defaults to true for Supabase Edge Functions, so
// unauthenticated requests are rejected before this code ever runs. Don't
// deploy with --no-verify-jwt for this function.

const GEMINI_MODEL = Deno.env.get("GEMINI_MODEL") ?? "gemini-3.1-flash-lite";
const GEMINI_API_KEY = Deno.env.get("GEMINI_API_KEY");

const MISTRAL_OCR_MODEL = Deno.env.get("MISTRAL_OCR_MODEL") ??
  "mistral-ocr-latest";
const MISTRAL_CHAT_MODEL = Deno.env.get("MISTRAL_CHAT_MODEL") ??
  "mistral-medium-latest";
const MISTRAL_API_KEY = Deno.env.get("MISTRAL_API_KEY");

const NANONETS_API_KEY = Deno.env.get("NANONETS_API_KEY");

const CORS_HEADERS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
};

type Provider = "gemini" | "mistral" | "nanonets";
const PROVIDERS: Provider[] = ["gemini", "mistral", "nanonets"];

type ProviderResult =
  | { ok: true; data: unknown }
  | { ok: false; status: number; error: string };

const GENERIC_READ_ERROR =
  "Could not read that receipt. Please enter the details manually.";
const RATE_LIMIT_ERROR =
  "Too many scans right now — please try again shortly.";
const UNREACHABLE_ERROR =
  "Could not reach the receipt scanner. Please try again.";
const NOT_CONFIGURED_ERROR =
  "Receipt scanning is not configured. Please enter details manually.";
const NO_RECEIPT_ERROR =
  "No receipt detected in the image. Please try again or enter details manually.";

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

// Shared across all three providers — this is the single source of truth
// for "how to read a receipt", so none of the provider-specific functions
// below duplicate their own copy.
const SYSTEM_INSTRUCTION = `
Your task:
1. First decide receipt_found: true only if the image shows a real, readable receipt/invoice/bill. If the image is not a receipt, is unrelated, or is too unclear to read, set receipt_found to false and fill every other field with its empty default (empty string, 0, empty array, or null for nullable fields) — do not guess or fabricate values.
2. Extract receipt details into the required JSON schema.
3. Keep all text fields short and concise.
   - Item name: remove IDs, sizes, promo text, packaging, advertisements, and unnecessary words.
   - Description: use only the merchant name or a simple title.
4. If no items or taxes are found, return an empty array.
5. Assign income_tax_category using this lookup table: ${TAX_RELIEF_LOOKUP}
   - Return the matching subcategory ID if available.
   - Otherwise return the matching main category ID.
   - The selected category must satisfy the category requirements.
   - If no suitable category exists, return null.
6. If an item contains multiple languages, merge them into one clean item name without duplication.
   - Do not translate.
   - Do not split into separate items.
`;

// Gemini-flavoured (OpenAPI-style `nullable` boolean) schema — the single
// source of truth for the response shape. Mistral and Nanonets expect
// standard JSON Schema (nullable expressed as a `type` union instead), so
// they consume this through toStandardJsonSchema() below rather than
// keeping a second hand-maintained copy.
const RESPONSE_SCHEMA = {
  type: "object",
  required: [
    "receipt_found",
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
    receipt_found: {
      type: "boolean",
      description:
        "True if the image contains a readable receipt/invoice/bill. False if the image shows no receipt, an unrelated photo, or a receipt too unclear to read. When false, fill every other field with its empty default (empty string, 0, empty array, or null) rather than guessing.",
    },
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
    category: {
      type: "string",
      enum: EXPENSE_CATEGORIES,
      description:
        'Best-matching category. If receipt_found is false, use "Others".',
    },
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

// Recursively strips the Gemini-only `nullable: true` keyword and converts
// it to the `type: [original, "null"]` form that standard JSON Schema (and
// therefore Mistral's/Nanonets' schema modes) expects. Everything else in
// RESPONSE_SCHEMA passes through unchanged.
function toStandardJsonSchema(schema: unknown): unknown {
  if (Array.isArray(schema)) return schema.map(toStandardJsonSchema);
  if (schema && typeof schema === "object") {
    const { nullable, ...rest } = schema as Record<string, unknown>;
    const out: Record<string, unknown> = {};
    for (const [k, v] of Object.entries(rest)) {
      out[k] = toStandardJsonSchema(v);
    }
    if (nullable === true && typeof out.type === "string") {
      out.type = [out.type, "null"];
    }
    return out;
  }
  return schema;
}

function extFromMime(mimeType: string): string {
  switch (mimeType) {
    case "image/png":
      return "png";
    case "image/webp":
      return "webp";
    default:
      return "jpg";
  }
}

function jsonResponse(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...CORS_HEADERS, "Content-Type": "application/json" },
  });
}

// ── Gemini ────────────────────────────────────────────────────────────────
// Single call: image in, schema-constrained JSON out.
async function callGemini(
  image: string,
  mimeType: string,
): Promise<ProviderResult> {
  if (!GEMINI_API_KEY) {
    console.error("[parse-receipt] Missing GEMINI_API_KEY secret");
    return { ok: false, status: 500, error: NOT_CONFIGURED_ERROR };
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
    return { ok: false, status: 502, error: UNREACHABLE_ERROR };
  }

  if (!geminiResponse.ok) {
    const errText = await geminiResponse.text();
    console.error(
      "[parse-receipt] Gemini error:",
      geminiResponse.status,
      errText,
    );
    const status = geminiResponse.status === 429 ? 429 : 502;
    return {
      ok: false,
      status,
      error: status === 429 ? RATE_LIMIT_ERROR : GENERIC_READ_ERROR,
    };
  }

  let geminiJson: any;
  try {
    geminiJson = await geminiResponse.json();
  } catch (e) {
    console.error("[parse-receipt] Failed to parse Gemini response JSON:", e);
    return { ok: false, status: 502, error: GENERIC_READ_ERROR };
  }

  const rawText: string | undefined =
    geminiJson?.candidates?.[0]?.content?.parts?.[0]?.text;

  if (!rawText) {
    console.error(
      "[parse-receipt] No text in Gemini response:",
      JSON.stringify(geminiJson),
    );
    return { ok: false, status: 502, error: GENERIC_READ_ERROR };
  }

  try {
    return { ok: true, data: JSON.parse(rawText) };
  } catch (e) {
    console.error("[parse-receipt] Gemini returned non-JSON text:", rawText);
    return { ok: false, status: 502, error: GENERIC_READ_ERROR };
  }
}

// ── Mistral ───────────────────────────────────────────────────────────────
// Two calls: OCR (image -> markdown text), then Medium chat (text -> schema
// -constrained JSON). Mirrors the working pipeline from your Colab notebook.
async function callMistral(
  image: string,
  mimeType: string,
): Promise<ProviderResult> {
  if (!MISTRAL_API_KEY) {
    console.error("[parse-receipt] Missing MISTRAL_API_KEY secret");
    return { ok: false, status: 500, error: NOT_CONFIGURED_ERROR };
  }

  // Step 1 — OCR: image -> markdown
  let ocrJson: any;
  try {
    const ocrResp = await fetch("https://api.mistral.ai/v1/ocr", {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        "Authorization": `Bearer ${MISTRAL_API_KEY}`,
      },
      body: JSON.stringify({
        model: MISTRAL_OCR_MODEL,
        document: {
          type: "image_url",
          image_url: `data:${mimeType};base64,${image}`,
        },
      }),
    });
    if (!ocrResp.ok) {
      const errText = await ocrResp.text();
      console.error("[parse-receipt] Mistral OCR error:", ocrResp.status, errText);
      const status = ocrResp.status === 429 ? 429 : 502;
      return {
        ok: false,
        status,
        error: status === 429 ? RATE_LIMIT_ERROR : GENERIC_READ_ERROR,
      };
    }
    ocrJson = await ocrResp.json();
  } catch (e) {
    console.error("[parse-receipt] Mistral OCR fetch failed:", e);
    return { ok: false, status: 502, error: UNREACHABLE_ERROR };
  }

  const receiptText: string | undefined = ocrJson?.pages?.[0]?.markdown;
  if (!receiptText) {
    console.error(
      "[parse-receipt] No markdown in Mistral OCR response:",
      JSON.stringify(ocrJson),
    );
    return { ok: false, status: 502, error: GENERIC_READ_ERROR };
  }

  // Step 2 — Medium: markdown -> structured JSON
  let chatJson: any;
  try {
    const chatResp = await fetch(
      "https://api.mistral.ai/v1/chat/completions",
      {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "Authorization": `Bearer ${MISTRAL_API_KEY}`,
        },
        body: JSON.stringify({
          model: MISTRAL_CHAT_MODEL,
          messages: [
            {
              role: "system",
              content:
                "You are a precise receipt data extraction agent. Analyze the provided receipt text and strictly follow the user's instructions.",
            },
            {
              role: "user",
              content:
                `Instructions:\n${SYSTEM_INSTRUCTION}\n\nReceipt Text:\n${receiptText}`,
            },
          ],
          response_format: {
            type: "json_schema",
            json_schema: {
              name: "receipt_extraction",
              schema: toStandardJsonSchema(RESPONSE_SCHEMA),
            },
          },
        }),
      },
    );
    if (!chatResp.ok) {
      const errText = await chatResp.text();
      console.error(
        "[parse-receipt] Mistral chat error:",
        chatResp.status,
        errText,
      );
      const status = chatResp.status === 429 ? 429 : 502;
      return {
        ok: false,
        status,
        error: status === 429 ? RATE_LIMIT_ERROR : GENERIC_READ_ERROR,
      };
    }
    chatJson = await chatResp.json();
  } catch (e) {
    console.error("[parse-receipt] Mistral chat fetch failed:", e);
    return { ok: false, status: 502, error: UNREACHABLE_ERROR };
  }

  const rawText: string | undefined = chatJson?.choices?.[0]?.message?.content;
  if (!rawText) {
    console.error(
      "[parse-receipt] No content in Mistral chat response:",
      JSON.stringify(chatJson),
    );
    return { ok: false, status: 502, error: GENERIC_READ_ERROR };
  }

  try {
    return { ok: true, data: JSON.parse(rawText) };
  } catch (e) {
    console.error("[parse-receipt] Mistral returned non-JSON text:", rawText);
    return { ok: false, status: 502, error: GENERIC_READ_ERROR };
  }
}

// ── Nanonets ──────────────────────────────────────────────────────────────
// Single call to the v1 sync endpoint: multipart file upload + schema,
// content comes back already parsed (not a string to re-parse).
async function callNanonets(
  image: string,
  mimeType: string,
): Promise<ProviderResult> {
  if (!NANONETS_API_KEY) {
    console.error("[parse-receipt] Missing NANONETS_API_KEY secret");
    return { ok: false, status: 500, error: NOT_CONFIGURED_ERROR };
  }

  let bytes: Uint8Array;
  try {
    bytes = Uint8Array.from(atob(image), (c) => c.charCodeAt(0));
  } catch (e) {
    console.error(
      "[parse-receipt] Failed to decode base64 image for Nanonets:",
      e,
    );
    return { ok: false, status: 400, error: "Could not read the uploaded image." };
  }

  const form = new FormData();
  form.append(
    "file",
    new Blob([bytes], { type: mimeType }),
    `receipt.${extFromMime(mimeType)}`,
  );
  form.append("output_format", "json");
  form.append("custom_instructions", SYSTEM_INSTRUCTION);
  form.append("prompt_mode", "append");
  form.append("json_options", JSON.stringify(toStandardJsonSchema(RESPONSE_SCHEMA)));

  let resp: Response;
  try {
    resp = await fetch(
      "https://extraction-api.nanonets.com/api/v1/extract/sync",
      {
        method: "POST",
        // Don't set Content-Type manually — fetch needs to generate the
        // multipart boundary itself from the FormData body.
        headers: { "Authorization": `Bearer ${NANONETS_API_KEY}` },
        body: form,
      },
    );
  } catch (e) {
    console.error("[parse-receipt] Nanonets fetch failed:", e);
    return { ok: false, status: 502, error: UNREACHABLE_ERROR };
  }

  if (!resp.ok) {
    const errText = await resp.text();
    console.error("[parse-receipt] Nanonets error:", resp.status, errText);
    const status = resp.status === 429 ? 429 : 502;
    return {
      ok: false,
      status,
      error: status === 429 ? RATE_LIMIT_ERROR : GENERIC_READ_ERROR,
    };
  }

  let respJson: any;
  try {
    respJson = await resp.json();
  } catch (e) {
    console.error("[parse-receipt] Failed to parse Nanonets response JSON:", e);
    return { ok: false, status: 502, error: GENERIC_READ_ERROR };
  }

  const content = respJson?.result?.json?.content;
  if (!content || typeof content !== "object") {
    console.error(
      "[parse-receipt] No content in Nanonets response:",
      JSON.stringify(respJson),
    );
    return { ok: false, status: 502, error: GENERIC_READ_ERROR };
  }

  return { ok: true, data: content };
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: CORS_HEADERS });
  }

  let body: { image?: string; mimeType?: string; provider?: string };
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

  // Defaults to gemini so any existing caller that doesn't send `provider`
  // keeps working unchanged.
  const provider = (body.provider ?? "gemini").toLowerCase() as Provider;
  if (!PROVIDERS.includes(provider)) {
    return jsonResponse({ error: `Unknown provider: ${provider}` }, 400);
  }

  let result: ProviderResult;
  switch (provider) {
    case "gemini":
      result = await callGemini(image, mimeType);
      break;
    case "mistral":
      result = await callMistral(image, mimeType);
      break;
    case "nanonets":
      result = await callNanonets(image, mimeType);
      break;
  }

  // Every provider shares RESPONSE_SCHEMA, so a `receipt_found: false`
  // result — a well-formed but empty extraction, e.g. the model was given
  // a non-receipt photo — can be caught here once instead of duplicating
  // the check inside callGemini/callMistral/callNanonets. Converting it to
  // a non-200 response lets the client's existing status!=200 error path
  // (and the snackbar it already shows) handle it the same as any other
  // scan failure, instead of a "successful" scan that silently blanks out
  // Step 3's form.
  if (
    result.ok && typeof result.data === "object" && result.data !== null &&
    (result.data as Record<string, unknown>).receipt_found === false
  ) {
    result = { ok: false, status: 422, error: NO_RECEIPT_ERROR };
  }

  if (!result.ok) {
    return jsonResponse({ error: result.error }, result.status);
  }
  return jsonResponse({ data: result.data }, 200);
});