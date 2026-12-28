// During key upgrades, Play can sign different Android releases with different certificates.
export function androidAppLinks(value) {
  if (!value?.trim()) return null;
  const fingerprints = value.split(',').map(item => item.trim().toUpperCase());
  if (fingerprints.some(item => !/^(?:[A-F0-9]{2}:){31}[A-F0-9]{2}$/.test(item))) {
    throw new Error('VIDLOOMA_ANDROID_APP_SIGNING_SHA256 requires comma-separated SHA-256 fingerprints with colon-delimited bytes.');
  }
  return [{
    relation: ['delegate_permission/common.handle_all_urls'],
    target: {
      namespace: 'android_app',
      package_name: 'com.vidlooma.vidlooma',
      sha256_cert_fingerprints: [...new Set(fingerprints)],
    },
  }];
}
