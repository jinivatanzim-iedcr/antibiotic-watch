# Testing and quality report

Date: 23 December 2026. All tests below were run in the build workspace and passed on the final version of the code.

| Test set | How it runs | Result |
|---|---|---|
| Database tests (`tests/sql/test_all.sql`) | PostgreSQL 16 with the four migrations and the invented demo district, each test as the real user role, rolled back afterwards | **53 of 53 passed** |
| Phone formula tests (`app/tests/calc.test.mjs`) | Node test runner | **6 of 6 passed** |
| Demo, all roles in one browser (`tests/e2e/flow_demo.py`) | Chromium, demo build, real database code running in the browser | **20 of 20 passed** |
| Live app, two phones, offline (`tests/e2e/flow_live.py`) | Chromium, live build, one central PostgreSQL behind a local stand-in for Supabase's login and API | **12 of 12 passed, 5 runs in a row** |

## Calculations checked against the proposal

| Worked example in the proposal | Expected | Database | Phone |
|---|---|---|---|
| Red line, 10 children, p = 5/30 | 40% (0.398) | 0.398 | 0.398 |
| Red line, 30 children | 30% (0.300) | 0.300 | 0.300 |
| Diarrhoea, p = 0.15, 20 children | 31% | 0.306 | 31% |
| 18 children (UHC H) | 34% | 0.339 | 34% |
| Table: 5, 15, 20, 25 children | 49%, 36%, 33%, 31% | same | — |
| Corner's own 95% CI, 12 of 30 | 25% to 58% | 24.6% to 57.7% | 25% to 58% |
| Three weeks, 36 of 90 | about 30% to 50% | yes | — |
| Pneumonia alarm line, 250/1,420 with 700 children | 20% (20.4%) | 20.43% | — |
| One week above = orange; two in a row = red; 9 of 30 is not above a line of 30.003% | as stated | yes | yes |
| UH&FPO message, UHC C, week 12 to 17 Dec | text in the proposal | same text in English and Bangla | — |

## Permissions checked (database level, not just the screens)

- Counter: reads only her corner's rows; cannot see picks, messages or tasks; cannot count another corner; cannot submit a double check.
- Checker: cannot read the counter's answers; sees only her 5 serial numbers each week; cannot submit a count.
- Supervisor (medical officer): cannot read the counter's answers; sees only the hidden 5; cannot save a visit that is not assigned to him.
- UH&FPO: sees only his upazila; cannot assign a task in another upazila.
- Civil surgeon: sees results for all 9 corners but no counts, rows, messages, cards or visits; cannot see the date of a coming unannounced visit; cannot count, visit or send cards; refused when calling the API directly.
- Corner provider: sees only cards the UH&FPO has sent; cannot count or send.
- Admin: places and people only; no counts or results; cannot count.
- No role can insert or update a table directly (tested for UH&FPO insert and update).

## Workflow checked end to end

- Full Saturday count in the browser: 30 cough or cold, 20 diarrhoea without blood, pneumonia, 10 picked children with typed serial numbers; random start; sent and stored.
- Blind double check; 2 of 5 differ; counter and checker agree from the register; the week is released; card and message made.
- UH&FPO receives the message, sends the card, assigns the red-flag visit to the medical officer.
- Provider sees the card and taps "received"; receipt stored.
- Medical officer saves the visit with parent check and blind recount; task closed; flag confirmed.
- Sudden fall with an open flag creates a task; the flag stays open when the figure falls; two weeks back within the line creates "ready to close"; a check that finds wrong data keeps the flag open; a clean check closes it; the audit log records the change.
- Visit after the deadline recorded as late.

## Offline and sync checked (live build)

- Phone offline: count saved on the phone; the bar shows "Offline · 1 saved on this phone".
- App closed and reopened with no internet: signed in offline; the saved count was still there.
- Second phone counts the same week online first; when the first phone comes back, it shows a conflict message; the server has one count, not two; the conflict is kept for the UH&FPO.
- Answer lost on the way back after the server saved the count: the phone re-sent it; the server stored it once.
- Offline sign-in refused 20 days after the last online sign-in (limit 14 days).

## Problems found during testing and fixed

- The sync function returned a number instead of rows for the indicators table (a column named `x` hid the row): fixed.
- The supervisor could read the counter's answers: row rule tightened so his recount is blind.
- At the end of a short count, the summary flashed before the "type serial numbers" step, so a counter could tap too early: fixed.
- Tapping "Sync now" while a failed sync was finishing lost the retry until the next minute: the app now queues another sync and retries 15 seconds after a network failure.
- The card was wider than a phone screen and boxed every line: fixed.
- An unannounced visit not yet due showed as "not done" in the monthly summary: now shows as pending.

## Not tested here, and why

| Not tested | Reason | What to do |
|---|---|---|
| The real Supabase service | Not reachable from the build workspace. The database code is the same, but Supabase's own login and API were replaced by a local stand-in | After step 1 of the setup guide, sign in once as each role and run one count |
| Building and installing the APK/AAB | Google's Android build servers were blocked here | First GitHub build (setup guide, step 4); install the debug APK on one phone |
| iOS build | Needs a Mac | GitHub "iOS compile check", then Xcode on a Mac |
| The demo at its claude.ai link | I cannot sign in to claude.ai from the workspace. The identical build was tested locally | Open the link and sign in as two roles |
| Real phones, slow networks, many users at once | Not available | Pilot with one upazila first |
| Printing from inside the Android app | Android's in-app browser has no print | Print from the website in Chrome, or share the card |

## Known limitations

- The card prints from a browser (web app). Inside the APK, use the website to print until a print plugin is added.
- If a person's password is changed on another phone, records saved offline under the old password are kept aside on that phone, not merged.
- Every account needs an email address (Supabase's free login uses email).
- Messages leave the app through the phone's Share button; an SMS gateway is for DGHS MIS to decide.
- The card, message and danger-sign wording is a draft until the National IMCI Programme approves it.
