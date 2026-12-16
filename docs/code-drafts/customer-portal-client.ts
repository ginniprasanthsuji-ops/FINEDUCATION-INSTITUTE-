/**
 * REVIEW-ONLY CUSTOMER PORTAL CLIENT — NOT CONNECTED TO index.html.
 *
 * Requires a configured Supabase browser client created with the project's
 * publishable key (never a service-role key), and a deployed/tested
 * "customer-requests" Edge Function. Do not activate until the intended
 * project and backup gates are confirmed and the SQL/Edge Function tests pass.
 */
import type { SupabaseClient } from "https://esm.sh/@supabase/supabase-js@2.95.0";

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
