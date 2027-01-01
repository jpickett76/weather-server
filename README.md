# Weather Server

[![Tests](https://github.com/jpickett76/weather-server/actions/workflows/test.yml/badge.svg)](https://github.com/jpickett76/weather-server/actions/workflows/test.yml)

An ad-free weather service you run yourself, built on free US government data (plus a NOAA pressure model through Open-Meteo). Rails 8, PostgreSQL, no Redis.

The phone app, **Home Front**, connects to it and lives in `/app`. Run one server, or several in different places so
alerts keep coming when one loses power (see [Run more than one server](#run-more-than-one-server)).

| What you get | Where it comes from |
|---|---|
| Current conditions, hourly and 7-day forecast, rain and snow totals | National Weather Service |
| Watches, warnings and advisories, pushed to phones | National Weather Service, checked every minute |
| Past hour of radar, coloured as rain, snow or hail | NOAA MRMS reflectivity and precipitation type (Iowa State's NEXRAD copy as a backup) |
| 18 hours of future radar in 15-minute steps | NOAA's HRRR model, hosted by Iowa State University |
| 6-14 day outlook: warmer or colder, wetter or drier than normal | NOAA Climate Prediction Center |
| Severe storm risk, today and the next two days | NOAA Storm Prediction Center |
| Active hurricanes and tropical storms, with forecast cones on the map | National Hurricane Center |
| Warnings and watches drawn on the radar map | National Weather Service |
| Nearby river levels, flood status and river forecasts | NOAA National Water Prediction Service |
| Air quality now and the next days | EPA AirNow |
| Hourly pressure for 16 days | NOAA's GFS model, through [Open-Meteo](https://open-meteo.com) (free for non-commercial use) |
| Place search by city or ZIP code | OpenStreetMap Nominatim |

> **Don't rely on this as your only warning.** It stops if your power, internet or server does.
> Keep your phone's built-in emergency alerts on, and consider a NOAA weather radio.

## Run it on your own machine

Any always-on Linux computer will do. An old laptop or a 2010 Mac mini is plenty.

### The quick way (Linux Mint, Ubuntu or Debian)

```bash
./install.sh                         # installs Docker, asks for a contact email, starts the server
./install.sh weather.example.com     # the same, and serves it over HTTPS with Caddy at that address
```

To serve the web version of the app at the same address, build it first (needs [Flutter](https://flutter.dev)):
`cd app && ./build_web.sh`, then run `./install.sh` again. Phones open `https://weather.example.com`,
and on an iPhone, Safari's Share, then Add to Home Screen makes it an app icon.

For the Caddy option, first point `weather.example.com` at your home (an A record to your public IP, or a CNAME to a
dynamic DNS name such as DuckDNS), and forward ports 80 and 443 on your router to this machine. Caddy gets the
HTTPS certificate by itself. If you already use Caddy for something else, like Jellyfin, the script adds a site and
keeps a backup of your old Caddyfile.

### Step by step

You need Docker:

```bash
sudo apt install docker.io docker-compose-v2
sudo usermod -aG docker $USER   # then restart, so every terminal picks up the new group
```

Start the server:

```bash
./setup.sh                      # asks for a contact email, creates .env
docker compose up -d --build
docker compose exec web bin/rails check
```

`check` contacts every data source and tells you which ones answered. For your own area, add a position:
`docker compose exec web bin/rails 'check[40.71,-74.01]'`

It starts again by itself after a reboot. If the machine normally goes to sleep, turn that off:

```bash
sudo systemctl mask sleep.target suspend.target hibernate.target hybrid-sleep.target
```

### Let phones reach it

If you used `./install.sh weather.example.com`, this is done. Otherwise, a Cloudflare Tunnel works without opening
any ports on your router:

1. Add a domain to a free Cloudflare account.
2. In Cloudflare's Zero Trust dashboard, create a tunnel and copy its token into `TUNNEL_TOKEN` in `.env`.
3. Give the tunnel a public hostname, such as `weather.yourdomain.com`, pointing to `http://web:3000`.
4. Run `docker compose --profile tunnel up -d`.
5. Open `https://weather.yourdomain.com/v1/status` on a phone with Wi-Fi off. You should see your server's name.

## Run it on Heroku

[![Deploy to Heroku](https://www.herokucdn.com/deploy/button.svg)](https://heroku.com/deploy?template=https://github.com/jpickett76/weather-server)

It uses one Basic dyno and the smallest PostgreSQL plan. Eco dynos won't work: they sleep, and alerts stop.
If you change the code, use your own fork's address in place of `jpickett76/weather-server`.

## Run more than one server

Servers don't depend on each other, so you can run as many as you like: one at home, one at a relative's house,
one on Heroku. If one loses power or internet, the others carry on.

- Each server has its own invite codes, phones and saved places. The app keeps a list of servers, registers
  with each one, and saves your places to all of them.
- The app reads the weather from whichever server answers, using `GET /v1/status` to skip any whose alert checks
  have stopped.
- Every server checks alerts and sends them, but you won't get each alert several times. A notification's tag is
  built from the National Weather Service alert ID and the place's position, never from anything stored on one
  server, so every server sends the same tag. Phones replace a notification that has the same tag instead of
  showing another.
- Every server must use the same Firebase project, so give each one the same `FIREBASE_CREDENTIALS`.

## Invite people

```bash
docker compose exec web bin/rails 'invites:create[Family,5]'   # one code, good for 5 phones
docker compose exec web bin/rails invites:list
docker compose exec web bin/rails devices:list
docker compose exec web bin/rails 'devices:remove[3]'
```

The server stores each phone's saved places, push token and optional name. No emails, no passwords.

## Turn on push alerts

1. Create a free Firebase project at https://console.firebase.google.com (Google Analytics isn't needed).
2. **Web push**, which covers iPhones through the Home Screen web app (iOS 16.4 and later) and Android in Chrome:
   - Add a **web app** to the project, and paste its `firebaseConfig` into `FIREBASE_WEB_CONFIG` in `.env` as one line of
     JSON, for example `{"apiKey":"...","projectId":"...","messagingSenderId":"...","appId":"..."}`.
   - In **Project settings, Cloud Messaging, Web Push certificates**, generate a key pair and put the key in
     `FIREBASE_VAPID_KEY`.
   - These two are public (every Firebase website sends them to visitors). The server serves the notification helper,
     `/firebase-messaging-sw.js`, from them.
3. **The Android app**: add an **Android app** to the project with the package name `io.github.jpickett76.weather` (or
   your own, if you changed it), download its `google-services.json`, and put it in `app/android/app/`. Git ignores it.
   Without it the Android app still builds, with alerts off.
4. In **Project settings, Service accounts**, generate a new private key. Run `base64 -w0 key.json`, put the result in
   `FIREBASE_CREDENTIALS`, and delete the downloaded file. This one is secret.
5. Run `docker compose up -d`. In the app, **Places, Turn on alerts**, then **Send a test alert**. On an iPhone, add the app
   to the Home Screen first and open it from there.

Push keys belong to whoever published the app, so running your own server with push means building your own copy
of the app. Everything else works without them. Never commit the key file.

Alerts are sent once. A routine reissue stays quiet, but a storm that gets worse buzzes again.

## The Android app

Android phones can use the website, or install the app, which is quicker and gets alerts the same way.

1. Make a signing key once. Every update must be signed with the same key, so back it up somewhere safe; if it's lost,
   phones have to uninstall the app and install it again.
   ```sh
   mkdir -p ~/.config/homefront && chmod 700 ~/.config/homefront
   keytool -genkeypair -keystore ~/.config/homefront/release.jks -storetype PKCS12 -alias homefront \
     -keyalg RSA -keysize 4096 -validity 10000 -dname "CN=Home Front"
   ```
   Then write `~/.config/homefront/key.properties` (or `app/android/key.properties`; git ignores both):
   ```
   storeFile=/home/you/.config/homefront/release.jks
   storePassword=...
   keyAlias=homefront
   keyPassword=...
   ```
2. For alerts, add `google-services.json` (see [Turn on push alerts](#turn-on-push-alerts)).
3. Run `cd app && ./build_android.sh`. It puts the app on the website at `/download/home-front.apk`.
4. On the phone, open that address, then open the downloaded file. Android asks once to allow installing apps from
   the browser. To update, build again and open the address again: the phone installs it over the old one.

## API

Send `Authorization: Bearer TOKEN` with everything except `status` and `POST devices`.

| Request | Purpose |
|---|---|
| `GET /v1/status` | Server name, and whether alert checks are working |
| `POST /v1/devices` | `invite_code`, `platform` (android, ios, web), `name`. Returns the token, once |
| `GET, PATCH, DELETE /v1/device` | This phone. PATCH takes `push_token`, `name` |
| `POST /v1/device/test_push` | Send a test alert |
| `GET, POST, PATCH, DELETE /v1/places` | `name`, `lat`, `lon`, `alerts_enabled`, `min_severity` (Minor, Moderate, Severe, Extreme) |
| `GET /v1/weather?lat=&lon=` | Everything for the main screen |
| `GET /v1/alerts?lat=&lon=` | Active alerts only |
| `GET /v1/radar` | Map tile addresses and times, past and future |
| `GET /v1/rivers?lat=&lon=` | Nearest river gauges: level, flood status, river forecast and flood stages |
| `GET /v1/geocode?q=` | Find places by city and state, or ZIP code |

In `weather`, a section that couldn't be loaded is `null` and explained in `errors`. In particular `"alerts": null`
means "couldn't check" and `"alerts": []` means "none active". The app must never show the first as all clear.

## Develop

With Ruby 3.3 or newer and PostgreSQL on your machine:

```bash
cd server
bundle install
bin/rails db:prepare
bin/rails test
bin/rails server
```

Or run the tests in Docker, with nothing else installed, against the database container from `docker compose up`:

```bash
docker compose run --rm --no-deps --user root -v "$PWD/server:/app" -e BUNDLE_WITHOUT= -e RAILS_ENV=test \
  -e DATABASE_URL="postgresql://weather:$(grep ^POSTGRES_PASSWORD= .env | cut -d= -f2)@db/weather_test" \
  web sh -c 'bundle install && bin/rails db:prepare && bin/rails test && rm -f log/test.log'
```

The tests also run on GitHub for every push and pull request.

## License

MIT for the code. The government data is public domain. Please credit the Iowa Environmental Mesonet for radar tiles.
The pressure forecast comes through Open-Meteo, which is free for non-commercial use and asks for credit (the app shows
it); see their [terms](https://open-meteo.com/en/terms) before using this commercially. Place search uses OpenStreetMap's
Nominatim, under its [usage policy](https://operations.osmfoundation.org/policies/nominatim/). The radar's base map is
CARTO's muted basemap when `CARTO_BASEMAP_API_KEY` is set (a free key for non-commercial use, up to 5 million tiles a
month: https://carto.com/basemaps/apikey; without one CARTO only shows an "API key required" watermark), and
OpenStreetMap's standard map otherwise. Use your own key: CARTO asks that keys aren't shared between projects.
