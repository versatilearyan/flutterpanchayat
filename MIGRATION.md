# Panchayat: web APK → native Flutter migration

Branch: `native-migration` · Started 2026-12-05 · This file is the progress tracker: update it after every feature.

Legend: ✅ done and tested · 🟡 exists but differs from the web / not verified · ❌ missing · ⏭ skipped on purpose (reason given) · ⛔ blocked (needs something outside the code)

---

## 1. What exists today (audit)

| Project | What it is | Role in the migration |
|---|---|---|
| `bharatxaryan` | Next.js 16 / React 19 web app (Tailwind 4, framer-motion, STOMP, LiveKit, SVGA). The real product. | **Source of truth** for screens, flows, rules and API calls. |
| `panchayat-mobile` | Expo / React Native WebView wrapper. Play app `world.panchayat.android`, v1.0.13 (code 14). | Source of truth for **native** features: Google sign-in, Play Billing, push, background voice service. |
| `panchayat-native` | Older React Native port (package `world.panchayat.app`). | Reference only. |
| `flutterpanchayat` | Flutter port in progress (~2.5 MB Dart, http client + ChangeNotifier stores). Many screens are pixel copies of the web. | **This app.** Being restructured and completed. |
| `panchayat-backend` | Spring Boot API, STOMP `/ws`, LiveKit tokens. | **Not changed.** All contracts stay as they are. |

### Native features of the Play wrapper (must exist in Flutter)
| Wrapper feature | How it works there | Flutter plan |
|---|---|---|
| Google sign-in | `@react-native-google-signin`, web client id → ID token → `POST /api/v1/auth/google` | ✅ `google_sign_in` 7 (`lib/.../google_auth.dart`). ⛔ needs Android OAuth client for `world.panchayat.android` + debug/upload/Play-signing SHA-1s. |
| Play Billing | `expo-iap`: buy → token → web calls `POST /payments/google-play/verify` → `finishPurchase` (consume); `pendingPurchases` on start | ❌ `in_app_purchase`, same flow, same endpoints (`/payments/google-play/products`, `/verify`). |
| Push | `expo-notifications` Expo token → `POST /api/v1/push/register` / `unregister`; backend sends via `exp.host` | ❌ `firebase_messaging` FCM token → exchanged for an Expo token at Expo's `getExpoPushToken` endpoint (what expo-notifications does) → same `/push/register`. ⛔ needs `google-services.json` for `world.panchayat.android` and the Expo project id. |
| Voice in background | `VoiceService` foreground service (microphone + mediaPlayback), wake lock, `MODE_IN_COMMUNICATION`, speaker unless headset/BT, notification with Mute / Leave | ❌ same Kotlin service in `android/`, called over a MethodChannel. |
| Back button | web `__panchayatBack`, else minimise app | 🟡 `PopScope` per screen; root minimises. |
| Deep link | scheme `panchayat://` | ❌ intent filter + handler. |
| Permissions | INTERNET, RECORD_AUDIO, MODIFY_AUDIO_SETTINGS, CAMERA, POST_NOTIFICATIONS, VIBRATE; portrait only | ❌ manifest. |

---

## 2. Decisions (owner, 2026-12-05)

1. **Look:** the web's layouts, spacing, screens and flows, recoloured to **one black/white light theme** (no dark mode, no theme switch; owner's decision 2026-12-06). Game boards and the inside of voice rooms keep their dark artwork, with light text on it (`core/theme/dark_art.dart`). Calm motion: short fades and slides only, no looping decorative animations. Content animations (gifts, VIP frames/entries/bubbles/badges, emotes, SVGA/MP4) play exactly as on the web.
2. **Identity:** this app becomes the next Play update of **`world.panchayat.android`**: version 1.0.14 (code 15), release-signed with the existing upload key (`C:\Users\PATHANIA\panchayat-keys\panchayat-upload.properties`). Nothing is uploaded to Play without the owner's go-ahead.
3. **Architecture:** full restructure: **Dio + Riverpod + feature-first** folders.

---

## 3. Target architecture

```
lib/
  main.dart                 runApp(ProviderScope(child: PanchayatApp()))
  app.dart                  MaterialApp, the one light theme, root switch (splash / sign-in / profile / shell)
  core/
    config/                 one place for every URL (backend, ws, chess, coop, site, Google client id)
    network/                Dio client (auth, refresh, retries, 429, de-dup reads), ApiError, JSON readers
    storage/                secure token store (flutter_secure_storage), device id
    realtime/               STOMP client
    theme/                  palette (light; dark only for art-backed screens), text styles
    widgets/                shared building blocks (buttons, sheets, avatars …)
    native/                 MethodChannel bridges (voice service, …)
  features/<feature>/
    data/                   API calls + models for that feature
    state/                  Riverpod providers / notifiers
    ui/                     screens and widgets
```
Rules: every HTTP call goes through `core/network`; no URL is written outside `core/config`; non-idempotent writes (payments, gifts, coins) are never retried unless they carry the backend's `requestId`.

