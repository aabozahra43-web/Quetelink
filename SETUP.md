# QuoteLink — Setup Guide

This guide takes about 15 minutes the first time.

## 1. Create a free Supabase project

1. Go to https://supabase.com and sign up (free tier is enough).
2. Click **New project**. Pick a name, set a database password, and choose the region closest to your users.
3. Wait about two minutes until the project is ready.

## 2. Run the database schema

1. In your Supabase project, open **SQL Editor** → **New query**.
2. Open `schema.sql` from this folder, copy everything, paste it into the editor, and click **Run**.
3. You should see "Success". This creates the tables, security rules, the signup trigger, the public functions, and the demo quote `demo-hvac-quote`.

## 3. Turn email confirmation on or off

- For quick testing: **Authentication → Providers → Email** and turn off **Confirm email**. Users are logged in right after signup.
- For production: keep **Confirm email** on. New users get a confirmation link first.

## 4. Fill in `config.js`

1. Copy `config.example.js` to `config.js` in the same folder.
2. In Supabase, go to **Project Settings → API**. Copy:
   - **Project URL** → `SUPABASE_URL`
   - **anon public** key → `SUPABASE_ANON_KEY`
   (Use the anon key only. Never put the `service_role` key in the app.)
3. Leave `CHECKOUT_URL` empty for now. When you have your Creem.io link, paste it there and the **Buy** buttons will go straight to checkout.

## 5. Test on your computer

You cannot open the pages by double-clicking them, because the app uses ES modules. Run a simple local server from the project folder:

```bash
python -m http.server 8000
```

Then open http://localhost:8000 in your browser.

## 6. Deploy in about 2 minutes

**Netlify (drag and drop):**
1. Go to https://app.netlify.com/drop.
2. Drag the whole project folder (including `config.js`) onto the page.
3. Netlify gives you a live URL.

**Vercel or Cloudflare Pages:** create a new project, connect your GitHub repo or upload the folder, and set the output directory to the root. No build command is needed.

After deploying, add your live URL in **Supabase → Authentication → URL Configuration → Site URL**.

## 7. Give a paid buyer the Full License

Users cannot change their own plan. When someone pays, run this in **SQL Editor**:

```sql
update public.profiles set is_pro = true where email = 'buyer@example.com';
```

To take it back (for example, after a refund):

```sql
update public.profiles set is_pro = false where email = 'buyer@example.com';
```

Purchase requests from the site are stored in the `purchase_requests` table. View them in **Table Editor**.

## 8. Notes

- **Currencies:** dashboard totals use the currency in your Settings. If you mix currencies, totals add the raw numbers together, so keep one currency per account when possible.
- **Overdue invoices:** an invoice is marked Overdue automatically when its due date has passed and a balance remains. You do not need to change anything.
- **Free limit:** the 3-document limit is enforced by the database as well as the dashboard, so it cannot be bypassed from the browser.
- **Public links:** each document gets a random link. Drafts are never public.

## 9. File list

| File | Purpose |
|---|---|
| `schema.sql` | Database tables, security rules, public functions, demo data |
| `config.example.js` | Template for your settings (copy to `config.js`) |
| `config.js` | Your settings (you create this) |
| `lib.js` | Shared code used by every page |
| `styles.css` | Shared design |
| `index.html` | Landing page |
| `login.html` | Log in and sign up |
| `dashboard.html` | Your documents and KPIs |
| `editor.html` | Create and edit quotes and invoices |
| `settings.html` | Business details and license |
| `quote.html` | Public quote and invoice page |
| `terms.html`, `privacy.html`, `refund.html` | Policy pages |
| `SETUP.md` | This guide |