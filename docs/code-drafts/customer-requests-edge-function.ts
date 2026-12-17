/**
 * REVIEW-ONLY SOURCE DRAFT — NOT DEPLOYED.
 * Customer request creation endpoint.
 *
 * Prerequisites:
 * - Tested CRM SQL draft installed in a disposable Supabase project.
 * - SUPABASE_URL and SUPABASE_PUBLISHABLE_KEYS (or legacy SUPABASE_ANON_KEY).
 * - CUSTOMER_PORTAL_ORIGINS as a comma-separated exact-origin allow-list.
 * - Frontend OTP session and UUID Idempotency-Key header.
 *
 * Never add a service-role key to this customer-facing function.
 */
import { createClient } from "npm:@supabase/supabase-js@2.95.0";

const MAX_BODY_BYTES = 12 * 1024;
const CATEGORIES = new Set([
  "complaint", "service_request", "order_enquiry", "itr_support",
  "sip_registration", "sip_start", "sip_pause", "sip_date_change",
  "sip_topup", "sip_enquiry",
]);

const FORM_KEYS: Record<string, string[]> = {
  complaint: [],
  service_request: [],
  order_enquiry: [],
  itr_support: ["itrYear", "itrIncome"],
  sip_registration: ["sipNewFund", "sipAmount", "sipDate", "sipDuration"],
  sip_start: ["sipFundName", "sipLastFour", "sipStartMonth", "sipStartAmount"],
  sip_pause: ["sipFundName", "sipLastFour", "sipPauseMonth", "sipPauseReason"],
  sip_date_change: ["sipFundName", "sipLastFour", "sipCurrentDate", "sipNewDate", "sipEffectiveMonth"],
  sip_topup: ["sipFundName", "sipLastFour", "sipCurrentAmount", "sipNewAmount", "sipEffectiveMonth"],
  sip_enquiry: [],
};

const REQUIRED_KEYS: Record<string, string[]> = {
  complaint: [],
  service_request: [],
  order_enquiry: [],
  itr_support: ["itrYear", "itrIncome"],
  sip_registration: ["sipAmount"],
  sip_start: ["sipStartMonth", "sipStartAmount"],
  sip_pause: ["sipPauseMonth"],
  sip_date_change: ["sipCurrentDate", "sipNewDate", "sipEffectiveMonth"],
  sip_topup: ["sipCurrentAmount", "sipNewAmount", "sipEffectiveMonth"],
  sip_enquiry: [],
};

const SENSITIVE_VALUE =
  /(?:\b[A-Z]{5}[0-9]{4}[A-Z]\b|\b[0-9]{12}\b|\b(?:otp|password|aadhaar|pan\s*card|bank\s*account|ifsc)\b)/i;

function json(data: unknown, status: number, origin?: string) {
  const headers = new Headers({
    "Content-Type": "application/json; charset=utf-8",
    "Cache-Control": "no-store",
    "Vary": "Origin",
  });
  if (origin) {
    headers.set("Access-Control-Allow-Origin", origin);
    headers.set("Access-Control-Allow-Methods", "GET, POST, OPTIONS");
    headers.set("Access-Control-Allow-Headers", "authorization, apikey, x-client-info, content-type, idempotency-key");
    headers.set("Access-Control-Max-Age", "600");
  }
  return new Response(JSON.stringify(data), { status, headers });
}

function isUuid(value: unknown): value is string {
  return typeof value === "string" &&
    /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(value);
}

