import 'package:material_ui/material_ui.dart';

import '../api/models.dart';
import '../api/server_api.dart';
import '../state/app_state.dart';
import 'format.dart';

class WeatherScreen extends StatefulWidget {
  const WeatherScreen(this.app, {super.key});
  final AppState app;

  @override
  State<WeatherScreen> createState() => _WeatherScreenState();
}

class _WeatherScreenState extends State<WeatherScreen> {
  FromServer<WeatherReport>? report;
  String? error;
  bool loading = false;
  String? shownKey;

  @override
  void initState() {
    super.initState();
    widget.app.addListener(_placeChanged);
    _placeChanged();
  }

  @override
  void dispose() {
    widget.app.removeListener(_placeChanged);
    super.dispose();
  }

  void _placeChanged() {
    final p = widget.app.selectedPlace;
    if (p?.key != shownKey) {
      shownKey = p?.key;
      report = null;
      load();
    }
  }

  Future<void> load() async {
    final place = widget.app.selectedPlace;
    if (place == null) return;
    setState(() { loading = true; error = null; });
    try {
      final r = await widget.app.fromAnyServer((api) => api.weather(place.lat, place.lon));
      if (mounted && place.key == widget.app.selectedPlace?.key) setState(() => report = r);
    } on ApiException catch (e) {
      if (mounted) setState(() => error = e.message);
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = widget.app;
    final place = app.selectedPlace;
    return Scaffold(
      appBar: AppBar(
        title: app.places.length < 2
            ? Text(place?.name ?? 'Weather')
            : DropdownButtonHideUnderline(
                child: DropdownButton<String>(
                  value: place?.key,
                  items: [for (final p in app.places) DropdownMenuItem(value: p.key, child: Text(p.name))],
                  onChanged: (k) => app.selectPlace(app.places.firstWhere((p) => p.key == k)),
                ),
              ),
        actions: [if (loading) const Padding(padding: EdgeInsets.all(16), child: SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2)))],
      ),
      body: place == null
          ? const _Empty('Add a place on the Places tab to see its weather.')
          : RefreshIndicator(
              onRefresh: load,
              child: ListView(padding: const EdgeInsets.all(12), children: [
                if (error != null) _Banner(icon: Icons.cloud_off, text: error!, error: true),
                if (report != null) ..._report(context, report!),
                if (report == null && error == null) const SizedBox(height: 200, child: Center(child: CircularProgressIndicator())),
              ]),
            ),
    );
  }

  List<Widget> _report(BuildContext context, FromServer<WeatherReport> from) {
    final r = from.value;
    final text = Theme.of(context).textTheme;
    final c = r.current;
    final hourly = r.hourly;
    final daily = r.daily;
    final rain = r.amounts('rain').fold<double>(0, (t, a) => t + a.inches);
    final snow = r.amounts('snow').fold<double>(0, (t, a) => t + a.inches);
    return [
      _Alerts(r.alerts, r.errors['alerts']),
      if (r.stale) const _Banner(icon: Icons.history, text: 'Some of this is from a saved copy. The weather service didn\'t answer just now.'),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: c == null
              ? Text('Current conditions aren\'t available: ${r.errors['current'] ?? 'unknown reason'}')
              : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(r.city, style: text.titleMedium),
                  Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                    Text(deg(c.temperature), style: text.displayLarge),
                    const SizedBox(width: 12),
                    Expanded(child: Padding(padding: const EdgeInsets.only(bottom: 12), child: Text(c.conditions, style: text.titleLarge))),
                  ]),
                  if (c.feelsLike != null && c.feelsLike != c.temperature) Text('Feels like ${deg(c.feelsLike)}'),
                  const SizedBox(height: 8),
                  Wrap(spacing: 16, runSpacing: 4, children: [
                    if (c.windMph != null) Text('Wind ${compass(c.windDirection)} ${c.windMph} mph${c.gustMph != null ? ', gusts ${c.gustMph}' : ''}'),
                    if (c.humidity != null) Text('Humidity ${c.humidity}%'),
                    if (c.pressure != null) Text('Pressure ${c.pressure} in'),
                    if (c.visibility != null) Text('Visibility ${c.visibility} mi'),
                  ]),
                  const SizedBox(height: 8),
                  Text('${c.stationName}, ${ago(c.observedAt)}', style: text.bodySmall),
                ]),
        ),
      ),
      if (rain > 0 || snow > 0)
        Card(
          child: ListTile(
            leading: Icon(snow > 0 ? Icons.ac_unit : Icons.water_drop),
            title: Text([if (rain > 0) 'Rain ${rain.toStringAsFixed(2)} in', if (snow > 0) 'Snow ${snow.toStringAsFixed(1)} in'].join(' · ')),
            subtitle: const Text('Expected over the next few days'),
          ),
        ),
      _Section('Next 24 hours'),
      if (hourly == null)
        Text('Hourly forecast isn\'t available: ${r.errors['hourly'] ?? ''}')
      else
        SizedBox(
          height: 128,
          child: ListView(scrollDirection: Axis.horizontal, children: [
            for (final h in hourly.take(24))
              SizedBox(
                width: 72,
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Column(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                      Text(hourLabel(h.time), style: text.bodySmall),
                      Text(deg(h.temperature), style: text.titleMedium),
                      Icon(_icon(h.conditions, h.daytime), size: 20),
                      Text('${h.precipChance}%', style: text.bodySmall?.copyWith(color: h.precipChance >= 30 ? Colors.blue : null)),
                    ]),
                  ),
                ),
              ),
          ]),
        ),
      _Section('7 days'),
      if (daily == null)
        Text('The 7-day forecast isn\'t available: ${r.errors['daily'] ?? ''}')
      else
        Card(
          child: Column(children: [
            for (final d in daily)
              ExpansionTile(
                leading: Icon(_icon(d.conditions, d.daytime)),
                title: Text(d.name),
                subtitle: Text('${d.conditions}${d.precipChance > 0 ? ' · ${d.precipChance}%' : ''}'),
                trailing: Text(deg(d.temperature), style: text.titleMedium),
                childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                children: [Text(d.details)],
              ),
          ]),
        ),
      Padding(
        padding: const EdgeInsets.all(12),
        child: Text('From ${from.server.label} · National Weather Service', style: text.bodySmall, textAlign: TextAlign.center),
      ),
    ];
  }
}

