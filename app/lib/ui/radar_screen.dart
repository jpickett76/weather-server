import 'dart:async';

import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../api/models.dart';
import '../api/server_api.dart';
import '../state/app_state.dart';
import 'format.dart';

class RadarScreen extends StatefulWidget {
  const RadarScreen(this.app, {super.key});
  final AppState app;

  @override
  State<RadarScreen> createState() => _RadarScreenState();
}

class _RadarScreenState extends State<RadarScreen> {
  Radar? radar;
  String? error;
  int frame = 0;
  Timer? player;
  Set<String>? shown; // which map layers are switched on; starts with the server's defaults
  DateTime? loadedAt;
  final map = MapController();
  String? centeredOn; // the place the map was last moved to
  bool mapReady = false;

  @override
  void initState() {
    super.initState();
    widget.app.addListener(_followPlace);
    load();
  }

  @override
  void dispose() {
    widget.app.removeListener(_followPlace);
    player?.cancel();
    super.dispose();
  }

  /// Keeps the map on the selected place: when the app starts, when a place is added, and when you switch places.
  void _followPlace() {
    final p = widget.app.selectedPlace;
    if (p == null || p.key == centeredOn || !mapReady) return;
    centeredOn = p.key;
    map.move(LatLng(p.lat, p.lon), _zoom);
    setState(() {});
  }

  static const _zoom = 8.0;

