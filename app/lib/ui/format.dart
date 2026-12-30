import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

String ago(DateTime? t) {
  if (t == null) return 'never';
  final d = DateTime.now().difference(t);
  if (d.inSeconds < 90) return 'just now';
  if (d.inMinutes < 90) return '${d.inMinutes} min ago';
  if (d.inHours < 36) return '${d.inHours} h ago';
  return DateFormat.MMMd().format(t);
}

String hourLabel(DateTime? t) => t == null ? '' : DateFormat.j().format(t);
String timeLabel(DateTime? t) => t == null ? '' : DateFormat.jm().format(t);
String dayTimeLabel(DateTime? t) => t == null ? '' : DateFormat('EEE h:mm a').format(t);

String compass(num? degrees) {
  if (degrees == null) return '';
  const points = ['N', 'NE', 'E', 'SE', 'S', 'SW', 'W', 'NW'];
  return points[((degrees % 360) / 45).round() % 8];
}

String deg(int? f) => f == null ? '--' : '$f°';

Future<bool> confirm(BuildContext context, String title, String message) async =>
    await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('OK')),
        ],
      ),
    ) ??
    false;

void showMessage(BuildContext context, String message) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
