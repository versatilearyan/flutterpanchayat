# Panchayat (Flutter)

The Panchayat frontend rebuilt in Flutter: one codebase for the **web app** and the **Android / iOS app**.
The backend is unchanged. Every API call uses the same paths, bodies, headers and token handling as the
Next.js web app (`panchayat-web-app 17`), so nothing on the server side needs to change.

## Run it

Web (uses the same `/backend` proxy as the Next.js app, so the backend needs no CORS change):

```bash
flutter build web
python3 tool/serve_web.py        # open http://localhost:8787
```

Phone (calls the backend directly, no proxy needed):

```bash
flutter run                      # with an Android/iOS device or emulator connected
```

Another backend (e.g. an ngrok URL):

```bash
flutter run --dart-define=BACKEND_URL=https://xyz.ngrok.app
BACKEND_URL=https://xyz.ngrok.app python3 tool/serve_web.py
```

## How it maps to the web app

| Web app (Next.js)            | Flutter                              |
| ---------------------------- | ------------------------------------ |
| `lib/config.ts`              | `lib/config.dart`                    |
| `lib/api/client.ts`          | `lib/api/client.dart`                |
| `lib/auth/token.ts`          | `lib/auth/token_store.dart`          |
| `lib/auth/device.ts`         | `lib/auth/device.dart`               |
| `lib/auth/auth.ts`           | `lib/api/auth_api.dart`              |
| `lib/api/users.ts`           | `lib/api/users_api.dart`             |
| `lib/api/wallet.ts`          | `lib/api/wallet_api.dart`            |
| `lib/api/voice-rooms.ts`     | `lib/api/voice_rooms_api.dart`       |
| `app/globals.css` (theme)    | `lib/theme.dart`                     |
| `components/navigation`      | `lib/screens/shell.dart`             |
| `components/home`            | `lib/screens/home_screen.dart`       |
| `next.config.ts` rewrite     | `tool/serve_web.py`                  |

## Progress

- [x] Phase 1: project, theme, API client (token refresh, retries, safe error messages), email sign-in,
      complete profile, bottom nav, Home, Rooms list, Profile
- [ ] Phase 2: voice rooms (LiveKit voice, STOMP chat, seats, gifts, SVGA effects)
- [ ] Phase 3: chat, full profile, wallet / coin packs, shop, VIP
- [ ] Phase 4: parivar, rankings, rewards, events, games
- [ ] Phase 5: Android / iOS builds and polish

Google sign-in is not in phase 1 yet; email sign-in works.
