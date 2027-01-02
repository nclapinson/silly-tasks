# The Ministry of Silly Tasks

A lightweight shared household chore tracker, styled as a British government bureaucracy that has been underfunded since 1987.

Built for two people on one shared Supabase table. No accounts, no notifications, no nonsense — just a running list of what needs doing and who hasn't done it yet.

---

## Stack

- **Frontend**: Single static HTML file (`index.html`) — vanilla JS, no build step
- **Database**: [Supabase](https://supabase.com) (Postgres) via the JS client
- **Fonts**: Playfair Display + Lora, Courier Prime for typed labels (Google Fonts)
- **Hosting**: Any static host (GitHub Pages, Netlify, etc.)

---

## Running locally

Open `index.html` in a browser. No server required — the Supabase client calls the API directly.

---

## Database setup

### Table: `tasks`

| Column | Type | Notes |
|---|---|---|
| `id` | uuid | Primary key |
| `title` | text | Required |
| `tag` | text | Department / category (optional) |
| `subcategory` | text | Folder tab name, written by AI. Null until labelled |
| `interval_days` | integer | Recurrence in days (7, 14, 30, 90, 365) |
| `due_date` | date | Date of next reckoning |
| `last_completed_at` | timestamptz | Null if never completed |
| `flagged` | text | Set to `'possible duplicate'` by the weekly cleanup job |
| `created_at` | timestamptz | Auto |

### Row-level security

The anon key in `index.html` is public by design, so access is locked down with RLS + Supabase Auth. Only signed-in users can read or write; the app shows a sign-in screen (Form ID-1) on first visit per device.

```sql
ALTER TABLE tasks ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS allow_read   ON tasks;
DROP POLICY IF EXISTS allow_update ON tasks;
DROP POLICY IF EXISTS allow_all    ON tasks;
CREATE POLICY household_only ON tasks
  FOR ALL TO authenticated USING (true) WITH CHECK (true);
```

Accounts are created by hand in the Supabase dashboard (Authentication → Users → Add user), with new sign-ups disabled (Authentication → Sign In / Providers → turn off "Allow new users to sign up").

### Subcategories (AI)

The Edge Function `supabase/functions/label-duties` has Claude name the folder tab of every duty whose `subcategory` is null. The app calls it after a duty is added, after its title or department is changed, and on load if any are unlabelled. Only signed-in users can run it.

- It needs the secret `ANTHROPIC_API_KEY` (Supabase dashboard → Edge Functions → Secrets), from the [Claude Console](https://platform.claude.com). Without it, new duties say "Misc." and everything else works.
- It sends Claude the titles, departments and existing subcategories of duties, nothing else.
- To have a duty relabelled, set its `subcategory` to null and reload the app.

### Keep-alive

`.github/workflows/supabase-keepalive.yml` queries the database every 6 hours. Supabase pauses free-tier projects with low activity over 7 days, and says a few requests *per day* is typically enough to avoid it (one every 3 days was not). This makes a pause unlikely, not impossible; only a paid plan rules it out.

- Run it by hand from the Actions tab to test. A failed run usually means the project is paused.
- GitHub disables scheduled workflows in public repos after 60 days without repo activity. If that happens, re-enable it from the Actions tab.

### If the database is paused

Open the project in the [Supabase dashboard](https://supabase.com/dashboard) and click **Resume project** (possible for up to a year after the pause). Meanwhile, the app shows the last register saved on that device, read-only, with a "Ministry is closed" banner and a **Try again** button.

### Weekly duplicate cleanup

Run once in the Supabase SQL editor to set up automatic duplicate detection:

```sql
-- Detection function
CREATE OR REPLACE FUNCTION flag_duplicate_tasks()
RETURNS void AS $$
BEGIN
  UPDATE tasks SET flagged = NULL
  WHERE flagged = 'possible duplicate'
  AND lower(trim(title)) NOT IN (
    SELECT lower(trim(title)) FROM tasks
    GROUP BY lower(trim(title)) HAVING count(*) > 1
  );

  UPDATE tasks SET flagged = 'possible duplicate'
  WHERE id IN (
    SELECT id FROM (
      SELECT id,
        ROW_NUMBER() OVER (
          PARTITION BY lower(trim(title)) ORDER BY created_at ASC
        ) AS rn
      FROM tasks
      WHERE lower(trim(title)) IN (
        SELECT lower(trim(title)) FROM tasks
        GROUP BY lower(trim(title)) HAVING count(*) > 1
      )
    ) sub WHERE rn > 1
  );
END;
$$ LANGUAGE plpgsql;

-- Schedule weekly (Sundays at 2am)
SELECT cron.schedule(
  'flag-duplicate-tasks',
  '0 2 * * 0',
  'SELECT flag_duplicate_tasks()'
);
```

Flagged tasks show a **⚑ Review** badge in the app. Tap the card to dismiss the flag or delete the duplicate.

---

## How it works

### Task lifecycle

1. **Active** — surfaced in the main list, sorted by urgency (most overdue first)
2. **Filed** — completed today, or next due date is more than 21 days away; shown behind the divider in plain manila folders
3. **Resurfaced** — the day after completion, if the next due date is within 21 days, the card returns to the active list

### Urgency heat system

Each department is an open filing drawer, and each duty is a folder in it. The drawer with the most pressing duty comes first. The tab shows the duty's subcategory, and the folder stock shows how overdue or upcoming the duty is:

| Class | When | Colour |
|---|---|---|
| `heat-5` | 7+ days overdue | Oxblood red |
| `heat-4` | 3–6 days overdue | Russet orange |
| `heat-3` | 1–2 days overdue | Goldenrod |
| `heat-2` | Due today | Canary yellow |
| `heat-1` | 1–3 days away | Pressboard green |
| `cool-1` | 4–10 days away | Grey-green pressboard |
| `cool-2` | 11–21 days away | Faded file blue |
| `just-done` | Filed | Plain manila |

### Interactions

| Action | How |
|---|---|
| Complete a task | Tap the card → FC-1 confirmation → File with the Ministry |
| Undo a completion | Tap a filed card → PCA-1 sheet → Whoops — Rescind the Filing |
| Add a task | Tap the + FAB → Form ST-7 |
| Edit a task | Tap any card → Amend Details → Form AM-3 |
| Delete a task | Tap any card → Strike from Record → Form DX-1 |
| Filter by department | Tap a tag pill |
| Clear a duplicate flag | Tap a ⚑ Review card → Not a duplicate — clear review flag |

### Form references

| Form | Purpose |
|---|---|
| ST-7 | Standard Task — new duty |
| AM-3 | Amendment — edit existing duty |
| DX-1 | Expungement — delete duty |
| FC-1 | Field Completion Notice — confirm completion |
| PCA-1 | Premature Completion Amendment — re-file or undo a filed task |

---

## Design

Full design artefacts are in `.design/silly-tasks-app/`:

- `DESIGN_BRIEF.md` — problem, solution, aesthetic direction, component inventory
- `INFORMATION_ARCHITECTURE.md` — view map, user flows, naming conventions
- `DESIGN_TOKENS.css` — full CSS custom property system (colours, type, spacing, motion)
- `TASKS.md` — original build task list

**Philosophy**: Institutional Paper — a lovingly recreated British government document aesthetic. Cream parchment, Playfair Display + Lora, heat-coded urgency stamps, and the quiet authority of a department that has been underfunded since 1987.

---

## Known issues / backlog

- Swipe-to-edit and swipe-to-delete are temporarily removed pending a reliable pointer event solution across desktop and mobile
