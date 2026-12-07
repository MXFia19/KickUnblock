<p align="center">
  <img src="assets/icon.png" width="112" alt="KickUnblock icon">
</p>

<h1 align="center">KickUnblock</h1>

<p align="center">
  An unofficial iPhone and iPad app to watch Kick: lives with real-time chat, VODs with
  chat replay, clips, multi-view and go-live notifications.
</p>

- **iOS 16 or later**, iPhone and iPad.
- **No account needed.** A Kick account is optional: it adds chat, follows synced with
  Kick, polls, channel points and drops.
- **English**, or **French** when the iPhone is in French (the language can also be
  chosen in Settings).
- **Free and open source**, with no ads and no analytics. KickUnblock is not affiliated
  with Kick.

**Contents:** [Install](#install) · [Features](#features) · [Gestures](#gestures) ·
[Settings](#settings) · [Privacy](#privacy) · [Kick account](#kick-account) ·
[Limits](#limits) · [How it works](#how-it-works) · [Development](#development)

## Install

The app is shipped as an unsigned IPA: the app that installs it signs it on your device.

1. **AltStore, SideStore or Feather**: add this source, then install KickUnblock from it.

   ```
   https://raw.githubusercontent.com/MXFia19/KickUnblock/main/apps.json
   ```

2. **Or** download `KickUnblock.ipa` from the
   [latest release](https://github.com/MXFia19/KickUnblock/releases/latest) and install
   it with the signing tool you use.

Every change to the app on `main` publishes a new release (`build-N`, version `0.1.N`)
and updates the source, so AltStore, SideStore and Feather offer the update. With a free
Apple ID, apps installed by AltStore or SideStore must be refreshed every 7 days.

## Features

### Watching

- **Player**: the app's own player, with controls over the video that hide while it
  plays:
  - play/pause, ±10 s, progress bar;
  - LIVE badge that catches up with the live;
  - quality, VOD speed, and subtitles when Kick provides them (optionally turned on in
    the app language);
  - pinch to fill the screen;
  - Picture in Picture, also when you leave the app, and AirPlay.

  The fullscreen button turns the iPhone to landscape, even with rotation lock on, with
  the chat beside the video, over it, or hidden. The iOS player can still be chosen in
  Settings.
- **Under the video**:
  - channel strip: follow, viewers, live duration, category, language;
  - title and viewers refreshed every minute;
  - "stream ended" notice;
  - sleep timer, share, open on kick.com.
- **Watch a live from the start**: plays the recording Kick makes during the live, with
  the chat replayed in sync. "Back to live" works at any time, and happens on its own
  at the end.
- **VODs**: resumed where you stopped, with the chat replayed in sync with the video.
- **Clips**: top clips of all time, of the month, week or day, or the most recent; save
  the ones you like.
- **Multi-view**: up to 4 lives at once; tap one to hear it.

### Chat

- **Real time**, with a fallback refreshed every 3 s.
- **Kick and 7TV emotes**: animated, but they stay still in Low Power Mode.
- **Messages and events**: badges, replies, subs, gifts and hosts. Deleted messages and
  bans are removed.
- **Pinned message and polls**, with live results.
- **Display**: optional timestamps, text size, and a "latest messages" button.
- **Filters**: hide users and words, bot commands (`!…`) and repeated messages.
- **Long press a message** to reply, copy it or hide its author.

### Discover

- **Home**: featured lives (they scroll by themselves), your followed channels that are
  live, the VOD to continue, top categories, recently watched channels, then every live.
- **Browse**: number of live channels and viewers, categories (with a filter) with their
  lives and clips, top clips of Kick, most followed channels, and all lives (sorted by
  viewers or as recommended by Kick).
- **Live titles and languages**: titles translated by Kick into the app language, and
  lives filtered by one or more languages.
- **Search**: channels and categories, with recent searches.
- **Channels**:
  - banner, verified badge, live card;
  - VODs (with your progress), clips, and schedule (streams the channel announces);
  - About: bio, socials, links, top gifters, recent categories.
- **Events**: live, upcoming and recently ended Kick events, with their live channels.
- **Top gifted subs**: channels that received the most gifted subs this hour, today,
  this week or this month.
- **Drops**: current and upcoming campaigns with their rewards. Signed in, you also see
  your progress and can claim finished rewards.

### Yours

- **Following**: kept on the iPhone, or your Kick account's follows when signed in, live
  channels first.
- **Go-live notifications** for followed channels, checked in the background when iOS
  allows it. Tapping one opens the live.
- **Library**: VODs to continue, saved clips, recently watched channels, multi-view.

### With a Kick account (optional)

- Write in the chat and reply to messages.
- Follow and unfollow on your account, and move the channels followed on the iPhone to
  it.
- Vote in polls.
- See your channel points and redeem rewards.
- Claim drops.
- See your Kicks balance, and whether you are subscribed to or banned from a channel.

Subscribing, gifting subs and your subscriptions open the kick.com pages inside the app:
payments stay on kick.com.

## Gestures

| Where | Gesture | Action |
| --- | --- | --- |
| Video | Tap | Show or hide the controls |
| Video | Double tap on the left or right | Back or forward 10 s (each extra tap adds 10 s) |
| Video | Pinch | Fill the screen, or show the whole video |
| Chat message | Long press | Reply, copy, hide the author |
| Channel card | Long press | Follow, multi-view, share, open on kick.com |
| Clip | Long press | Save or remove from saved clips |
| Multi-view tile | Tap | Hear this live |
| Lists | Pull down | Refresh |

## Settings

- **Kick account**: sign in or out, Kicks balance, your channel, drops, subscriptions,
  account settings.
- **Appearance**: 7 accent colors, carbon or pure black background, language, start tab.
- **Playback**: maximum quality, resume VODs, Picture in Picture when leaving the app,
  subtitles in the app language, KickUnblock player or iOS player.
- **Chat**: show chat, landscape position, timestamps, text size, 7TV and animated
  emotes, subs, gifts and hosts, chat replay on VODs, hidden users and words, bot
  commands, repeated messages.
- **Browse**: hide 18+ streams, translate stream titles.
- **Notifications**: go-live alerts for followed channels.
- **History**: clear watch history and recent searches.

## Privacy

- The app only talks to Kick:
  - `kick.com`, `web.kick.com`, and Kick's image and video servers;
  - Pusher, the chat service Kick's own site uses;
  - 7TV (`7tv.io`) for emotes.

  It has no analytics, no ads, and no server of mine in between.
- Settings, history, follows (when not signed in), saved clips and VOD progress stay on
  the iPhone.
- The Kick session, if you sign in, stays in the iOS keychain of this iPhone (details
  below).

## Kick account

- **Sign-in** happens on the real kick.com page, in a web view inside the app
  (Settings → Kick account). You type your password on kick.com; the app never sees
  it. Google or Apple sign-in may be refused inside an app's web view; email or
  username and password work.
- **Session storage**: once you are signed in, kick.com sets its `session_token`
  cookie. The app reads it, checks it with `kick.com/api/v1/user`, and keeps it in the
  iOS keychain. It stays on this iPhone only: never in the app's settings, never shown
  or logged.
- **Use**: the session is sent the way kick.com's own site sends it
  (`Authorization: Bearer`), and only to `kick.com` and `web.kick.com`. If Kick
  rejects it, the app signs out and says so.
- **Signing out** deletes the session from the keychain and the kick.com data of the
  in-app web view, and brings back the channels followed on the iPhone before signing
  in. On Kick's side the session stays valid until it expires; kick.com's security
  settings can end every session.
- **No official API**: I don't use Kick's official API. It needs a client secret that
  can't be kept secret in a public app, and it has no follow, chat history or drops
  endpoints.

## Limits

- **Kick can change**: KickUnblock is unofficial and reads the same requests as Kick's
  website. When Kick changes them, a feature can break until an update.
- **Refused requests**: Kick may refuse some requests, especially actions done with an
  account. The app then shows "Kick refused the app's requests (error 403)"; kick.com
  in the app still works.
- **Points and drops**: Kick counts watch time on its own site and app, so watching in
  KickUnblock may not earn channel points or drops progress.
- **Notifications**: they depend on iOS background refresh, about every 15 minutes or
  more, and not at all if Background App Refresh is off.

## How it works

- **Data**: kick.com's API (`/api/v2/channels/…`, `/api/v2/clips`, `/api/search`,
  `/api/v1/subcategories`, chat history) and web.kick.com:
  - lives with translated titles;
  - events and the gifted subs leaderboard;
  - channel schedules;
  - VOD and live recordings.

  The app sends plain requests (URLSession and its User-Agent): it doesn't pretend to
  be a browser or the Kick app. If web.kick.com doesn't answer, lives come from
  kick.com's older `/stream/livestreams` list.
- **Video**: AVPlayer reads Kick's HLS streams directly:
  - Amazon IVS for lives;
  - the recordings listed by web.kick.com for VODs and "from the start";
  - `clips.kick.com` for clips.
- **Chat**:
  - Lives use Kick's Pusher connection, with the key Kick gives its own website. The
    key is fetched each time and never written in the app.
  - If that fails, the public chat history is read every 3 s.
  - VODs use the public chat history, read up to the video's position.
  - Pinned messages and polls come from the same history and Pusher events.
- **7TV**: global emotes, and the channel's emotes when it has some.

## Development

- **Code**: `Sources/`, SwiftUI for iOS 16+. The Xcode project is generated by
  [XcodeGen](https://github.com/yonaskolb/XcodeGen) from `project.yml`.
- **Local build**: run `xcodegen generate`, open `KickUnblock.xcodeproj`, or run
  `./buildipa.sh` for an unsigned IPA.
- **Texts**: English keys in the code, French in `Sources/Localization.swift`.
- **Releases**: `.github/workflows/build.yml` builds the IPA, publishes the
  `build-N` release and updates `apps.json`. The `Changelog:` lines of commit messages
  become the release notes.
- **`worker/`**: an experimental Cloudflare Worker (API and stream relay for a
  website), not used by the app.