---

## 4. Feature inventory (web → Flutter)

### Account
| Feature | Web | Flutter | Status |
|---|---|---|---|
| Splash | (native) Splash | `splash_screen.dart` | ✅ |
| Google / email OTP / verify / success | auth/AuthFlow | `sign_in_screen.dart` | ✅ (Google ⛔ OAuth client) |
| Complete profile (name, gender, DOB 18+) | AuthFlow ProfileStep | `complete_profile_screen.dart` | ✅ |
| Change email | profile/EmailChange (`/users/me/email/code`, `/verify`) | profile/ui/email_change.dart (in Edit profile) | ✅ |
| Delete account | profile/DeleteAccountSheet | edit_profile_sheet | 🟡 |
| Account bans / suspension notice | safety/AccountBans (`/user/queue/account`) | profile/ui/vip_prompts.dart (full-screen notice, then sign out) | ✅ |
| Maintenance / version / update prompt | system/* (`/features`, status) | status_api | 🟡 |

### Main tabs
| Feature | Web | Flutter | Status |
|---|---|---|---|
| Bottom nav, tab backgrounds | navigation/BottomNav, ui/PanchayatBackground | shell.dart, backdrop.dart | 🟡 recolour |
| Home (rooms, games, shortcuts, promos) | home/HomeScreen, DuoPromo, SpyPromo | home_screen.dart, duo_promo, spy_promo | ✅ |
| Rooms list / create room | rooms/RoomsScreen, CreateRoom | rooms_screen, create_room_screen | 🟡 |
| Chat list / conversation / invites / blocks | chat/* | chat_screen, conversation_screen | 🟡 |
| Chat groups, chat wallpaper | chat/ChatGroups (`/chat/groups`) | chat/ui/chat_groups.dart (create, info, rename, photo, members, admins; per-chat wallpaper) | ✅ |
| Discover (hub, billboard, notices, moments) | discover/* | discover_screen | 🟡 |
| Nearby | discover/NearbyScreen (`/nearby`, `/nearby/me`) | — | ⏭ skipped: no entry point anywhere in the web UI |
| Profile, stats, visitors, user profile | profile/* | profile_screen, profile/* | 🟡 |
| Titles | profile/ProfileTitles (`/titles`) | profile/ui/titles.dart (worn on profiles, My titles, Shop tab; buying stays off in the Play app) | ✅ |
| Guard removal | profile/GuardRemoval (`/guard-removal`) | profile/ui/guard_screen.dart | ✅ |
| Gifts received / with me | `/users/{id}/gifts/received`, `/with-me` | partial | 🟡 |
| User level / EXP task | `/users/me/level`, `/users/me/exp/task` | stats_screen (level from `/users/me/stats`) | ⏭ `/exp/task` belongs to the web's demo tasks; nothing to port |

### Voice rooms
| Feature | Web | Flutter | Status |
|---|---|---|---|
| Join/leave, seats, mic, speaker, host controls, people sheet | rooms/VoiceRoom, RoomParts, useLiveVoice (LiveKit) | voice_room_screen, room_session, room_media | 🟡 verify |
| Background voice (foreground service) | wrapper VoiceService | VoiceService.kt + core/native/voice_service.dart | 🟡 needs a phone test |
| Room chat, emotes, mentions | useRoomChat, Emotes, Mentions | voice_room_screen, emotes.dart | 🟡 |
| Gift panel, categories, lucky info | gifts/GiftPanel (`/gifts/categories`, `/gifts/lucky-info`) | voice_room_screen `_GiftPanel` (tab order from admin categories, lucky-coins rule) | ✅ |
| Gift overlay (SVGA/MP4), server gift banner | gifts/GiftOverlay, GiftBanner (`/topic/gift-news`) | gift_overlay.dart, gifts/ui/gift_news.dart (ribbon over every screen, Settings switch, Join asks first) | ✅ |
| PK, music, treasure, watch together, kharidari/auction, settings | rooms/* | room_pk, room_music, room_treasure, watch_together, kharidari, room_settings | 🟡 |
| Room level, contribution, relations | RoomLevel (`/contribution`, `/me/relations`) | badges, room_cards | 🟡 |
| Observer mode / ban / warn | rooms/ObserverBan (`/observer*`) | voice_rooms/ui/observer_ban.dart (in the room profile card) | ✅ |
| Couple room (CP Room Pass) | rooms/CoupleRoom, cp/CpRoomPass (`/cp/room-plans`, `/cp/me/subscription`, `/cp/me/room/scene`) | love_home | 🟡 room pass ❌ |
| Voice metrics | `/voice-metrics` | core/network/voice_metrics.dart, from room_session (join, connect, reconnect, gave up, mic, failures) | ✅ |

### VIP, effects and assets (content animations: must match the web 1:1)
| Feature | Web | Flutter | Status |
|---|---|---|---|
| VIP 1–11 sets: seat frame, chat bubble, entry banner, badge (SVGA) | lib/app/effects.ts, effects/VipFx, `/public/effects/vipN` | shared/effects/vip_effects.dart; badge also in the chat list and DM header | ✅ |
| Gift-set effects + wear | effects.ts GiftSets, `/users/me/gift-set-wear` | — | ⏭ web `GIFT_SET_COSMETICS = false` |
| Name frames (crown-name, royal-name) | `/public/frames` | vip_effects.dart name-frame plates | ✅ |
| VIP entry / level-up / renew prompts | vip/VipEntry, VipLevelUp, VipRenewPrompt | profile/ui/vip_prompts.dart (level-up with rewards → Bag, renew → VIP page); entry banners in rooms | ✅ |
| VIP plans + cosmetics preview | vip/VipBenefits, VipCosmeticsPreview (`/vip/plans`, `/vip/cosmetics`) | vip_benefits_screen | ✅ cosmetics; plans ⏭ (Play app sells nothing) |
| Relation tags art, signs | `/public/tags`, `/public/signs` | kharidari (emoji only) | 🟡 |
| Emotes | `/public/emotes` (42) | assets/art/emotes (42) | ✅ |

### Market and money
| Feature | Web | Flutter | Status |
|---|---|---|---|
| Shop, bag, ranking, PK coins, wallet | market/* | market/* | 🟡 |
| Buy coins/VIP (web: payments/initiate + status; Play: Billing) | market/CheckoutSheet, PaymentReturn | — | ⏭ owner: the Play app sells nothing |
| Manual top-up (VIP, royal, CP room) | market/ManualTopupSheet (`/manual-topup/*`) | — | ⏭ the Play app sells nothing |
| Payment tickets | market/TicketSheet (`/payment-tickets*`) | — | ⏭ the Play app sells nothing |
| Royal pack, CP ring buy, CP charm | market/RoyalPack, CpRing (`/cp/rings/{id}/buy`), CpCharm | cp_api | 🟡 |

### Rewards and social
| Feature | Web | Flutter | Status |
|---|---|---|---|
| Daily login prompt | rewards/DailyLogin (`/daily-login`, `/claim`) | rewards/ui/daily_login.dart (auto once a day + Home shortcut) | ✅ |
| Welcome gift | rewards/WelcomeGift (`/welcome-gift`, `/claim`) | rewards/ui/daily_login.dart `openWelcomeGift` | ✅ |
| Daily gift, refer | rewards/DailyGift, ReferScreen | daily_gift, refer_screen (rates, `?ref=` from links applied after sign-in) | ✅ |
| Red packets | redpacket/RedPacket | red_packet* | 🟡 |
| Friends: follow/unfollow/unfriend/decline/status | social/* (`/friends/{id}/*`) | friends_screen | 🟡 |
| Parivar (family) | parivar/* | parivar/* | 🟡 |
| Notifications, tasks | sheets/* | social/* | 🟡 |
| Reports (+ proof upload), block | safety/Safety (`/reports`, `/reports/proof`) | shared/safety/report.dart (profiles, rooms, messages) | ✅ |
| Sarpanch profile + announcements | sarpanch/* | discover/ui/sarpanch_screen.dart (from the official chat) | ✅ |
| Festival theme / popup / banner | festival/* (`/festival/active`) | features/festival/festival.dart (popup once per version, Home banner, background, fireworks/confetti/lights/diyas) | ✅ |
| Event center | events/EventCenter | event_center_screen | 🟡 |
| Newbie rooms / badge | newbie/* | newbie_rooms | 🟡 |

### Games
| Game | Web | Flutter | Status |
|---|---|---|---|
| Games hub / lobby | games/GamesHub, GameLobby | games_hub_screen | 🟡 |
| Ludo | games/ludo | ludo_screen | 🟡 (bots/cancel: no web UI, nothing to port) |
| Chess | games/ChessScreen | chess_screen | 🟡 |
| Jackaroo | games/jackaroo | jackaroo_screen | 🟡 |
| Hill (Pahadi Daud) | games/hill | hill_screen | 🟡 |
| Raja Mantri Chor Sipahi | games/rmcs | rmcs_screen | 🟡 |
| Duo / co-op | games/coop | duo_screen (Godot web) | 🟡 |
| **Spy** | games/spy (`/spy/*`) | games/spy/ (spy_home, spy_room, spy_details, spy_parts, spy_art, spy_voice, spy_api) | ✅ (needs a phone test) |
| **Gaddaar** | games/gaddar (`/gaddar/*`, `/voice-rooms/{id}/gaddar`) | games/gaddar/* (native Canvas) | ✅ needs a phone test |
| Chat invites (room, game, table cards + invite sheet) | social/Invites | shared/invites/invites.dart | ✅ |

---

## 5. API inventory

The web calls **220** distinct `/api/v1` paths; Flutter calls **152**. Paths the web uses that Flutter does not (yet):

`chat/blocks, chat/groups, chat/conversations/{id}/accept|decline|invites, cp/me/room/scene, cp/me/subscription, cp/rings/{id}/buy, cp/room-plans, daily-login(+/claim), features, festival/active, friends/{id}/decline|follow|status|unfollow|unfriend, gaddar/t/{id}, gaddar/tables(+/join), gifts/categories, gifts/lucky-info, guard-removal, ludo/{id}(+/bots, /cancel), manual-topup/cp-room|info|mine|requests(+/{id}/cancel|submit)|royal|vip, music/songs/{id}, nearby(+/me), newbie, observer/me, payment-tickets(+/{id}, /{id}/messages), payments/google-play/products|verify, payments/initiate, payments/{id}/status, referrals/apply|rates, reports(+/proof), rewards/{id}/plate, sarpanch/announcements/latest, sarpanch/profile, spy/advanced|home|quick|r/{id}|rooms(+/join)|words(+/mine), titles, users/me/email/code|verify, users/me/exp/task, users/me/gift-set-wear, users/me/level, users/{id}/gifts/received|with-me, vip/cosmetics, vip/plans, voice-metrics, voice-rooms/me/relations, voice-rooms/{id}/contribution|gaddar|gifts|observer(+/ban, /warn), welcome-gift(+/claim)`

(Some are reached in Flutter by building paths from variables; each one is checked when its feature is migrated.)
Real-time: STOMP over `wss://api.panchayat.world/ws` (chat, room chat, notices); LiveKit for voice; chess `wss://panchayat.world/chess-ws`; co-op `wss://api.panchayat.world/coop-ws`.

---

## 6. Plan and progress

| # | Step | Status |
|---|---|---|
| 0 | Audit, inventory, decisions (this file) | ✅ |
| 1 | Restructure to core/features/shared; Dio client with the same behaviour; secure token storage (keeps existing logins); Riverpod root | ✅ 98 files moved, imports rewritten, analyzer 0 errors, debug build OK. Session + theme on Riverpod; other screens still read `SessionScope` (same object) until each feature moves to providers. |
| 2 | Theme system: one black/white light theme, calm motion; recolour every screen | ✅ `P.*` is fixed to the light palette; cards, sheets, bottom nav, page backdrop, auth screens and Settings recoloured (dark card colours → light surfaces, white text → black). Game boards and the voice room screen + its widgets import `dark_art.dart`, so their text stays light on the dark artwork. Android launch screen white. Fine-tuning per screen happens in step 10. |
| 3 | Android identity: `world.panchayat.android`, name, icons, permissions, portrait, deep link, release signing, version 1.0.14 (15) | ✅ Play app icons and notification icon, same permissions, `panchayat://`, R8 + keep rules. Release signing reads the Gradle property `panchayatUploadKeys` (set in `~/.gradle/gradle.properties` on the owner's PC, never in the repo). |
| 4 | Background voice service (Kotlin) + audio routing + notification actions | 🟡 `VoiceService.kt` (same as the Play app) + `core/native/voice_service.dart`, driven by `RoomSession`: starts when voice connects, mic state on the notification, Mute/Leave buttons work, stops on leave, leaves when the app is swiped away. Android back on Home minimises. Needs a phone test. |
| 5 | VIP/gift-set effects (frames, bubbles, entries, badges), name frames, tags, signs: same files and fitting as effects.ts | ✅ `shared/effects/vip_effects.dart`: the 11 VIP layouts from effects.ts, the server/reward resolver from vip-cosmetics.ts (`frameUrl`/`bubbleUrl`/`entryAnimationUrl`/`badgeUrl`, `rewardEffects` FRAME/BUBBLE/ENTRY/BADGE/PROFILE with admin fit, name-frame plates, entry `SLOT` avatar/name filled into the SVGA's own image keys), and VipFrame/VipAvatar/VipBadge/VipBubble/VipPageEffect. Used on room seats, room chat (badge + animated bubble), entry banners, the in-room profile card and people list, your profile and other people's profiles (frame, badge, page effect). VIP Benefits shows each level's cosmetics (`/vip/cosmetics?level=`) with Wear / Take off. `MediaArt` now plays MP4 too. The effect files come from the server, as on the web, so nothing large is bundled. Unit tests: `test/vip_effects_test.dart`. Gift sets give no cosmetics (web `GIFT_SET_COSMETICS = false`). Badge next to names in the chat list and DM header too (`PersonVipBadge`, one profile fetch per person per run). Discover posts carry no VIP level on the web either. |
| 6 | Money: Play Billing, manual top-up, payment tickets, VIP plans, CP room pass, royal pack | ⏭ Owner rule: the Play app sells nothing. Texts that pointed at buying now say it can't be bought in this app. |
| 7 | Rewards and social gaps | ✅ (2026-12-06) Daily login, welcome gift, referral rates + apply from links, reports/block, titles, chat groups + wallpaper, guard removal, email change, Sarpanch, festival, observer, VIP level-up/renew, account-ban notice, server gift banner, gift categories + lucky info, VIP badge in chats, voice metrics. Deep links (`app_links`): `panchayat://` and panchayat.world links open the same places as the web's notice buttons (`shared/open_action.dart`). Nearby skipped (no web entry point). |
| 8 | Games: Spy, Gaddaar; Ludo bots/cancel | ✅ **Gaddaar is native** (no WebView): `games/gaddar/` is a line-for-line port of the web. `canvas2d.dart` is a Canvas2D shim over Flutter's Canvas, so `village3d.dart` (the oblique-3D village), `looks.dart` (topi/kurta/face) and `gaddar_field.dart` (camera, prediction, server smoothing, fog, lights-out, vents, bodies, sabotage) draw the same pictures as the web. The village is pre-drawn once at 1.5x and sprites at 1.25x; each frame only copies them (Ticker + CustomPainter, no widget rebuilds). `gaddar_screen.dart`: entrance (create, code, open tables every 6 s), lobby (map, rules, look picker, chat, host settings, public/code-only), landscape village with joystick + action/hold buttons, role card, sabotage alert, six kaam games (`gaddar_tasks.dart`), Sarpanch ki baithak (speaking turns with ring timer, vote, result), end screen with confetti, guide shown the first time. Sounds: `gaddar_sound.dart` renders the web's synthesiser notes into WAV in memory. Voice: a table gets its own LiveKit channel (`gaddar_voice.dart`, mic only on your turn) and ducks the voice room (`RoomSession.duckRoomVoice`); in a voice room your room mic opens on your turn (`RoomSession.sitToTalk`). The owner chose flutter_scene, but the web village is 2D-canvas oblique 3D, so a Canvas port matches it exactly and avoids Flutter GPU crashes on phones without Vulkan. `web_game_screen.dart` is deleted. **Spy in the Village is native** (`games/spy/`): home (animated chaupal backdrop in 5 themes, swinging sign, quick play, search with password pad, create, word pairs with gold), room (chairs, hanging board, lantern timer, Jasoos Chacha log, chat, emotes, tomatoes/marigolds that fly to a face, category vote, word reveal flip, voted-out stamp, spy's last guess, result with likes/follow/rating), Room Details (guests and requests, admins, level, background incl. own photo upload, announcement, donation history). Voice: its own LiveKit channel, mic only when the server allows (`spy_voice.dart`), speaker mute, ducks the voice room. The Play app sells nothing, so buying/renewing/donating Advanced Rooms is not offered (as the web in the Play app). Spy is in the Games hub (tile, hero card) and chat table invites open it. Ludo bots/cancel: the web has no UI for them, nothing to port. |
| 9 | Push (FCM → Expo token) | ⏭ deferred by the owner (2026-12-06): not wanted for now |
| 10 | Screen-by-screen check against the web on a real phone; profiling; release APK + AAB | 🟡 Smoothness pass: photos and gift art decode at the size shown (`cacheWidth`) instead of full size, festival effects cap their particles and stop for reduce-motion. Release APK + AAB built (see Build notes). Phone check still to do (needs the owner's OK to use the phone). |

### Blocked: needs the owner
- **Google sign-in:** add Android OAuth clients (package `world.panchayat.android`) in Google Cloud project 688204337983 for the debug SHA-1 `50:46:8A:9D:B6:66:AF:21:A2:A6:EF:A5:74:72:53:2F:DD:6C:C6:01`, the upload key SHA-1 `F9:50:46:4A:B6:AD:69:FB:B1:1E:41:30:D0:5B:CB:1E:5C:9D:AF:BB`, and the Play app-signing SHA-1 (Play Console → App integrity). The Play-signing client probably exists already for the wrapper.
- **Push (deferred by the owner, only if they ask later):** Firebase `google-services.json` for `world.panchayat.android` and the Expo project id the backend's tokens belong to.
- **Play Billing:** in-app products already exist for the wrapper; the Flutter build uses the same product ids from `/payments/google-play/products`.


### Owner changes that differ from the web
- **Charm levels ×10 (2026-12-06):** each charm level needs 10× the web's points (Star 1 10k … Crown 12 60M), in `shared/widgets/badges.dart` `charmTiers` (the Stats screen reads the same list). The owner wants this editable from the admin panel: the app is ready (`applyCharmLadder(List<int>)`), but the server has no setting for it yet: needs a backend setting + public read endpoint + admin page. Until then the web still shows the old ladder.

### 2026-12-06: smoothness pass and web origin/main (e6497a3)
- Animations: `shared/widgets/svga_store.dart`. One download, one parse per file and size shared by every seat, pictures unpacked at the size shown, 2 at a time, idle files freed (low memory too). Gifts are warmed by download only.
- Start: tabs build the first time they're opened, and hidden tabs stop their animations. No splash, and the room opens at once with empty seats (no spinner).
- Room: no OWNER/ADMIN tag on seats (the web shows it on the profile card and the online list only). Join / Follow is in the room pill. "X asked to come on the mic" is shown to everyone. Royal / name frames from `/frames/...` show (site pictures).
- Home: Daily shortcut removed; daily login is the compact 7-day card.
- Gift panel as GiftPanel.tsx: title + close, Lucky note, Me + seated people as round pictures, gold-underlined tabs + Package (Bag gifts, free), info line (Charm / perk / frame days / Gain up to / VIP), VIP tags, legendary sparkle, ×1 ×5 ×10 ×99, message box for announced gifts, full-width "Send X to Y" (coral, gold for legendary). Sends at once with no confirm, as on the web.
- Profile: "@handle · ID", charm badge and Parivar sign in the level row, "+N" new visitors on Visitors.
- Room: the music pill sits at the left above the seats (the web's real layout), and the chat opens with the two welcome lines plus "You joined the room".
- Pictures: `shared/widgets/net_image.dart` replaces Image.network. Pictures are kept on the phone for 30 days, with one download per link. Videos open their player only when first on screen.

### 2026-12-06: web vs Flutter audit (code)
- Endpoint diff (web `lib/api` + components vs Flutter `lib/`): every endpoint the web UI really calls is in Flutter, except the ones skipped on purpose: money (payments, manual top-up, tickets, VIP plans, CP room plans), Nearby, `exp/task`, `users/me/level`, `gift-set-wear`, `gifts/with-me` (no web UI uses it), `sarpanch/announcements/latest` (no web UI uses it), `invite-code` and Spy Advanced buying.
- Room profile card = RoomOverlays.tsx RoomProfileCard: a centred white card with:
  - their banner, or the rose-lanterns scene;
  - a "His/Her/My CP" pill opening Love Home;
  - their frame, name in their font, official tick, VIP badge and role badge;
  - Lv and charm (light);
  - "ID: x" copy and their Parivar sign;
  - the BFF title chip (tag Lv 3+), bio and Intimate space strip;
  - Friend / Chat / Gift (yours: My profile / Gift), and 💍 Propose (`cp/ui/propose_sheet.dart`: pick a ring from your bag or buy one with coins, a message, send);
  - "Your seat" (Mute / Spectate);
  - Owner/Admin tools: Mute, Lift up, Invite to mic, Make/Remove admin, Make/Remove co-owner, Kick out, Ban (new `RoomStateApi` calls, same endpoints as room-state.ts);
  - the observer panel.
- Seat sheet = SeatMenuSheet: "Seat No.N", centred lines, Open/Close seat, Mute seat, Invite someone (listeners, or "Move here" for seated people), "Mute my mic", "Leave the mic" (owner: fixed seat), and Cancel.
- Between seats (`voice_rooms/ui/widgets/room_links.dart`): CP partners side by side show their CP level badge; BFF-tagged people show the tag badge with wings and candy bubbles (the admin's tag picture when set, otherwise a gold badge with the emoji, since the web's hand-drawn SVG badges are not ported). It also shows between pairs. Tapping opens Love Home or the BFF space.
- BFF tag levels now start at Lv 1, as tags.ts does (they were one lower).
- Bag:
  - the Royal frame's "Customize name & font" (`market/ui/frame_customize.dart`, PUT `/rewards/{id}/plate`, with a live preview alone and on a seat);
  - Family Treasure wins (badges, titles, pictures; same ones merged);
  - chest rings by their real name.
- Name-frame plates now use the chosen font, and the outline is as thin as on the web (`nameFace` moved to `shared/widgets/name_face.dart`).
- Profile: a "Rooms" panel and an "X's rooms" page (Hosting / Joined). It uses real data only: the web's random rooms for other people are not copied.
- Room info sheet (`voice_rooms/ui/room_info.dart`, RoomInfoSheet), opened by tapping the room pill. It has:
  - the cover over the sheet edge, Settings and Share;
  - name, category, tier or Temporary, and the ID;
  - room exp with a bar (opens the level page);
  - owner and admins;
  - Online / Members, Join / Follow;
  - Fans, Nation, Mode, Contribution, Announcement;
  - the Owner/Admin powers table.
- People sheet: a new Members tab (owner, co-owners, admins, you, and the Join banner). The web's sample members are mock data, so they're left out.
- Room settings: checked row by row against RoomSettings.tsx; everything is there, including the cover upload and scenes.
- Newbie welcome rooms (`newbie/ui/newbie_room_ui.dart`, NewbieUi.tsx):
  - the big glowing HOST seat;
  - Seats ON/OFF, remembered on the phone;
  - regular seats, and an "✨ EXTRA WELCOME SEATS" section;
  - a NEWBIE tag under newcomers' names (one batched `/newbie/check`, cached 5 min);
  - the one-time Welcome card (`/newbie/me`, `/me/welcome-seen`): Explore Panchayat, Meet the Host, Explore Voice Rooms, Community Rules, Got it.

## Build notes

- Flutter 3.50 needs Gradle 9.3.1+, AGP 9.1.1+ and Kotlin 2.4.10+: the project uses Gradle 9.5.0, AGP 9.3.1, Kotlin 2.4.20 (Flutter's template versions). `app/build.gradle.kts` no longer applies `kotlin-android` and sets `jvmTarget` in `kotlin { compilerOptions }`.
- A build needs a few GB free on C:. Old Gradle versions not used by any project were cleared on 2026-12-06 when the disk was full.

### 2026-12-06 (evening): room parity round 2
- Seat move: seated people tap a free seat to move there ("You moved to seat N"), also with mic order on (useRoomSession takeSeat).
- Seat size: useSeatScale (smaller on short screens) + useFitSeatScale (seats shrink so the chat keeps ~26 % of the room, grow back; never while typing).
- Seat landed pulse: gold ring + "Seat N" label when you land on a seat.
- Couple Room (CoupleRoom.tsx): 5 animated scenes (one painter, one clock), two 96 pt seats + HeartBond, "Couple Room · Lv · days", Scene picker (PATCH /cp/me/room/scene), Invite your partner, gift panel opens on the CP tab. CP Room Pass chip left out (Play app sells nothing).
- Panda stickers (PandaFx.tsx): all 42 scenes ported 1:1 (10 entrances, 16 body moves, 31 effects) in widgets/panda_fx.dart.
- Web testing only: tool/serve_web.py also passes the chat WebSocket (/backend/ws) and the backend's /uploads through the proxy (the backend refuses a localhost Origin). net_image + svga_store skip the phone file cache on web. Phones unchanged.

### 2026-12-06 (night): paint errors, CP prompt, create room
- Fixed the per-frame paint error floods (the cause of missing seat frames, emotes and CP badges, and of lag): Panda keyframes at scale 0, the seat sticker's unbounded OverflowBox, the Moments heart kept at scale 0, and unsafe bubble/frame fits (`safeBubbleBox`, `_okScale`). Temporary `lib/core/debug/paint_probe.dart` is still hooked in main.dart: remove it once logs stay clean.
- CP proposal prompt over every page, voice rooms included (`cp_proposal_prompt.dart`, the web's CpProposalPrompt on /user/queue/cp); app has `appNavigatorKey`.
- Couple ranking rows open the couple's Love Home.
- Create Room: one permanent room per user (owned, non-temporary room in the list → "You already own one" + link to it), coins refresh after a permanent room.
- Speed: warmup runs 3 downloads at a time from 1.5 s after sign-in; a picked gift's animation is prepared before Send; room people's photos and frames download as soon as the list arrives; media downloads retry 5 times (1/2/4/8/15 s).
- Room keyboard: backdrop keeps the full screen height (no zoom/jump); seats frozen while typing.
- Charm ladder shows the real badge art (CharmLevelArt) and the drawn star/diamond/crown icon; BFF slot bars on one line; own name in the chosen name font; tag input without double border.
- Music for staff: `room_music_player.dart` written (MethodChannel "panchayat/music"), NOT wired yet: needs MusicMixer.kt + sheet tabs.

### 2026-12-06 (late): endpoint parity pass
- Audit (scratchpad apiaudit/audit.py): web 225 /api paths vs Flutter. Added: room chat photo (POST /voice-rooms/{id}/chat/image + moderation verdict on /user/queue/notify), GET /users/me/level (stats: "got/cap today" per EXP source).
- Seat invite now the web's centred white dialog (Refuse / Accept, countdown, "move from seat A to B").
- Country chip shows only the short code (IN).
- New `lib/shared/global_prompts.dart`, above every page (app.dart): SarpanchBanner (SYSTEM chat message → banner 7 s → that chat), ParivarRedPacketPrompt (PARIVAR_REDPACKET → 12 s banner → family chat), RewardWon (/user/queue/rewards → "You won" card → Bag).
- Auto day/night (`core/theme/day_night.dart`): 6:00–17:59 warm ivory + gold light palette, night = web dark (lifted off pure black). Checked every minute and on app resume. Voice rooms, games, Parivar, CP screens are always dark (`AlwaysDark` mixin / `DarkZone`); the whole app is dark while one is open.
- Deliberately not ported (web never calls them, or not for the Play app): Nearby (route never opened), gifts/with-me (unused), ludo bots (unused), gift-set-wear + exp/task (signed-out demo only), spy advanced buy, CP subscription/room plans, payments, manual top-up, google-play, /api/version + AppUpdatePrompt (web build / APK only), /api/v1/features (CP Room Pass).
- Room music for owner/admins: `MusicMixer.kt` decodes the song (MediaExtractor/MediaCodec) and mixes it into the call through flutter_webrtc's AudioProcessingController (capture post-processing = goes out to the room; render pre-processing = you hear it, AEC keeps it out of the mic). Mic button while a song plays only turns your voice on/off. Sheet for staff: Ordered / Requests / Library / Upload tabs + player (seek, play/pause, next, repeat, volume); upload via file_picker. Listeners see the title from /topic/voice-rooms/{id}/music (`RoomSession.songOnAir`).
  - Difference from web: the web sends a separate `music:<title>` track; the app's song is inside the mic audio, so a web listener's "Music off" can't silence a song played from the app.
  - Build: app/build.gradle.kts `compileOnly io.github.webrtc-sdk:android:150.7871.04` (same as flutter_webrtc); gradle.properties `kotlin.jvm.target.validation.mode=warning` (file_picker's JVM target mismatch).
  - Not yet tested on a phone: the WebRTC buffer is assumed to be mono FloatS16 (numFrames floats, 10 ms).


## 2026-12-07 phone fixes

- **SVGA frames / bubbles / badges / titles / gift animations never showed**: `SvgaStore.acquire` stored
  `_parse(...).whenComplete(() => _parsing.remove(key))`; the arrow returned the removed future (itself), so the
  future waited for itself forever. Every shared SVGA unpacked but never reached a view (entry banners use `fresh`,
  which is why only they worked). Fixed with a block body. Gifts and entries now jump the unpack queue (`urgent`),
  work nobody waits for any more is skipped, and a view leaving mid-load gives its claim back.
- Gift animation: the gift's own picture pops up while it unpacks (no spinner), like a still, then the animation.
- Room chat: short chat starts at the top and flows down (web), newest line stays at the bottom once full.
- @mentions (web Mentions.tsx): "@" picker over the chat, @handles blue (yours gold), "X mentioned you" toast,
  "Text chat is off in this room" hint when banText.
- VIP rooms: gold borders + floating crown (web VipDecor).
- Music pill: own song first, else the room's broadcast; a paused song keeps its title (web MusicPill).
- CP Room Pass (non-buy parts only, Play app sells nothing): days-left chip in Couple Room and CP page, pass events
  on /user/queue/cp, and "X & Y have a Couple Room" badge for visitors.
- Still TEMPORARY: SV lifecycle print in kit.dart SvgaView, MUSIC logs in MusicMixer.kt, PROFILE-SAVE in
  edit_profile_sheet.dart, paint_probe.dart. Remove after the phone check.
