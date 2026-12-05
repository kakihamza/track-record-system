# Track Record System — Software Requirements Specification (SRS)

5 December 2026 · Prepared by Hamza Cheik.

This SRS defines the functional and non-functional requirements for the Track Record System (TRS), an exam-paper handover tracker built for Academy Arabe Djibouti.

## 1. Introduction

**1.1 Purpose.** This document specifies the requirements for the Track Record System (TRS), a web application that records the handover and return of examination papers between academy staff and professors.

**1.2 Scope.** TRS runs as a single responsive web page, usable on phones and tablets, in English, French and Arabic (right-to-left). It is installable as an app icon on Android and, through the browser, on iPhone. Data is shared across devices through a central database, or kept on one device in local mode.

**1.3 Intended audience.** The academy's administration (owner/buyer), the developer, and anyone who maintains or extends the system.

**1.4 Definitions and acronyms.**

| Term | Meaning |
| --- | --- |
| TRS | Track Record System |
| Handover | The act of giving exam papers to a professor, recorded as one entry |
| Return | The professor giving the marked papers back |
| Admin | A user who can manage accounts, settings and reports |
| Control / Staff | A user who registers handovers and records returns |
| Guest | A read-only user, no phone numbers shown |
| PWA | Progressive Web App — a web app installable like a native app |
| RLS | Row Level Security, a Postgres/Supabase access-control feature |

**1.5 References.** WhatsApp click-to-chat links; Supabase REST/RPC API; SheetJS (xlsx) library.

## 2. Overall description

**2.1 Product perspective.** TRS is a standalone system, not part of a larger suite. It can run in two modes: local (data on one device, browser storage) or remote (data shared through a Supabase Postgres database, accessed only through server-side functions).

**2.2 User classes.**

| Class | Can do |
| --- | --- |
| Admin | Everything staff can, plus manage accounts, change the return-day rule, view the Dashboard, export Excel, use the Help guide and the install button |
| Staff (Control) | Register handovers, record returns, send WhatsApp reminders, print slips |
| Guest | View records only, no phone numbers, cannot save changes |

**2.3 Operating environment.** A modern mobile or desktop browser (Chrome, Safari, Edge, Firefox). Hosted as a static site (Netlify) with a Supabase backend. No native app store install required.

**2.4 Constraints.**
- The WhatsApp message must be sent by a person tapping Send; TRS cannot send it automatically without a paid messaging service.
- Friday is the only non-working day in the return-date calculation.
- A new record requires a professor's phone number; older imported records are exempt.

**2.5 Assumptions and dependencies.** The academy has an internet connection for remote mode. The Supabase project remains active (paused free projects stop the app working). Professors carry a WhatsApp-capable phone.

## 3. Functional requirements

**3.1 Authentication.** FR-1: Each user signs in with an account and a 4–12 digit PIN. FR-2: PINs are stored hashed (bcrypt), never in plain text. FR-3: Five wrong attempts lock an account for 30 seconds. FR-4: The first user created becomes admin. FR-5: A session expires after 12 hours.

**3.2 Registering a handover.** FR-6: A form captures professor name (with autocomplete from past names), subject (with suggestions), level (from a fixed list of Licence/Master programs), phone number, number of papers, and date. FR-7: Phone number is required for new records. FR-8: On save, the system computes a return date from the papers count and the return-day rule.

**3.3 Return-date rule.** FR-9: Return date = handover date + max(minimum days, ceil(papers ÷ papers-per-day)), counting only working days. FR-10: Friday is the only non-working day. FR-11: Admin can change the minimum days and papers-per-day settings, and recalculate all pending return dates.

**3.4 Recording returns.** FR-12: Staff record papers returned, which can happen in parts (partial delivery) with a running log of each delivery. FR-13: A record is complete once delivered equals papers taken.

**3.5 Reminders.** FR-14: Staff can send a WhatsApp reminder to one professor, or all professors with a pending, overdue handover at once (bulk, one chat opened per tap of "Open next one"). FR-15: Each professor is addressed with the title "Prof" (or the Arabic equivalent) unless their name already carries a title. FR-16: Every reminder sent is logged with date, time, sender and professor.

