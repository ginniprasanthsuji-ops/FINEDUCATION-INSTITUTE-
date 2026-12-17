/**
 * REVIEW-ONLY SOURCE DRAFT — NOT DEPLOYED.
 * Admin Customer Requests API. All privileged database operations use
 * caller-scoped SECURITY DEFINER RPCs; no service-role key is used here.
 *
 * Required secrets:
 * - SUPABASE_URL
 * - SUPABASE_PUBLISHABLE_KEYS (default) or SUPABASE_ANON_KEY
 * - CUSTOMER_PORTAL_ORIGINS (comma-separated exact origins)
 *
 * Prerequisite: review-only SQL draft successfully tested on a disposable
 * Supabase project, including all Admin bridge RPC grants and RLS tests.
 */
import { createClient } from "npm:@supabase/supabase-js@2.95.0";

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
const STATUSES = new Set(["submitted", "in_review", "waiting_for_customer", "resolved", "closed"]);
const CATEGORIES = new Set([
  "complaint", "service_request", "order_enquiry", "itr_support",
  "sip_registration", "sip_start", "sip_pause", "sip_date_change",
  "sip_topup", "sip_enquiry",
]);
const MAX_QUERY_LENGTH = 1200;
const MAX_BODY_BYTES = 8 * 1024;

function json(data: unknown, status: number, origin?: string) {
  const headers = new Headers({
    "Content-Type": "application/json; charset=utf-8",
    "Cache-Control": "no-store",
    "Vary": "Origin",
  });
  if (origin) {
    headers.set("Access-Control-Allow-Origin", origin);
    headers.set("Access-Control-Allow-Methods", "GET, POST, PATCH, OPTIONS");
    headers.set("Access-Control-Allow-Headers", "authorization, apikey, x-client-info, content-type");
    headers.set("Access-Control-Max-Age", "600");
  }
  return new Response(JSON.stringify(data), { status, headers });
}

function encodeCursor(row: { created_at: string; id: string }) {
  const raw = btoa(JSON.stringify({ created_at: row.created_at, id: row.id }));
  return raw.replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/g, "");
}

function decodeCursor(value: string | null) {
  if (!value) return null;
  if (value.length > 512 || !/^[A-Za-z0-9_-]+$/.test(value)) return undefined;
  try {
    const base = value.replace(/-/g, "+").replace(/_/g, "/");
    const parsed = JSON.parse(atob(base + "=".repeat((4 - base.length % 4) % 4)));
    if (!parsed || typeof parsed !== "object" || Array.isArray(parsed) ||
        Object.keys(parsed).sort().join(",") !== "created_at,id" ||
        typeof parsed.created_at !== "string" || !Number.isFinite(Date.parse(parsed.created_at)) ||
        typeof parsed.id !== "string" || !UUID.test(parsed.id)) return undefined;
    return { created_at: new Date(parsed.created_at).toISOString(), id: parsed.id };
  } catch {
    return undefined;
  }
}

function errorCode(error: { code?: string; message?: string }) {
  if (error.code === "42501") return { status: 403, error: "forbidden" };
  if (error.code === "P0002") return { status: 404, error: "not_found" };
  if (error.code === "23514") return { status: 409, error: "invalid_status_transition" };
  if (error.code === "22023") {
    const message = error.message ?? "";
    if (message.includes("invalid_status_transition")) return { status: 409, error: "invalid_status_transition" };
    return { status: 422, error: "validation_error" };
  }
  return { status: 500, error: "internal_error" };
}

