// =========================================================
// lib.js — shared helpers for every QuoteLink page (ES module)
// =========================================================
import { createClient } from "https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2/+esm";
import {
  SUPABASE_URL,
  SUPABASE_ANON_KEY,
  BRAND_NAME,
  COMPANY_NAME,
  SUPPORT_EMAIL,
  LICENSE_PRICE_LABEL,
  CHECKOUT_URL,
  FREE_DOCUMENT_LIMIT,
} from "./config.js";

export const APP = {
  BRAND_NAME,
  COMPANY_NAME,
  SUPPORT_EMAIL,
  LICENSE_PRICE_LABEL,
  CHECKOUT_URL,
  FREE_DOCUMENT_LIMIT,
};

export const sb = createClient(SUPABASE_URL, SUPABASE_ANON_KEY);

export const CURRENCIES = ["USD", "CAD", "AUD", "GBP", "EUR", "SAR", "AED", "EGP"];
export const PAYMENT_TERM_DAYS = { "Due on Receipt": 0, "Net 7": 7, "Net 15": 15, "Net 30": 30 };
export const STATUS_LABEL = {
  draft: "Draft",
  sent: "Sent",
  viewed: "Viewed",
  approved: "Approved",
  declined: "Declined",
  unpaid: "Unpaid",
  partial: "Partial",
  paid: "Paid",
  overdue: "Overdue",
};

// ---------- DOM helpers ----------
export const $ = (sel, root = document) => root.querySelector(sel);
export const $$ = (sel, root = document) => [...root.querySelectorAll(sel)];

export function esc(value) {
  return String(value ?? "").replace(/[&<>"']/g, (c) =>
    ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c])
  );
}

export function toast(message) {
  let el = document.getElementById("toast");
  if (!el) {
    el = document.createElement("div");
    el.id = "toast";
    el.className = "toast";
    el.setAttribute("role", "status");
    document.body.appendChild(el);
  }
  el.textContent = message;
  el.classList.add("is-visible");
  clearTimeout(el._hide);
  el._hide = setTimeout(() => el.classList.remove("is-visible"), 2600);
}

// ---------- Numbers and dates ----------
export const num = (v) => {
  const n = parseFloat(v);
  return Number.isFinite(n) ? n : 0;
};

export const round2 = (n) => Math.round((Number(n) || 0) * 100) / 100;

export function money(amount, currency = "USD") {
  try {
    return new Intl.NumberFormat("en-US", { style: "currency", currency }).format(Number(amount) || 0);
  } catch {
    return `${(Number(amount) || 0).toFixed(2)} ${currency}`;
  }
}

export function todayISO() {
  const d = new Date();
  return new Date(d.getTime() - d.getTimezoneOffset() * 60000).toISOString().slice(0, 10);
}

export function addDaysISO(iso, days) {
  const d = new Date(`${iso}T00:00:00`);
  d.setDate(d.getDate() + days);
  return new Date(d.getTime() - d.getTimezoneOffset() * 60000).toISOString().slice(0, 10);
}

export function fmtDate(value) {
  if (!value) return "—";
  return new Date(`${String(value).slice(0, 10)}T00:00:00`).toLocaleDateString("en-US", {
    month: "short",
    day: "numeric",
    year: "numeric",
  });
}

// ---------- Slugs and links ----------
export function randomSlug(length = 14) {
  const alphabet = "abcdefghjkmnpqrstuvwxyz23456789";
  const bytes = new Uint32Array(length);
  crypto.getRandomValues(bytes);
  return Array.from(bytes, (b) => alphabet[b % alphabet.length]).join("");
}

export function publicLink(slug) {
  return new URL(`quote.html?slug=${encodeURIComponent(slug)}`, location.href).href;
}

// ---------- Totals and status ----------
export function calcTotals({ items, discountType, discountValue, taxEnabled, taxPercent }) {
  const subtotal = round2(
    items.reduce((sum, i) => sum + round2(num(i.quantity) * num(i.unit_price)), 0)
  );

  let discount = 0;
  if (discountType === "fixed") discount = Math.min(subtotal, num(discountValue));
  if (discountType === "percent") discount = (subtotal * Math.min(100, num(discountValue))) / 100;
  discount = round2(discount);

  const taxable = subtotal - discount;
  const rate = taxEnabled ? num(taxPercent) : 0;
  const tax = round2((taxable * rate) / 100);

  return {
    subtotal,
    discount_amount: discount,
    tax_percent: rate,
    tax_amount: tax,
    total: round2(taxable + tax),
  };
}