function validatePayload(value: unknown) {
  if (!value || typeof value !== "object" || Array.isArray(value)) return null;
  const body = value as Record<string, unknown>;
  const allowedTopLevel = ["category", "subject", "details", "form_data"];
  if (Object.keys(body).some((key) => !allowedTopLevel.includes(key))) return null;

  const category = body.category;
  const subject = body.subject;
  const details = body.details;
  const form_data = body.form_data;
  if (typeof category !== "string" || !CATEGORIES.has(category)) return null;
  if (typeof subject !== "string" || subject.trim().length < 1 || subject.trim().length > 160) return null;
  if (typeof details !== "string" || details.trim().length < 1 || details.trim().length > 5000) return null;
  if (SENSITIVE_VALUE.test(subject + " " + details)) return null;
  if (!form_data || typeof form_data !== "object" || Array.isArray(form_data)) return null;

  const suppliedFields = form_data as Record<string, unknown>;
  if (Object.keys(suppliedFields).some((key) => !FORM_KEYS[category].includes(key))) return null;
  if (Object.keys(suppliedFields).some((key) => typeof suppliedFields[key] !== "string" && typeof suppliedFields[key] !== "number")) return null;
  const fields = Object.fromEntries(
    Object.entries(suppliedFields).filter(([, raw]) =>
      typeof raw !== "string" || raw.trim() !== ""
    ),
  );

  for (const key of REQUIRED_KEYS[category]) {
    if (fields[key] === undefined || String(fields[key]).trim() === "") return null;
  }
  for (const [key, raw] of Object.entries(fields)) {
    const text = String(raw).trim();
    if (text.length > 160 || SENSITIVE_VALUE.test(text)) return null;
    if (key === "sipLastFour" && !/^[0-9]{4}$/.test(text)) return null;
  }

  const amountKeys = category === "sip_registration" ? ["sipAmount"]
    : category === "sip_start" ? ["sipStartAmount"]
    : category === "sip_topup" ? ["sipCurrentAmount", "sipNewAmount"] : [];
  for (const key of amountKeys) {
    const amount = Number(fields[key]);
    if (!Number.isFinite(amount) || amount < 100 || amount > 10_000_000) return null;
  }

  const monthKeys = category === "sip_start" ? ["sipStartMonth"]
    : category === "sip_pause" ? ["sipPauseMonth"]
    : ["sip_date_change", "sip_topup"].includes(category) ? ["sipEffectiveMonth"] : [];
  for (const key of monthKeys) {
    if (typeof fields[key] !== "string" || !/^[0-9]{4}-(0[1-9]|1[0-2])$/.test(fields[key] as string)) return null;
  }

  if (category === "sip_date_change") {
    for (const key of ["sipCurrentDate", "sipNewDate"]) {
      if (!/^([1-9]|1[0-9]|2[0-8])$/.test(String(fields[key] ?? ""))) return null;
    }
  }
  if (category === "sip_registration" && fields.sipDate !== undefined &&
      String(fields.sipDate) !== "" && !/^([1-9]|1[0-9]|2[0-8])$/.test(String(fields.sipDate))) return null;

  return {
    category,
    subject: subject.trim(),
    details: details.trim(),
    form_data: fields,
  };
}

