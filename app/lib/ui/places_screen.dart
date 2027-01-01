import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:geolocator/geolocator.dart';
import 'package:material_ui/material_ui.dart';

import '../api/models.dart';
import '../api/server_api.dart';
import '../push/push.dart';
import '../state/app_state.dart';
import 'format.dart';

class PlacesScreen extends StatelessWidget {
  const PlacesScreen(this.app, {super.key});
  final AppState app;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: app,
      builder: (context, _) => Scaffold(
        appBar: AppBar(title: const Text('Places')),
        floatingActionButton: app.places.length >= 10
            ? null
            : FloatingActionButton.extended(
                icon: const Icon(Icons.add_location_alt),
                label: const Text('Add place'),
                onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => AddPlaceScreen(app))),
              ),
        body: app.places.isEmpty
            ? const Center(
                child: Padding(
                  padding: EdgeInsets.all(32),
                  child: Text(
                    'Add your home, work, or anywhere you want weather and alerts for.',
                    textAlign: TextAlign.center,
                  ),
                ),
              )
            : ListView(
                padding: const EdgeInsets.only(bottom: 88),
                children: [
                  AlertsCard(app),
                  for (final p in app.places)
                    ListTile(
                      leading: Icon(p.key == app.selectedPlace?.key ? Icons.place : Icons.place_outlined),
                      title: Text(p.name),
                      subtitle: Text(p.alertsEnabled ? 'Alerts: ${p.minSeverity} and up' : 'Alerts off'),
                      onTap: () => app.selectPlace(p),
                      trailing: IconButton(
                        tooltip: 'Settings',
                        icon: const Icon(Icons.tune),
                        onPressed: () => showModalBottomSheet(
                          context: context,
                          showDragHandle: true,
                          builder: (_) => _PlaceSettings(app, p),
                        ),
                      ),
                    ),
                ],
              ),
      ),
    );
  }
}

class _PlaceSettings extends StatelessWidget {
  const _PlaceSettings(this.app, this.place);
  final AppState app;
  final SavedPlace place;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: app,
      builder: (context, _) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ListTile(
              title: Text(place.name, style: Theme.of(context).textTheme.titleLarge),
              subtitle: Text('${place.lat.toStringAsFixed(3)}, ${place.lon.toStringAsFixed(3)}'),
            ),
            SwitchListTile(
              title: const Text('Push alerts for this place'),
              value: place.alertsEnabled,
              onChanged: (v) => app.updatePlace(place, alertsEnabled: v),
            ),
            ListTile(
              enabled: place.alertsEnabled,
              title: const Text('Alert me for'),
              trailing: DropdownButton<String>(
                value: place.minSeverity,
                onChanged: place.alertsEnabled ? (v) => app.updatePlace(place, minSeverity: v) : null,
                items: [for (final l in SavedPlace.levels) DropdownMenuItem(value: l, child: Text('$l and up'))],
              ),
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline),
              title: const Text('Remove this place'),
              onTap: () async {
                if (await confirm(context, 'Remove ${place.name}?', 'You\'ll stop getting its weather and alerts.')) {
                  await app.deletePlace(place);
                  if (context.mounted) Navigator.pop(context);
                }
              },
            ),
          ],
        ),
      ),
    );
  }
}

class AddPlaceScreen extends StatefulWidget {
  const AddPlaceScreen(this.app, {super.key});
  final AppState app;

  @override
  State<AddPlaceScreen> createState() => _AddPlaceScreenState();
}

class _AddPlaceScreenState extends State<AddPlaceScreen> {
  final name = TextEditingController();
  final search = TextEditingController();
  final coords = TextEditingController();
  List<PlaceMatch>? matches;
  ({String label, double lat, double lon})? chosen;
  bool busy = false;
  String? error;

  void choose(String label, double lat, double lon, {String? suggestedName}) {
    setState(() {
      chosen = (label: label, lat: lat, lon: lon);
      error = null;
      if (name.text.trim().isEmpty && suggestedName != null) name.text = suggestedName;
    });
  }

