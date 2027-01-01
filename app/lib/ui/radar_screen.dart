import 'dart:async';

import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../api/models.dart';
import '../api/server_api.dart';
import '../radar/precip_colors.dart';
import '../radar/precip_tiles.dart';
import '../state/app_state.dart';
import 'format.dart';

const _agent = 'io.github.jpickett76.weather';

// CARTO's dark map is nearly black with faint borders. This lifts it to charcoal (slightly blue) and brightens its
// lines and water, so you can still see where you are under the radar.
const _liftDarkMap = ColorFilter.matrix(<double>[
  1.8, 0, 0, 0, 16, //
  0, 1.8, 0, 0, 18,
  0, 0, 1.8, 0, 24,
  0, 0, 0, 1, 0,
]);
const _noFilter = ColorFilter.matrix(<double>[1, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 1, 0]);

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
  bool fast = false;
  Set<String>? shown; // which map layers are switched on; starts with the server's defaults
  bool clouds = false; // satellite clouds under the radar, shown only with the current frame
  DateTime? loadedAt;
  final map = MapController();
  String? centeredOn; // the place the map was last moved to
  bool mapReady = false;
  LatLng? me; // where the phone is, once asked

  static const _zoom = 8.0;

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
  void _followPlace({bool force = false}) {
    final p = widget.app.selectedPlace;
    if (p == null || (!force && p.key == centeredOn) || !mapReady) return;
    centeredOn = p.key;
    map.move(LatLng(p.lat, p.lon), _zoom);
    setState(() {});
  }

  Future<void> _showMe() async {
    try {
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied || permission == LocationPermission.deniedForever) {
        throw 'The app isn\'t allowed to see your location.';
      }
      final pos = await Geolocator.getCurrentPosition(locationSettings: const LocationSettings(accuracy: LocationAccuracy.medium));
      setState(() => me = LatLng(pos.latitude, pos.longitude));
      map.move(me!, 9);
    } catch (e) {
      if (mounted) showMessage(context, e.toString());
    }
  }

  Future<void> load() async {
    setState(() => error = null);
    try {
      final r = await widget.app.fromAnyServer((api) => api.radar());
      // The forecast comes in 15-minute steps; hourly is plenty for seeing what's coming, and a quarter of the data.
      final frames = r.value.frames.where((f) => !f.future || f.time.minute == 0).toList();
      final trimmed = Radar(frames, r.value.credit, r.value.futureError, r.value.overlays, r.value.basemap, r.value.clouds);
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
    _startPlayer();
  }

  void _startPlayer() {
    player?.cancel();
    player = Timer.periodic(Duration(milliseconds: fast ? 350 : 700), (_) {
      final n = radar?.frames.length ?? 0;
      if (n > 0) setState(() => frame = (frame + 1) % n);
    });
    setState(() {});
  }

  void _chooseLayers() {
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      builder: (sheet) => StatefulBuilder(
        builder: (sheet, refresh) => SafeArea(
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const ListTile(title: Text('Map style')),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'auto', label: Text('Match phone'), icon: Icon(Icons.brightness_auto)),
                    ButtonSegment(value: 'light', label: Text('Light'), icon: Icon(Icons.light_mode)),
                    ButtonSegment(value: 'dark', label: Text('Dark'), icon: Icon(Icons.dark_mode)),
                  ],
                  selected: {widget.app.mapStyle},
                  onSelectionChanged: (v) async {
                    await widget.app.setMapStyle(v.first);
                    setState(() {});
                    refresh(() {});
                  },
                ),
              ),
              const ListTile(title: Text('Map layers'), subtitle: Text('From NOAA.')),
              if (radar!.clouds != null)
                SwitchListTile(
                  title: const Text('Clouds'),
                  subtitle: const Text('Latest satellite picture, under the radar. Shown for now only, so it hides while the radar plays. '
                      'Low cloud shows in daytime only.'),
                  value: clouds,
                  onChanged: (on) {
                    setState(() => clouds = on);
                    refresh(() {});
                  },
                ),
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
      ),
    );
  }

  /// One radar frame as a map layer: NOAA MRMS coloured by rain/snow/hail when the type layer is available,
  /// plain MRMS otherwise, or the forecast model's tiles (which already show rain, snow and mix in their own colours).
  Widget _frameLayer(RadarFrame f, {required bool dark}) {
    if (f.isWms && f.typeUrl != null) {
      return TileLayer(
        key: ValueKey('frame-${f.key}-$dark'),
        tileProvider: PrecipTileProvider(
            intensityUrl: f.wmsUrl!, intensityLayer: f.wmsLayers!, typeUrl: f.typeUrl!, typeLayer: f.typeLayers!, time: f.wmsTime!,
            dark: dark),
        panBuffer: 0,
        tileDisplay: const TileDisplay.instantaneous(),
        userAgentPackageName: _agent,
      );
    }
    if (f.isWms) {
      return TileLayer(
        key: ValueKey('frame-${f.key}'),
        wmsOptions: WMSTileLayerOptions(
          baseUrl: '${f.wmsUrl}?', layers: [f.wmsLayers!], version: '1.3.0', format: 'image/png', transparent: true,
          otherParameters: {'time': f.wmsTime!},
        ),
        panBuffer: 0,
        tileDisplay: const TileDisplay.instantaneous(),
        userAgentPackageName: _agent,
      );
    }
    return TileLayer(
      key: ValueKey('frame-${f.key}'),
      urlTemplate: f.tiles,
      maxNativeZoom: 8, // the forecast model is a 3 km grid, so closer tiles add nothing
      panBuffer: 0,
      tileDisplay: const TileDisplay.instantaneous(),
      userAgentPackageName: _agent,
    );
  }

  @override
  Widget build(BuildContext context) {
    final place = widget.app.selectedPlace;
    final dark = switch (widget.app.mapStyle) {
      'light' => false,
      'dark' => true,
      _ => Theme.of(context).brightness == Brightness.dark,
    };
    final center = place == null ? const LatLng(39.83, -98.58) : LatLng(place.lat, place.lon); // middle of the US
    final frames = radar?.frames ?? const <RadarFrame>[];
    final index = frames.isEmpty ? 0 : frame.clamp(0, frames.length - 1);
    final current = frames.isEmpty ? null : frames[index];
    // Radar older than 15 minutes is out of date; fetch the newest frames again.
    if (loadedAt != null && DateTime.now().difference(loadedAt!) > const Duration(minutes: 15)) {
      loadedAt = null;
      scheduleMicrotask(load);
    }
    // The frame on show plus the next two are kept on the map (the hidden ones invisible), so their pictures are
    // already loaded when the animation gets to them: no blinking. Each fades in over the one before.
    final window = frames.isEmpty ? const <int>{} : {for (var k = -1; k <= 2; k++) (index + k) % frames.length};
    // The server picks the base map: CARTO's muted maps (place names drawn above the radar) when it has a CARTO key.
    final basemap = radar?.basemap ?? Basemap.fallback;
    final labels = basemap.labels(dark);

    return Scaffold(
      appBar: AppBar(title: const Text('Radar'), actions: [
        if ((radar?.overlays ?? const []).isNotEmpty)
          IconButton(tooltip: 'Map layers', icon: const Icon(Icons.layers_outlined), onPressed: _chooseLayers),
        IconButton(tooltip: 'Refresh', icon: const Icon(Icons.refresh), onPressed: load),
      ]),
      body: Column(children: [
        Expanded(
          child: Stack(children: [
            FlutterMap(
              mapController: map,
              options: MapOptions(
                initialCenter: center,
                initialZoom: place == null ? 4 : _zoom,
                minZoom: 3,
                maxZoom: 15, // street level; NOAA's MRMS radar is drawn fresh for each zoom, so it stays sharp
                onMapReady: () {
                  mapReady = true;
                  centeredOn = place?.key;
                  _followPlace();
                },
              ),
              children: [
                ColorFiltered(
                  colorFilter: dark ? _liftDarkMap : _noFilter,
                  child: TileLayer(
                    key: ValueKey('base-${basemap.base(dark)}'),
                    urlTemplate: basemap.base(dark),
                    subdomains: basemap.subdomains,
                    userAgentPackageName: _agent,
                    panBuffer: 0,
                  ),
                ),
                // The satellite picture is of right now, so it fades out while the loop plays or the timeline is
                // on another time, rather than sit still under radar that's moving.
                if (clouds && radar?.clouds != null)
                  AnimatedOpacity(
                    opacity: player == null && index == frames.lastIndexWhere((f) => !f.future) ? 1 : 0,
                    duration: const Duration(milliseconds: 300),
                    child: TileLayer(
                      key: ValueKey('clouds-${radar!.clouds!.infrared}-$dark'),
                      tileProvider: CloudTileProvider(infrared: radar!.clouds!.infrared, visible: radar!.clouds!.visible, dark: dark),
                      maxNativeZoom: radar!.clouds!.maxNativeZoom, // the satellite sees about 1-2 km; closer adds nothing
                      panBuffer: 0,
                      userAgentPackageName: _agent,
                    ),
                  ),
                for (final i in window)
                  AnimatedOpacity(
                    key: ValueKey('fade-${frames[i].key}'),
                    opacity: i == index ? (dark ? 1.0 : 0.85) : 0, // full strength on a dark map
                    duration: const Duration(milliseconds: 250),
                    child: _frameLayer(frames[i], dark: dark),
                  ),
                for (final o in radar?.overlays ?? const <MapOverlay>[])
                  if (shown?.contains(o.id) ?? false)
                    Opacity(
                      opacity: 0.75,
                      child: TileLayer(
                        key: ValueKey('overlay-${o.id}'),
                        wmsOptions: WMSTileLayerOptions(
                          baseUrl: '${o.url}?', layers: o.layers.split(','), version: '1.3.0', format: 'image/png', transparent: true,
                        ),
                        panBuffer: 0,
                        userAgentPackageName: _agent,
                      ),
                    ),
                if (labels != null)
                  TileLayer(
                    key: ValueKey('labels-$labels'),
                    urlTemplate: labels,
                    subdomains: basemap.subdomains,
                    userAgentPackageName: _agent,
                    panBuffer: 0,
                  ),
                MarkerLayer(markers: [
                  if (place != null) Marker(point: center, child: const Icon(Icons.place, color: Colors.red, size: 32)),
                  if (me != null)
                    Marker(
                      point: me!,
                      width: 20,
                      height: 20,
                      child: Container(
                        decoration: BoxDecoration(
                          color: const Color(0xFF1E88E5), shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 3),
                          boxShadow: const [BoxShadow(blurRadius: 4, color: Colors.black38)],
                        ),
                      ),
                    ),
                ]),
                // Credits the map and radar sources, as their terms require.
                Align(
                  alignment: Alignment.bottomLeft,
                  child: Container(
                    margin: const EdgeInsets.all(4),
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    color: (dark ? Colors.black : Colors.white).withValues(alpha: 0.7),
                    child: Text(
                      '${basemap.credit} · ${radar?.credit.isNotEmpty == true ? radar!.credit : 'Radar: NOAA'}',
                      style: TextStyle(fontSize: 9, color: dark ? Colors.white70 : Colors.black87),
                    ),
                  ),
                ),
              ],
            ),
            Positioned(
              right: 12,
              top: 12,
              child: Column(children: [
                if (place != null)
                  _MapButton(icon: Icons.home_outlined, tooltip: 'Back to ${place.name}', onPressed: () => _followPlace(force: true)),
                const SizedBox(height: 8),
                _MapButton(icon: Icons.my_location, tooltip: 'Where I am', onPressed: _showMe),
              ]),
            ),
            if (current != null)
              Positioned(
                left: 12,
                top: 12,
                child: _TimeBadge(current),
              ),
          ]),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 6, 12, 8),
            child: error != null
                ? ListTile(leading: const Icon(Icons.cloud_off), title: Text(error!))
                : current == null
                    ? const LinearProgressIndicator()
                    : Column(mainAxisSize: MainAxisSize.min, children: [
                        Row(children: [
                          IconButton.filled(onPressed: togglePlay, icon: Icon(player == null ? Icons.play_arrow : Icons.pause)),
                          const SizedBox(width: 4),
                          Expanded(
                            child: _Timeline(
                              frames: frames,
                              index: index,
                              onChanged: (i) => setState(() => frame = i),
                            ),
                          ),
                          TextButton(
                            onPressed: () {
                              fast = !fast;
                              if (player != null) _startPlayer();
                              setState(() {});
                            },
                            child: Text(fast ? '2×' : '1×'),
                          ),
                        ]),
                        _Legend(dark: dark),
                      ]),
          ),
        ),
      ]),
    );
  }
}