**3.6 Printable slip.** FR-17: Staff can print a handover slip showing professor, subject, papers, dates, signed by hand.

**3.7 Reporting.** FR-18: Admin can export all records, deliveries and the message log to an Excel workbook (three sheets).

**3.8 Administration.** FR-19: Admin can add, edit and delete accounts, and assign a role (admin/staff/guest). FR-20: Admin can tidy professor names to Title Case. FR-21: Admin can view a Dashboard with counts of registrations, pending and delivered handovers.

**3.9 Localization.** FR-22: The interface is available in English, French and Arabic, with full right-to-left layout for Arabic.

**3.10 Installable app.** FR-23: Admin sees an icon-only button to install the app to an Android home screen. FR-24: iPhone users install through the browser's "Add to Home Screen".

**3.11 Help.** FR-25: Admin-only Help button opens an in-app User Guide with chapters for each feature, role-aware (a guest sees a guest-specific chapter).

## 4. Non-functional requirements

| Category | Requirement |
| --- | --- |
| Performance | Changes sync to other devices within 15 seconds; typical actions respond in under 1 second on a normal connection |
| Security | PINs hashed (bcrypt); all database access goes through server-side functions (RLS enabled, no direct table access); session tokens expire after 12 hours |
| Usability | Usable one-handed on a phone; compact forms and record rows; works for non-technical staff with no training beyond the in-app guide |
| Reliability | Changes are not lost on a dropped connection; local mode keeps working offline (remote mode needs connectivity) |
| Localization | Full English, French and Arabic support, including right-to-left layout and date/number conventions |
| Compatibility | Works on current versions of Chrome, Safari, Edge and Firefox, on phones, tablets and desktops |
| Maintainability | Single-file application; new data fields need no database schema change (stored as JSON) |
| Availability | Depends on the hosting plan: a free-tier database pauses after 7 days of inactivity; a paid plan removes this limit |

## 5. External interface requirements

**5.1 User interface.** A single responsive web page: a sign-in screen, a Desk tab (register + record list, staff and admin), and a Dashboard tab (admin only: tools, accounts, message log, Help and install buttons).

**5.2 Hardware interfaces.** None beyond a standard phone, tablet or computer with a camera-free browser; no special hardware required.

**5.3 Software interfaces.**
- **Supabase REST/RPC API**: all data operations (sign in, pull, push, account management) go through named server functions (`ed_login`, `ed_pull`, `ed_push`, etc.), never direct table access.
- **WhatsApp**: reminders and confirmations use `wa.me` / `api.whatsapp.com` click-to-chat links, which open the user's own WhatsApp with a pre-filled message.
- **SheetJS (xlsx)**: generates the Excel export client-side.
- **Browser storage**: `localStorage` for local mode and language/session preference; `sessionStorage` for the active session token.

**5.4 Communications interfaces.** HTTPS only. The Supabase project uses a publishable (anonymous) API key; all authorization is enforced server-side.

## 6. Data requirements

| Table | Holds |
| --- | --- |
| ed_accounts | id, name, position, role (admin/staff/guest), hashed PIN, failed-attempt count, lock expiry |
| ed_records | id, JSON data (professor, subject, level, phone, papers, dates, delivery log, message log), who registered it, deleted flag, last-updated time |
| ed_rule | the single current return-date rule: minimum days, papers-per-day |
| ed_sessions | session token, linked account, expiry |

New fields on a record (such as the message log) are added inside the JSON data without changing the table structure.

## 7. Appendix: glossary

- **Local mode** — data stored only in the browser of one device, no sharing between devices.
- **Remote mode** — data stored centrally in Supabase, shared live across every signed-in device.
- **Alarm** — a visual highlight on a record that is not yet returned and has one working day or less left.
- **Working day** — any day except Friday.
- **RPC function** — a named server-side procedure the app calls instead of touching a database table directly.
