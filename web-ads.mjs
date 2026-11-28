const sdkUrl = 'https://imasdk.googleapis.com/js/sdkloader/ima3.js';
let sdkLoading;

function loadSdk() {
  if (globalThis.google?.ima) return Promise.resolve();
  sdkLoading ??= new Promise((resolve, reject) => {
    const script = document.createElement('script');
    script.src = sdkUrl;
    script.async = true;
    script.addEventListener('load', resolve, { once: true });
    script.addEventListener('error', reject, { once: true });
    document.head.append(script);
  });
  return sdkLoading;
}

export function createWebPreRoll(video, overlay, adTagUrl) {
  let attempted = false;
  loadSdk().catch(() => {});

  return {
    playFromGesture() {
      const ima = globalThis.google?.ima;
      if (attempted || !ima) return Promise.resolve(false);
      attempted = true;

      return new Promise(resolve => {
        let display;
        let loader;
        let manager;
        let timeout;
        let finished = false;

        function finish() {
          if (finished) return;
          finished = true;
          clearTimeout(timeout);
          window.removeEventListener('resize', resize);
          for (const sdkObject of [manager, loader, display]) {
            try { sdkObject?.destroy(); } catch {}
          }
          overlay.hidden = true;
          resolve(true);
        }

        function resize() {
          if (!manager) return;
          try {
            manager.resize(overlay.clientWidth, overlay.clientHeight, ima.ViewMode.NORMAL);
          } catch {}
        }

        try {
          overlay.hidden = false;
          display = new ima.AdDisplayContainer(overlay, video);
          video.load();
          display.initialize();
          loader = new ima.AdsLoader(display);
          loader.addEventListener(ima.AdErrorEvent.Type.AD_ERROR, finish);
          loader.addEventListener(ima.AdsManagerLoadedEvent.Type.ADS_MANAGER_LOADED, event => {
            if (finished) return;
            try {
              const settings = new ima.AdsRenderingSettings();
              settings.restoreCustomPlaybackStateOnAdBreakComplete = true;
              manager = event.getAdsManager(video, settings);
              manager.addEventListener(ima.AdErrorEvent.Type.AD_ERROR, finish);
              manager.addEventListener(ima.AdEvent.Type.CONTENT_PAUSE_REQUESTED, () => video.pause());
              manager.addEventListener(ima.AdEvent.Type.CONTENT_RESUME_REQUESTED, finish);
              manager.addEventListener(ima.AdEvent.Type.ALL_ADS_COMPLETED, finish);
              manager.addEventListener(ima.AdEvent.Type.LOADED, event => {
                if (!event.getAd().isLinear()) finish();
              });
              manager.addEventListener(ima.AdEvent.Type.STARTED, () => clearTimeout(timeout));
              manager.init(overlay.clientWidth, overlay.clientHeight, ima.ViewMode.NORMAL);
              manager.start();
            } catch {
              finish();
            }
          });
          const request = new ima.AdsRequest();
          request.adTagUrl = adTagUrl;
          request.linearAdSlotWidth = overlay.clientWidth;
          request.linearAdSlotHeight = overlay.clientHeight;
          request.setAdWillAutoPlay(false);
          request.setAdWillPlayMuted(video.muted);
          window.addEventListener('resize', resize);
          timeout = setTimeout(finish, 8000);
          loader.requestAds(request);
        } catch {
          finish();
        }
      });
    },
  };
}
