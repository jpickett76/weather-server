import 'package:material_ui/material_ui.dart';

import '../api/models.dart';
import '../api/server_api.dart';
import '../state/app_state.dart';
import 'forecast_widgets.dart';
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
    final days = r.daily == null ? null : DaySummary.fromPeriods(r.daily!);
    final daytime = hourly?.firstOrNull?.daytime ?? true;
    final rain = r.amounts('rain').fold<double>(0, (t, a) => t + a.inches);
    final snow = r.amounts('snow').fold<double>(0, (t, a) => t + a.inches);
    return [
      _Alerts(r.alerts, r.errors['alerts']),
      if (r.stale) const _Banner(icon: Icons.history, text: 'Some of this is from a saved copy. The weather service didn\'t answer just now.'),
      if (c != null)
        NowPanel(city: r.city, now: c, today: days?.firstOrNull, daytime: daytime)
      else
        _Banner(icon: Icons.cloud_off, text: 'Current conditions aren\'t available: ${r.errors['current'] ?? 'unknown reason'}'),
      if (rain > 0 || snow > 0)
        Card(
          margin: const EdgeInsets.only(top: 12),
          child: ListTile(
            leading: Icon(snow > 0 ? Icons.ac_unit : Icons.water_drop, color: snow > 0 ? const Color(0xFF81D4FA) : const Color(0xFF42A5F5)),
            title: Text([if (rain > 0) 'Rain ${rain.toStringAsFixed(2)} in', if (snow > 0) 'Snow ${snow.toStringAsFixed(1)} in'].join(' · ')),
            subtitle: const Text('Expected over the next few days'),
          ),
        ),
      const _Section('Hourly'),
      if (hourly == null) Text('The hourly forecast isn\'t available: ${r.errors['hourly'] ?? ''}') else HourlyStrip(hourly),
      _Section(r.outlook.isEmpty ? '7 days' : 'Next 2 weeks'),
      if (days == null)
        Text('The 7-day forecast isn\'t available: ${r.errors['daily'] ?? ''}')
      else
        DayStrip(days, outlook: r.outlook),
      Padding(
        padding: const EdgeInsets.all(12),
        child: Text('From ${from.server.label} · National Weather Service', style: text.bodySmall, textAlign: TextAlign.center),
      ),
    ];
  }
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
