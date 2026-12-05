# Track Record System — Product Requirements Document (PRD)

5 December 2026 · Prepared by Hamza Cheik.

This PRD describes the problem, users, scope, features and business model for the Track Record System.

## 1. Problem and goals

**Problem.** Academy Arabe Djibouti hands out and collects exam papers from professors on paper or by memory, with no shared record. Staff cannot easily see who still holds papers, who is overdue, or follow up without manually checking phone numbers and dates.

**Goals.**
- Every handover and return is recorded once, visible to every admin and staff member at once.
- Overdue professors are easy to spot and easy to remind, in one tap.
- Records survive staff turnover: nothing lives only in one person's head or notebook.

**Success looks like.** Staff register a handover in under a minute. An admin can tell, at a glance, how many papers are outstanding and who to chase. No handover is lost or forgotten.

## 2. Users and personas

| Persona | Role in TRS | Needs |
| --- | --- | --- |
| Director / Admin | Admin | Oversight: dashboard, accounts, reports, settings |
| Control officer | Staff | Daily use: register handovers, record returns, send reminders |
| Visiting inspector | Guest | Look at records without changing or seeing phone numbers |
| Professor | Not a system user | Receives papers, receives WhatsApp reminders, signs the printed slip |

## 3. Scope

**In scope (delivered).** Multilingual web app; role-based accounts; handover registration with return-date rule; return tracking with partial deliveries; manual WhatsApp reminders (single and bulk); printable handover slip; message log; Excel export; admin Dashboard; installable app icon (Android); in-app Help guide; academy branding and icons; optional subscription/licence lock (built, currently not enabled).

**Out of scope (not delivered).** Fully automatic WhatsApp or SMS sending with no tap required; native iOS/Android app store listing; integration with the academy's other systems (student records, grading); multi-school / multi-tenant management from one dashboard.

## 4. Features (prioritized)

| Priority | Feature | Status |
| --- | --- | --- |
| Must-have | Register / track handovers and returns | Delivered |
| Must-have | Role-based accounts (admin/staff/guest) | Delivered |
| Must-have | Multilingual, right-to-left Arabic support | Delivered |
| Should-have | WhatsApp reminders (manual tap) | Delivered |
| Should-have | Excel export with message log | Delivered |
| Should-have | Installable app icon, Help guide | Delivered |
| Could-have | Subscription / licence lock per school | Built, not enabled |
| Could-have | Fully automatic WhatsApp or SMS sending | Not started — needs a paid messaging service |
| Won't-have (this release) | Multi-school dashboard | Out of scope |

## 5. Business model

TRS is offered as a rental (subscription), not a one-time sale: the client keeps a licence to use the app while paying; the developer keeps the source code.

| Item | Price |
| --- | --- |
| One-time setup (development, deployment, branding, training) | 100,000 DJF |
| Monthly subscription (hosting, database, backups, updates, support) | 150 USD (≈ 26,660 DJF) |

Each school runs its own copy with its own database, so one school's data never mixes with another's. A subscription that lapses can be set to lock the app after a grace period, using the licence feature already built.

## 6. Risks and open questions

- **Free-tier pausing.** A free Supabase project pauses after 7 days of inactivity. A paying client should be moved to a paid plan ($25/month) to avoid this.
- **Weak PINs.** Some accounts still use easily guessed PINs (such as 0000); these should be changed before handing the app to a paying client.
- **Untested export at scale.** The Excel export has not been run against the live SheetJS library in this environment; it should be checked once on the live site.
- **Ownership while employed.** Whether the developer may sell software built while employed by the academy has not been confirmed with a lawyer.
- **Open question.** Whether the academy wants full ownership of the source code (a higher one-time price) instead of the rental/licence model.

## 7. Roadmap

**Now (shipped).** Core tracking, reminders, reports, multilingual UI, installable app icon, admin Help guide.

**Next (when the first paying school signs).** Re-enable the subscription/licence lock for that school; move its database to a paid Supabase plan; tidy professor names and weak PINs before handover.

**Later (optional, paid add-on).** Fully automatic WhatsApp confirmation messages through the WhatsApp Business API (about $0.004 per message in the region, plus setup for a verified business account), or SMS as an alternative.
