# Diagnostics (MongoDB Atlas)

Windows-only test builds send logs and crash reports to MongoDB Atlas through
`mongo_dart` (the Atlas Data API was retired in Sep 2025).

Code: `lib/core/logging/`.

## Atlas setup

1. Create a free **M0** cluster.
2. Database Access: create user `app_logger` with **readWrite** on
   `autopharma_diagnostics` only (not Atlas admin).
3. Network Access: add the test PC's IP. For a short test, `0.0.0.0/0` works
   but remove it afterwards.
4. Get the connection string. Add `safeAtlas=true` to the query string, for
   example:
   `mongodb+srv://app_logger:PASSWORD@cluster0.xxxxx.mongodb.net/?retryWrites=true&safeAtlas=true`
5. Create indexes (Atlas UI → Data Explorer → Indexes, or `mongosh`):
   - `errors`: `{ "fingerprint": 1, "ts": -1 }`, `{ "ts": -1 }`,
     `{ "session_id": 1 }`, `{ "screen": 1, "ts": -1 }`
   - `logs`: `{ "session_id": 1, "ts": 1 }`, `{ "ts": -1 }`
   - Timestamps are stored as ISO-8601 strings (`ts`), so Mongo TTL indexes
     do not apply to them. Clean old data by hand, for example:
     `db.logs.deleteMany({ ts: { $lt: "2026-12-01T00:00:00.000Z" } })`.
6. Browse with MongoDB Compass or Atlas Data Explorer.

## Run the app with diagnostics

```bash
flutter run -d windows \
  --dart-define=MONGO_URI="mongodb+srv://app_logger:PASSWORD@cluster0.xxxxx.mongodb.net/?retryWrites=true&safeAtlas=true" \
  --dart-define=DIAG_APP_VERSION=1.0.0 \
  --dart-define=DIAG_BUILD_NUMBER=1 \
  --dart-define=DIAG_GIT_COMMIT=$(git rev-parse --short HEAD) \
  --dart-define=DIAG_VERBOSE=true
```

- No `MONGO_URI`: the pipeline is off. Nothing is logged or sent.
- `DIAG_VERBOSE=true`: `info` events are uploaded too. Without it, `info`
  events stay in memory as breadcrumbs and only warnings and errors are sent.
- Credentials live only in the build command. Do not commit them.

## Collections

- `installations` — one snapshot per launch: device, OS, app info, launch count.
- `sessions` — a start doc (`exit_type: "active"`) at launch and an end doc
  (`exit_type: "normal"`) on clean exit. If the app is killed or crashes, the
  next launch adds a doc with `exit_type: "unknown"` for the previous session.
  Group by `session_id` and take the latest `ts` to see final state.
- `logs` — info/warn events: `level`, `category`, `event`, `message`, `data`.
- `errors` — errors and crashes: `source`, `error_type`, `message`,
  `stack_trace`, `fingerprint`, `breadcrumbs`, `data`, `record_ids`, `screen`.

## Fields sent on every document

`ts` (UTC), `ts_local`, `tz_offset_min`, `session_id`, `installation_id`,
`app_version`, `build_number`, `git_commit`, `build_mode`, `screen`,
`memory_rss_mb`, `platform`, `os_version`, `hostname`, `processor_count`,
`dart_version`, `locale`, `screen_physical_width/height`,
`device_pixel_ratio`, `screen_logical_width/height`.

## Privacy

`redactor.dart` replaces values whose keys look like personal data: names,
phone, mobile, email, address, notes, reference, token, password, secret, URI.
Record IDs stay. Do not log customer names or full records in new code.

## Useful Compass queries

- Recent errors: filter `{ ts: { $gte: "2026-12-15T00:00:00.000Z" } }`, sort
  `ts` descending.
- Group crashes: aggregation group by `fingerprint`, count, first/latest `ts`.
- Unclean exits: `{ exit_type: "unknown" }`.
- Same-session trail: `{ session_id: "<id>" }` in `logs` and `errors`.

## Test checklist

- Start the app → `installations` and `sessions` (`active`) docs appear.
- Trigger a validation error in sales → `errors` doc with breadcrumbs.
- Kill the app in Task Manager → next launch shows `unknown` for that session.
- Disconnect internet → events stay in `pending.json` → reconnect → flushed.
- Check that customer names never appear in any uploaded document.
