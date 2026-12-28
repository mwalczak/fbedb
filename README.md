# fbedb

The list of Facebook events collected by [fbevents](https://github.com/mwalczak/fbevents),
running at **https://fbedb.walczaki.com**.

- Open the site to browse events from today on, closest first, grouped by day. The top line
  shows how many there are (and how many match the filters) and when the newest one was collected. Past events are
  never shown (except ones still running, like a festival that started yesterday). Filter by
  venue (the Facebook Page an event came from, or "Nearby" for events from the town page) or
  search, or press **New** for only the events first saved in the last 3 days (they carry a "new"
  tag). Filters stay in the address, so a filtered list can be bookmarked.
- The **☰ menu** on top has **Pages we check**, **Suggest a Page**, **Manage Pages** and **About**
  (a short plain-language description for people a link is shared with; the same text is in the
  page's link-preview tags). They open as popups
  with a ✕ in the corner; the browser's Back button closes the popup instead of leaving the site.
- **Polish or English**, whichever the browser prefers (its `Accept-Language`): texts, dates and
  plural forms. A browser asking for neither gets English; requests without the header (link
  previews) get Polish. `?lang=en` or `?lang=pl` overrides it. The texts are in `src/strings.js`.
- **Pages we check** (anyone): the Pages on the list and the ones waiting for approval, with
  search, so people can look before suggesting. "show on the list" filters the events by that Page;
  "Not here? Suggest a Page" opens the suggestion form with the search filled in.
- **Manage Pages** (log in with the token) lists the Facebook Pages fbevents checks: add,
  rename, pause or remove them. Removing a Page keeps its events, and the Page is remembered so
  it isn't suggested again (adding it yourself puts it back).
- **Suggest a Page:** anyone can suggest a Page (address, optional name, note and their name).
  It waits under "Waiting for approval" in Manage Pages and isn't checked until you approve it;
  you can also reject it with a reason. A suggestion is refused when the Page is already on the
  list, paused, waiting, rejected or removed, also under the address Facebook redirects it to.
  A suggestion whose name looks like a known Page's is flagged as a possible duplicate. No sign-in:
  5 suggestions per hour per address, and a hidden field catches simple bots.
- **Adaptive schedule:** a Page is checked on every run (twice a day) while it brings new events.
  Each check without a new event moves it one step slower: daily, every 2 days, every 4 days,
  weekly at most. One new event puts it back on every run. New Pages start on every run. Manage
  Pages shows each Page's schedule, with **Check on next run** and **Always check** to override it.
- fbevents posts every event it finds to the API. Events are stored once, by their Facebook
  event id, so the same event posted again only updates it. fbevents emails only the events
  that were new here.

No dependencies: plain Node 22 with its built-in SQLite. The database file lives on a
persistent volume in k3s.

## API

All requests except the event list, the Pages list and suggestions need `Authorization: Bearer <TOKEN>`.

| Request | What |
| --- | --- |
| `GET /api/pages` | Pages on the list and waiting for approval: `id`, `name`, `url`, `events`, `status` (active, paused, pending). Public unless `PUBLIC_LIST=false` |
| `POST /api/suggestions` | Anyone: suggest a Page, `{"url", "name"?, "note"?, "by"?}` (5 per hour per address) |
| `GET /api/events` | Events from today on (Warsaw time), closest first, and `last_collected` (when the newest event was saved). Public unless `PUBLIC_LIST=false` |
| `POST /api/events` | Save events from a fbevents run (below) |
| `GET /api/sources` | Facebook Pages on the list, each with its schedule and `due` (check it on this run); `?status=pending`: suggestions, with `similar` names |
| `POST /api/sources` | Add a Page: `{"url": "https://www.facebook.com/SomeVenue", "name": "…"}` |
| `PATCH /api/sources/{id}` | `{"name": "…"}`, `{"enabled": false}`, `{"pinned": true}` (always check), `{"check_now": true}`; for a suggestion `{"status": "active"}` (approve) or `{"status": "rejected", "reject_reason": "…"}` |
| `DELETE /api/sources/{id}` | Take a Page off the list (its events stay; it's remembered as removed) |
| `GET /api/me` | 204 if the token is right |
| `GET /healthz` | Health check |

Saving events:

```sh
curl -X POST https://fbedb.walczaki.com/api/events -H "Authorization: Bearer $TOKEN" \
  -H 'Content-Type: application/json' -d '{"events": [
    {"url": "https://www.facebook.com/events/1234567890/", "name": "Concert", "start": 1791900000,
     "end": 1791907200, "place": "The Venue", "city": "Rybnik", "lat": 50.1, "lon": 18.5,
     "distance_km": 1.2, "sources": [{"kind": "page", "url": "https://www.facebook.com/TheVenue"}]},
    {"url": "https://www.facebook.com/events/2345678901/", "touch": true, "sources": [{"kind": "nearby"}]}
  ]}'
```

```json
{"new": ["1234567890"], "updated": [], "unknown": ["2345678901"], "invalid": 0}
```

- The event is matched on the number in its `url`; other fields are optional, and missing ones
  don't erase what is stored. `start`/`end` are Unix seconds.
- `touch: true` only refreshes an event that is already stored ("still listed") and never
  creates one, so fbevents can report events it didn't open again without adding the ones
  it skipped as past or too far away.
- `sources` links the event to Pages on the list (matched by address) and marks `nearby` ones.
- `checked` (optional, next to `events`) lists the Pages fbevents looked at in this run, as
  `{"url": "…", "final_url": "…"}`: their schedules move on (back to every run if one of their
  events was new). `final_url` is where Facebook redirected, e.g. the vanity name of a
  `profile.php?id=…` Page; it's remembered so both addresses count as the same Page.

## Deploy

Every push runs the tests. Pushes to `main` also build the image, push it to GHCR and apply
`k8s.yaml` on the k3s server, the same way as `mobile-scores` and `ip`.

The same workflow also runs every Monday at 03:37 UTC: it rebuilds the image from a fresh
`node:22-alpine` (no cache, plus `apk upgrade`) and deploys it, so security fixes arrive without
code changes. Images are tagged `<commit>-<run number>`, so each rebuild replaces the pod. GitHub
pauses scheduled workflows after 60 days without commits; re-enable it under Actions → Test and
deploy → Enable workflow (you get an email when that happens).

Repository secrets (Settings → Secrets and variables → Actions):

- `VPS_HOST`, `VPS_SSH_KEY`: same as in `mobile-scores`
- `FBEDB_TOKEN`: a long random string (`openssl rand -hex 24`). Put the **same value** in the
  `FBEDB_TOKEN` secret of the fbevents repo. You also log in to Manage Pages with it.

One-time setup:

- DNS: point `fbedb.walczaki.com` at the server (unless there is already a `*.walczaki.com` record).
- After the first run, make the GHCR package public (Packages → fbedb → Package settings →
  Change visibility), then re-run the workflow.

To make the list private too, set `PUBLIC_LIST` to `"false"` in `k8s.yaml`.

## Backups

Every night at 4:30 (Warsaw) the CronJob `fbedb-backup` copies the database to two [restic](https://restic.net)
repositories and checks them:

- `/mnt/backup/fbedb` on the server's second disk, for mistakes, bad updates and a failure of the system disk,
- `fbedb` in the bucket `walczaki-backup` in Cloudflare R2, encrypted, for when the whole server is lost.

Each keeps 14 daily, 8 weekly, 12 monthly and 10 yearly copies. The token is not in the copies.

The keys to R2 and the password of the copies there are in the secret `backup-r2`, made by hand as described in
[garden](https://github.com/mwalczak/garden#backups), here in the namespace `default`. **Without the password the copies
in R2 can't be read.** Without the secret, only the copy on the server is made.

The workflow **Backups** fails when the last good copy is over a day old, so GitHub sends an e-mail. Started by hand, it
makes a copy right away. GitHub pauses scheduled workflows after 60 days without commits (it e-mails first): the copies
go on, but nobody is told when they fail, so re-enable it under Actions.

The disk is mounted at `/mnt/backup` by its line in `/etc/fstab`, and shared with the other projects. When it isn't
mounted, copies fail instead of filling the system disk. A new server needs such a disk and the directory
`/mnt/backup/fbedb` (`sudo mkdir`) before its first copy.

To restore, on the server:

```sh
kubectl create job --from=cronjob/fbedb-backup fbedb-before-restore    # keep the present state too
kubectl wait --for=condition=complete job/fbedb-before-restore --timeout=1h
kubectl logs job/fbedb-before-restore                                  # lists the copies: pick an ID

kubectl scale deployment/fbedb --replicas=0
kubectl wait --for=delete pod -l app=fbedb
kubectl create job --from=cronjob/fbedb-restore fbedb-restore --dry-run=client -o yaml |
  sed 's/value: latest/value: 1a2b3c4d/' | kubectl apply -f -    # the ID; `latest` would be the copy just made
kubectl wait --for=condition=complete job/fbedb-restore --timeout=1h
kubectl scale deployment/fbedb --replicas=1
kubectl delete job fbedb-before-restore fbedb-restore
```

To take the copy from R2, where the IDs differ, also add `-e 's/value: server/value: r2/'` to `sed` (and `-e` before the
other expression). The job `fbedb-before-restore` lists the copies of both. On a new server skip that job and take
`latest`, before the first nightly copy.

The database is replaced whole or not at all.

## Maintenance

The **Maintenance** workflow (Actions tab) runs one-off database fixes inside the running pod:

- `unlink-overlinked`: events linked to more than `max_pages` Pages lose their Page links (the
  events stay). For events fbevents picked up from Facebook's own menus instead of a Page; the
  next fbevents run links them again to the Pages that really list them. Try a dry run first.
- `list-pending`: read-only; lists the suggested Pages waiting for approval (who, when, note,
  similar names), e.g. for checking from somewhere without the token.
- `approve` / `reject` with `page_url` (and an optional `reason`): the same as the buttons in
  Manage Pages, for one suggestion.

## Local development

```sh
npm test
TOKEN=dev npm start   # http://localhost:8080
```
