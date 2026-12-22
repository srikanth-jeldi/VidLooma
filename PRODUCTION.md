# VidLooma production checklist

## Launch requirements

VidLooma supports 100 creator channels with free creator accounts and sharing. The initial operating budget assumes no ad revenue. Free viewers can watch with ads. Optional viewer Premium removes VidLooma ads. Any increase in billable hosting capacity requires an explicit budget decision.

A release item is complete when it works in the normal app flow and passes the listed production checks. A local check, CI artifact, or schema alone is recorded separately.

## 1. Creator accounts and sharing

- [ ] Connect the Cloudflare D1 Free database and run the migration on a staging database. The migration applied in Wrangler local D1. Local SQL tests covered 100 creator accounts and channels, ownership, quotas, folders, and playback deduplication.
- [ ] Enable persistent creator signup and sign-in in staging. Registration, login, logout, and cross-account link isolation passed on a test database. Account recovery and managed-upload ownership flows remain pending. Keep Google and Facebook sign-in for the final phase.
- [ ] Import existing R2 items and retain existing share links. Verify upload history, dates, expiry, manual deletion, and automatic cleanup with staging data.
- [ ] Verify Creator Studio folder management on staging. Local checks cover nested folders, moving links, filtering and deleting empty folders. Public folder sharing, supported non-video files and additional visibility controls remain pending. Verify password-protected links on the deployed service.
- [ ] Verify creator-hosted sharing on a second phone. Creating, listing, sharing, and deleting authorized HTTPS links passed local tests. Native link opening and real hosted playback remain pending.
- [ ] Enforce per-creator and shared managed storage limits. The D1 migration defaults managed storage to zero. Enable automatic 5 GiB increments up to 20 GiB only when the approved shared budget has capacity. Test concurrent upload reservations, failed uploads, quota exhaustion, and deletion.
- [ ] Enable and verify direct R2 playback. Signed redirects passed local tests with mocked R2 metadata. Set `VIDLOOMA_DIRECT_PLAYBACK=1` in staging and verify R2 access, password gating, seek and resume, expiry, and playback on a second device. Track request and storage usage before expanding hosted uploads.

## 2. Viewer experience and video delivery

- [ ] Complete native link opening on Android and iOS, plus browser fallback. Verify app launch, local file playback, player controls, subtitles, and fullscreen on target devices.
- [ ] Deliver 240p, 360p, and 720p selection. Verify 4K and 8K on the supported codecs and devices. Define conversion, bitrate, and storage budgets before enabling the quality ladder.
- [ ] Confirm which hosted videos allow authorized offline access and ship it for those videos. Cover viewer catalog and micro dramas in the feature-parity check. Creator content rights and permissions must cover playback and downloads.
- [ ] Test end-to-end playback under load, including concurrent viewers, expired links, unavailable sources, abusive request rates, and free-tier exhaustion.

## 3. Monetization, referrals, and payouts

- [ ] Connect live ads and verify supported placements in each viewer surface. Measure actual impressions, show rate, eCPM, and payout reconciliation. Test pre-roll, fullscreen, and mid-roll with the provider's allowed placements.
- [x] Implement viewer accounts, Android Play checkout, server verification, restore, expiry, authenticated subscription events, crown and ad suppression. Local tests use simulated Play responses.
- [ ] Apply the [Premium rollout](PREMIUM.md), test a Play-installed build with a licence tester and verify live purchase, restore, refund, cancellation and ad removal.
- [ ] Qualify and deduplicate playback sessions before using views for earnings. Test dropped playback, retries, repeated views, fraud controls, and separation of video starts from qualified or monetized views.
- [ ] Add referral coupons, verified signup and 10 eligible uploads, plus original-uploader credit for eligible shared links. Define retry-safe attribution and abuse review before paying rewards.
- [ ] Add creator earnings and payouts with a durable ledger, reconciliation, and payout failure recovery. Payout rules and provider accounts need to be configured before live money movement.

## 4. AI enhancement and native releases

- [ ] Verify the Windows player AI export on an installed build. The Enhance menu and helper are included in the Windows AI branch. Real-ESRGAN exported a 12-frame 64×48 sample at 256×192 with audio through the helper on an Intel UHD 620. Test quality, audio sync, and compatibility on representative videos and target hardware.
- [ ] Verify cutter, joiner, and video enhancement exports on devices. Exercise crash recovery and verify supported resolution and codec combinations.
- [ ] Test the Windows installer on a clean machine. Verify install, local playback, filters, AI export when configured, and uninstall. The unsigned Windows installer already builds in CI.
- [ ] Finish the Android device UI review and signed AAB. Build and verify signed macOS and iOS outputs with Xcode.
- [ ] Finish Google and Facebook sign-in after the core launch flows. Test account linking, consent, callback validation, and recovery.

## Production sign-off

Verify creator signup, account isolation, upload or link registration, and playback on a second device. Confirm Free and Premium entitlement behavior, usable reporting, quota enforcement, application monitoring, and a rollback path. Publish the production links and build artifacts after those checks pass.
## Private playback checks

Use `node check-r2-video.mjs --local` for an isolated, offline test. On a workstation with existing project R2 environment settings, `node check-r2-video.mjs --r2` runs a loopback VidLooma service with the private bucket. Both modes need FFmpeg. On the deployed service image, `node check-r2-video.mjs --hosted` can use the existing upload key to check the fixed VidLooma Render origin. Keep the key in the service environment. The command does not print it. Run the hosted check only after the intended deployment is live.

These checks create a short synthetic video, validate that it stays locked until the correct password is provided, decode H.264 and AAC media, compare a byte range and delete the newly created video. A cleanup failure identifies the test video for operator review. A local pass does not verify R2. Confirm actual playback on a second phone with a separate test upload.