export function balanceDue(doc) {
  return Math.max(0, round2(num(doc.total) - num(doc.amount_paid)));
}

export function effectiveStatus(doc) {
  const isOpenInvoice =
    doc.type === "invoice" && !["draft", "paid"].includes(doc.status) && balanceDue(doc) > 0;
  if (isOpenInvoice && doc.due_date && doc.due_date < todayISO()) return "overdue";
  return doc.status;
}

export function statusBadge(status) {
  return `<span class="badge badge-${esc(status)}">${esc(STATUS_LABEL[status] ?? status)}</span>`;
}

export function isFreeLimitError(err) {
  return String(err?.message || "").includes("FREE_LIMIT_REACHED");
}

// ---------- Auth and data ----------
export async function currentUser() {
  const { data: { session } } = await sb.auth.getSession();
  return session?.user ?? null;
}

export async function requireSession() {
  const user = await currentUser();
  if (!user) {
    location.replace("login.html");
    return null;
  }
  return user;
}

export async function loadProfile(userId) {
  const { data, error } = await sb.from("profiles").select("*").eq("id", userId).single();
  if (error) throw error;
  return data;
}

export async function countOwnDocuments(userId) {
  const { count, error } = await sb
    .from("quotes")
    .select("id", { count: "exact", head: true })
    .eq("user_id", userId);
  if (error) throw error;
  return count ?? 0;
}

export async function nextNumber(userId, type) {
  const { data, error } = await sb.from("quotes").select("number").eq("user_id", userId).eq("type", type);
  if (error) throw error;
  const max = data.reduce((m, r) => Math.max(m, parseInt(r.number.split("-")[1], 10) || 0), 1000);
  return `${type === "invoice" ? "INV" : "QT"}-${max + 1}`;
}

// ---------- Purchase modal ----------
export function openPurchaseModal() {
  if (APP.CHECKOUT_URL) {
    location.href = APP.CHECKOUT_URL;
    return;
  }
  ensurePurchaseModal();
  $("#purchase-form").hidden = false;
  $("#pr-done").hidden = true;
  $("#pr-error").textContent = "";
  $("#purchase-modal").classList.add("is-open");
}

function ensurePurchaseModal() {
  if ($("#purchase-modal")) return;
  const mail = `mailto:${APP.SUPPORT_EMAIL}?subject=${encodeURIComponent(`${APP.BRAND_NAME} Full License request`)}`;
  document.body.insertAdjacentHTML(
    "beforeend",
    `
    <div class="modal-backdrop" id="purchase-modal" role="dialog" aria-modal="true" aria-labelledby="purchase-title">
      <div class="modal">
        <div class="modal-header">
          <h3 id="purchase-title">Get the Full License — ${esc(APP.LICENSE_PRICE_LABEL)}</h3>
          <button type="button" class="btn btn-ghost btn-icon" data-close aria-label="Close">✕</button>
        </div>
        <form id="purchase-form" novalidate>
          <div class="modal-body">
            <p class="muted small">Pay once, use forever. No monthly or per-user fees. Unlimited quotes and invoices, your own branding, no QuoteLink badge, overdue tracking, payment reminders and email support. 14-day money-back guarantee.</p>
            <div class="field"><label class="label" for="pr-name">Your name</label><input class="input" id="pr-name" required autocomplete="name"></div>
            <div class="field"><label class="label" for="pr-email">Email</label><input class="input" id="pr-email" type="email" required autocomplete="email"></div>
            <div class="field"><label class="label" for="pr-business">Business name (optional)</label><input class="input" id="pr-business" autocomplete="organization"></div>
            <div class="field"><label class="label" for="pr-message">Message (optional)</label><textarea class="textarea" id="pr-message" rows="3"></textarea></div>
            <p class="form-error" id="pr-error" role="alert"></p>
          </div>
          <div class="modal-footer">
            <a class="btn btn-secondary" href="${mail}">Email us instead</a>
            <button class="btn btn-primary" type="submit" id="pr-submit">Send Request</button>
          </div>
        </form>
        <div class="modal-body" id="pr-done" hidden>
          <div class="alert alert-success">Thanks! Your request was received. We will reply to the email you entered.</div>
          <p class="small muted">Prefer email? Write to <a href="${mail}">${esc(APP.SUPPORT_EMAIL)}</a>.</p>
          <div class="flex justify-end mt-4"><button class="btn btn-primary" type="button" data-close>Done</button></div>
        </div>
      </div>
    </div>`
  );
  $("#purchase-form").addEventListener("submit", submitPurchase);
}