IconData _icon(String conditions, bool daytime) {
  final c = conditions.toLowerCase();
  if (c.contains('thunder')) return Icons.thunderstorm;
  if (c.contains('snow') || c.contains('flurr') || c.contains('sleet') || c.contains('ice')) return Icons.ac_unit;
  if (c.contains('rain') || c.contains('shower') || c.contains('drizzle')) return Icons.water_drop;
  if (c.contains('fog') || c.contains('haze') || c.contains('smoke')) return Icons.foggy;
  if (c.contains('wind')) return Icons.air;
  if (c.contains('cloud') || c.contains('overcast')) return daytime ? Icons.wb_cloudy : Icons.cloud;
  return daytime ? Icons.wb_sunny : Icons.nightlight_round;
}

/// Alerts, with the important distinction the server makes: null = couldn't check, [] = none.
class _Alerts extends StatelessWidget {
  const _Alerts(this.alerts, this.error);
  final List<WeatherAlert>? alerts;
  final String? error;

  @override
  Widget build(BuildContext context) {
    final list = alerts;
    if (list == null) {
      return _Banner(
          icon: Icons.report_problem,
          error: true,
          text: 'Couldn\'t check for weather alerts right now${error != null ? ' ($error)' : ''}. '
              'This does NOT mean there are none.');
    }
    if (list.isEmpty) return const SizedBox.shrink();
    final colors = Theme.of(context).colorScheme;
    return Column(children: [
      for (final a in list)
        Card(
          color: a.severe ? colors.errorContainer : colors.tertiaryContainer,
          child: ExpansionTile(
            leading: Icon(Icons.warning, color: a.severe ? colors.error : colors.tertiary),
            title: Text(a.event, style: const TextStyle(fontWeight: FontWeight.bold)),
            subtitle: Text([if (a.ends != null) 'Until ${dayTimeLabel(a.ends)}', a.severity].join(' · ')),
            childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            expandedCrossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (a.headline != null) Text(a.headline!, style: const TextStyle(fontWeight: FontWeight.w600)),
              if (a.instruction != null) ...[const SizedBox(height: 8), Text(a.instruction!)],
              if (a.description != null) ...[const SizedBox(height: 8), Text(a.description!)],
              if (a.area != null) ...[const SizedBox(height: 8), Text('Area: ${a.area}', style: Theme.of(context).textTheme.bodySmall)],
            ],
          ),
        ),
    ]);
  }
}

class _Banner extends StatelessWidget {
  const _Banner({required this.icon, required this.text, this.error = false});
  final IconData icon;
  final String text;
  final bool error;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Card(
      color: error ? colors.errorContainer : colors.surfaceContainerHighest,
      child: ListTile(leading: Icon(icon, color: error ? colors.error : null), title: Text(text)),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section(this.title);
  final String title;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 16, 4, 8),
        child: Text(title, style: Theme.of(context).textTheme.titleMedium),
      );
}

class _Empty extends StatelessWidget {
  const _Empty(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Center(child: Padding(padding: const EdgeInsets.all(32), child: Text(text, textAlign: TextAlign.center)));
}
