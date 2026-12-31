const styles = `
  :root { color-scheme: dark; font: 16px/1.65 system-ui, sans-serif; color: #eeeaf9; background: #100d1b; }
  * { box-sizing: border-box; }
  body { margin: 0; }
  header, main, footer { width: min(100% - 32px, 760px); margin-inline: auto; }
  header { padding-block: 24px 12px; }
  header img { display: block; width: 168px; height: auto; border-radius: 12px; }
  main { padding: clamp(24px, 5vw, 42px); border: 1px solid #57466e; border-radius: 24px;
    background: linear-gradient(150deg, #251a37, #171529 70%); overflow-wrap: anywhere; }
  h1, h2 { line-height: 1.2; }
  h1 { margin: 0 0 16px; font-size: clamp(2rem, 7vw, 3.4rem); letter-spacing: -.06em; }
  h2 { margin: 30px 0 8px; font-size: 1.25rem; }
  p, li { color: #ddd4ee; }
  a { color: #b6f2e8; text-underline-offset: .18em; }
  a:focus-visible { outline: 2px solid #b6f2e8; outline-offset: 3px; border-radius: 3px; }
  .action { display: inline-block; margin: 8px 0 0; padding: 10px 16px; border-radius: 10px;
    background: #b6f2e8; color: #172635; font-weight: 700; text-decoration: none; }
  footer { display: flex; flex-wrap: wrap; gap: 10px 18px; padding-block: 20px 28px; }
`;

const footer = `<a href="/">Home</a><a href="/privacy">Privacy policy</a>
  <a href="/support">Support</a><a href="/account-deletion">Account deletion</a>
  <a href="/community-guidelines">Community guidelines</a>`;
const publisher = 'EpitomeHub Technologies Private Limited';
const publisherEmail = 'contactus@epitomehub.com';

function page(title, content) {
  return `<!doctype html>
<html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>${title} · VidLooma</title><style>${styles}</style>
<header><a href="/"><img src="/vidlooma-white.png" width="240" height="80" alt="VidLooma home"></a></header>
<main><h1>${title}</h1>${content}</main><footer>${footer}</footer></html>`;
}