  void _chooseLayers() {
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      builder: (sheet) => StatefulBuilder(
        builder: (sheet, refresh) => SafeArea(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const ListTile(title: Text('Map layers'), subtitle: Text('Shown on top of the radar. From NOAA.')),
            for (final o in radar!.overlays)
              SwitchListTile(
                title: Text(o.name),
                subtitle: Text(switch (o.id) {
                  'warnings' => 'Tornado, severe storm, flood and winter warnings and watches',
                  'fronts' || 'fronts_2' || 'fronts_3' => 'Weather Prediction Center: cold, warm and stationary fronts, H and L pressure centers',
                  'storm_risk' => 'Storm Prediction Center: green marginal to magenta high',
                  'tropical' => 'Forecast cones, tracks and coastal warnings',
                  _ => '',
                }),
                value: shown?.contains(o.id) ?? false,
                onChanged: (on) {
                  setState(() => on ? (shown ??= {}).add(o.id) : shown?.remove(o.id));
                  refresh(() {});
                },
              ),
          ]),
        ),
      ),
    );
  }

  Future<void> load() async {
    setState(() => error = null);
    try {
      final r = await widget.app.fromAnyServer((api) => api.radar());
      // The forecast comes in 15-minute steps; hourly is plenty for seeing what's coming, and a quarter of the data.
      final frames = r.value.frames.where((f) => !f.future || f.time.minute == 0).toList();
      final trimmed = Radar(frames, r.value.credit, r.value.futureError, r.value.overlays);
      final now = frames.lastIndexWhere((f) => !f.future);
      setState(() {
        radar = trimmed;
        frame = now < 0 ? 0 : now;
        loadedAt = DateTime.now();
        shown ??= {for (final o in trimmed.overlays) if (o.onByDefault) o.id};
      });
    } on ApiException catch (e) {
      setState(() => error = e.message);
    }
  }

  void togglePlay() {
    if (player != null) {
      player!.cancel();
      setState(() => player = null);
      return;
    }
    player = Timer.periodic(const Duration(milliseconds: 700), (_) {
      final n = radar?.frames.length ?? 0;
      if (n > 0) setState(() => frame = (frame + 1) % n);
    });
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final place = widget.app.selectedPlace;
    final center = place == null ? const LatLng(39.83, -98.58) : LatLng(place.lat, place.lon); // middle of the US
    final frames = radar?.frames ?? const <RadarFrame>[];
    final current = frames.isEmpty ? null : frames[frame.clamp(0, frames.length - 1)];
    // Radar older than 15 minutes is out of date; fetch the newest frames again.
    if (loadedAt != null && DateTime.now().difference(loadedAt!) > const Duration(minutes: 15)) {
      loadedAt = null;
      scheduleMicrotask(load);
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Radar'), actions: [
        if ((radar?.overlays ?? const []).isNotEmpty)
          IconButton(tooltip: 'Map layers', icon: const Icon(Icons.layers_outlined), onPressed: _chooseLayers),
        IconButton(tooltip: 'Refresh', icon: const Icon(Icons.refresh), onPressed: load),
      ]),
      body: Column(children: [
        Expanded(
          child: FlutterMap(
            mapController: map,
            options: MapOptions(
              initialCenter: center,
              initialZoom: place == null ? 4 : _zoom,
              minZoom: 4,
              maxZoom: 15, // street level; NOAA's MRMS radar is drawn fresh for each zoom, so it stays sharp
              onMapReady: () {
                mapReady = true;
                centeredOn = place?.key;
                _followPlace();
              },
            ),
            children: [
              TileLayer(
                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: 'io.github.jpickett76.weather',
                panBuffer: 0, // only what's on screen
              ),
              if (current != null)
                Opacity(
                  opacity: 0.7,
                  child: current.isWms
                      ? TileLayer(
                          key: ValueKey(current.key),
                          wmsOptions: WMSTileLayerOptions(
                            baseUrl: '${current.wmsUrl}?',
                            layers: [current.wmsLayers!],
                            version: '1.3.0',
                            format: 'image/png',
                            transparent: true,
                            otherParameters: {'time': current.wmsTime!},
                          ),
                          panBuffer: 0, // only what's on screen; each frame is a fresh set of pictures
                          userAgentPackageName: 'io.github.jpickett76.weather',
                        )
                      : TileLayer(
                          key: ValueKey(current.key),
                          urlTemplate: current.tiles,
                          maxNativeZoom: 8, // the forecast model is a 3 km grid, so closer tiles add nothing
                          panBuffer: 0,
                          userAgentPackageName: 'io.github.jpickett76.weather',
                        ),
                ),
              for (final o in radar?.overlays ?? const <MapOverlay>[])
                if (shown?.contains(o.id) ?? false)
                  Opacity(
                    opacity: 0.75,
                    child: TileLayer(
                      key: ValueKey('overlay-${o.id}'),
                      wmsOptions: WMSTileLayerOptions(
                        baseUrl: '${o.url}?',
                        layers: o.layers.split(','),
                        version: '1.3.0',
                        format: 'image/png',
                        transparent: true,
                      ),
                      panBuffer: 0,
                      userAgentPackageName: 'io.github.jpickett76.weather',
                    ),
                  ),
              if (place != null) MarkerLayer(markers: [Marker(point: center, child: const Icon(Icons.place, color: Colors.red, size: 32))]),
              // Credits the map and radar sources, as their terms require.
              Align(
                alignment: Alignment.bottomLeft,
                child: Container(
                  margin: const EdgeInsets.all(4),
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  color: Colors.white.withValues(alpha: 0.8),
                  child: Text(
                    '© OpenStreetMap contributors · ${radar?.credit.isNotEmpty == true ? radar!.credit : 'Radar: NWS NEXRAD via Iowa Environmental Mesonet'}',
                    style: const TextStyle(fontSize: 10, color: Colors.black87),
                  ),
                ),
              ),
            ],
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 16, 8),
            child: error != null
                ? ListTile(leading: const Icon(Icons.cloud_off), title: Text(error!))
                : current == null
                    ? const LinearProgressIndicator()
                    : Row(children: [
                        IconButton.filledTonal(onPressed: togglePlay, icon: Icon(player == null ? Icons.play_arrow : Icons.pause)),
                        Expanded(
                          child: Slider(
                            value: frame.toDouble(),
                            max: (frames.length - 1).toDouble(),
                            divisions: frames.length > 1 ? frames.length - 1 : null,
                            onChanged: (v) => setState(() => frame = v.round()),
                          ),
                        ),
                        SizedBox(
                          width: 96,
                          child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                            Text(dayTimeLabel(current.time), style: Theme.of(context).textTheme.bodySmall),
                            Text(current.future ? 'Forecast' : 'Radar',
                                style: TextStyle(fontWeight: FontWeight.bold, color: current.future ? Colors.orange : null)),
                          ]),
                        ),
                      ]),
          ),
        ),
      ]),
    );
  }
}