Deno.serve(async (req: Request) => {
  const configuredOrigins = (Deno.env.get("CUSTOMER_PORTAL_ORIGINS") ?? "")
    .split(",").map((item) => item.trim()).filter(Boolean);
  const requestOrigin = req.headers.get("Origin") ?? "";
  const allowedOrigin = requestOrigin && configuredOrigins.includes(requestOrigin) ? requestOrigin : undefined;

  if (requestOrigin && !allowedOrigin) {
    return json({ error: "origin_not_allowed" }, 403);
  }
  if (req.method === "OPTIONS") {
    return allowedOrigin
      ? new Response(null, {
          status: 204,
          headers: {
            "Access-Control-Allow-Origin": allowedOrigin,
            "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
            "Access-Control-Allow-Headers": "authorization, apikey, x-client-info, content-type, idempotency-key",
            "Access-Control-Max-Age": "600",
            "Vary": "Origin",
          },
        })
      : json({ error: "origin_not_allowed" }, 403);
  }
  if (!["GET", "POST"].includes(req.method)) return json({ error: "method_not_allowed" }, 405, allowedOrigin);
  const requestUrl = new URL(req.url);
  if (requestUrl.search.length > 1200) return json({ error: "query_too_large" }, 414, allowedOrigin);
  if (req.method === "POST" && !(req.headers.get("content-type") ?? "").toLowerCase().startsWith("application/json")) {
    return json({ error: "content_type_must_be_json" }, 415, allowedOrigin);
  }

  const authHeader = req.headers.get("Authorization") ?? "";
  const tokenMatch = authHeader.match(/^Bearer\s+(.+)$/i);
  const idempotencyKey = req.headers.get("Idempotency-Key");
  if (!tokenMatch) return json({ error: "unauthenticated" }, 401, allowedOrigin);
  if (req.method === "POST" && !isUuid(idempotencyKey)) {
    return json({ error: "missing_or_invalid_idempotency_key" }, 422, allowedOrigin);
  }

  const url = Deno.env.get("SUPABASE_URL");
  const publishableMap = Deno.env.get("SUPABASE_PUBLISHABLE_KEYS");
  let publishableKey = Deno.env.get("SUPABASE_ANON_KEY");
  if (publishableMap) {
    try {
      publishableKey = (JSON.parse(publishableMap) as Record<string, string>).default;
    } catch {
      console.error("customer-requests publishable key configuration invalid");
      return json({ error: "service_unavailable" }, 503, allowedOrigin);
    }
  }
  if (!url || !publishableKey) {
    console.error("customer-requests configuration missing");
    return json({ error: "service_unavailable" }, 503, allowedOrigin);
  }

  const supabase = createClient(url, publishableKey, {
    auth: { persistSession: false, autoRefreshToken: false },
    global: { headers: { Authorization: authHeader } },
  });

  try {
    const { data: userResult, error: authError } = await supabase.auth.getUser(tokenMatch[1]);
    if (authError || !userResult.user) return json({ error: "unauthenticated" }, 401, allowedOrigin);

    if (req.method === "GET") {
      const requestId = requestUrl.searchParams.get("id");
      if (requestId !== null) {
        if (!isUuid(requestId)) return json({ error: "invalid_request_id" }, 422, allowedOrigin);
        const { data: row, error: detailError } = await supabase
          .from("customer_requests")
          .select("id,request_number,category,subject,details,form_data,status,created_at,updated_at")
          .eq("id", requestId)
          .eq("customer_user_id", userResult.user.id)
          .maybeSingle();
        if (detailError) {
          console.error("customer request detail query failed", { code: detailError.code });
          return json({ error: "internal_error" }, 500, allowedOrigin);
        }
        if (!row) return json({ error: "not_found" }, 404, allowedOrigin);

        const { data: history, error: historyError } = await supabase.rpc(
          "get_my_customer_request_status_history",
          { p_request_id: requestId },
        );
        if (historyError) {
          if (historyError.code === "P0002") return json({ error: "not_found" }, 404, allowedOrigin);
          console.error("customer request history RPC failed", { code: historyError.code });
          return json({ error: "internal_error" }, 500, allowedOrigin);
        }
        return json({
          request: row,
          status_history: Array.isArray(history) ? history : [],
        }, 200, allowedOrigin);
      }

      const limitRaw = requestUrl.searchParams.get("limit") ?? "20";
      if (!/^(?:[1-9]|[1-4][0-9]|50)$/.test(limitRaw)) {
        return json({ error: "invalid_page_limit" }, 422, allowedOrigin);
      }
      const limit = Number(limitRaw);
      const cursorValue = requestUrl.searchParams.get("cursor");
      let cursor: { created_at: string; id: string } | null = null;
      if (cursorValue) {
        if (cursorValue.length > 512 || !/^[A-Za-z0-9_-]+$/.test(cursorValue)) {
          return json({ error: "invalid_page_cursor" }, 422, allowedOrigin);
        }
        try {
          const normalized = cursorValue.replace(/-/g, "+").replace(/_/g, "/");
          const decoded = JSON.parse(atob(normalized + "=".repeat((4 - normalized.length % 4) % 4)));
          if (!decoded || typeof decoded !== "object" || Array.isArray(decoded) ||
              Object.keys(decoded).sort().join(",") !== "created_at,id" ||
              typeof decoded.created_at !== "string" || !Number.isFinite(Date.parse(decoded.created_at)) ||
              !isUuid(decoded.id)) throw new Error("invalid_cursor");
          cursor = { created_at: new Date(decoded.created_at).toISOString(), id: decoded.id };
        } catch {
          return json({ error: "invalid_page_cursor" }, 422, allowedOrigin);
        }
      }

      let query = supabase
        .from("customer_requests")
        .select("id,request_number,category,subject,status,created_at,updated_at")
        .eq("customer_user_id", userResult.user.id)
        .order("created_at", { ascending: false })
        .order("id", { ascending: false })
        .limit(limit + 1);
      if (cursor) {
        const filter = "created_at.lt." + cursor.created_at +
          ",and(created_at.eq." + cursor.created_at + ",id.lt." + cursor.id + ")";
        query = query.or(filter);
      }
      const { data: rows, error: listError } = await query;
      if (listError) {
        console.error("customer request list query failed", { code: listError.code });
        return json({ error: "internal_error" }, 500, allowedOrigin);
      }
      const found = Array.isArray(rows) ? rows : [];
      const hasMore = found.length > limit;
      const requests = found.slice(0, limit);
      const last = requests.length ? requests[requests.length - 1] : null;
      const nextCursor = hasMore && last
        ? btoa(JSON.stringify({ created_at: last.created_at, id: last.id }))
            .replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/g, "")
        : null;
      return json({ requests, next_cursor: nextCursor }, 200, allowedOrigin);
    }

    const declaredLength = Number(req.headers.get("content-length") ?? "0");
    if (declaredLength > MAX_BODY_BYTES) return json({ error: "payload_too_large" }, 413, allowedOrigin);
    const bytes = new Uint8Array(await req.arrayBuffer());
    if (bytes.byteLength > MAX_BODY_BYTES) return json({ error: "payload_too_large" }, 413, allowedOrigin);
    let raw: unknown;
    try {
      raw = JSON.parse(new TextDecoder().decode(bytes));
    } catch {
      return json({ error: "invalid_json" }, 400, allowedOrigin);
    }
    const payload = validatePayload(raw);
    if (!payload) return json({ error: "validation_error" }, 422, allowedOrigin);

    const { data, error } = await supabase.rpc("create_customer_request", {
      p_idempotency_key: idempotencyKey,
      p_category: payload.category,
      p_subject: payload.subject,
      p_details: payload.details,
      p_form_data: payload.form_data,
    });
    if (error) {
      const message = error.message ?? "";
      if (message.includes("rate_limited")) return json({ error: "rate_limited" }, 429, allowedOrigin);
      if (message.includes("idempotency_key_payload_mismatch")) return json({ error: "idempotency_conflict" }, 409, allowedOrigin);
      if (message.includes("request_in_progress_retry")) return json({ error: "request_in_progress_retry" }, 409, allowedOrigin);
      if (message.includes("invalid_") || message.includes("required_form_field_missing")) {
        return json({ error: "validation_error" }, 422, allowedOrigin);
      }
      console.error("customer-requests RPC failed", { code: error.code });
      return json({ error: "internal_error" }, 500, allowedOrigin);
    }

    const row = Array.isArray(data) ? data[0] : null;
    if (!row) return json({ error: "internal_error" }, 500, allowedOrigin);
    return json({
      request: {
        id: row.request_id,
        request_number: row.request_number,
        category: payload.category,
        subject: payload.subject,
        status: row.request_status,
        created_at: row.request_created_at,
      },
      idempotent_replay: row.idempotent_replay,
    }, row.idempotent_replay ? 200 : 201, allowedOrigin);
  } catch {
    console.error("customer-requests unexpected failure");
    return json({ error: "internal_error" }, 500, allowedOrigin);
  }
});
