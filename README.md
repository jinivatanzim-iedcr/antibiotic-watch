# Antibiotic Watch at the IMCI corner

A weekly count, from the IMCI register, of children with cough or cold, or diarrhoea without blood, who were given an antibiotic they did not need; a blind double check; Bangla feedback cards; supervision tasks and visits; and a district heatmap and funnel plot. Web app, Android app and iOS app from one code base, working offline, with one central database.

No patient names, phone numbers or photos are collected.

## Folders

| Folder | What is in it |
|---|---|
| `supabase/migrations/` | The database: tables, calculations, role rules. Run these four files on Supabase |
| `supabase/first_district.sql` | Creates your real district and invites the first Admin |
| `supabase/demo/` | The invented demo district (demo and tests only) |
| `app/` | The app (React + Vite PWA). `app/android` and `app/ios` are the Capacitor phone projects |
| `.github/workflows/` | Free builds on GitHub: website, Android APK/AAB, iOS compile check |
| `tests/` | Database tests, browser tests (demo and live, two phones, offline) |
| `dev/` | Local test helpers only (stand-in for Supabase's login and API) |
| `docs/` | Audit and gap analysis, architecture, setup guide, test report |
| `audit/` | Copies of the earlier demo pages, for reference |

## Who does what in the app

| Role | Opens | Does |
|---|---|---|
| Counter (statistician or a nurse who did not treat the children) | 1 · Weekly count and check | Saturday count, monthly DHIS2 numbers, prints the card, agrees differences with the checker |
| Second checker | 1 · Weekly count and check | Checks 5 serial numbers without seeing the counter's answers |
| UH&FPO | 1, 2 and 3 | Reads the Saturday message, sends cards, assigns and records visits, watches his upazila's dashboard |
| Supervisor (medical officer) | Supervision visits | Visits given to him: parent check, blind recount, dispensary book, result |
| Civil surgeon | 3 · Dashboard | Whole district: heatmap, funnel plot, flags, overdue tasks, monthly summary |
| IMCI corner provider | 2 · Messages and cards | Receives the weekly card, taps "received" |
| Admin | Set-up | Places, accounts, district average after 8 weeks, settings |

## Quick start

- Try the demo: `cd app && npm ci && npm run dev`, open http://localhost:5173, choose any invented account (password `demo1234`).
- Set up the real app: follow `docs/03-setup-and-deployment.md`.
- Run the tests: see `docs/04-qa-report.md` (commands at the top of each test file).

## Status

Built and tested on 23 December 2026 for the E-Health Hackathon 2026 (thematic area 001, Primary Health Care). The live service is not deployed yet: it needs the free Supabase and GitHub accounts described in the setup guide. Card and message wording is a draft until the National Newborn Health and IMCI Programme approves it.
