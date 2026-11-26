(function () {
  var CAPTURE_OPTS = {
    echoCancellation: true,
    noiseSuppression: true,
    autoGainControl: true,
  };
  var room = null;
  var audioContainer = null;
  var beforeUnloadHandler = null;
  var pageHideHandler = null;
  var visibilityHandler = null;
  var focusHandler = null;
  var resumeHandler = null;
  var micTrackCleanup = null;
  var micWatchdogInterval = null;
  var micRecoverTimer = null;
  var desiredMicOn = false;
  var micRecovering = false;
  var keepAliveCtx = null;
  var keepAliveOsc = null;
  var keepAliveGain = null;
  var keepAliveAudioEl = null;
  var wakeLockRelease = null;
  var leaveUrl = '';
  var leaveToken = '';
  var leaveSent = false;

  function clearMicTrackBindings() {
    if (typeof micTrackCleanup === 'function') {
      try {
        micTrackCleanup();
      } catch (e) {}
    }
    micTrackCleanup = null;
  }

  function clearRecoverTimer() {
    if (micRecoverTimer) {
      clearTimeout(micRecoverTimer);
      micRecoverTimer = null;
    }
  }

  function clearWatchdog() {
    if (micWatchdogInterval) {
      clearInterval(micWatchdogInterval);
      micWatchdogInterval = null;
    }
  }

  function clearUnloadHandlers() {
    if (beforeUnloadHandler) {
      window.removeEventListener('beforeunload', beforeUnloadHandler);
      beforeUnloadHandler = null;
    }
    if (pageHideHandler) {
      window.removeEventListener('pagehide', pageHideHandler);
      pageHideHandler = null;
    }
    if (visibilityHandler) {
      document.removeEventListener('visibilitychange', visibilityHandler);
      visibilityHandler = null;
    }
    if (focusHandler) {
      window.removeEventListener('focus', focusHandler);
      focusHandler = null;
    }
    if (resumeHandler) {
      window.removeEventListener('resume', resumeHandler);
      resumeHandler = null;
    }
  }

  function sendKeepaliveLeave() {
    if (leaveSent || !leaveUrl || !leaveToken) return;
    leaveSent = true;
    try {
      fetch(leaveUrl, {
        method: 'POST',
        headers: { Authorization: 'Bearer ' + leaveToken },
        keepalive: true,
      }).catch(function () {});
    } catch (e) {}
  }

  function ensureContainer() {
    var existing = document.getElementById('coora-voice-audio');
    if (existing) {
      audioContainer = existing;
      return existing;
    }
    var div = document.createElement('div');
    div.id = 'coora-voice-audio';
    div.style.cssText =
      'position:fixed;width:0;height:0;overflow:hidden;opacity:0;pointer-events:none;';
    document.body.appendChild(div);
    audioContainer = div;
    return div;
  }

  function attachTrack(track) {
    if (!track || !window.LivekitClient) return;
    var Track = window.LivekitClient.Track;
    if (track.kind !== Track.Kind.Audio) return;
    var el = track.attach();
    el.autoplay = true;
    el.playsInline = true;
    ensureContainer().appendChild(el);
    if (typeof el.play === 'function') {
      el.play().catch(function () {});
    }
  }

  function detachTrack(track) {
    if (!track || typeof track.detach !== 'function') return;
    var els = track.detach();
    for (var i = 0; i < els.length; i++) {
      if (els[i] && els[i].remove) els[i].remove();
    }
  }

  function clearAudio() {
    var c = audioContainer || document.getElementById('coora-voice-audio');
    if (c) c.innerHTML = '';
  }

  function startBackgroundKeepAlive() {
    stopBackgroundKeepAlive();
    try {
      if (
        navigator &&
        navigator.locks &&
        typeof navigator.locks.request === 'function'
      ) {
        navigator.locks
          .request('coora-voice-active', function () {
            return new Promise(function (resolve) {
              wakeLockRelease = resolve;
            });
          })
          .catch(function () {});
      }
    } catch (e) {}

    try {
      var AudioCtx = window.AudioContext || window.webkitAudioContext;
      if (AudioCtx) {
        var ctx = new AudioCtx();
        if (ctx.state && ctx.state !== 'running' && typeof ctx.resume === 'function') {
          ctx.resume().catch(function () {});
        }
        var osc = ctx.createOscillator();
        var gain = ctx.createGain();
        var dest =
          typeof ctx.createMediaStreamDestination === 'function'
            ? ctx.createMediaStreamDestination()
            : null;
        osc.type = 'sine';
        osc.frequency.value = 20;
        gain.gain.value = 0.000001;
        osc.connect(gain);
        if (dest) {
          gain.connect(dest);
        } else {
          gain.connect(ctx.destination);
        }
        osc.start(0);
        keepAliveCtx = ctx;
        keepAliveOsc = osc;
        keepAliveGain = gain;

        if (dest && dest.stream) {
          var a = document.createElement('audio');
          a.setAttribute('data-coora-keepalive', '1');
          a.autoplay = true;
          a.playsInline = true;
          a.muted = false;
          a.volume = 0.01;
          a.srcObject = dest.stream;
          ensureContainer().appendChild(a);
          keepAliveAudioEl = a;
          if (typeof a.play === 'function') {
            a.play().catch(function () {});
          }
        }
      }
    } catch (e) {}
  }

  function stopBackgroundKeepAlive() {
    if (typeof wakeLockRelease === 'function') {
      try {
        wakeLockRelease();
      } catch (e) {}
    }
    wakeLockRelease = null;
    if (keepAliveAudioEl) {
      try {
        keepAliveAudioEl.pause();
        keepAliveAudioEl.srcObject = null;
        if (keepAliveAudioEl.remove) keepAliveAudioEl.remove();
      } catch (e) {}
    }
    keepAliveAudioEl = null;
    if (keepAliveOsc) {
      try {
        keepAliveOsc.stop();
        keepAliveOsc.disconnect();
      } catch (e) {}
    }
    keepAliveOsc = null;
    if (keepAliveGain) {
      try {
        keepAliveGain.disconnect();
      } catch (e) {}
    }
    keepAliveGain = null;
    if (keepAliveCtx) {
      try {
        if (typeof keepAliveCtx.close === 'function') {
          keepAliveCtx.close().catch(function () {});
        }
      } catch (e) {}
    }
    keepAliveCtx = null;
  }

  function resumeAudioPlaybackElements() {
    if (
      keepAliveCtx &&
      keepAliveCtx.state &&
      keepAliveCtx.state !== 'running' &&
      typeof keepAliveCtx.resume === 'function'
    ) {
      keepAliveCtx.resume().catch(function () {});
    }
    if (
      keepAliveAudioEl &&
      keepAliveAudioEl.paused &&
      typeof keepAliveAudioEl.play === 'function'
    ) {
      keepAliveAudioEl.play().catch(function () {});
    }
    var c = audioContainer || document.getElementById('coora-voice-audio');
    if (c) {
      var els = c.querySelectorAll('audio');
      for (var i = 0; i < els.length; i++) {
        if (els[i] && els[i].paused && typeof els[i].play === 'function') {
          els[i].play().catch(function () {});
        }
      }
    }
    if (room && typeof room.startAudio === 'function') {
      room.startAudio().catch(function () {});
    }
  }

  function isMicrophonePublication(pub) {
    if (!pub) return false;
    var lk = window.LivekitClient;
    var micSrc =
      lk && lk.Track && lk.Track.Source ? lk.Track.Source.Microphone : 'microphone';
    return !pub.source || pub.source === micSrc || pub.source === 'microphone';
  }

  function getLocalMicPublication() {
    if (!room || !room.localParticipant) return null;
    var lp = room.localParticipant;
    var lk = window.LivekitClient;
    if (
      lk &&
      lk.Track &&
      lk.Track.Source &&
      typeof lp.getTrackPublication === 'function'
    ) {
      var direct = lp.getTrackPublication(lk.Track.Source.Microphone);
      if (direct) return direct;
    }
    var found = null;
    if (
      lp.audioTrackPublications &&
      typeof lp.audioTrackPublications.forEach === 'function'
    ) {
      lp.audioTrackPublications.forEach(function (pub) {
        if (!found && pub) found = pub;
      });
    }
    return found;
  }

  function scheduleMicRecovery(delayMs) {
    if (!desiredMicOn || !room || !room.localParticipant) return;
    clearRecoverTimer();
    micRecoverTimer = setTimeout(function () {
      micRecoverTimer = null;
      ensureMicAlive().catch(function () {});
    }, delayMs || 400);
  }

  function bindLocalMicTrack(pub) {
    clearMicTrackBindings();
    if (!pub || !pub.track) return;
    var lkTrack = pub.track;
    var mst = lkTrack.mediaStreamTrack || null;
    var onTrackProblem = function () {
      if (desiredMicOn) scheduleMicRecovery(500);
    };
    if (mst && typeof mst.addEventListener === 'function') {
      mst.addEventListener('mute', onTrackProblem);
      mst.addEventListener('ended', onTrackProblem);
    }
    var lk = window.LivekitClient;
    var upstreamEvt = lk && lk.TrackEvent ? lk.TrackEvent.UpstreamPaused : null;
    if (upstreamEvt && typeof lkTrack.on === 'function') {
      lkTrack.on(upstreamEvt, onTrackProblem);
    }
    micTrackCleanup = function () {
      if (mst && typeof mst.removeEventListener === 'function') {
        mst.removeEventListener('mute', onTrackProblem);
        mst.removeEventListener('ended', onTrackProblem);
      }
      if (upstreamEvt && typeof lkTrack.off === 'function') {
        lkTrack.off(upstreamEvt, onTrackProblem);
      }
    };
  }

  async function ensureMicAlive() {
    if (!room || !room.localParticipant || !desiredMicOn) return false;
    if (micRecovering) return false;
    micRecovering = true;
    try {
      resumeAudioPlaybackElements();
      var pub = getLocalMicPublication();
      var mst = pub && pub.track ? pub.track.mediaStreamTrack : null;
      if (pub && pub.track && mst && mst.readyState === 'live') {
        if (
          pub.track.isUpstreamPaused &&
          typeof pub.track.resumeUpstream === 'function'
        ) {
          await pub.track.resumeUpstream().catch(function () {});
        }
        if (!mst.enabled) mst.enabled = true;
        if (pub.isMuted && typeof pub.unmute === 'function') {
          await pub.unmute().catch(function () {});
        }
        if (mst.muted) {
          if (typeof pub.track.restart === 'function') {
            await pub.track.restart(CAPTURE_OPTS).catch(function () {});
          } else {
            await room.localParticipant.setMicrophoneEnabled(true, CAPTURE_OPTS);
          }
        }
      } else {
        await room.localParticipant.setMicrophoneEnabled(true, CAPTURE_OPTS);
      }
      var updatedPub = getLocalMicPublication();
      bindLocalMicTrack(updatedPub);
      var updatedMst =
        updatedPub && updatedPub.track ? updatedPub.track.mediaStreamTrack : null;
      return Boolean(
        updatedPub &&
          updatedPub.track &&
          !updatedPub.isMuted &&
          updatedMst &&
          updatedMst.readyState === 'live' &&
          updatedMst.enabled
      );
    } catch (e) {
      return false;
    } finally {
      micRecovering = false;
    }
  }

  async function disconnect() {
    leaveSent = true;
    leaveUrl = '';
    leaveToken = '';
    desiredMicOn = false;
    clearRecoverTimer();
    clearWatchdog();
    clearMicTrackBindings();
    clearUnloadHandlers();
    stopBackgroundKeepAlive();
    var current = room;
    room = null;
    clearAudio();
    if (current) {
      try {
        await current.disconnect();
      } catch (e) {}
    }
  }

  async function connect(
    url,
    token,
    onReconnecting,
    onReconnected,
    onDisconnected,
    onChanged,
    onAudioPlaybackChanged,
    onDataReceived,
    nextLeaveUrl,
    nextAuthToken
  ) {
    var lk = window.LivekitClient;
    if (!lk || !lk.Room || !lk.RoomEvent) {
      throw new Error('LiveKit SDK tidak termuat.');
    }

    await disconnect();
    leaveUrl = nextLeaveUrl ? String(nextLeaveUrl) : '';
    leaveToken = nextAuthToken ? String(nextAuthToken) : '';
    leaveSent = false;

    var Room = lk.Room;
    var RoomEvent = lk.RoomEvent;
    var r = new Room({
      adaptiveStream: false,
      dynacast: false,
      disconnectOnPageLeave: false,
      stopLocalTrackOnUnpublish: true,
      publishDefaults: {
        dtx: false,
        red: true,
        stopMicTrackOnMute: false,
      },
      audioCaptureDefaults: CAPTURE_OPTS,
    });
    room = r;

    var notifyChanged = function () {
      if (typeof onChanged === 'function') onChanged();
    };
    var notifyPlayback = function () {
      if (typeof onAudioPlaybackChanged === 'function') onAudioPlaybackChanged();
    };

    r.on(RoomEvent.Reconnecting, function () {
      if (typeof onReconnecting === 'function') onReconnecting();
    });
    r.on(RoomEvent.Reconnected, function () {
      resumeAudioPlaybackElements();
      if (desiredMicOn) scheduleMicRecovery(250);
      if (typeof onReconnected === 'function') onReconnected();
    });
    r.on(RoomEvent.Disconnected, function () {
      if (room === r) {
        room = null;
        desiredMicOn = false;
        clearRecoverTimer();
        clearWatchdog();
        clearMicTrackBindings();
        clearAudio();
        clearUnloadHandlers();
        stopBackgroundKeepAlive();
        leaveUrl = '';
        leaveToken = '';
        if (typeof onDisconnected === 'function') onDisconnected();
      }
    });

    var changeEvents = [
      RoomEvent.ParticipantConnected,
      RoomEvent.ParticipantDisconnected,
      RoomEvent.ActiveSpeakersChanged,
      RoomEvent.TrackUnmuted,
      RoomEvent.ParticipantNameChanged,
    ];
    for (var i = 0; i < changeEvents.length; i++) {
      if (changeEvents[i]) {
        r.on(changeEvents[i], notifyChanged);
      }
    }

    r.on(RoomEvent.LocalTrackPublished, function (pub) {
      if (isMicrophonePublication(pub)) {
        bindLocalMicTrack(pub);
      }
      notifyChanged();
    });
    r.on(RoomEvent.LocalTrackUnpublished, function (pub) {
      if (isMicrophonePublication(pub) && desiredMicOn) {
        scheduleMicRecovery(500);
      }
      notifyChanged();
    });
    r.on(RoomEvent.TrackMuted, function (pub, participant) {
      if (
        participant === r.localParticipant &&
        isMicrophonePublication(pub) &&
        desiredMicOn
      ) {
        scheduleMicRecovery(500);
      }
      notifyChanged();
    });

    r.on(RoomEvent.TrackSubscribed, function (track) {
      attachTrack(track);
      notifyChanged();
    });
    r.on(RoomEvent.TrackUnsubscribed, function (track) {
      detachTrack(track);
      notifyChanged();
    });
    if (RoomEvent.AudioPlaybackStatusChanged) {
      r.on(RoomEvent.AudioPlaybackStatusChanged, notifyPlayback);
    }
    if (RoomEvent.DataReceived) {
      r.on(RoomEvent.DataReceived, function (payload, participant, kind, topic) {
        if (typeof onDataReceived !== 'function') return;
        try {
          var text = new TextDecoder().decode(payload);
          var senderId =
            participant && participant.identity ? String(participant.identity) : '';
          var senderName =
            participant && participant.name && String(participant.name).trim()
              ? String(participant.name).trim()
              : '';
          onDataReceived(topic ? String(topic) : '', text, senderId, senderName);
        } catch (e) {}
      });
    }

    try {
      await r.connect(url, token);
    } catch (err) {
      if (room === r) room = null;
      clearAudio();
      throw err;
    }

    startBackgroundKeepAlive();

    if (r.remoteParticipants && typeof r.remoteParticipants.forEach === 'function') {
      r.remoteParticipants.forEach(function (p) {
        if (!p || !p.audioTrackPublications) return;
        p.audioTrackPublications.forEach(function (pub) {
          if (pub && pub.isSubscribed && pub.track) {
            attachTrack(pub.track);
          }
        });
      });
    }

    if (typeof r.startAudio === 'function') {
      await r.startAudio().catch(function () {});
    }
    notifyPlayback();

    beforeUnloadHandler = function () {
      sendKeepaliveLeave();
      try {
        r.disconnect();
      } catch (e) {}
    };
    pageHideHandler = function (ev) {
      if (ev && ev.persisted) return;
      sendKeepaliveLeave();
      try {
        r.disconnect();
      } catch (e) {}
    };
    visibilityHandler = function () {
      resumeAudioPlaybackElements();
      if (desiredMicOn) {
        ensureMicAlive().catch(function () {});
        if (document.hidden) {
          scheduleMicRecovery(1500);
        }
      }
    };
    focusHandler = function () {
      resumeAudioPlaybackElements();
      if (desiredMicOn) scheduleMicRecovery(250);
    };
    resumeHandler = function () {
      resumeAudioPlaybackElements();
      if (desiredMicOn) scheduleMicRecovery(250);
    };

    window.addEventListener('beforeunload', beforeUnloadHandler);
    window.addEventListener('pagehide', pageHideHandler);
    document.addEventListener('visibilitychange', visibilityHandler);
    window.addEventListener('focus', focusHandler);
    window.addEventListener('resume', resumeHandler);

    micWatchdogInterval = setInterval(function () {
      if (!desiredMicOn || !room || !room.localParticipant || micRecovering) return;
      resumeAudioPlaybackElements();
      var pub = getLocalMicPublication();
      var mst = pub && pub.track ? pub.track.mediaStreamTrack : null;
      var broken =
        !pub ||
        !pub.track ||
        pub.isMuted ||
        pub.track.isUpstreamPaused ||
        !mst ||
        !mst.enabled ||
        mst.muted ||
        mst.readyState !== 'live';
      if (broken) {
        ensureMicAlive()
          .then(function (ok) {
            if (ok) notifyChanged();
          })
          .catch(function () {});
      }
    }, 4000);
  }

  async function setMicEnabled(enabled) {
    if (!room || !room.localParticipant) {
      throw new Error('Belum terhubung ke room voice.');
    }
    desiredMicOn = Boolean(enabled);
    if (!desiredMicOn) {
      clearRecoverTimer();
    } else {
      resumeAudioPlaybackElements();
    }
    await room.localParticipant.setMicrophoneEnabled(desiredMicOn, CAPTURE_OPTS);
    if (desiredMicOn) {
      bindLocalMicTrack(getLocalMicPublication());
    }
  }

  async function startAudio() {
    if (!room) return;
    resumeAudioPlaybackElements();
    if (typeof room.startAudio === 'function') {
      await room.startAudio();
    }
    var c = audioContainer || document.getElementById('coora-voice-audio');
    if (c) {
      var els = c.querySelectorAll('audio');
      for (var i = 0; i < els.length; i++) {
        if (typeof els[i].play === 'function') {
          await els[i].play().catch(function () {});
        }
      }
    }
  }

  function canPlaybackAudio() {
    return Boolean(room && room.canPlaybackAudio !== false);
  }

  function hasLocal() {
    return Boolean(room && room.localParticipant);
  }

  function getPeersJson(myName, micOn) {
    if (!room) return '[]';
    var out = [];
    var me = room.localParticipant;
    if (me) {
      var localName =
        myName && String(myName).trim()
          ? String(myName).trim()
          : me.name && String(me.name).trim()
          ? String(me.name).trim()
          : 'Kamu';
      out.push({
        id: me.identity || '',
        name: localName,
        muted: !micOn,
        speaking: Boolean(me.isSpeaking),
      });
    }
    if (room.remoteParticipants && typeof room.remoteParticipants.forEach === 'function') {
      room.remoteParticipants.forEach(function (p) {
        if (!p) return;
        var pName =
          p.name && String(p.name).trim() ? String(p.name).trim() : 'Anggota';
        out.push({
          id: p.identity || '',
          name: pName,
          muted: !p.isMicrophoneEnabled,
          speaking: Boolean(p.isSpeaking),
        });
      });
    }
    return JSON.stringify(out);
  }

  async function publishData(topic, payload) {
    if (
      !room ||
      !room.localParticipant ||
      typeof room.localParticipant.publishData !== 'function'
    ) {
      return false;
    }
    try {
      var bytes = new TextEncoder().encode(String(payload || ''));
      await room.localParticipant.publishData(bytes, {
        reliable: true,
        topic: String(topic || 'coora-jam'),
      });
      return true;
    } catch (e) {
      return false;
    }
  }

  window.CooraVoice = {
    connect: connect,
    setMicEnabled: setMicEnabled,
    ensureMicAlive: ensureMicAlive,
    startAudio: startAudio,
    canPlaybackAudio: canPlaybackAudio,
    hasLocal: hasLocal,
    getPeersJson: getPeersJson,
    publishData: publishData,
    disconnect: disconnect,
  };
})();
