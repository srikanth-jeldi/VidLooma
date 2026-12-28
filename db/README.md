# VidLooma D1 schema

The migration defines creator accounts, channels, folder ownership, media references, managed-storage reservations, and deduplicated eligible playback records. The schema starts with zero managed storage available. Creators can register external media references without using the storage pool.

## Local setup

Use a Cloudflare D1 Free database and bind it to the backend. Configure Wrangler with `migrations_dir = "db/migrations"` for the D1 binding. Run `npx wrangler d1 migrations apply <database-name> --local` to apply the migration to the local database. The remote database ID and backend binding are required before applying remotely.

## Backend contract

- Authorize edits using the signed-in creator and the channel owner before executing writes. The foreign keys enforce folder and media ownership relationships. The backend must validate external source URLs and playback permissions.
- Before issuing a managed upload, insert an R2 media row in `pending` with the full authorized size. The write fails if the creator or shared pool lacks space. Check actual object size before marking it ready. Keep charged bytes reserved until the object is removed. The application can raise a creator's quota only within the launch plan's shared allowance.
- Add an eligible playback row after server-side validation of the player session, elapsed watch time, and eligibility. Store a keyed pseudonymous viewer fingerprint. The unique keys deduplicate sessions and one qualifying view per viewer, media item, and UTC day. A row alone does not establish ad eligibility or earnings.

The migration runs on an empty D1 database. Existing R2 assets and creator credentials require an explicit backfill when the backend is integrated.

## Creator access through Render

Apply `0001_creator_sharing.sql`, `0002_creator_credentials.sql`, and `0006_shared_video_moderation.sql` before enabling creator accounts. `0006` adds the playback-permission column used when creators save a link, even with moderation switched off. With all D1 variables present, the homepage opens the persistent `/studio` dashboard. The legacy `/creator` dashboard uses its existing sign-in and storage. Set `D1_ACCOUNT_ID`, `D1_DATABASE_ID`, and `D1_API_TOKEN` in the server environment. Use a Cloudflare API token with D1 Write permission scoped to the applicable account. The token stays on the backend.

Studio registration is open by default. Set `VIDLOOMA_CREATOR_REGISTRATION=0` to pause new signups while existing creators can still sign in. Configuring `VIDLOOMA_CREATOR_INVITE` shows an optional code field. The server checks a supplied code and accepts a blank field. A code grants no extra privileges. Creator and viewer signups require at least 8 characters, up to 256 UTF-8 bytes. Existing passwords keep working.

Creator accounts can add links to compatible direct HTTPS videos. Managed R2 storage stays at zero in this flow. Cloudflare's D1 REST API is subject to the global Cloudflare API rate limit, so measure production traffic and switch to a Workers binding if the application outgrows that limit.

Use `/readyz` to check whether the server can query the required D1 schema. The endpoint also checks migrations for enabled moderation, extra video qualities, and viewer entitlements. It returns `503` while the required configuration or schema is unavailable. Render request logs distinguish authorization, missing schema, rate limiting, and upstream failures without logging tokens, queries, or video URLs. Check a known `/api/share/<id>` and play its video on a second device as part of release verification.

The auth module stores scrypt password verifiers and SHA-256 digests of random session tokens. It returns raw session tokens to the HTTP layer to issue as protected cookies. The `/studio` HTTP layer throttles login and registration, requires its action header for mutations, and rejects cross-origin browser mutations.

External media URLs go directly to the viewer's player. The backend stores the URL and a creator's permission confirmation. The media host must support playback from the VidLooma app.

## Viewer Premium entitlements

The older `0005_viewer_premium.sql` and `VIDLOOMA_PREMIUM_ENTITLEMENTS=1` are specific to Creator Studio accounts. Google Play subscriptions are keyed to separate viewer IDs. Matching emails never transfer purchases or grant creator permissions.

Apply `0008_viewer_accounts.sql` to the existing D1 database and set `VIDLOOMA_VIEWER_ACCOUNTS=1` to enable viewer profiles. Registration is open unless `VIDLOOMA_VIEWER_REGISTRATION=0`. Apply `0009_play_subscriptions.sql` and complete the [Google Play setup](../PREMIUM.md) before enabling billing. Session tokens are valid for 30 days with at most ten sessions per viewer. Account deletion removes associated Play records and sessions. It cannot cancel Google Play renewals.

To inspect the web demos on staging, set `VIDLOOMA_WEB_PREVIEWS=1` and open a viewer page with `?preview-ads=1` or `/premium?preview=1` for the plans only. The cloud server defaults to hiding both previews. Android checkout displays prices returned by Google Play.

## Shared-video moderation

Apply `0006_shared_video_moderation.sql` to the D1 database before setting `VIDLOOMA_MODERATION_ENABLED=1` on Render. Test a Creator Studio watch link, report it from a viewer session, and confirm that a legacy upload administrator can hide and restore it from `/moderation`. Once a moderation action has hidden content, keep this setting enabled to continue enforcing the action.

`/privacy`, `/support`, and `/account-deletion` are public. The privacy and support pages default to the publisher's public email. Configure `VIDLOOMA_PRIVACY_EMAIL` if a dedicated support inbox takes over. Do not put account credentials in public contact links.

## Creator-supplied playback qualities

Apply `0007_external_video_qualities.sql` before setting `VIDLOOMA_VIDEO_QUALITIES=1`. In Creator Studio, a new share link can include optional direct HTTPS MP4 or WebM URLs for 240p, 360p, 720p, 1080p, 4K and 8K encodes of the same video. VidLooma stores the supplied links. Use the configured media host to produce and serve the encodes. Player compatibility depends on the viewer's device and codecs.
