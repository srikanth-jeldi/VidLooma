// Included only on shared watch pages. Keep the two clocks separate. A seek
// changes the playhead, but it does not count as time spent watching.
function createWatchTimeline(ui) {
  let phase = 'details';
  let enabled = false;
  let suspended = true;
  let remaining = 10;
  let watched = 0;
  let midShown = false;
  let ended = false;

  function finishBreak() {
    if (!['pre', 'mid', 'post'].includes(phase)) return;
    const final = phase === 'post';
    phase = final ? 'complete' : 'playing';
    ui.closeBreak();
    if (final) ui.replay();
    else ui.play();
  }

  function startBreak(slot) {
    phase = slot;
    remaining = 6;
    ui.showBreak(slot);
    ui.progress(remaining);
  }

  return {
    get phase() { return phase; },
    setPolicy(allow) {
      suspended = false;
      enabled = allow;
      if (phase === 'details') {
        if (!enabled) remaining = 0;
        ui.wait(remaining, enabled);
      } else if (!enabled) finishBreak();
    },
    suspend() { suspended = true; },
    open() {
      if (phase !== 'details' || suspended || remaining > 0) return;
      phase = 'playing';
      ui.open();
      if (enabled) startBreak('pre');
      else ui.play();
    },
    tick(seconds) {
      if (suspended || remaining <= 0 || !(seconds > 0)) return;
      remaining = Math.max(0, remaining - seconds);
      if (phase === 'details') ui.wait(remaining, enabled);
      else if (remaining === 0) finishBreak();
      else ui.progress(remaining);
    },
    watch(seconds) {
      if (phase !== 'playing' || midShown || ended || suspended || !enabled || !(seconds > 0)) return;
      watched += seconds;
      if (watched >= 90) {
        midShown = true;
        startBreak('mid');
      }
    },
    end() {
      if (phase !== 'playing' || ended) return;
      ended = true;
      if (enabled && !suspended) startBreak('post');
      else {
        phase = 'complete';
        ui.replay();
      }
    },
    skip() { if (!suspended) finishBreak(); },
  };
}

