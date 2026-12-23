# Audit of the earlier work and gap analysis

Date: 23 December 2026. Baseline: the proposal "Antibiotic Watch at the IMCI corner" (17 pages, last revised 22 December 2026) and the deck of the same date. The copies attached to the request match the latest versions word for word.

## What existed before

| Item | What it was | Built for | Reused in the app |
|---|---|---|---|
| Four demo pages, 8 Dec 2026: "Antibiotic Watch CHCP", "Supervisor", "Data MIS", "District" | One shared HTML file (about 110 KB) shown under four titles, on invented data kept in the browser | The earlier design: community clinics, monthly DHIS2 data, a 99.8% control line, monthly red flags | The idea of a feedback card, a red-flag case list and a CSV view. Not the workflow, which the proposal replaced |
| PHC Antibiotic Watch, 8 Dec 2026 | Single page of the same earlier design | Same | Nothing |
| Walkthrough page "How Antibiotic Watch works", last version 22 Dec 2026 | Bangla/English page that explains the weekly count, double check, heatmap, funnel plot, red line, message, card and visit log, on invented data | The current proposal | The rules, the Bangla wording of the message and card, the visit reasons and agreed actions, and the invented district figures (UHC C red flag, UHC G diarrhoea flag, UHC H with 18 children) |

None of the earlier pages had a server, a shared database, logins, role rules, offline storage or a phone app. Saved in `audit/` for reference.

## Gap analysis against the proposal

| Requirement in the proposal | Before | Now |
|---|---|---|
| Saturday count of last week (Saturday to Thursday), first and last serial, random start, wrap-around | Shown in the walkthrough only | Count screen on the phone; random start from the phone's secure random numbers; wraps from the last serial to the first |
| Register without serial numbers: random date and row | Mentioned | Done: random day, then random row on that day |
| Up to 30 cough or cold, 20 diarrhoea without blood, all if fewer; 10 pneumonia for safety | Mentioned | Enforced on the phone and again by the database |
| Children with pneumonia, ear infection, dysentery or severe dehydration left out | Mentioned | Reminder on every row; the counter taps "Not counted" |
| 8 medicine choices including "Not written" | Yes | Yes |
| 10 children picked at random; serial typed right after the medicine and then locked; 5 to the checker, 5 hidden | Simulated | The phone picks the positions; the database splits them 5/5 at random when the count arrives, so even the phone does not know the split |
| Checker blind to the counter's answers | Simulated | Enforced by database row rules: the checker's account cannot read the counter's answers |
| 4 or 5 of 5 match: week stands; 2 or more differ: both agree from the register; both answers kept | Simulated | Done; both answers kept in `check_answers` for the agreement figure |
| Checker away: week goes out "not yet double-checked", back-up checks next working day | Text only | Counter chooses this at the end of the count; message and card carry the label until the check is done |
| Red line p + 1.96 √(p(1−p)/n), p from the first 8 weeks, separate for each illness, no fixed 40% | Calculated in the page | Calculated in the database; the Admin locks p after 8 weeks; tests check 40%, 30%, 31%, 34% |
| One week above = orange, two in a row = red flag | Yes | Yes |
| Card (Bangla, A5) and message (English and Bangla) made from the count, after the double check | Mock-up | Made by the database; UH&FPO sends the card to the corner; provider taps "received" |
| Heatmap and funnel plot from real data | Invented arrays | Drawn from the database's results; filters by illness, upazila, corner and week |
| Tasks: red flag 7 days, sudden fall, blanks over 20%, syrup, ready to close, monthly visit on a random day | Partly in the walkthrough | All six made by the database, with deadlines; overdue shown in red to the civil surgeon |
| Flag closes only after two weeks within the line and a supervisor check | Text | Enforced |
| Visit: date, parent check, recount of hidden serials, dispensary book, result, reason, agreed action | Visit log mock-up | Done; recount is blind; "wrong data found" corrects the week and the flag opens again |
| Monthly summary (visits, unannounced visit, parent check, recount, double check, flags, pneumonia share, Access share, not written) | Text | Calculated by the database for each corner and month |
| Pneumonia share alarm: corner's first two months + 95% interval | Worked example | Done; tested on the example (20.4%) |
| No patient names, phone numbers or photos | Yes | No such field exists anywhere in the database |

## Gaps in the request itself, and how they were settled

| Gap | Settled as (your choice, 23 Dec) |
|---|---|
| The permission table had no place for the medical officer the UH&FPO sends on a visit | New role "Supervisor (medical officer)": sees only visits assigned to him, never the counter's answers |
| Nobody was named to set up corners and accounts | New role "Admin": places, accounts, district average and settings; sees no counts |
| Monthly DHIS2 rows 14 and 16 must come from somewhere without typing twice | The counter types the two numbers on the first Saturday of the month (about a minute); a DHIS2 link can replace this once DGHS gives access |
| Who prints the card | The counter, from Component 1, as the proposal says; the UH&FPO sends the phone copy |

## Still open (need DGHS or your decision)

- Final Bangla wording of the card, message, parent sentence and danger signs: marked "draft, to be approved by the National Newborn Health and IMCI Programme" on every screen where it appears.
- Syrup alarm thresholds: set as our proposal (halving over 4 weeks, syrup within 20%); the Admin can change them.
- How messages leave the app (SMS, email, DHIS2 app): the app has an in-app inbox and a Share button; DGHS MIS decides the rest.
- Whether each statistician's office has a printer.
