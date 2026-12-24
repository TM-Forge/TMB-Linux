// TMB's site adapter, authored for its native renderer integration.
// It keeps ordinary player metadata intact and removes only ad descriptors.
(() => {
  'use strict';
  const installKey = Symbol.for('tmb.youtube.adapter');
  if (globalThis[installKey]) return;
  globalThis[installKey] = true;
  const parseJSON = JSON.parse;
  const stringifyJSON = JSON.stringify;
  const adFields = ['adPlacements', 'playerAds', 'adSlots'];
  function cleanPlayer(value) {
    if (!value || typeof value !== 'object') return value;
    if (value.videoDetails || value.streamingData || value.playabilityStatus) {
      for (const name of adFields) {
        if (Object.prototype.hasOwnProperty.call(value, name)) {
          try { delete value[name]; } catch (_) { /* frozen response */ }
        }
      }
    }
    if (value.playerResponse && typeof value.playerResponse === 'object')
      cleanPlayer(value.playerResponse);
    if (Array.isArray(value)) {
      for (const entry of value) {
        if (entry && typeof entry === 'object' && entry.playerResponse)
          cleanPlayer(entry.playerResponse);
      }
    }
    return value;
  }
  function isPlayerResponse(url) {
    try {
      const parsed = new URL(url, location.href);
      const host = parsed.hostname;
      const youtube = ['youtube.com', 'youtube-nocookie.com', 'youtubekids.com']
        .some(domain => host === domain || host.endsWith('.' + domain));
      return youtube &&
        (/\/youtubei\/v1\/player(?:\/|$)/.test(parsed.pathname) ||
         parsed.pathname === '/get_video_info' ||
         parsed.pathname === '/watch' || parsed.pathname === '/playlist');
    } catch (_) {
      return false;
    }
  }
  function cleanText(text, url) {
    if (typeof text !== 'string' || !text || !isPlayerResponse(url)) return text;
    try {
      // Leave HTML, malformed payloads and unrelated endpoints untouched.
      // Never fabricate playability, streaming URLs or authorization status.
      const value = Reflect.apply(parseJSON, JSON, [text]);
      const before = Reflect.apply(stringifyJSON, JSON, [value]);
      cleanPlayer(value);
      const after = Reflect.apply(stringifyJSON, JSON, [value]);
      return before === after ? text : after;
    } catch (_) {
      return text;
    }
  }
  for (const property of ['ytInitialPlayerResponse', 'playerResponse']) {
    const descriptor = Object.getOwnPropertyDescriptor(globalThis, property);
    if (descriptor && !descriptor.configurable) {
      cleanPlayer(globalThis[property]);
      continue;
    }
    let value = cleanPlayer(globalThis[property]);
    Object.defineProperty(globalThis, property, {
      configurable: true,
      enumerable: descriptor ? descriptor.enumerable : true,
      get() { return value; },
      set(next) { value = cleanPlayer(next); },
    });
  }
  const responseJSON = Response.prototype.json;
  Response.prototype.json = function() {
    const shouldClean = isPlayerResponse(this.url);
    if (!shouldClean) return Reflect.apply(responseJSON, this, arguments);
    return Reflect.apply(responseJSON, this, arguments)
      .then(cleanPlayer);
  };
  const responseText = Response.prototype.text;
  Response.prototype.text = function() {
    const url = this.url;
    return Reflect.apply(responseText, this, arguments)
      .then(text => cleanText(text, url));
  };
  const xhrText = Object.getOwnPropertyDescriptor(
    XMLHttpRequest.prototype, 'responseText');
  if (xhrText && xhrText.configurable && xhrText.get) {
    Object.defineProperty(XMLHttpRequest.prototype, 'responseText', {
      ...xhrText,
      get() {
        // Preserve native InvalidStateError for non-text response types.
        return cleanText(Reflect.apply(xhrText.get, this, []), this.responseURL);
      },
    });
  }
  const xhrResponse = Object.getOwnPropertyDescriptor(
    XMLHttpRequest.prototype, 'response');
  if (xhrResponse && xhrResponse.configurable && xhrResponse.get) {
    Object.defineProperty(XMLHttpRequest.prototype, 'response', {
      ...xhrResponse,
      get() {
        const value = Reflect.apply(xhrResponse.get, this, []);
        if (!isPlayerResponse(this.responseURL)) return value;
        if (this.responseType === 'json') return cleanPlayer(value);
        if (!this.responseType || this.responseType === 'text')
          return cleanText(value, this.responseURL);
        return value;
      },
    });
  }
  // Use the site's own skip control when it becomes available. Ordinary
  // playback is never sought, muted, paused, or replaced by this observer.
  let observedPlayer = null;
  let queued = false;
  const skip = () => {
    queued = false;
    if (!observedPlayer || !observedPlayer.classList.contains('ad-showing')) return;
    const button = observedPlayer.querySelector(
      '.ytp-ad-skip-button,.ytp-ad-skip-button-modern,.ytp-skip-ad-button');
    if (button && !button.disabled) button.click();
  };
  // The player root's class is the signal that an ad has started. Watching
  // every control and video node below it adds work during initial playback.
  const playerObserver = new MutationObserver(() => {
    if (queued) return;
    queued = true;
    setTimeout(() => {
      skip();
      // The skip control can be attached shortly after the ad state changes.
      setTimeout(skip, 250);
      setTimeout(skip, 750);
    }, 50);
  });
  function bindPlayer() {
    const player = document.getElementById('movie_player');
    if (!player || player === observedPlayer) return;
    observedPlayer = player;
    playerObserver.disconnect();
    playerObserver.observe(player, {attributes: true, attributeFilter: ['class']});
    skip();
  }
  const initialObserver = new MutationObserver(() => {
    bindPlayer();
    if (observedPlayer) initialObserver.disconnect();
  });
  initialObserver.observe(document.documentElement, {childList: true, subtree: true});
  document.addEventListener('DOMContentLoaded', bindPlayer, {once: true});
  document.addEventListener('yt-navigate-finish', bindPlayer);
  bindPlayer();
})();
