# VidLooma Premium rollout

## 1. Prepare the backend

For initial setup, leave both `VIDLOOMA_PLAY_BILLING` and `VIDLOOMA_PLAY_VERIFICATION` unset. Keep `VIDLOOMA_WEB_PREVIEWS` off on live traffic. Check the existing D1 migration history before applying anything. Follow [D1 setup](db/README.md) for the creator and moderation schema. On the same database apply the new migrations once in order.

1. `db/migrations/0008_viewer_accounts.sql`
2. `db/migrations/0009_play_subscriptions.sql`

Set `VIDLOOMA_VIEWER_ACCOUNTS=1`. Check `/readyz`, `/api/viewer/session` and an existing studio share's `/api/share/<id>`. All should return HTTP 200. Check actual playback on a second phone. An HTML response alone does not verify playback. If D1 fails, use the sanitized server log category to check schema, token access and service availability.

Viewer profiles are separate from Creator Studio. The web login at `/premium` uses an HttpOnly cookie. Android stores a 30-day bearer using Android Keystore. Guest viewing remains available. The delete link is `/premium#delete`. Deletion removes the profile and cannot be undone. The user must cancel any auto-renewal in Google Play separately.

## 2. Configure the Play test track

Upload a signed bundle with the billing permission under `com.vidlooma.vidlooma` to internal testing. Use the existing upload certificate. Create the **VidLooma Premium** subscription with ID `vidlooma_premium`. Use a standard auto-renewing phase with no trial, introductory offer, installment or prepaid schedule. The app displays Play's regional prices and rechecks them before launching checkout.

| Base plan ID | Period | India target | US target |
| --- | --- | ---: | ---: |
| monthly | P1M | ₹99 | $1.00 |
| three-months | P3M | ₹249 | $2.50 |
| six-months | P6M | ₹499 | $5.00 |
| annual | P1Y | ₹999 | $10.00 |

Check actual plan availability, tax, billing terms and amounts in the target regions. Keep the app free to install. Configure licence testers and internal testing access. Review app access, data safety, account deletion, financial and advertising declarations against the actual build. Provide a working reviewer login and access instructions for restricted features.

## 3. Connect verification and refunds

Enable Google Play Android Developer API in the intended Google Cloud project. Grant the backend service account the minimum Play permissions for this app's subscription lookup and acknowledgement. Set the following only in the backend secret store.

| Setting | Value |
| --- | --- |
| `VIDLOOMA_PLAY_SERVICE_ACCOUNT_JSON` | Backend service account JSON, never a client-side asset |
| `VIDLOOMA_PLAY_TOKEN_KEY` | Independent persistent 32-byte random key encoded as 64 hex characters. Keep a secure backup. Re-encrypt existing receipts before changing it. |
| `VIDLOOMA_PLAY_PUSH_EMAIL` | Dedicated Pub/Sub authenticated push service account |
| `VIDLOOMA_PLAY_PUSH_AUDIENCE` | `https://vidlooma.onrender.com/api/viewer/play/notifications` |

Create a Pub/Sub topic and grant publisher access for Play's notification service. Configure a wrapped authenticated push subscription to that same HTTPS endpoint with the exact OIDC audience and push email above. Configure subscription and voided purchase notifications in Play Console. Keep the token encryption key separate from upload and playback keys.

| Backend mode | `VIDLOOMA_PLAY_VERIFICATION` | `VIDLOOMA_PLAY_BILLING` | `verificationAvailable` | `billingAvailable` |
| --- | --- | --- | --- | --- |
| Viewer accounts only | 0 or unset | 0 or unset | false | false |
| Verify and restore existing purchases | 1 | 0 or unset | true | false |
| Verify and offer checkout | Any | 1 | true | true |

Both Play modes enable viewer accounts and require the same D1 migrations and credentials. Only the exact value `1` enables a switch. Existing deployments with `VIDLOOMA_PLAY_BILLING=1` keep checkout enabled. Check the two flags in `GET /api/viewer/session` after each deployment. Use `billingAvailable` for offers and checkout. Use `verificationAvailable` for restores, falling back to `billingAvailable` when talking to older servers.

Start with `VIDLOOMA_PLAY_VERIFICATION=1` and `VIDLOOMA_PLAY_BILLING=0`. Confirm that `/readyz` returns 200, checkout stays hidden and a Play Console test notification gets HTTP 204. This checks authenticated delivery only. Test subscription lookup and acknowledgement with an actual Play test purchase on the internal track. Enable checkout with `VIDLOOMA_PLAY_BILLING=1` only on the intended test deployment until launch. Monitor failed deliveries and verify retries.

Verification mode still processes real purchases. Android can submit an existing Play receipt to `/api/viewer/verify` or ask `/api/viewer/restore` to recheck saved receipts. Both routes require the viewer's bearer token. Neither route initiates a purchase. The switch controls the VidLooma checkout UI. Pause offers in Play Console separately to stop store sales.

The server verifies subscriptions against Google Play, binds the opaque viewer ID and acknowledges after granting access. The push payload triggers a new Play lookup. A cancellation can retain paid access through its end date. Grace remains active, account hold and expiry remove access. A refund without revocation can keep access when Play still reports it as valid. The app opens [Google's refund flow](https://support.google.com/googleplay/answer/15574897). No money is refunded automatically by VidLooma.

A running server checks up to 20 due subscriptions per minute, with a six-hour refresh interval and earlier retries for outstanding acknowledgements. A sleeping instance cannot run timers. Keep Pub/Sub retries configured and monitor delivery and acknowledgements. For scale, move reconciliation to a continuously available worker. Never log bearer tokens, Play tokens, private keys or complete push bodies.

## 4. Deliver the ad-free benefit

Set `VIDLOOMA_SPONSOR_JSON` only for an approved, current direct campaign. It must contain exactly four strings, `name` (48 characters), `headline` (90), `body` (180) and `url` (public HTTPS). The limits are maximum lengths. The free web home and shared player can show the text placement. The Android watch screen shows text only. Web visitors can choose to visit the sponsor. No tracking or third-party script is added. Missing configuration leaves the placement empty. The benefits endpoint omits it for verified Premium viewers. AdMob and ad-network earnings require separate integration.

Before enabling paid offers, verify actual free-tier advertising and a meaningful ad-free benefit. On an internal Play-installed build, test each base plan, pending and declined payments, an interrupted purchase, app restart, second-device restore, incorrect viewer, renewal, cancellation, refund with revocation and deletion. Confirm crown state and no ad, countdown or sponsor placement on every paid playback path. Check that an expired account loses its crown and the free placement returns.

Run `node --test test/*.test.mjs`, `flutter test` in `native-player` and `gradlew :app:testDebugUnitTest` in its Android directory. Local tests simulate Play. For an incident, stop new sales in Play and set `VIDLOOMA_PLAY_VERIFICATION=1` and `VIDLOOMA_PLAY_BILLING=0` in the same deployment. Keep the existing secrets so subscribers retain access, restore and notifications. Disable sponsored placements if ad suppression is unavailable.

[Play Billing integration](https://developer.android.com/google/play/billing/integrate) · [Subscription lifecycle](https://developer.android.com/google/play/billing/lifecycle/subscriptions) · [Real-time notifications](https://developer.android.com/google/play/billing/getting-ready) · [Testing](https://developer.android.com/google/play/billing/test)