function attachWatchFlow({ video, playbackUrl, policy, onOpen }) {
  const shell = video.parentElement;
  const overlay = shell.querySelector('.player-overlay');
  const card = find('watch-card');
  const poster = find('watch-poster');
  const runtime = find('watch-runtime');
  const button = find('open-video');
  const label = find('watch-open-label');
  const ready = find('watch-countdown-ready');
  const ad = find('watch-break');
  const clip = find('break-clip');
  const skip = find('break-skip');
  const resume = find('resume-video');
  const quality = find('watch-quality');
  shell.append(ad, resume);

  // Capture a still without playing the content, recording a view or needing
  // cross-origin canvas access. A host that refuses seeking retains the artwork.
  poster.onloadedmetadata = () => {
    const length = poster.duration;
    if (!Number.isFinite(length) || length <= 0) return;
    const seconds = Math.max(1, Math.round(length));
    const pad = n => String(n).padStart(2, '0');
    const clock = (seconds >= 3600 ? Math.floor(seconds / 3600) + ':' + pad(Math.floor(seconds / 60) % 60)
      : Math.floor(seconds / 60)) + ':' + pad(seconds % 60);
    const height = Math.min(poster.videoWidth, poster.videoHeight);
    runtime.textContent = (height ? height + 'p · ' : '') + clock;
    runtime.hidden = false;
    try { poster.currentTime = Math.min(1.5, length * 0.15); } catch {}
  };
  poster.onloadeddata = poster.onseeked = () => {
    if (poster.videoWidth && poster.readyState >= 2) poster.hidden = false;
  };
  poster.onerror = () => { poster.hidden = true; };
  poster.src = playbackUrl;

  let timer;
  let lastTick;
  let playingSample;
  let suspended = true;
  function stopTimer() {
    clearInterval(timer);
    timer = undefined;
  }
  function runTimer() {
    if (timer || suspended) return;
    lastTick = performance.now();
    timer = setInterval(() => {
      const now = performance.now();
      const elapsed = (now - lastTick) / 1000;
      lastTick = now;
      if (!document.hidden) flow.tick(elapsed);
    }, 100);
  }
  function playContent() {
    resume.hidden = true;
    video.play().catch(() => {
      if (ad.hidden && video.paused && !video.error) {
        resume.textContent = '▶ Play video';
        resume.hidden = false;
      }
    });
  }
  function playAdClip() {
    // The display creative underneath is also the fallback if decoding,
    // connectivity or autoplay fails. The ad cannot hold playback indefinitely.
    clip.muted = true;
    clip.play().catch(() => { if (!suspended) clip.hidden = true; });
  }
  const flow = createWatchTimeline({
    wait(seconds, enabled) {
      button.hidden = false;
      button.disabled = seconds > 0;
      button.style.setProperty('--ready', (100 - seconds * 10) + '%');
      const title = seconds > 0 ? 'Wait ' + Math.ceil(seconds) + 's to open' : enabled ? 'Open link' : 'Play video';
      if (label.textContent !== title) label.textContent = title;
      ready.hidden = !enabled;
      const note = seconds > 0 ? 'Loading ad · Your video plays right after it.' : 'Your link is ready.';
      if (ready.textContent !== note) ready.textContent = note;
      if (seconds > 0) runTimer();
      else stopTimer();
    },
    open() {
      button.disabled = true;
      poster.removeAttribute('src');
      poster.load();
      onOpen();
      video.src = playbackUrl;
      card.scrollIntoView({ block: 'nearest' });
    },
    play: playContent,
    showBreak(slot) {
      playingSample = undefined;
      video.pause();
      if (video.webkitDisplayingFullscreen) {
        try { video.webkitExitFullscreen(); } catch {}
      }
      quality.disabled = true;
      video.inert = overlay.inert = true;
      shell.dataset.break = slot;
      const sponsor = policy.sponsor;
      find('break-brand').textContent = sponsor?.name || 'VidLooma Premium';
      find('break-headline').textContent = sponsor?.headline || 'Watch ad-free';
      find('break-copy').textContent = sponsor?.body || 'Skip the wait on every shared video.';
      ad.hidden = false;
      if (!sponsor) {
        if (!clip.hasAttribute('src')) clip.src = '/vidlooma-spot.mp4';
        playAdClip();
      }
      skip.focus({ preventScroll: true });
      runTimer();
    },
    progress(seconds) {
      find('break-progress').value = 1 - seconds / 6;
      find('break-remaining').textContent = Math.ceil(seconds) + 's';
    },
    closeBreak() {
      stopTimer();
      clip.pause();
      clip.hidden = ad.hidden = true;
      clip.removeAttribute('src');
      clip.load();
      delete shell.dataset.break;
      video.inert = overlay.inert = false;
      quality.disabled = false;
      video.focus({ preventScroll: true });
    },
    replay() {
      resume.textContent = '↻ Replay video';
      resume.hidden = false;
      resume.focus({ preventScroll: true });
    },
  });

  clip.onplaying = () => { if (!ad.hidden) clip.hidden = false; };
  clip.onerror = () => { clip.hidden = true; };
  button.onclick = () => flow.open();
  skip.onclick = () => flow.skip();
  resume.onclick = playContent;
  video.addEventListener('play', () => {
    if (shell.dataset.break) video.pause();
    else resume.hidden = true;
  });
  function baseline() {
    playingSample = { time: performance.now(), position: video.currentTime };
  }
  video.addEventListener('playing', baseline);
  for (const name of ['pause', 'seeking', 'waiting', 'emptied', 'ratechange']) {
    video.addEventListener(name, () => { playingSample = undefined; });
  }
  video.addEventListener('timeupdate', () => {
    if (suspended || document.hidden || video.paused || video.seeking || !ad.hidden) return;
    const last = playingSample;
    baseline();
    if (!last) return;
    const elapsed = (playingSample.time - last.time) / 1000;
    const advanced = (playingSample.position - last.position) / video.playbackRate;
    flow.watch(Math.min(elapsed, advanced));
  });
  video.addEventListener('ended', () => flow.end());
  function suspend() {
    suspended = true;
    playingSample = undefined;
    flow.suspend();
    stopTimer();
    if (!ad.hidden) {
      clip.pause();
      ad.hidden = true;
    }
    if (flow.phase === 'details') button.disabled = true;
  }
  function updatePolicy(next) {
    policy = next;
    suspended = false;
    if (flow.phase === 'details') {
      if (policy.enabled && !policy.sponsor && !clip.hasAttribute('src')) {
        clip.preload = 'auto';
        clip.src = '/vidlooma-spot.mp4';
      } else if ((!policy.enabled || policy.sponsor) && clip.hasAttribute('src')) {
        clip.removeAttribute('src');
        clip.load();
      }
    }
    flow.setPolicy(policy.enabled);
    if (shell.dataset.break) {
      ad.hidden = false;
      if (clip.hasAttribute('src')) playAdClip();
      runTimer();
    }
  }
  window.addEventListener('pagehide', suspend);
  if (!document.hidden) updatePolicy(policy);
  return { suspend, updatePolicy };
}
