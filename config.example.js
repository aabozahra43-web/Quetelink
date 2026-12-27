// =========================================================
// QuoteLink — central configuration
// Copy this file to `config.js` and fill in your values.
// `config.js` is what the app imports. Keep the same export names.
// =========================================================

// Supabase: Project Settings > API
export const SUPABASE_URL = "https://YOUR-PROJECT-REF.supabase.co";
export const SUPABASE_ANON_KEY = "YOUR-SUPABASE-ANON-PUBLIC-KEY";

// Branding
export const BRAND_NAME = "QuoteLink";
export const COMPANY_NAME = "AboZahra Tech";
export const SUPPORT_EMAIL = "ahmed@abozahratech.com";

// Pricing
export const LICENSE_PRICE_LABEL = "$170";

// Checkout
// Leave empty to open the Purchase Request modal.
// Paste your Creem.io checkout link here later to redirect buyers directly.
export const CHECKOUT_URL = "";

// Free plan
export const FREE_DOCUMENT_LIMIT = 3;

// Convenience object for pages that prefer one import
export const APP_CONFIG = {
  SUPABASE_URL,
  SUPABASE_ANON_KEY,
  BRAND_NAME,
  COMPANY_NAME,
  SUPPORT_EMAIL,
  LICENSE_PRICE_LABEL,
  CHECKOUT_URL,
  FREE_DOCUMENT_LIMIT,
};