Deno.serve(async (req: Request) => {
  const origins = (Deno.env.get("CUSTOMER_PORTAL_ORIGINS") ?? "")
    .split(",").map((v) => v.trim()).filter(Boolean);
  const reqOrigin = req.headers.get("Origin") ?? "";
  const origin = reqOrigin && origins.includes(reqOrigin) ? reqOrigin : undefined;

  if (reqOrigin && !origin) return json({ error: "origin_not_allowed" }, 403);
  if (req.method === "OPTIONS") {
    return origin
      ? new Response(null, { status: 204, headers: {
          "Access-Control-Allow-Origin": origin,
          "Access-Control-Allow-Methods": "GET, POST, PATCH, OPTIONS",
          "Access-Control-Allow-Headers": "authorization, apikey, x-client-info, content-type",
          "Access-Control-Max-Age": "600",
          "Vary": "Origin",
        } })
      : json({ error: "origin_not_allowed" }, 403);
  }

  const url = new URL(req.url);
  if (url.search.length > MAX_QUERY_LENGTH) return json({ error: "query_too_large" }, 414, origin);
  if (!["GET", "POST", "PATCH"].includes(req.method)) {
    return json({ error: "method_not_allowed" }, 405, origin);
  }

  const authHeader = req.headers.get("Authorization") ?? "";
  const match = authHeader.match(/^Bearer\s+(.+)$/i);
  if (!match) return json({ error: "unauthenticated" }, 401, origin);

  let publishableKey = Deno.env.get("SUPABASE_ANON_KEY");
  const keyMap = Deno.env.get("SUPABASE_PUBLISHABLE_KEYS");
  if (keyMap) {
    try { publishableKey = (JSON.parse(keyMap) as Record<string, string>).default; }
    catch { return json({ error: "service_unavailable" }, 503, origin); }
  }
  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  if (!supabaseUrl || !publishableKey) return json({ error: "service_unavailable" }, 503, origin);

  const supabase = createClient(supabaseUrl, publishableKey, {
    auth: { persistSession: false, autoRefreshToken: false },
    global: { headers: { Authorization: authHeader } },
  });

  try {
    const { data: identity, error: authError } = await supabase.auth.getUser(match[1]);
    if (authError || !identity.user) return json({ error: "unauthenticated" }, 401, origin);

    const id = url.searchParams.get("id");
    if (req.method === "GET" && id !== null) {
      if (!UUID.test(id)) return json({ error: "invalid_request_id" }, 422, origin);
      const { data, error } = await supabase.rpc("admin_get_customer_request_detail", {
        p_request_id: id,
      });
      if (error) {
        const mapped = errorCode(error);
        return json({ error: mapped.error }, mapped.status, origin);
      }
      if (!data) return json({ error: "not_found" }, 404, origin);
      return json(data, 200, origin);
    }

    if (req.method === "GET") {
      const status = url.searchParams.get("status");
      const category = url.searchParams.get("category");
      const prefix = url.searchParams.get("q");
      const limitRaw = url.searchParams.get("limit") ?? "20";
      if (status && !STATUSES.has(status)) return json({ error: "invalid_status_filter" }, 422, origin);
      if (category && !CATEGORIES.has(category)) return json({ error: "invalid_category_filter" }, 422, origin);
      if (prefix && !/^FD-[A-Z0-9]{1,10}$/.test(prefix)) return json({ error: "invalid_request_prefix" }, 422, origin);
      if (!/^(?:[1-9]|[1-4][0-9]|50)$/.test(limitRaw)) return json({ error: "invalid_page_limit" }, 422, origin);
      const limit = Number(limitRaw);
      const cursor = decodeCursor(url.searchParams.get("cursor"));
      if (cursor === undefined) return json({ error: "invalid_page_cursor" }, 422, origin);

      const { data, error } = await supabase.rpc("admin_list_customer_requests", {
        p_status: status || null,
        p_category: category || null,
        p_request_number_prefix: prefix || null,
        p_limit: limit,
        p_before_created_at: cursor?.created_at ?? null,
        p_before_id: cursor?.id ?? null,
      });
      if (error) {
        const mapped = errorCode(error);
        return json({ error: mapped.error }, mapped.status, origin);
      }
      const rows = Array.isArray(data) ? data : [];
      const hasMore = rows.length > limit;
      const items = rows.slice(0, limit);
      const last = items.length ? items[items.length - 1] : null;
      return json({
        requests: items,
        next_cursor: hasMore && last ? encodeCursor(last) : null,
      }, 200, origin);
    }

    const declaredLength = Number(req.headers.get("content-length") ?? "0");
    if (declaredLength > MAX_BODY_BYTES) return json({ error: "payload_too_large" }, 413, origin);
    if (!(req.headers.get("content-type") ?? "").toLowerCase().startsWith("application/json")) {
      return json({ error: "content_type_must_be_json" }, 415, origin);
    }
    const bytes = new Uint8Array(await req.arrayBuffer());
    if (bytes.byteLength > MAX_BODY_BYTES) return json({ error: "payload_too_large" }, 413, origin);
    let body: unknown;
    try { body = JSON.parse(new TextDecoder().decode(bytes)); }
    catch { return json({ error: "invalid_json" }, 400, origin); }
    if (!body || typeof body !== "object" || Array.isArray(body) || !UUID.test(id ?? "")) {
      return json({ error: "invalid_request" }, 422, origin);
    }
    const record = body as Record<string, unknown>;

    if (req.method === "PATCH") {
      if (Object.keys(record).sort().join(",") !== "operation,status" ||
          record.operation !== "set_status" || typeof record.status !== "string" ||
          !STATUSES.has(record.status)) {
        return json({ error: "validation_error" }, 422, origin);
      }
      const { data, error } = await supabase.rpc("admin_transition_customer_request", {
        p_request_id: id,
        p_new_status: record.status,
      });
      if (error) {
        const mapped = errorCode(error);
        return json({ error: mapped.error }, mapped.status, origin);
      }
      return json({ status: data }, 200, origin);
    }

    if (req.method === "POST") {
      if (Object.keys(record).sort().join(",") !== "note,operation" ||
          record.operation !== "add_note" || typeof record.note !== "string" ||
          record.note.trim().length < 1 || record.note.trim().length > 4000) {
        return json({ error: "validation_error" }, 422, origin);
      }
      const { data, error } = await supabase.rpc("admin_add_customer_request_note", {
        p_request_id: id,
        p_note: record.note.trim(),
      });
      if (error) {
        const mapped = errorCode(error);
        return json({ error: mapped.error }, mapped.status, origin);
      }
      return json({ note_id: data }, 201, origin);
    }

    return json({ error: "method_not_allowed" }, 405, origin);
  } catch {
    console.error("admin-customer-requests unexpected failure");
    return json({ error: "internal_error" }, 500, origin);
  }
});
