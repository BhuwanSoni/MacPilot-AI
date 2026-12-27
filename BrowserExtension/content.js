(() => {
  const api = typeof browser !== "undefined" ? browser : chrome;

  function collectMediaElements(root, out = []) {
    if (!root) return out;
    const nodes = root.querySelectorAll("video, audio");
    for (const el of nodes) {
      if (el.readyState > 0 && !el.ended) out.push(el);
    }
    const all = root.querySelectorAll("*");
    for (const node of all) {
      if (node.shadowRoot) collectMediaElements(node.shadowRoot, out);
    }
    return out;
  }

  function mediaScore(el) {
    let score = 0;
    if (!el.paused) score += 1_000_000;
    if (!el.muted && el.volume > 0) score += 500_000;
    if (el.tagName === "VIDEO") score += 100_000;
    try {
      const rect = el.getBoundingClientRect();
      score += Math.min(99_999, Math.round((Math.max(0, rect.width) * Math.max(0, rect.height)) / 100));
    } catch (_) {}
    if ((el.videoWidth || 0) > 200 && (el.videoHeight || 0) > 120) score += 50_000;
    if (el.currentTime > 0) score += 5_000;
    return score;
  }

  function pickMediaElement() {
    const nodes = collectMediaElements(document);
    if (!nodes.length) return null;
    nodes.sort((a, b) => mediaScore(b) - mediaScore(a));
    return nodes[0];
  }

  function metaContent(selector) {
    const node = document.querySelector(selector);
    return node ? (node.content || node.getAttribute("href") || "").trim() : "";
  }

  function textContent(selector) {
    const node = document.querySelector(selector);
    return node && node.textContent ? node.textContent.trim() : "";
  }

  function detectPlatform(host) {
    if (host.includes("music.youtube.com")) return "YouTube Music";
    if (host.includes("youtube.com") || host.includes("youtu.be")) return "YouTube";
    if (host.includes("netflix.com")) return "Netflix";
    if (host.includes("primevideo.com") || host.includes("amazon.")) return "Prime Video";
    if (host.includes("disneyplus.com")) return "Disney+";
    if (host.includes("jiohotstar.com") || host.includes("hotstar.")) return "JioHotstar";
    if (host === "kick.com" || host.endsWith(".kick.com")) return "Kick";
    if (host === "twitch.tv" || host.endsWith(".twitch.tv")) return "Twitch";
    if (host.includes("open.spotify.com")) return "Spotify";
    if (host.includes("vimeo.com")) return "Vimeo";
    return host;
  }

  function cleanTitle(raw, platform) {
    let title = (raw || platform)
      .replace(/ - YouTube Music$/i, "")
      .replace(/ - YouTube$/i, "")
      .replace(/ \| Netflix$/i, "")
      .replace(/ - Watch Live on JioHotstar$/i, "")
      .replace(/ \| Watch Live on JioHotstar$/i, "")
      .replace(/ - Watch Online on JioHotstar$/i, "")
      .replace(/ - Watch on JioHotstar$/i, "")
      .replace(/ - JioHotstar$/i, "")
      .replace(/ \| JioHotstar$/i, "")
      .replace(/ - Disney\+ Hotstar$/i, "")
      .replace(/ - Hotstar$/i, "")
      .replace(/ \| Hotstar$/i, "")
      .replace(/ Live \| Kick$/i, "")
      .replace(/ Live - Kick$/i, "")
      .replace(/ \| Kick$/i, "")
      .replace(/ - Kick$/i, "")
      .replace(/ - Twitch$/i, "")
      .replace(/ \| Twitch$/i, "")
      .trim();
    if ((platform === "JioHotstar") && title.toLowerCase().startsWith("watch ")) {
      title = title.slice(6).trim();
    }
    return title || platform;
  }

  function readMetadata(el) {
    const host = location.hostname.toLowerCase();
    const platform = detectPlatform(host);
    const isKick = platform === "Kick";
    const isHotstar = platform === "JioHotstar";
    let ms = null;
    try {
      ms = navigator.mediaSession && navigator.mediaSession.metadata;
    } catch (_) {}

    const rawTitle =
      (ms && ms.title) ||
      textContent('[data-uia="video-title"]') ||
      textContent(".atvwebplayersdk-title-text") ||
      textContent('[data-testid="hero-title"]') ||
      textContent('[data-testid="media-title"]') ||
      textContent('[data-testid="player-title"]') ||
      textContent('[data-testid="content-title"]') ||
      textContent('[data-testid="stream-title"]') ||
      textContent('[data-a-target="stream-title"]') ||
      (isKick ? textContent("main h1") : "") ||
      (isHotstar ? textContent("h1") : "") ||
      textContent("h1.ytd-watch-metadata yt-formatted-string") ||
      textContent("ytmusic-player-bar .title") ||
      textContent('[data-testid="context-item-link"]') ||
      metaContent('meta[property="og:title"]') ||
      document.title ||
      platform;

    let artist =
      (ms && ms.artist) ||
      (isKick ? textContent('[data-testid="channel-username"]') || textContent('a[href^="/"] span.font-bold') || "Kick" : "") ||
      (isHotstar ? "JioHotstar" : "") ||
      textContent("#channel-name a") ||
      textContent("ytmusic-player-bar .byline") ||
      textContent('[data-a-target="stream-game-link"]') ||
      metaContent('meta[property="og:site_name"]') ||
      metaContent('meta[name="author"]') ||
      platform;

    let artworkURL = "";
    try {
      if (ms && ms.artwork && ms.artwork.length) {
        artworkURL = ms.artwork[ms.artwork.length - 1].src || ms.artwork[0].src || "";
      }
    } catch (_) {}
    if (!artworkURL) {
      artworkURL = metaContent('meta[property="og:image"]') || metaContent('meta[property="twitter:image"]');
    }
    if (!artworkURL && host.includes("youtube.com")) {
      const videoId = new URLSearchParams(location.search).get("v");
      if (videoId) artworkURL = `https://i.ytimg.com/vi/${videoId}/hqdefault.jpg`;
    }
    if (artworkURL) {
      try {
        artworkURL = new URL(artworkURL, location.href).href;
      } catch (_) {
        artworkURL = "";
      }
    }

    const title = cleanTitle(rawTitle, platform);
    const rawDuration = el.duration;
    const isLive =
      rawDuration === Infinity ||
      ((isKick || isHotstar || platform === "Twitch") && !Number.isFinite(rawDuration)) ||
      Boolean(document.querySelector('[data-testid="live-badge"], [data-a-target="player-badge-live"]'));

    let playbackRate = el.playbackRate || 1;
    try {
      if (window.movie_player && typeof window.movie_player.getPlaybackRate === "function") {
        playbackRate = window.movie_player.getPlaybackRate() || playbackRate;
      }
    } catch (_) {}

    const duration = !isLive && Number.isFinite(rawDuration) && rawDuration > 0 ? rawDuration : null;
    const position = Number.isFinite(el.currentTime) && el.currentTime >= 0 ? el.currentTime : null;

    return {
      title,
      artist,
      platform,
      url: location.href,
      artworkURL: artworkURL || null,
      position,
      duration,
      isPlaying: !el.paused,
      isMuted: Boolean(el.muted),
      playbackRate: isLive ? null : playbackRate,
      isFullscreen: Boolean(document.fullscreenElement),
      isLive,
      contentKind: el.tagName === "AUDIO" ? "audio" : "video"
    };
  }

  let lastSignature = "";
  let lastURL = location.href;
  let intervalId = null;

  function pushState(force = false) {
    if (location.href !== lastURL) {
      lastURL = location.href;
      force = true;
    }
    const el = pickMediaElement();
    if (!el) {
      if (lastSignature !== "empty" || force) {
        lastSignature = "empty";
        api.runtime.sendMessage({ type: "macpilot:mediaClear" }).catch(() => {});
      }
      return;
    }
    const payload = readMetadata(el);
    const sig = `${payload.url}|${payload.title}|${payload.isPlaying}|${payload.isMuted}|${payload.isLive}|${payload.playbackRate}|${Math.floor(payload.position || 0)}`;
    if (!force && sig === lastSignature) return;
    lastSignature = sig;
    api.runtime.sendMessage({ type: "macpilot:mediaUpdate", payload }).catch(() => {});
  }

  function clickFullscreenFallback(el) {
    const btn =
      document.querySelector(".ytp-fullscreen-button") ||
      document.querySelector('[data-testid*="fullscreen" i]') ||
      document.querySelector('button[aria-label*="fullscreen" i]') ||
      document.querySelector('button[aria-label*="full screen" i]') ||
      document.querySelector('button[title*="fullscreen" i]') ||
      document.querySelector('button[title*="full screen" i]');
    if (btn) {
      btn.click();
      return;
    }
    if (el && el.requestFullscreen) el.requestFullscreen().catch(() => {});
  }

  function handleCommand(message) {
    const el = pickMediaElement();
    if (!el) return { ok: false, reason: "no-media" };
    switch (message.action) {
      case "playPause":
        if (el.paused) el.play().catch(() => {});
        else el.pause();
        break;
      case "toggleMute":
        el.muted = !el.muted;
        break;
      case "seekFraction":
        if (Number.isFinite(el.duration) && el.duration > 0 && typeof message.value === "number") {
          el.currentTime = Math.min(el.duration, Math.max(0, el.duration * message.value));
        }
        break;
      case "seekBy":
        if (Number.isFinite(el.duration) && typeof message.value === "number") {
          const next = Math.max(0, (el.currentTime || 0) + message.value);
          el.currentTime = Math.min(el.duration, next);
        }
        break;
      case "setSpeed":
        if (typeof message.value === "number" && message.value >= 0.25 && message.value <= 4) {
          try {
            if (window.movie_player && typeof window.movie_player.setPlaybackRate === "function") {
              window.movie_player.setPlaybackRate(message.value);
            }
          } catch (_) {}
          el.playbackRate = message.value;
        }
        break;
      case "toggleFullscreen":
        if (document.fullscreenElement) document.exitFullscreen().catch(() => {});
        else clickFullscreenFallback(el);
        break;
      default:
        return { ok: false, reason: "unknown-action" };
    }
    setTimeout(() => pushState(true), 120);
    return { ok: true };
  }

  ["play", "pause", "ratechange", "seeked", "volumechange", "ended", "loadedmetadata"].forEach((evt) => {
    document.addEventListener(evt, () => pushState(true), true);
  });
  document.addEventListener("fullscreenchange", () => pushState(true), true);
  window.addEventListener("popstate", () => setTimeout(() => pushState(true), 250));

  // Track SPA route changes on React/Next.js apps (JioHotstar & Kick)
  for (const method of ["pushState", "replaceState"]) {
    const orig = history[method];
    if (typeof orig === "function") {
      history[method] = function (...args) {
        const result = orig.apply(this, args);
        setTimeout(() => pushState(true), 300);
        return result;
      };
    }
  }

  api.runtime.onMessage.addListener((message, _sender, sendResponse) => {
    if (message && message.type === "macpilot:command") {
      sendResponse(handleCommand(message));
      return true;
    }
    if (message && message.type === "macpilot:poll") {
      pushState(true);
      sendResponse({ ok: true });
      return true;
    }
    return false;
  });

  pushState(true);
  intervalId = setInterval(() => pushState(false), 1000);
  window.addEventListener("beforeunload", () => {
    if (intervalId) clearInterval(intervalId);
    api.runtime.sendMessage({ type: "macpilot:mediaClear" }).catch(() => {});
  });
})();