  Future<void> runSearch() async {
    final q = search.text.trim();
    if (q.length < 2) return setState(() => error = 'Type a city and state, like Linn, KS, or a ZIP code.');
    FocusScope.of(context).unfocus();
    setState(() {
      busy = true;
      error = null;
      matches = null;
    });
    try {
      final r = await widget.app.fromAnyServer((api) => api.geocode(q));
      setState(() {
        matches = r.value;
        if (r.value.isEmpty) error = 'Nothing found for "$q". Try adding the state, or use a ZIP code.';
      });
      if (r.value.length == 1) {
        final only = r.value.single;
        choose(only.name, only.lat, only.lon, suggestedName: only.name);
      }
    } on ApiException catch (e) {
      setState(() => error = e.message);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> useMyLocation() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        throw 'Location is turned off on this device. Search by city or ZIP code instead.';
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied || permission == LocationPermission.deniedForever) {
        throw 'The app isn\'t allowed to see your location. Search by city or ZIP code instead.';
      }
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.medium),
      );
      choose('Your current location', pos.latitude, pos.longitude, suggestedName: 'Home');
    } catch (e) {
      setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> save() async {
    final place = chosen;
    if (place == null) return setState(() => error = 'Search for the place, or use your location, first.');
    if (name.text.trim().isEmpty) return setState(() => error = 'Give the place a name.');
    setState(() {
      busy = true;
      error = null;
    });
    final saved = await widget.app.addPlace(name.text, place.lat, place.lon);
    await widget.app.selectPlace(saved);
    if (!mounted) return;
    final failed = widget.app.syncErrors.values.toSet();
    if (failed.isNotEmpty) showMessage(context, 'Saved. Not every server has it yet: ${failed.first}');
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final picked = chosen;
    return Scaffold(
      appBar: AppBar(title: const Text('Add a place')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            controller: search,
            decoration: InputDecoration(
              labelText: 'City and state, or ZIP code',
              hintText: 'Linn, KS',
              border: const OutlineInputBorder(),
              suffixIcon: IconButton(
                tooltip: 'Search',
                icon: const Icon(Icons.search),
                onPressed: busy ? null : runSearch,
              ),
            ),
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => runSearch(),
          ),
          if (busy) const Padding(padding: EdgeInsets.only(top: 8), child: LinearProgressIndicator()),
          if (matches != null && matches!.length > 1)
            Card(
              margin: const EdgeInsets.only(top: 8),
              child: RadioGroup<PlaceMatch>(
                groupValue: matches!
                    .where((m) => picked != null && m.lat == picked.lat && m.lon == picked.lon)
                    .firstOrNull,
                onChanged: (m) {
                  if (m != null) choose(m.name, m.lat, m.lon, suggestedName: m.name);
                },
                child: Column(
                  children: [
                    for (final m in matches!)
                      RadioListTile<PlaceMatch>(
                        value: m,
                        title: Text(m.name),
                        subtitle: m.detail == null ? null : Text(m.detail!),
                      ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: busy ? null : useMyLocation,
              icon: const Icon(Icons.my_location),
              label: const Text('Use my location instead'),
            ),
          ),
          if (picked != null)
            Card(
              color: colors.secondaryContainer,
              child: ListTile(
                leading: const Icon(Icons.place),
                title: Text(picked.label),
                subtitle: Text('${picked.lat.toStringAsFixed(3)}, ${picked.lon.toStringAsFixed(3)}'),
              ),
            ),
          const SizedBox(height: 16),
          TextField(
            controller: name,
            decoration: const InputDecoration(
              labelText: 'Name it',
              hintText: 'Home, Work, Mom\'s house…',
              border: OutlineInputBorder(),
            ),
            textCapitalization: TextCapitalization.words,
          ),
          if (error != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(error!, style: TextStyle(color: colors.error)),
            ),
          const SizedBox(height: 16),
          FilledButton(onPressed: busy || picked == null ? null : save, child: const Text('Save place')),
          const SizedBox(height: 8),
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: const Text('Enter a position instead'),
            children: [
              TextField(
                controller: coords,
                decoration: const InputDecoration(
                  labelText: 'Latitude, longitude',
                  hintText: '39.7456, -97.0892',
                  border: OutlineInputBorder(),
                  helperText: 'Tip: long-press a spot in Google Maps to copy its position',
                ),
                keyboardType: const TextInputType.numberWithOptions(signed: true, decimal: true),
                onChanged: (s) {
                  final p = parseCoordinates(s);
                  if (p != null) choose('Position you entered', p.$1, p.$2);
                },
              ),
            ],
          ),
          const SizedBox(height: 16),
          Text(
            'Weather and alerts cover the United States and its territories. Place search by OpenStreetMap.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}

/// Accepts "39.7456, -97.0892" (what Google Maps copies when you long-press a spot).
(double, double)? parseCoordinates(String s) {
  final m = RegExp(r'^\s*(-?\d+(?:\.\d+)?)\s*[, ]\s*(-?\d+(?:\.\d+)?)\s*$').firstMatch(s);
  if (m == null) return null;
  final lat = double.parse(m[1]!), lon = double.parse(m[2]!);
  return lat.abs() <= 90 && lon.abs() <= 180 ? (lat, lon) : null;
}

/// Turns alerts on for this phone, says where they stand, and sends a test.
class AlertsCard extends StatefulWidget {
  const AlertsCard(this.app, {super.key});
  final AppState app;

  @override
  State<AlertsCard> createState() => _AlertsCardState();
}

class _AlertsCardState extends State<AlertsCard> {
  PushState? state;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    final s = await pushState(widget.app);
    if (mounted) setState(() => state = s);
  }

  Future<void> _turnOn() async {
    setState(() => busy = true);
    final problem = await enablePush(widget.app);
    await _refresh();
    if (!mounted) return;
    setState(() => busy = false);
    showMessage(context, problem ?? 'Alerts are on. You\'ll get warnings for your places on this phone.');
  }

  Future<void> _test({int delay = 0}) async {
    setState(() => busy = true);
    try {
      await widget.app.fromAnyServer((api) => api.testPush(delay: delay));
      if (mounted) {
        showMessage(
            context,
            delay > 0
                ? 'Now close the app (swipe it away) and lock your phone. The alert arrives in $delay seconds.'
                : 'Test alert sent. With the app open it shows here; to see a real notification, use "Test in 15 seconds".');
      }
    } on ApiException catch (e) {
      if (mounted) showMessage(context, e.message);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final (icon, title, detail) = switch (state) {
      null => (Icons.notifications_none, 'Alerts on this phone', 'Checking…'),
      PushState.on => (Icons.notifications_active, 'Alerts are on', 'Warnings for your places will buzz this phone.'),
      PushState.off => (Icons.notifications_off_outlined, 'Alerts are off', 'Turn them on to be warned about storms at your places.'),
      PushState.denied => (Icons.notifications_off, 'Alerts are blocked',
          'This phone said no to notifications. Allow them in the phone\'s settings for this app, then tap Turn on.'),
      PushState.needsHomeScreen => (Icons.add_to_home_screen, 'Add to Home Screen for alerts',
          'On iPhone, alerts only work in the Home Screen app: tap Share, then Add to Home Screen, and open it from there.'),
      PushState.unsupported => (Icons.notifications_off_outlined, 'Alerts aren\'t available here',
          kIsWeb ? 'This browser can\'t receive alerts.' : 'This copy of the app was built without alerts.'),
    };
    return Card(
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      color: state == PushState.on ? colors.primaryContainer : null,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(4, 4, 12, 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          ListTile(leading: Icon(icon), title: Text(title), subtitle: Text(detail)),
          Row(mainAxisAlignment: MainAxisAlignment.end, children: [
            if (busy) const Padding(padding: EdgeInsets.all(8), child: SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))),
            if (state == PushState.on) ...[
              TextButton(onPressed: busy ? null : () => _test(), child: const Text('Test now')),
              FilledButton.tonal(onPressed: busy ? null : () => _test(delay: 15), child: const Text('Test in 15 seconds')),
            ],
            if (state == PushState.off || state == PushState.denied)
              FilledButton.icon(onPressed: busy ? null : _turnOn, icon: const Icon(Icons.notifications_active), label: const Text('Turn on alerts')),
          ]),
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 4, 0),
            child: Text('Keep your phone\'s own emergency alerts on too: this server can go offline.', style: TextStyle(fontSize: 12)),
          ),
        ]),
      ),
    );
  }
}
