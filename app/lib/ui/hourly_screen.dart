import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../api/models.dart';
import '../state/app_state.dart';
import '../state/weather_feed.dart';
import 'forecast_widgets.dart';
import 'format.dart';
import 'weather_screen.dart' show PlacePicker;

/// Every hour the Weather Service forecasts (about 6½ days), grouped by day.
class HourlyScreen extends StatelessWidget {
  const HourlyScreen(this.app, this.feed, {super.key});
  final AppState app;
  final WeatherFeed feed;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([app, feed]),
      builder: (context, _) {
        final hours = feed.report?.value.hourly;
        return Scaffold(
          appBar: AppBar(title: PlacePicker(app)),
          body: app.selectedPlace == null
              ? const Center(child: Text('Add a place on the Places tab first.'))
              : hours == null
                  ? Center(
                      child: feed.loading
                          ? const CircularProgressIndicator()
                          : Text(feed.error ?? feed.report?.value.errors['hourly'] ?? 'The hourly forecast isn\'t available.'),
                    )
                  : RefreshIndicator(onRefresh: feed.load, child: _HourList(hours)),
        );
      },
    );
  }
}

class _HourList extends StatefulWidget {
  const _HourList(this.hours);
  final List<HourForecast> hours;

  @override
  State<_HourList> createState() => _HourListState();
}

class _HourListState extends State<_HourList> {
  HourlyMetric metric = HourlyMetric.temperature;

  @override
  Widget build(BuildContext context) {
    final hours = widget.hours;
    final text = Theme.of(context).textTheme;
    final last = hours.lastOrNull?.time;
    // Group into days by local date.
    final days = <DateTime, List<HourForecast>>{};
    for (final h in hours) {
      final t = h.time;
      if (t == null) continue;
      days.putIfAbsent(DateTime(t.year, t.month, t.day), () => []).add(h);
    }
    return CustomScrollView(slivers: [
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Swipe through all ${hours.length} hours${last == null ? '' : ', to ${DateFormat('EEEE h a').format(last)}'}',
                style: text.bodySmall),
            const SizedBox(height: 8),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(children: [
                for (final m in HourlyMetric.values)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(label: Text(m.label), selected: m == metric, onSelected: (_) => setState(() => metric = m)),
                  ),
              ]),
            ),
            HourlyStrip(hours, limit: hours.length, metric: metric),
          ]),
        ),
      ),
      for (final MapEntry(key: day, value: list) in days.entries) ...[
        SliverPersistentHeader(pinned: true, delegate: _DayHeader(day)),
        SliverList.separated(
          itemCount: list.length,
          separatorBuilder: (_, _) => const Divider(height: 1, indent: 16, endIndent: 16),
          itemBuilder: (context, i) => _HourRow(list[i]),
        ),
      ],
      const SliverToBoxAdapter(child: SizedBox(height: 24)),
    ]);
  }
}

class _HourRow extends StatelessWidget {
  const _HourRow(this.h);
  final HourForecast h;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final colors = Theme.of(context).colorScheme;
    final wet = h.precipChance >= 20;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(children: [
        SizedBox(width: 56, child: Text(hourLabel(h.time), style: text.titleSmall)),
        WeatherIcon(h.conditions, daytime: h.daytime, size: 28),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(h.conditions, style: text.bodyMedium, maxLines: 2, overflow: TextOverflow.ellipsis),
            Text(
              [
                if (h.wind.isNotEmpty) 'Wind ${h.wind}',
                if (h.gustMph != null) 'gusts ${h.gustMph}',
                if (h.humidity != null) '${h.humidity}% humidity',
              ].join(' · '),
              style: text.bodySmall?.copyWith(color: colors.outline),
            ),
          ]),
        ),
        SizedBox(
          width: 52,
          child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
            Icon(Icons.water_drop, size: 14, color: wet ? const Color(0xFF42A5F5) : colors.outlineVariant),
            Text('${h.precipChance}%', style: text.bodySmall?.copyWith(color: wet ? const Color(0xFF1E88E5) : colors.outline)),
          ]),
        ),
        SizedBox(
          width: 56,
          child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text(deg(h.temperature), style: text.titleLarge?.copyWith(fontWeight: FontWeight.w600)),
            if (h.feelsLike != null && h.feelsLike != h.temperature)
              Text('feels ${deg(h.feelsLike)}', style: text.bodySmall?.copyWith(color: colors.outline)),
          ]),
        ),
      ]),
    );
  }
}

class _DayHeader extends SliverPersistentHeaderDelegate {
  _DayHeader(this.day);
  final DateTime day;

  @override
  double get minExtent => 40;
  @override
  double get maxExtent => 40;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final label = day == today
        ? 'Today'
        : day == today.add(const Duration(days: 1))
            ? 'Tomorrow'
            : DateFormat.EEEE().format(day);
    return Container(
      color: Theme.of(context).colorScheme.surfaceContainer,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      alignment: Alignment.centerLeft,
      child: Text('$label, ${DateFormat.MMMMd().format(day)}', style: Theme.of(context).textTheme.titleSmall),
    );
  }

  @override
  bool shouldRebuild(_DayHeader old) => old.day != day;
}
