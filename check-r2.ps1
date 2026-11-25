param([switch]$Video)
$ErrorActionPreference = 'Stop'
Set-Location -LiteralPath $PSScriptRoot
Write-Host 'VidLooma R2 connection check'
$env:R2_BUCKET = 'vidlooma-demo'
$env:R2_ACCOUNT_ID = (Read-Host 'Cloudflare Account ID').Trim()
if ($env:R2_ACCOUNT_ID -notmatch '^[a-f0-9]{32}$') {
    Write-Host 'Invalid Account ID. Copy all 32 characters from R2 Overview.'
    exit 1
}
function Read-MaskedValue([string]$Label) {
    $value = Read-Host -Prompt $Label -AsSecureString
    return ([System.Net.NetworkCredential]::new('', $value)).Password.Trim()
}
$env:R2_ACCESS_KEY_ID = Read-MaskedValue 'New R2 Access Key ID'
$env:R2_SECRET_ACCESS_KEY = Read-MaskedValue 'New R2 Secret Access Key'
if (-not $env:R2_ACCESS_KEY_ID -or -not $env:R2_SECRET_ACCESS_KEY) {
    Write-Host 'Both R2 keys are required.'
    exit 1
}
if ($Video) {
    node ./check-r2-video.mjs
    exit $LASTEXITCODE
}
$nodeCode = @"
console.log('Checking private bucket access...');
const timer = setTimeout(() => {
  console.error('R2 check timed out.');
  process.exit(1);
}, 25000);
try {
  const { connectStorage } = await import('./cloud-storage.mjs');
  await connectStorage(process.env);
  console.log('R2 connection OK');
} catch (error) {
  const status = error.__META__?.httpStatusCode;
  const code = String(error.code || error.name || 'Error');
  console.error('R2 check failed: ' + (/^[a-z0-9_]+$/i.test(code) ? code : 'Error')
    + (Number.isInteger(status) ? ' (HTTP ' + status + ')' : ''));
  process.exitCode = 1;
} finally {
  clearTimeout(timer);
}
"@
$nodeCode.Replace('__META__', '$metadata') | node --input-type=module
exit $LASTEXITCODE
