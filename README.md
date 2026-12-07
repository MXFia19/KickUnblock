# KickUnblock

An iPhone app to watch Kick: lives with real-time chat, multi-view, channel VODs (with
chat replay) and clips, search, categories, events, schedules, followed channels, a
library and go-live notifications. With an optional Kick account: chat, follows synced
with Kick, polls, channel points and drops. English by default, French when the iPhone
is in French (or chosen in Settings).

## Install

Add the source `https://raw.githubusercontent.com/MXFia19/KickUnblock/main/apps.json`
in AltStore, SideStore or Feather, or download `KickUnblock.ipa` from the latest
release. Every push to `main` that changes the app publishes a new build there.

## Features

- **Home**: featured lives (they scroll by themselves), your followed channels that are
  live, the VOD to continue, top categories, recently watched channels, then every live.
- **Live titles and languages**: titles translated by Kick into the app language (can be
  turned off), and lives filtered by one or more languages, on Home, All lives and
  category pages.
- **Player**: the app's own player, with controls over the video that hide while it
  plays: play/pause, ±10 s (or double tap the left or right of the video), progress bar,
  LIVE badge that catches up with the live, quality, VOD speed, subtitles when Kick
  provides them (optionally turned on in the app language), pinch to fill the screen,
  Picture in Picture — also when you leave the app — and AirPlay. Fullscreen turns the
  iPhone to landscape even with rotation lock on, with the chat beside or over the video.
  The iOS player is still available in Settings. Under the video: channel strip (follow,
  viewers, live duration, category, language), title and viewers refreshed every minute,
  "stream ended" notice, sleep timer, share and open on kick.com.
- **Watch a live from the start**: plays the recording Kick makes during the live (you can
  seek in it) with the chat replayed in sync; "Back to live" at any time, and
  automatically at the end.
- **VODs**: resumed where you stopped, with the chat replayed in sync with the video.
- **Chat**: real time (with a fallback refreshed every 3 s), Kick and 7TV emotes
  (animated, still in Low Power Mode), badges, replies, subs, gifts and hosts, deleted
  messages and bans removed, pinned message, polls (live results), optional timestamps,
  text size, "latest messages" button; in landscape beside the video, over it, or
  hidden.
- **Chat filters**: hide users and words, bot commands (`!…`) and repeated messages; long
  press a message to copy it or hide its author.
- **Multi-view**: up to 4 lives at once; tap one to hear it.
- **Channels**: banner, verified badge, live card, VODs (with progress), clips (top all
  time, month, week, today, or most recent; save them), schedule (streams the channel
  announces), About (bio, socials, links, top gifters, recent categories), follow,
  multi-view and share.
- **Browse and search**: number of live channels and viewers, categories (with a filter)
  and their lives and clips, top clips of Kick, most followed channels, all lives (sorted
  by viewers or as recommended by Kick), channel and category search with recent
  searches.
- **Events**: live, upcoming and recently ended Kick events, with their live channels.
- **Top gifted subs**: channels that received the most gifted subs this hour, today,
  this week or this month.
- **Drops**: current and upcoming campaigns with their rewards; when signed in, your
  progress and a button to claim finished rewards.
- **Following**: kept on the iPhone, or your Kick account's follows when signed in, live
  ones first; notifications when a followed channel goes live (checked in the background
  when iOS allows it), and tapping one opens the live.
- **Kick account (optional)**: sign in on kick.com inside the app (Settings → Kick
  account). Then: write in the chat and reply to a message (long press), follow and
  unfollow on your account (and move the channels followed on the iPhone to it), vote in
  polls, see your channel points and redeem rewards, claim drops, see your Kicks balance,
  whether you are subscribed to or banned from a channel. Subscribing, gifting subs and
  your subscriptions open the kick.com pages inside the app: payments stay on kick.com.
- **Library**: VODs to continue, saved clips, recently watched channels, multi-view.
- **Appearance**: 7 accent colors, carbon or pure black background, language, start tab.

## How it reads Kick

- Data: kick.com's API (`/api/v2/channels/…`, `/api/v2/clips`, `/api/search`,
  `/api/v1/subcategories`, chat history) and web.kick.com (lives with translated titles,
  events, gifted subs leaderboard, channel schedules, VOD and live recordings), with
  plain requests from the app (URLSession and its User-Agent) — it doesn't pretend to be
  a browser or the Kick app. If web.kick.com doesn't answer, lives come from kick.com's
  older `/stream/livestreams` list.
- Video: AVPlayer reads Kick's HLS streams directly (Amazon IVS for lives, the
  recordings listed by web.kick.com for VODs and "from the start", `clips.kick.com` for
  clips).
- Chat: lives use Kick's Pusher connection with the key Kick gives its own website
  (asked each time, never written in the app); if that fails, the public chat history is
  read every 3 s. VODs use the public chat history, read up to the video's position.
  Pinned messages and polls come from the same history and Pusher events.
- 7TV: global emotes, and the channel's emotes when it has some (`7tv.io`).

If Kick refuses the app's requests, it shows "Kick refused the app's requests
(error 403)".

## Kick account

- Sign-in happens on the real kick.com page, in a web view inside the app: you type your
  password on kick.com, the app never sees it. Google or Apple sign-in may be refused
  inside an app's web view; email or username and password work.
- Once you are signed in, kick.com sets its `session_token` cookie. The app reads that
  cookie, checks it with `kick.com/api/v1/user`, and keeps it in the iOS keychain (this
  iPhone only, never in the app's settings, never shown or logged).
- The session is sent the way kick.com's own site sends it (`Authorization: Bearer`),
  and only to `kick.com` and `web.kick.com`. If Kick rejects it, the app signs out and
  says so.
- Signing out deletes the session from the keychain and the kick.com data of the in-app
  web view, and brings back the channels followed on the iPhone before signing in. On
  Kick's side the session stays valid until it expires; kick.com's security settings can
  end every session.
- I don't use Kick's official API: it needs a client secret that can't be kept secret
  in a public app, and it has no follow, chat history or drops endpoints.
- Kick's request formats were read from its website and may change. Kick may also refuse
  some actions coming from the app (error 403); kick.com in the app still works then.
- Watch time is counted by Kick on its own site and app: watching in KickUnblock may not
  earn channel points or drops progress.

## Development

- Code: `Sources/` (SwiftUI, iOS 16+), project generated by XcodeGen (`project.yml`).
- Texts: English keys in the code, French in `Sources/Localization.swift`.
- Build: `.github/workflows/build.yml` (unsigned IPA, release `build-N`, source
  `apps.json`); `Changelog:` lines in commit messages become the release notes.
- `worker/`: experimental Cloudflare Worker (API and stream relay for a website), not
  used by the app.
