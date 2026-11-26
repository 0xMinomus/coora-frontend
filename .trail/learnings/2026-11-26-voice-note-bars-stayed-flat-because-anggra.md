---
title: "Voice note bars stayed flat because the level buffer could not shrink, and mention-by-username and typing status need the backend"
author: Anggra
date: 2026-11-26
branch: main
cost: { minutes: 29, tokens: 235236 }
id: l-1a5ffd45
scope: repo
status: active
src: agent
touches:
  - lib/core/realtime.dart
  - lib/features/chat/chat_page.dart
  - lib/features/files/file_widgets.dart
  - lib/features/files/files_page.dart
  - lib/features/settings/account_page.dart
  - lib/features/workspace/overview_page.dart
  - lib/core/web_media_web.dart
  - lib/features/chat/chat_mentions.dart
  - lib/core/api.dart
---

## Decided
- The live recording waveform was flat because the rolling level buffer was a fixed-length list. Every shift (removeAt + add) threw, and the recorder's catch-all swallowed it, so mic data arrived but the UI never updated. Peaks for the sent voice note were collected before the throw, which is why sent notes still had a waveform. The buffer is now growable.
- Typing/recording status goes over the existing workspace WebSocket: client sends `typing.update` {state: typing|recording|idle}, backend should broadcast `typing.updated` with actor from the connection. The name avoids the `chat.` prefix because the live client reloads all messages on any `chat.*` event.
- Google Forms and Keep/Notes are hidden behind one flag rather than removed.

## Tried and ruled out
- Fixing mention handles in the frontend alone: the backend has no username column and drops `username` from PATCH /auth/me, so other members' usernames are unknown to the browser. Handed off to Art (backend).

## Watch out
- Errors inside the recorder's level timer are swallowed silently; reproduce in a browser with a fake getUserMedia (oscillator) and instrument AnalyserNode before guessing.
- The backend WebSocket read loop only answers "ping" until Art adds the relay; the typing indicator shows nothing until then.

In the code:
- lib/features/chat/chat_page.dart `_recordLevels` (List.filled(..., growable: true)), `_emitTyping`, `_onTypingEvent`, `_TypingIndicator`
- lib/core/web_media_web.dart `VoiceNoteRecorder._startLevelMonitor` (catch (_))
- lib/core/realtime.dart `Realtime.send`
- lib/features/files/file_widgets.dart `kShowFormsAndNotes`
- backend: internal/realtime/hub.go read loop, internal/auth/handler.go updateMe, internal/workspace/repository.go ListMembers
