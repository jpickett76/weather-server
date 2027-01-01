import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'state/app_state.dart';
import 'state/weather_feed.dart';
import 'push/push.dart';
import 'update_check.dart';
import 'ui/hourly_screen.dart';
import 'ui/places_screen.dart';
import 'ui/radar_screen.dart';
import 'ui/servers_screen.dart';
import 'ui/weather_screen.dart';

class PrefsStore implements KeyValueStore {
  PrefsStore(this._prefs);
  final SharedPreferencesAsync _prefs;
  @override
  Future<String?> read(String key) => _prefs.getString(key);
  @override
  Future<void> write(String key, String value) => _prefs.setString(key, value);
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final app = AppState(PrefsStore(SharedPreferencesAsync()));
  await app.load();
  runApp(WeatherApp(app));
}

/// Shows messages (like an alert arriving while the app is open) from anywhere in the app.
final messenger = GlobalKey<ScaffoldMessengerState>();

class WeatherApp extends StatelessWidget {
  const WeatherApp(this.app, {super.key});
  final AppState app;

  @override
  Widget build(BuildContext context) {
    ThemeData theme(Brightness b) => ThemeData(colorScheme: .fromSeed(seedColor: const Color(0xFF1565C0), brightness: b));
    return MaterialApp(
      scaffoldMessengerKey: messenger,
      title: 'Home Front',
      theme: theme(Brightness.light),
      darkTheme: theme(Brightness.dark),
      home: ListenableBuilder(
        listenable: app,
        builder: (context, _) => app.servers.isEmpty ? AddServerScreen(app, firstRun: true) : HomeShell(app),
      ),
    );
  }
}

class HomeShell extends StatefulWidget {
  const HomeShell(this.app, {super.key});
  final AppState app;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> with WidgetsBindingObserver {
  int tab = 0;
  late final feed = WeatherFeed(widget.app);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _wake();
    startPush(widget.app, (title, body) {
      messenger.currentState?.showSnackBar(SnackBar(
        duration: const Duration(seconds: 10),
        content: Text(body.isEmpty ? title : '$title\n$body'),
      ));
    });
  }

  @override
  void dispose() {
    feed.dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // Each time the app opens: see which servers answer, and copy any place changes a server missed.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _wake();
  }

  Future<void> _wake() async {
    await reloadIfUpdated(); // web only: if a newer version was published, load it
    await widget.app.checkServers();
    await widget.app.syncAllPlaces();
    await widget.app.loadDevices();
    if (widget.app.pushToken != null) await widget.app.syncPushToken(); // a server that was down catches up
    await feed.load(maxAge: const Duration(minutes: 10)); // fresh weather when you come back to the app
  }

  @override
  Widget build(BuildContext context) {
    final screens = [
      WeatherScreen(widget.app, feed, onShowHourly: () => setState(() => tab = 1)),
      HourlyScreen(widget.app, feed),
      RadarScreen(widget.app),
      PlacesScreen(widget.app),
      ServersScreen(widget.app),
    ];
    return Scaffold(
      body: IndexedStack(index: tab, children: screens),
      bottomNavigationBar: NavigationBar(
        selectedIndex: tab,
        onDestinationSelected: (i) => setState(() => tab = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.wb_sunny_outlined), selectedIcon: Icon(Icons.wb_sunny), label: 'Weather'),
          NavigationDestination(icon: Icon(Icons.schedule), label: 'Hourly'),
          NavigationDestination(icon: Icon(Icons.radar), label: 'Radar'),
          NavigationDestination(icon: Icon(Icons.place_outlined), selectedIcon: Icon(Icons.place), label: 'Places'),
          NavigationDestination(icon: Icon(Icons.dns_outlined), selectedIcon: Icon(Icons.dns), label: 'Servers'),
        ],
      ),
    );
  }
}
