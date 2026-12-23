# Setting up the real app

This needs three free accounts that only you can create: Supabase (database), GitHub (code, website and APK build) and, for iPhones in the App Store or TestFlight, Apple. I could not open these sites from the build workspace, so none of the steps below has been done for you yet.

## 1. The database (Supabase, about 20 minutes)

1. Go to supabase.com, sign up, and create a project. Choose the Singapore or Mumbai region (closest to Bangladesh). Keep the database password somewhere safe.
2. Open **SQL Editor**. Paste and run these files from the `supabase/migrations` folder, one at a time, in this order:
   `20261223000001_core.sql`, `20261223000002_logic.sql`, `20261223000003_api.sql`, `20261223000004_rls.sql`.
3. Open `supabase/first_district.sql`, change the district name and the first Admin's email, and run it.
4. **Authentication > Sign In / Providers > Email**: leave email sign-up on (people need it to create their account after the Admin invites them). Turn "Confirm email" OFF. On the free plan Supabase's built-in email only reaches members of the Supabase project team, a few messages an hour, so invited staff would never receive the confirmation. Access stays protected: an account gets a role only if its email was invited, and row-level security limits each role. If you later add your own SMTP server (Authentication > Emails > SMTP settings), you can turn it back on. A non-technical, click-by-click version of this guide is the Claude Doc "How to set up Antibiotic Watch, step by step".
5. **Project Settings > API**: copy the **Project URL** and the **anon public** key. You will need both below. Never put the "service_role" key in the app.

Do not run `dev/auth_shim.sql` or `supabase/demo/demo_seed.sql` on Supabase. They are only for the demo and local tests.

## 2. The code on GitHub

1. Sign up at github.com and create a new repository, for example `antibiotic-watch`. A **public** repository gets free website hosting and unlimited free builds; a private one gets 2,000 free build minutes a month.
2. Unzip the source and put its contents in the repository. The easiest way is the free **GitHub Desktop** app (clone the empty repository, copy the files into its folder, then Commit and Push). The web page's "Add file > Upload files" also works, but it takes a limited number of files per upload (about 100), so upload the `app` folder and the rest in separate goes.
3. **Settings > Secrets and variables > Actions > New repository secret**: add `VITE_SUPABASE_URL` (the Project URL) and `VITE_SUPABASE_ANON_KEY` (the anon key). Without these two, every build is the demo with invented data.

## 3. The website with a shareable link (GitHub Pages, free)

1. **Settings > Pages > Build and deployment > Source**: choose **GitHub Actions**.
2. **Actions > Web app on GitHub Pages > Run workflow**. After 2 to 3 minutes the link appears in the run, like `https://YOUR-NAME.github.io/antibiotic-watch/`.
3. Open the link on a phone in Chrome (Android) or Safari (iPhone) and choose **Add to Home screen**. It then works offline.

Other free hosts (Netlify, Vercel, Cloudflare Pages) also work: build with `npm run build` in the `app` folder and upload the `app/dist` folder.

## 4. The Android app (APK and AAB, built free on GitHub)

1. **Actions > Android build > Run workflow**. It takes about 10 to 15 minutes.
2. Open the finished run and download **antibiotic-watch-android**. Inside:
   - `app-debug.apk`: install it on any Android phone (Android 8 or newer). The phone will ask to allow installs from this source.
   - `app-release.aab`: for the Google Play Store. Google accepts only a signed AAB.
3. To sign the release for Play Store: make a keystore once (`keytool -genkey -v -keystore release.jks -alias aw -keyalg RSA -keysize 2048 -validity 10000`), convert it to text (`base64 -w0 release.jks`), and add four secrets: `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS` (`aw`), `ANDROID_KEY_PASSWORD`. Keep the keystore file safe: Play Store updates must be signed with the same key.

I could not run this build in my workspace (Google's Android servers were blocked there), so the first GitHub run is the first real build. If it fails, send me the log from the run.

## 5. iPhone

- **Without paying anything:** iPhone users open the website in Safari and choose **Add to Home screen**. It works offline like the Android web install.
- **As a real iOS app:** you need a Mac with Xcode and an Apple Developer Program membership (US$99 a year; Apple has a fee waiver programme for non-profits and government bodies, so ask IEDCR or DGHS to apply). Then, on the Mac: `cd app && npm ci && npm run build && npx cap sync ios`, open `app/ios/App/App.xcodeproj` in Xcode, choose your team under Signing & Capabilities, then **Product > Archive > Distribute App > TestFlight**.
- **Actions > iOS compile check** builds the iOS project on GitHub's Mac machines without signing, to confirm it compiles. Mac minutes count ten times on private repositories.

## 6. First week of real use

1. The Admin signs in, adds upazilas, facilities and IMCI corners, and invites each person (Set-up > People). Each person opens the link, taps "Create account" and uses the invited email.
2. Set the pilot's first Saturday (Set-up > Settings).
3. For the first 8 Saturdays there is no red line: cells show grey "baseline". After the 8th week, the Admin taps "Set the district average" (Set-up > District average). If DGHS agrees a different value, type it there.
4. The UH&FPO names the second checker and one back-up (invite both with the role "Second checker" for that corner).

## Limits of the free plans (checked 23 Dec 2026; verify before relying on them)

- Supabase free: 500 MB database per project, up to 2 active projects, no automatic backups, and the project is **paused after one week without use**. A pilot with weekly Saturday counts keeps it active, but the holiday weeks could pause it; the owner gets a warning email first and can restore it from the dashboard. For the pilot itself, the Pro plan (US$25 a month) has daily backups and no pausing.
- Our data are small: one corner adds about 60 rows a week, so 9 corners for 26 weeks is about 14,000 rows, well under 500 MB.
- GitHub Pages: free for public repositories.
- GitHub Actions: free on public repositories; 2,000 minutes a month on private ones (an Android build takes about 10 to 15).

## Running it on your own computer (for a developer)

```
cd app && npm ci
npm run dev                     # demo with invented data at http://localhost:5173
cp .env.example .env.production # add the Supabase URL and key, then:
npm run build                   # live web app in app/dist
```