export function policyPages({ privacyEmail, studioAvailable, moderationEnabled, viewerAccounts }) {
  const email = typeof privacyEmail === 'string' && /^[a-z0-9._+-]+@[a-z0-9.-]+\.[a-z]{2,}$/i.test(privacyEmail)
    ? privacyEmail : publisherEmail;
  const contact = `<h2>Privacy contact</h2><p>Email <a href="mailto:${email}">${email}</a> for privacy requests.</p>`;
  const manage = '<a href="https://play.google.com/store/account/subscriptions?sku=vidlooma_premium&amp;package=com.vidlooma.vidlooma" rel="noreferrer">Manage subscriptions in Google Play</a>';
  return new Map([
    ['/privacy', page('Privacy policy', `
      <p>${publisher} provides VidLooma. This policy covers the video player, watch links and Creator Studio.</p>
      <h2>Playing media</h2>
      <p>You can play videos without creating an account. When you choose a local file, VidLooma reads it on your device for playback and editing. Local playback and editing do not upload the file. An upload or a share link is a separate action.</p>
      <p>Watch links are loaded from VidLooma. Some videos play from a creator’s external host. That host receives your playback requests and may handle network data under its own privacy policy. VidLooma’s managed player records aggregate playback starts.</p>
      ${viewerAccounts ? `<h2>Viewer profiles and Google Play</h2>
      <p>When you register, VidLooma stores your email, display name, salted password verifier and sign-in records in Cloudflare D1. Viewer accounts are separate from Creator Studio. Sign-in sessions last up to 30 days. Android encrypts the session token on your device and uses it with VidLooma watch links to check ad-free access.</p>
      <p>For purchases we send an opaque viewer ID to Google Play to associate the subscription with your profile. Google handles payment details. We verify purchases and changes with Google and store the plan, status, expiry, token digest and an encrypted purchase token for renewal checks. We discard the encrypted token when Play reports the subscription ended. Deleting your viewer account removes its profile, sessions and subscription records from VidLooma. Google maintains its own order history.</p>` : ''}
      <h2>Advertising on Android</h2>
      <p>Free viewers may see a Google AdMob banner on the shared video page. We keep banners out of local playback and hide the banner when you open the shared video. We do not request this banner when your verified Premium access is active.</p>
      <p>On free watch links, a 10-second countdown can precede the Open link button. Skippable VidLooma or sponsor messages may appear before playback, once after 90 seconds of viewing and after the video ends. These messages use no third-party ad tracker. Verified Premium viewers skip the wait and these messages.</p>
      <p>Google’s mobile ads and consent services may collect and share your IP address and approximate location, app interactions, diagnostics, advertising ID, app set ID and other device or account identifiers. Google uses this data for advertising, analytics and fraud prevention. VidLooma does not include your video files, link passwords or viewer email in ad requests.</p>
      <p>Where available, use <strong>Ad privacy options</strong> on the Android shared video page to review your choices. See <a href="https://policies.google.com/technologies/partner-sites" rel="noreferrer">how Google uses information from apps</a> and the <a href="https://policies.google.com/privacy" rel="noreferrer">Google Privacy Policy</a>.</p>
      <h2>Creator accounts and links</h2>
      <p>Creator Studio stores your email address, display name, channel name, a salted password verifier, session records, folders and the watch links you make. Shared links can show the video's title and your channel name to people with the link. Managed uploads store the submitted video and its metadata. Keep private information out of videos and titles you share.</p>
      <h2>Security and service providers</h2>
      <p>VidLooma uses HTTPS for web requests and cookies to keep you signed in and protect access to videos. Render hosts the web service. Cloudflare D1 stores Creator Studio data and Cloudflare R2 stores managed video files.</p>
      ${moderationEnabled ? '<p>VidLooma stores the report reason, optional details and a keyed value derived from a first-party report cookie to help limit repeated safety reports. Blocked channels are stored in the browser or app player on your device.</p>' : ''}
      <p>If you contact support, we receive the address, message and files you choose to send. We use this information to respond and troubleshoot. Please leave out passwords, private watch links and unnecessary personal information.</p>
      <h2>Retention and deletion</h2>
      <p>You can remove your watch links in Creator Studio. Managed watch links expire after the retention period shown in the upload dashboard. Creator Studio keeps account records while your account is active. See <a href="/account-deletion">account deletion</a> to remove your account and its associated Creator Studio data.</p>${contact}`)],
    ['/support', page('VidLooma support', `
      <p>For help with playback, sharing or Creator Studio, contact ${publisher} at <a href="mailto:${email}?subject=VidLooma%20support">${email}</a>.</p>
      <h2>Help with playback</h2>
      <p>Open the local video picker to play a file on your device. To watch a shared video, open or paste the VidLooma watch link. If the video is unavailable, ask the person who shared it to check that the link still works.</p>
      ${viewerAccounts ? `<h2>Premium, cancellations and refunds</h2>
      <p>Sign in to the viewer profile used to buy Premium and use the same Google Play account. In the Android app, open your profile and choose <strong>Restore purchases</strong>. If verification fails, try restoring again before paying.</p>
      <p>${manage} to cancel renewal. You normally keep access through the paid period. You can <a href="https://support.google.com/googleplay/answer/15574897" rel="noreferrer">request a refund from Google Play</a>. VidLooma updates access when Google Play reports a change.</p>` : ''}
      <h2>What to include in a support request</h2>
      <p>Include the device model, operating system, VidLooma version and what happened. Leave out passwords, invite codes and private videos.</p>
      <p>For creator account removal, use <a href="/account-deletion">account deletion</a>. For data questions, read the <a href="/privacy">privacy policy</a>.</p>`)],
    ['/account-deletion', page('Delete your VidLooma account', `
      ${viewerAccounts ? `<h2>Viewer profile</h2>
      <p>Open your viewer profile, sign in, choose <strong>Delete viewer account</strong> and confirm with your password. Deletion removes your profile, all sessions and your VidLooma subscription records. A new profile cannot restore this account’s purchase. Local videos are unaffected.</p>
      <p>Deleting the account does not stop Google Play charges. ${manage} to cancel renewal. For help if you cannot sign in, contact us below.</p>
      <a class="action" href="/premium#delete">Delete viewer account</a><h2>Creator Studio</h2>` : ''}
      <p>Sign in to Creator Studio and open <strong>Account settings</strong>. Enter your current password and confirm deletion.</p>
      <p>Deletion removes your Creator Studio profile, channel, sessions, folders and watch links. Videos hosted by another service stay with that service. Local videos stay on your device.</p>
      <p>If you cannot sign in or Creator Studio asks you to remove managed videos first, contact us for help with your deletion request.</p>
      ${studioAvailable ? '<a class="action" href="/studio?account=delete">Open Creator Studio account settings</a>' : '<p>Creator Studio is currently unavailable.</p>'}${contact}`)],
    ['/community-guidelines', page('Community guidelines', `
      <p>Share only videos that you own or have permission to distribute. Respect other people’s privacy and obtain permission before sharing private or identifying information.</p>
      <p>VidLooma prohibits child sexual abuse or exploitation, sexually explicit content, harassment, hate speech, threats, graphic violence, scams, spam and copyright infringement. These rules apply to videos, titles, channels and links to other sites.</p>
      ${moderationEnabled ? '<p>On a Creator Studio watch page, open <strong>Safety options</strong> to report a video or its channel, or block that channel on your device. VidLooma may review reports, restrict access to videos and suspend sharing from channels that break these rules.</p>' : ''}`)],
  ]);
}