class _MapButton extends StatelessWidget {
  const _MapButton({required this.icon, required this.tooltip, required this.onPressed});
  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Material(
        elevation: 3,
        shape: const CircleBorder(),
        color: Theme.of(context).colorScheme.surface,
        child: IconButton(tooltip: tooltip, icon: Icon(icon), onPressed: onPressed),
      );
}

class _TimeBadge extends StatelessWidget {
  const _TimeBadge(this.frame);
  final RadarFrame frame;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final ahead = frame.time.difference(DateTime.now());
    final ago = DateTime.now().difference(frame.time).inMinutes;
    final label = frame.future
        ? (ahead.inMinutes < 90 ? 'in ${ahead.inMinutes} min' : 'in ${(ahead.inMinutes / 60).round()} h')
        : (ago < 8 ? 'now' : '$ago min ago');
    return Material(
      elevation: 3,
      borderRadius: BorderRadius.circular(20),
      color: frame.future ? const Color(0xFFFB8C00) : colors.surface,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: Text('${frame.future ? 'Forecast' : 'Radar'}, $label · ${timeLabel(frame.time)}',
            style: TextStyle(fontWeight: FontWeight.w600, color: frame.future ? Colors.white : colors.onSurface)),
      ),
    );
  }
}

/// A slider whose track shows the past hour (blue) and the forecast (orange), with a mark at "now".
class _Timeline extends StatelessWidget {
  const _Timeline({required this.frames, required this.index, required this.onChanged});
  final List<RadarFrame> frames;
  final int index;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final lastPast = frames.lastIndexWhere((f) => !f.future);
    final n = frames.length;
    final nowAt = n < 2 || lastPast < 0 ? 0.0 : lastPast / (n - 1);
    return SizedBox(
      height: 40,
      child: Stack(alignment: Alignment.center, children: [
        // The slider's track is inset by its thumb on each side; draw the coloured track to match.
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: LayoutBuilder(builder: (context, c) {
            return SizedBox(
              height: 24,
              child: Stack(clipBehavior: Clip.none, alignment: Alignment.centerLeft, children: [
                Row(children: [
                  Expanded(flex: (nowAt * 1000).round().clamp(1, 1000), child: Container(height: 6, color: const Color(0xFF64B5F6))),
                  Expanded(flex: ((1 - nowAt) * 1000).round().clamp(1, 1000), child: Container(height: 6, color: const Color(0xFFFFB74D))),
                ]),
                Positioned(left: c.maxWidth * nowAt - 1, top: 0, bottom: 0, child: Container(width: 2, color: Theme.of(context).colorScheme.onSurface)),
              ]),
            );
          }),
        ),
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            activeTrackColor: Colors.transparent,
            inactiveTrackColor: Colors.transparent,
            activeTickMarkColor: Colors.transparent,
            inactiveTickMarkColor: Colors.transparent,
          ),
          child: Slider(
            value: index.toDouble(),
            max: (n - 1).clamp(1, 1 << 20).toDouble(),
            divisions: n > 1 ? n - 1 : null,
            onChanged: n > 1 ? (v) => onChanged(v.round()) : null,
          ),
        ),
      ]),
    );
  }
}

/// What the colours mean.
class _Legend extends StatelessWidget {
  const _Legend({required this.dark});
  final bool dark;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme.labelSmall;
    Widget bar(String label, List<Color> colors) => Expanded(
          child: Row(children: [
            Text(label, style: text),
            const SizedBox(width: 6),
            Expanded(
              child: Container(
                height: 8,
                decoration: BoxDecoration(borderRadius: BorderRadius.circular(4), gradient: LinearGradient(colors: colors)),
              ),
            ),
          ]),
        );
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 2, 4, 0),
      child: Row(children: [
        bar('Rain', (dark ? rainScaleDark : rainScale).map((e) => e.$2).toList()),
        const SizedBox(width: 12),
        bar('Snow', (dark ? snowScaleDark : snowScale).map((e) => e.$2).toList()),
        const SizedBox(width: 12),
        Container(width: 10, height: 10, decoration: const BoxDecoration(color: hailColor, shape: BoxShape.circle)),
        const SizedBox(width: 4),
        Text('Hail', style: text),
        const SizedBox(width: 8),
        Text('light → heavy', style: text?.copyWith(color: Theme.of(context).colorScheme.outline)),
      ]),
    );
  }
}
