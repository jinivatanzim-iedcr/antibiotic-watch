# Architecture

## The choice: one web app, three ways to install it

| Part | Technology | Why |
|---|---|---|
| App screens | React 18 + Vite, built as a Progressive Web App (PWA) | One code base for Android, iPhone and the web. A PWA installs from Chrome or Safari ("Add to Home screen") and works offline, so a phone needs no app store |
| Android and iOS apps | Capacitor 9 wraps the same built web app | Gives an APK, an AAB for Google Play and an Xcode project, without a second code base |
| Central database and logins | Supabase (PostgreSQL + login service), free plan | Real logins and row-level security: the database itself refuses data a role should not see. Free to start; standard PostgreSQL, so DGHS can move it to its own server later |
| Demo | The same PostgreSQL code running inside the browser (PGlite) | The demo link runs the real database code with invented data, with no server |

Flutter or React Native were not chosen: either would need a separate web app, and the team would maintain two code bases. A PWA alone would not give an APK or Play Store file, so Capacitor is added on top.

## How data moves

```
Phone (counter, checker, provider, supervisor)          Supabase (one central database)
 ┌──────────────────────────────┐                        ┌────────────────────────────────────┐
 │ Screens                      │   aw_* functions       │ Writes: aw_submit_count, aw_submit_ │
 │ Encrypted copy of the data   │ ─────────────────────► │ check, aw_save_visit ... (check the │
 │ Queue of unsent work (outbox)│                        │ role, then calculate)               │
 │                              │ ◄───────────────────── │ Read: aw_pull (row rules decide     │
 └──────────────────────────────┘   changes since last   │ what each person may see)           │
                                    sync                  └────────────────────────────────────┘
```

- Every write goes through one database function. Each checks the caller's role and place, does the work, and records the phone's write id in `mutation_log`. A phone that re-sends after a lost answer gets the same reply, and nothing is stored twice.
- The phone reads with `aw_pull`, which returns only rows the person may see (PostgreSQL row-level security) that changed since the last sync.
- All calculations (indicators, red line, statuses, flags, tasks, messages, cards, monthly summary) run in the database, so every phone sees the same figures. The phone repeats the red-line formula only to show a provisional figure and card before a count is sent.

## Who may do what

The database enforces this; the app also hides what a role cannot open.

| Role | Component 1: count and check | Component 2: messages and cards | Component 3: dashboard | Notes |
|---|---|---|---|---|
| Counter | Yes: count, print card, monthly DHIS2 numbers, agree differences | No | No | Own corner only. Never sees how picks were split |
| Second checker | Check only: 5 serial numbers per week | No | No | Never sees the counter's answers before sending |
| UH&FPO | Yes (view, agree differences, enter DHIS2 numbers) | Yes: messages, send cards, tasks, assign, visits | Yes, own upazila | |
| Supervisor (medical officer) | No | Visits assigned to him only | No | Recounts blind; never sees the counter's answers |
| Civil surgeon | No | No | Yes, whole district | Sees results, flags, overdue tasks and summaries; no counts, messages or visit notes; never the date of a coming unannounced visit |
| IMCI corner provider | No | Receive cards and messages, tap "received" | No | Only cards the UH&FPO has sent |
| Admin | No | No | No | Places, accounts, district average, settings. Sees no counts |

## Database tables

`supabase/migrations/20261223000001_core.sql` creates them. No table has a field for a patient's name, phone number, address or photo.

| Group | Tables |
|---|---|
| Places and people | districts (with settings), upazilas, facilities, corners, profiles (role and place), invitations |
| Weekly count | counts (one per corner per week), count_rows (one per counted child: illness, medicine, and a register reference for the 10 picked children only), picks (the 10 picked children and who gets each) |
| Double check | checks, check_answers (both people's answers kept) |
| Results | baselines (district average p), indicators (per corner, week and illness: n, x, %, red line, 95% CI, status), weekly_quality (blanks, pneumonia with amoxicillin, Access and Watch, syrup, check agreement) |
| Supervision | flags, tasks, visits |
| Feedback | messages (UH&FPO and corner versions, English and Bangla), cards, receipts |
| Monthly | monthly_dhis2 (rows 14 and 16); the monthly summary is calculated by `aw_monthly_summary` |
| Sync and audit | mutation_log (stops duplicates), sync_conflicts, audit_log (who changed what, when, old and new values) |

## Offline design

- **First sign-in needs internet.** The phone then keeps an encrypted copy of what the person may see.
- **Encryption on the phone.** A random key (AES-GCM, 256-bit) encrypts the copy and the queue. That key is itself locked with the person's password (PBKDF2, 210,000 rounds). A lost phone does not expose the records.
- **Offline sign-in** is allowed for 14 days after the last online sign-in (the Admin can change this). After that the phone asks for internet.
- **Work saved offline** goes into a queue, saved after every tap. Closing the app or restarting the phone loses nothing; an unfinished count reopens where it stopped.
- **Sync** runs on start, when the internet returns, every minute, 15 seconds after a failed attempt, and on "Sync now". The bar at the top always shows online or offline, how many items wait on the phone and the time of the last sync.
- **Duplicates** cannot happen: every write carries an id made on the phone, and the database ignores a write it has already done.
- **Conflicts**: if two phones count the same corner and week, the first one stands; the second gets a clear message, and its copy is kept in `sync_conflicts` for the UH&FPO. A visit for a task already closed is treated the same way.
- **Cards offline**: after a count is saved without internet, the counter can open a provisional card made on the phone, marked as provisional.

## Security notes

- Row-level security is on for every table; no role can insert, update or delete a table directly. Tests confirm this.
- Only the Supabase "anon" public key goes into the app; the service key is never used by the app.
- Accounts are created by invitation: a person who signs up without an invitation gets no role and sees nothing.
- Free-text fields (visit notes) warn "do not write any names"; they are limited to 600 characters and hidden from the civil surgeon.
