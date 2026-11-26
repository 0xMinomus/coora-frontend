(function () {
  var apiPromise = null;
  var mountSeq = 0;
  var player = null;
  var hostEl = null;
  var currentVideoId = '';
  var currentPlaylistId = '';
  var emittedPlaylistId = '';
  var ready = false;
  var cbPlaylist = null;
  var cbMetadata = null;
  var cbEnded = null;
  var cbState = null;

  function ensureApi() {
    if (window.YT && typeof window.YT.Player === 'function') {
      return Promise.resolve();
    }
    if (apiPromise) return apiPromise;
    apiPromise = new Promise(function (resolve, reject) {
      var prevReady = window.onYouTubeIframeAPIReady;
      var settled = false;
      function finish() {
        if (settled) return;
        if (window.YT && typeof window.YT.Player === 'function') {
          settled = true;
          resolve();
        }
      }
      window.onYouTubeIframeAPIReady = function () {
        if (typeof prevReady === 'function') {
          try {
            prevReady();
          } catch (e) {}
        }
        finish();
      };
      var existing = document.querySelector(
        'script[src*="youtube.com/iframe_api"]'
      );
      if (!existing) {
        var s = document.createElement('script');
        s.src = 'https://www.youtube.com/iframe_api';
        s.async = true;
        s.onerror = function () {
          apiPromise = null;
          if (!settled) {
            settled = true;
            reject(new Error('Failed to load YouTube IFrame API'));
          }
        };
        (document.head || document.body).appendChild(s);
      }
      var checks = 0;
      var timer = setInterval(function () {
        checks++;
        if (window.YT && typeof window.YT.Player === 'function') {
          clearInterval(timer);
          finish();
        } else if (checks > 200 || settled) {
          clearInterval(timer);
        }
      }, 100);
    });
    return apiPromise;
  }

  function destroyPlayer() {
    ready = false;
    var p = player;
    player = null;
    if (p && typeof p.destroy === 'function') {
      try {
        p.destroy();
      } catch (e) {}
    }
    if (hostEl) {
      try {
        hostEl.innerHTML = '';
      } catch (e) {}
    }
  }

  function emitState(p) {
    if (!p) return;
    var vid = '';
    var title = '';
    var author = '';
    try {
      var data = typeof p.getVideoData === 'function' ? p.getVideoData() : null;
      if (data) {
        vid = data.video_id ? String(data.video_id) : '';
        title = data.title ? String(data.title) : '';
        author = data.author ? String(data.author) : '';
      }
    } catch (e) {}
    if (vid) currentVideoId = vid;
    if (vid && title && typeof cbMetadata === 'function') {
      try {
        cbMetadata(vid, title, author);
      } catch (e) {}
    }
    if (currentPlaylistId && emittedPlaylistId !== currentPlaylistId) {
      try {
        var ids = typeof p.getPlaylist === 'function' ? p.getPlaylist() : null;
        if (
          Array.isArray(ids) &&
          ids.length > 0 &&
          typeof cbPlaylist === 'function'
        ) {
          emittedPlaylistId = currentPlaylistId;
          cbPlaylist(
            currentPlaylistId,
            JSON.stringify(ids),
            vid || '',
            title || '',
            author || ''
          );
        }
      } catch (e) {}
    }
  }

  function notifyPlayerState(state) {
    if (typeof cbState === 'function') {
      try {
        cbState(Number(state));
      } catch (e) {}
    }
  }

  async function mount(
    el,
    videoId,
    playlistId,
    startSeconds,
    autoplay,
    mute,
    onPlaylistLoaded,
    onTrackMetadata,
    onTrackEnded,
    onPlayerStateChange
  ) {
    var mySeq = ++mountSeq;
    destroyPlayer();
    hostEl = el || null;
    cbPlaylist = onPlaylistLoaded || null;
    cbMetadata = onTrackMetadata || null;
    cbEnded = onTrackEnded || null;
    cbState = onPlayerStateChange || null;

    var vid = videoId ? String(videoId) : '';
    var pid = playlistId ? String(playlistId) : '';
    var startSec = Math.max(0, Number(startSeconds || 0) || 0);
    currentVideoId = vid;
    currentPlaylistId = pid;
    emittedPlaylistId = '';

    if (!hostEl) return;
    await ensureApi();
    if (mySeq !== mountSeq || !hostEl) return;

    // YT.Player replaces its target node; always hand it an inner div so Flutter's HtmlElementView host stays intact.
    var inner = document.createElement('div');
    inner.style.width = '100%';
    inner.style.height = '100%';
    inner.style.display = 'block';
    hostEl.innerHTML = '';
    hostEl.appendChild(inner);

    var playerVars = {
      enablejsapi: 1,
      rel: 0,
      autoplay: autoplay ? 1 : 0,
      mute: mute ? 1 : 0,
      origin: window.location.origin,
    };

    var config = {
      width: '100%',
      height: '100%',
      playerVars: playerVars,
      events: {
        onReady: function (ev) {
          if (mySeq !== mountSeq) return;
          ready = true;
          var p = ev && ev.target ? ev.target : player;
          if (!p) return;
          applyVolume(p);
          try {
            if (mute && typeof p.mute === 'function') {
              p.mute();
            } else if (!mute && typeof p.unMute === 'function') {
              p.unMute();
            }
            if (startSec > 0.25 && typeof p.seekTo === 'function') {
              p.seekTo(startSec, true);
            }
            if (autoplay && typeof p.playVideo === 'function') {
              p.playVideo();
            }
          } catch (e) {}
          emitState(p);
          notifyPlayerState(-2);
          setTimeout(function () {
            if (mySeq === mountSeq && player === p) {
              emitState(p);
            }
          }, 500);
        },
        onStateChange: function (ev) {
          if (mySeq !== mountSeq) return;
          var state = ev ? ev.data : -99;
          var p = ev && ev.target ? ev.target : player;
          if (state === 1 || state === 2 || state === 3 || state === 5) {
            emitState(p);
          } else if (state === 0) {
            var endedVid = currentVideoId || '';
            try {
              var d =
                p && typeof p.getVideoData === 'function'
                  ? p.getVideoData()
                  : null;
              if (d && d.video_id) endedVid = String(d.video_id);
            } catch (e) {}
            if (typeof cbEnded === 'function') {
              try {
                cbEnded(endedVid);
              } catch (e) {}
            }
          }
          if (typeof state === 'number') {
            notifyPlayerState(state);
          }
        },
      },
    };

    if (pid && !vid) {
      playerVars.listType = 'playlist';
      playerVars.list = pid;
    } else if (pid && vid) {
      config.videoId = vid;
      playerVars.list = pid;
      if (startSec >= 1) playerVars.start = Math.floor(startSec);
    } else if (vid) {
      config.videoId = vid;
      if (startSec >= 1) playerVars.start = Math.floor(startSec);
    }

    player = new window.YT.Player(inner, config);
  }

  async function load(videoId, playlistId, startSeconds, autoplay, mute) {
    if (!hostEl) return;
    var pid = playlistId ? String(playlistId) : '';
    var startSec = Math.max(0, Number(startSeconds || 0) || 0);
    if (!player || !ready || pid.length > 0) {
      await mount(
        hostEl,
        videoId,
        playlistId,
        startSec,
        autoplay,
        mute,
        cbPlaylist,
        cbMetadata,
        cbEnded,
        cbState
      );
      return;
    }
    var vid = videoId ? String(videoId) : '';
    if (!vid) return;
    currentPlaylistId = '';
    emittedPlaylistId = '';
    currentVideoId = vid;
    try {
      if (mute && typeof player.mute === 'function') {
        player.mute();
      } else if (!mute && typeof player.unMute === 'function') {
        player.unMute();
      }
      var opts = { videoId: vid, startSeconds: startSec };
      if (autoplay && typeof player.loadVideoById === 'function') {
        player.loadVideoById(opts);
      } else if (typeof player.cueVideoById === 'function') {
        player.cueVideoById(opts);
      }
    } catch (e) {
      await mount(
        hostEl,
        videoId,
        playlistId,
        startSec,
        autoplay,
        mute,
        cbPlaylist,
        cbMetadata,
        cbEnded,
        cbState
      );
    }
  }

  function setPlaying(playing) {
    if (!player || !ready) return;
    try {
      if (playing && typeof player.playVideo === 'function') {
        player.playVideo();
      } else if (!playing && typeof player.pauseVideo === 'function') {
        player.pauseVideo();
      }
    } catch (e) {}
  }

  // Volume dari slider Coora (0-100). Slider bawaan YouTube di pemutar
  // sempit berupa popover vertikal yang cepat hilang, jadi Coora punya
  // slider sendiri; nilainya dipasang ulang setiap pemutar baru siap.
  var desiredVolume = null;

  function applyVolume(p) {
    if (desiredVolume == null || !p) return;
    try {
      if (typeof p.setVolume === 'function') p.setVolume(desiredVolume);
    } catch (e) {}
  }

  function setVolume(volume) {
    var v = Math.round(Number(volume));
    if (!isFinite(v)) return;
    desiredVolume = Math.max(0, Math.min(100, v));
    if (player && ready) applyVolume(player);
  }

  function setMuted(muted) {
    if (!player || !ready) return;
    try {
      if (muted && typeof player.mute === 'function') {
        player.mute();
      } else if (!muted && typeof player.unMute === 'function') {
        player.unMute();
      }
    } catch (e) {}
  }

  function seekTo(seconds) {
    if (!player || !ready) return;
    try {
      if (typeof player.seekTo === 'function') {
        player.seekTo(Math.max(0, Number(seconds || 0) || 0), true);
      }
    } catch (e) {}
  }

  function getCurrentTime() {
    if (!player || !ready) return -1;
    try {
      if (typeof player.getCurrentTime === 'function') {
        var t = Number(player.getCurrentTime());
        return isFinite(t) && t >= 0 ? t : -1;
      }
    } catch (e) {}
    return -1;
  }

  function getPlayerState() {
    if (!player || !ready) return -1;
    try {
      if (typeof player.getPlayerState === 'function') {
        var s = Number(player.getPlayerState());
        return isFinite(s) ? s : -1;
      }
    } catch (e) {}
    return -1;
  }

  function getCurrentVideoId() {
    try {
      if (player && typeof player.getVideoData === 'function') {
        var d = player.getVideoData();
        if (d && d.video_id) return String(d.video_id);
      }
    } catch (e) {}
    return currentVideoId || '';
  }

  function unmount() {
    mountSeq++;
    destroyPlayer();
    hostEl = null;
    currentVideoId = '';
    currentPlaylistId = '';
    emittedPlaylistId = '';
    cbPlaylist = null;
    cbMetadata = null;
    cbEnded = null;
    cbState = null;
  }

  window.CooraMusic = {
    mount: mount,
    load: load,
    setPlaying: setPlaying,
    setMuted: setMuted,
    setVolume: setVolume,
    seekTo: seekTo,
    getCurrentTime: getCurrentTime,
    getPlayerState: getPlayerState,
    getCurrentVideoId: getCurrentVideoId,
    unmount: unmount,
  };
})();
