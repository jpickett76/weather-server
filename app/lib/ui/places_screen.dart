import 'package:geolocator/geolocator.dart';
import 'package:material_ui/material_ui.dart';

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
            ? const Center(child: Padding(padding: EdgeInsets.all(32), child: Text('Add your home, work, or anywhere you want weather and alerts for.', textAlign: TextAlign.center)))
            : ListView(padding: const EdgeInsets.only(bottom: 88), children: [
                for (final p in app.places)
                  ListTile(
                    leading: Icon(p.key == app.selectedPlace?.key ? Icons.place : Icons.place_outlined),
                    title: Text(p.name),
                    subtitle: Text(p.alertsEnabled ? 'Alerts: ${p.minSeverity} and up' : 'Alerts off'),
                    onTap: () => app.selectPlace(p),
                    trailing: IconButton(
                      tooltip: 'Settings',
                      icon: const Icon(Icons.tune),
                      onPressed: () => showModalBottomSheet(context: context, showDragHandle: true, builder: (_) => _PlaceSettings(app, p)),
                    ),
                  ),
              ]),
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
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          ListTile(title: Text(place.name, style: Theme.of(context).textTheme.titleLarge),
              subtitle: Text('${place.lat.toStringAsFixed(3)}, ${place.lon.toStringAsFixed(3)}')),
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
        ]),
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
  final name = TextEditingController(text: 'Home');
  final coords = TextEditingController();
  bool busy = false;
  String? error;

  Future<void> useMyLocation() async {
    setState(() { busy = true; error = null; });
    try {
      if (!await Geolocator.isLocationServiceEnabled()) throw 'Location is turned off on this device.';
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied || permission == LocationPermission.deniedForever) {
        throw 'The app isn\'t allowed to see your location. You can type coordinates instead.';
      }
      final pos = await Geolocator.getCurrentPosition(locationSettings: const LocationSettings(accuracy: LocationAccuracy.medium));
      coords.text = '${pos.latitude.toStringAsFixed(4)}, ${pos.longitude.toStringAsFixed(4)}';
    } catch (e) {
      setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  /// Accepts "39.7456, -97.0892" (what Google Maps copies when you long-press a spot).
  (double, double)? parse(String s) {
    final m = RegExp(r'^\s*(-?\d+(?:\.\d+)?)\s*[, ]\s*(-?\d+(?:\.\d+)?)\s*$').firstMatch(s);
    if (m == null) return null;
    final lat = double.parse(m[1]!), lon = double.parse(m[2]!);
    return lat.abs() <= 90 && lon.abs() <= 180 ? (lat, lon) : null;
  }

  Future<void> save() async {
    final point = parse(coords.text);
    if (name.text.trim().isEmpty) return setState(() => error = 'Give the place a name.');
    if (point == null) return setState(() => error = 'Enter a position like 39.7456, -97.0892, or use your location.');
    setState(() { busy = true; error = null; });
    final place = await widget.app.addPlace(name.text, point.$1, point.$2);
    await widget.app.selectPlace(place);
    if (!mounted) return;
    final failed = widget.app.syncErrors.values.toSet();
    if (failed.isNotEmpty) showMessage(context, 'Saved. Not every server has it yet: ${failed.first}');
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Add a place')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        TextField(controller: name, decoration: const InputDecoration(labelText: 'Name', border: OutlineInputBorder())),
        const SizedBox(height: 16),
        TextField(
          controller: coords,
          decoration: const InputDecoration(
              labelText: 'Position', hintText: '39.7456, -97.0892', border: OutlineInputBorder(),
              helperText: 'Tip: long-press a spot in Google Maps to copy its position'),
          keyboardType: const TextInputType.numberWithOptions(signed: true, decimal: true),
        ),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(onPressed: busy ? null : useMyLocation, icon: const Icon(Icons.my_location), label: const Text('Use my location')),
        ),
        if (error != null) Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error))),
        const SizedBox(height: 16),
        FilledButton(onPressed: busy ? null : save, child: const Text('Save')),
        const SizedBox(height: 16),
        const Text('Weather and alerts cover the United States and its territories.'),
      ]),
    );
  }
}
