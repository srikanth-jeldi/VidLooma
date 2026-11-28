# VidLooma D1 schema

The migration defines creator accounts, channels, folder ownership, media references, managed-storage reservations, and deduplicated eligible playback records. The schema starts with zero managed storage available. Creators can register external media references without using the storage pool.

## Local setup

Use a Cloudflare D1 Free database and bind it to the backend. Configure Wrangler with `migrations_dir = "db/migrations"` for the D1 binding. Run `npx wrangler d1 migrations apply <database-name> --local` to apply the migration to the local database. The remote database ID and backend binding are required before applying remotely.

## Backend contract

- Authorize edits using the signed-in creator and the channel owner before executing writes. The foreign keys enforce folder and media ownership relationships. The backend must validate external source URLs and playback permissions.
- Before issuing a managed upload, insert an R2 media row in `pending` with the full authorized size. The write fails if the creator or shared pool lacks space. Check actual object size before marking it ready. Keep charged bytes reserved until the object is removed. The application can raise a creator's quota only within the launch plan's shared allowance.
- Add an eligible playback row after server-side validation of the player session, elapsed watch time, and eligibility. Store a keyed pseudonymous viewer fingerprint. The unique keys deduplicate sessions and one qualifying view per viewer, media item, and UTC day. A row alone does not establish ad eligibility or earnings.

The migration runs on an empty D1 database. Existing R2 assets and creator credentials require an explicit backfill when the backend is integrated.
