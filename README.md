# Track Record System (TRS)

Exam-paper handover tracker for Academy Arabe Djibouti. A single-file web app (English, French, Arabic — right-to-left) for recording when exam papers are handed to and returned by professors.

Made by Hamza Cheik.

## Structure

- `app/` — the deployable application (`index.html` + PWA assets: manifest, service worker, icons, favicon). Drag this folder's contents into Netlify to deploy.
- `database/supabase-setup.sql` — one-time Supabase Postgres setup (tables, RLS, RPC functions). Run in the Supabase SQL Editor.
- `database/licence-feature-archive/` — the subscription/licence-lock feature (SQL + app versions), built but not currently enabled on the live site. Re-apply when a paying school is ready to go live under the rental model.
- `SETUP-GUIDE.md` — setup notes.

## Live site

https://academytrackrecordsystem.netlify.app/

## Stack

- Frontend: vanilla HTML/CSS/JS, single file, no build step.
- Backend: Supabase (Postgres + RPC functions, row-level security enforced server-side).
- Hosting: Netlify (static).

## Roles

- **Admin** — full access: accounts, Dashboard, reports, settings, Help guide, install button.
- **Staff (Control)** — register handovers, record returns, send WhatsApp reminders, print slips.
- **Guest** — read-only, no phone numbers.

See the Product Requirements Document, Software Requirements Specification and Terms of Reference (shared separately) for full details.
