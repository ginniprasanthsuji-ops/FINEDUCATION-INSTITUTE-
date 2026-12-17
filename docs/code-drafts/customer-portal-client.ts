/**
 * REVIEW-ONLY CUSTOMER PORTAL CLIENT — NOT CONNECTED TO index.html.
 *
 * Requires a configured Supabase browser client created with the project's
 * publishable key (never a service-role key), and a deployed/tested
 * "customer-requests" Edge Function. Do not activate until the intended
 * project and backup gates are confirmed and the SQL/Edge Function tests pass.
 */
import type { SupabaseClient } from "@supabase/supabase-js";

export type CustomerRequestCategory =
  | "complaint"
  | "service_request"
  | "order_enquiry"
  | "itr_support"
  | "sip_registration"
  | "sip_start"
  | "sip_pause"
  | "sip_date_change"
  | "sip_topup"
  | "sip_enquiry";

const CATEGORY_BY_LABEL: Array<[string, CustomerRequestCategory]> = [
  ["Complaint", "complaint"],
  ["New Service Request", "service_request"],
  ["Order Status Enquiry", "order_enquiry"],
  ["Income Tax Filing", "itr_support"],
  ["SIP New Registration", "sip_registration"],
  ["SIP Start", "sip_start"],
  ["SIP Pause", "sip_pause"],
  ["SIP Date Change", "sip_date_change"],
  ["SIP Top-up", "sip_topup"],
  ["SIP Doubts & Enquiry", "sip_enquiry"],
];

const FORM_KEYS: Record<CustomerRequestCategory, readonly string[]> = {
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

export function normalizeIndianPhone(input: string): string {
  const compact = input.replace(/[\s()-]/g, "").replace(/^\+/, "");
  const digits = compact.startsWith("91") ? compact.slice(2) : compact;
  if (!/^[6-9][0-9]{9}$/.test(digits)) {
    throw new Error("Enter a valid 10-digit Indian mobile number.");
  }
  return `+91${digits}`;
}

/** Sends SMS OTP. Supabase Auth provider/SMS configuration is required. */
export async function sendCustomerOtp(
  supabase: SupabaseClient,
  phoneInput: string,
): Promise<void> {
  const phone = normalizeIndianPhone(phoneInput);
  const { error } = await supabase.auth.signInWithOtp({ phone });
  if (error) throw new Error("OTP could not be sent. Please try again later.");
}

/** Verifies SMS OTP and returns only the authenticated user's verified phone. */
export async function verifyCustomerOtp(
  supabase: SupabaseClient,
  phoneInput: string,
  token: string,
): Promise<{ userId: string; phone: string }> {
  const phone = normalizeIndianPhone(phoneInput);
  if (!/^\d{6}$/.test(token)) throw new Error("Enter the 6-digit OTP.");
  const { data, error } = await supabase.auth.verifyOtp({
    phone,
    token,
    type: "sms",
  });
  if (error || !data.user) throw new Error("OTP verification failed.");
  const { data: verified, error: userError } = await supabase.auth.getUser();
  if (userError || !verified.user || verified.user.id !== data.user.id) {
    throw new Error("Could not verify the signed-in customer.");
  }
  const verifiedPhone = verified.user.phone;
  if (!verifiedPhone) throw new Error("Verified account has no phone number.");
  return { userId: verified.user.id, phone: verifiedPhone };
}

function categoryFromLabel(label: string): CustomerRequestCategory {
  const match = CATEGORY_BY_LABEL.find(([prefix]) => label.startsWith(prefix));
  if (!match) throw new Error("Select a valid request category.");
  return match[1];
}

/**
 * Builds only allow-listed dynamic fields. Never sends the typed phone or
 * display name as identity; the Edge Function derives identity from the JWT.
 */
export function buildCustomerRequestPayload(input: {
  selectedLabel: string;
  details: string;
  dynamicFields: Record<string, string | number | null | undefined>;
}) {
  const category = categoryFromLabel(input.selectedLabel);
  const details = input.details.trim();
  if (!details || details.length > 5000) {
    throw new Error("Enter request details (maximum 5,000 characters).");
  }
  const form_data: Record<string, string | number> = {};
  for (const key of FORM_KEYS[category]) {
    const value = input.dynamicFields[key];
    if (value === null || value === undefined || String(value).trim() === "") continue;
    if (typeof value !== "string" && typeof value !== "number") {
      throw new Error("Invalid form field.");
    }
    form_data[key] = typeof value === "string" ? value.trim() : value;
  }
  return {
    category,
    subject: input.selectedLabel.trim().slice(0, 160),
    details,
    form_data,
  };
}

/**
 * Creates one request. Caller must retain idempotencyKey when retrying the
 * same submission; generate a fresh UUID only for a genuinely new request.
 */
export async function createCustomerRequest(
  supabase: SupabaseClient,
  input: {
    selectedLabel: string;
    details: string;
    dynamicFields: Record<string, string | number | null | undefined>;
    idempotencyKey: string;
  },
) {
  if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(input.idempotencyKey)) {
    throw new Error("A valid request idempotency key is required.");
  }
  const { data: userData, error: userError } = await supabase.auth.getUser();
  if (userError || !userData.user) throw new Error("Please sign in with OTP first.");

  const payload = buildCustomerRequestPayload(input);
  const { data, error } = await supabase.functions.invoke("customer-requests", {
    body: payload,
    headers: { "Idempotency-Key": input.idempotencyKey },
  });
  if (error) throw new Error("Your request could not be saved. Please retry safely.");
  return data;
}