async function submitPurchase(e) {
  e.preventDefault();
  const err = $("#pr-error");
  err.textContent = "";
  const name = $("#pr-name").value.trim();
  const email = $("#pr-email").value.trim();
  if (!name || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) {
    err.textContent = "Please enter your name and a valid email.";
    return;
  }
  const submit = $("#pr-submit");
  submit.disabled = true;
  const { error } = await sb.from("purchase_requests").insert({
    name,
    email,
    business_name: $("#pr-business").value.trim(),
    message: $("#pr-message").value.trim(),
    source: location.pathname.split("/").pop() || "index.html",
  });
  submit.disabled = false;
  if (error) {
    err.textContent = `Could not send right now. Please email ${APP.SUPPORT_EMAIL} instead.`;
    return;
  }
  $("#purchase-form").hidden = true;
  $("#pr-done").hidden = false;
  e.currentTarget.reset();
}

// ---------- Shared nav and footer ----------
export async function renderNavbar(active = "") {
  const host = document.getElementById("app-nav");
  if (!host) return;
  const user = await currentUser();
  const links = user
    ? [["dashboard.html", "Dashboard"], ["settings.html", "Settings"]]
    : [
        ["index.html#how-it-works", "How It Works"],
        ["index.html#pricing", "Pricing"],
        ["quote.html?slug=demo-hvac-quote", "Live Sample"],
      ];

  host.innerHTML = `
    <header class="navbar">
      <div class="container navbar-inner">
        <a class="brand" href="index.html">
          <span class="brand-mark">QL</span>
          <span>${esc(APP.BRAND_NAME)}<small>by ${esc(APP.COMPANY_NAME)}</small></span>
        </a>
        <nav class="nav-links" id="nav-links">
          ${links.map(([href, text]) => `<a href="${href}" ${active === href ? 'aria-current="page"' : ""}>${text}</a>`).join("")}
          ${user ? `<a href="#" id="logout-link">Log Out</a>` : `<a href="login.html">Log In</a>`}
        </nav>
        <div class="nav-actions">
          ${user ? "" : `<a class="btn btn-primary btn-sm" href="login.html?mode=signup">Start Free</a>`}
          <button class="menu-toggle" id="menu-toggle" type="button" aria-label="Open menu" aria-expanded="false">☰</button>
        </div>
      </div>
    </header>`;
}

export function renderFooter() {
  const host = document.getElementById("app-footer");
  if (!host) return;
  host.innerHTML = `
    <footer class="site-footer">
      <div class="container footer-inner">
        <div>© 2026 ${esc(APP.COMPANY_NAME)} · <a href="mailto:${esc(APP.SUPPORT_EMAIL)}">${esc(APP.SUPPORT_EMAIL)}</a></div>
        <nav class="footer-links">
          <a href="terms.html">Terms</a>
          <a href="privacy.html">Privacy</a>
          <a href="refund.html">Refund Policy</a>
        </nav>
      </div>
    </footer>`;
}

// ---------- Global click handling (modals, nav, buy buttons) ----------
document.addEventListener("click", async (e) => {
  const buy = e.target.closest("[data-open-purchase]");
  if (buy) {
    e.preventDefault();
    openPurchaseModal();
    return;
  }

  const close = e.target.closest("[data-close]");
  if (close) {
    close.closest(".modal-backdrop")?.classList.remove("is-open");
    return;
  }
  if (e.target.classList?.contains("modal-backdrop")) {
    e.target.classList.remove("is-open");
    return;
  }

  const menu = e.target.closest("#menu-toggle");
  if (menu) {
    const open = $("#nav-links")?.classList.toggle("is-open");
    menu.setAttribute("aria-expanded", String(!!open));
    return;
  }

  if (e.target.closest("#logout-link")) {
    e.preventDefault();
    await sb.auth.signOut();
    location.href = "index.html";
  }
});