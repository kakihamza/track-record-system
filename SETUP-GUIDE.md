# Shared database setup (free, about 10 minutes)

1. Go to https://supabase.com, sign up (free) and click "New project". Pick any name and a database password, and the region closest to you. Wait about 2 minutes.
2. Left menu: SQL Editor > New query. Open `supabase-setup.sql`, paste ALL of it, click Run. You should see "Success".
3. Left menu: Project Settings > API. Copy two values: the Project URL, and the "anon" (public) key.
4. Open `index.html` in a text editor. Near the top find:
       window.TRACK_DB={url:"",key:""};
   Paste your values between the quotes, save.
5. Upload `index.html` to your free host (Netlify Drop, Cloudflare Pages or GitHub Pages) as before.
6. Open the site. The first screen creates the first admin. After that, the admin adds staff accounts in the Dashboard. Every phone and computer now sees the same data.

Notes
- The anon key is meant to be public. The tables cannot be read directly. All access goes through the functions in the SQL file, which check the PIN and the role on the server.
- Supabase free projects pause after 7 days with no activity. Opening the app once a week prevents that. Supabase's free plan has no automatic backups, so use the Excel export regularly.
- If `url` and `key` are left empty, the app works as before, storing data only in each browser.
- Data already saved in the admin's browser is uploaded once, when the first admin is created.