/** Logout clears the Supabase Auth session on this device. */
export async function signOutCustomer(supabase: SupabaseClient): Promise<void> {
  const { error } = await supabase.auth.signOut();
  if (error) throw new Error("Could not sign out. Please retry.");
}


export type CustomerRequestListItem = {
  id: string;
  request_number: string;
  category: CustomerRequestCategory;
  subject: string;
  status: string;
  created_at: string;
  updated_at: string;
};

export type CustomerRequestDetail = CustomerRequestListItem & {
  details: string;
  form_data: Record<string, string | number>;
};

export type CustomerRequestStatusEvent = {
  event_type: string;
  new_status: string | null;
  created_at: string;
};

export type CustomerRequestPage = {
  requests: CustomerRequestListItem[];
  next_cursor: string | null;
};

export type CustomerRequestDetailResponse = {
  request: CustomerRequestDetail;
  status_history: CustomerRequestStatusEvent[];
};

type CustomerReadConfig = {
  /** Exact deployed function URL, e.g. https://PROJECT.supabase.co/functions/v1/customer-requests */
  functionUrl: string;
  /** Supabase publishable/anon key only. Never pass a service-role key. */
  publishableKey: string;
};

async function customerRead<T>(
  supabase: SupabaseClient,
  config: CustomerReadConfig,
  query: URLSearchParams,
): Promise<T> {
  if (!/^https:\/\/[^\s]+\/functions\/v1\/customer-requests$/.test(config.functionUrl)) {
    throw new Error("Customer request API URL is not configured correctly.");
  }
  if (!config.publishableKey.trim()) {
    throw new Error("Customer request API key is not configured.");
  }
  const { data: sessionData, error: sessionError } = await supabase.auth.getSession();
  const accessToken = sessionData.session?.access_token;
  if (sessionError || !accessToken) throw new Error("Please sign in with OTP first.");

  // Verify the session with Auth before using its access token for a protected read.
  const { data: userData, error: userError } = await supabase.auth.getUser(accessToken);
  if (userError || !userData.user) throw new Error("Your session is invalid. Please sign in again.");

  const url = new URL(config.functionUrl);
  url.search = query.toString();
  const response = await fetch(url.toString(), {
    method: "GET",
    headers: {
      Authorization: `Bearer ${accessToken}`,
      apikey: config.publishableKey,
      Accept: "application/json",
    },
    cache: "no-store",
  });
  let body: unknown;
  try {
    body = await response.json();
  } catch {
    throw new Error("The request service returned an invalid response.");
  }
  if (!response.ok) {
    const code = body && typeof body === "object" && "error" in body
      ? String((body as { error: unknown }).error)
      : "unknown_error";
    if (response.status === 401) throw new Error("Please sign in again to view your requests.");
    if (response.status === 404) throw new Error("The requested record was not found.");
    if (response.status === 422) throw new Error("The request query is invalid.");
    if (response.status === 429) throw new Error("Too many requests. Please wait and retry.");
    throw new Error(`Could not load customer requests (${code}).`);
  }
  return body as T;
}

/** Lists only the signed-in customer's requests. Cursor is opaque; pass back unchanged. */
export async function listCustomerRequests(
  supabase: SupabaseClient,
  config: CustomerReadConfig,
  options: { limit?: number; cursor?: string | null } = {},
): Promise<CustomerRequestPage> {
  const limit = options.limit ?? 20;
  if (!Number.isInteger(limit) || limit < 1 || limit > 50) {
    throw new Error("Page size must be between 1 and 50.");
  }
  if (options.cursor && (options.cursor.length > 512 || !/^[A-Za-z0-9_-]+$/.test(options.cursor))) {
    throw new Error("Invalid request page cursor.");
  }
  const query = new URLSearchParams({ limit: String(limit) });
  if (options.cursor) query.set("cursor", options.cursor);
  return customerRead<CustomerRequestPage>(supabase, config, query);
}

/** Reads one request; the Edge Function enforces ownership and returns safe status history. */
export async function getCustomerRequestDetail(
  supabase: SupabaseClient,
  config: CustomerReadConfig,
  requestId: string,
): Promise<CustomerRequestDetailResponse> {
  if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(requestId)) {
    throw new Error("Invalid request ID.");
  }
  return customerRead<CustomerRequestDetailResponse>(
    supabase,
    config,
    new URLSearchParams({ id: requestId }),
  );
}
