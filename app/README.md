# Weather app

The phone and web app for the weather server in this repository. One Flutter codebase for Android, iPhone and the web.

- **Weather:** current conditions, the next 24 hours, 7 days, and active alerts. If the server couldn't check for alerts,
  the app says so plainly and never shows that as "no alerts".
- **Radar:** the past hour and the forecast ahead, with a slider and a play button.
- **Places:** up to 10, each with its own alert settings. Add one from your location or by typing its position.
- **Servers:** use one weather server or several. The app reads from whichever answers, and copies your places to all of
  them, catching up any that were unreachable. With servers in different places, alerts keep coming when one goes down.

Push notifications aren't wired into the app yet. The server side is ready (see "Turn on push alerts" in the main README).

## Develop

Needs Flutter 3.50 or newer.

```bash
flutter pub get
flutter test             # includes tests that simulate a server going down
flutter run -d chrome    # or a connected phone
./build_web.sh        # the web version; phones pick up new builds by themselves
```
