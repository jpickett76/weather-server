import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../api/server_api.dart';
import '../state/app_state.dart';
import 'format.dart';

String get thisPlatform => kIsWeb
    ? 'web'
    : defaultTargetPlatform == TargetPlatform.iOS
        ? 'ios'
        : 'android';

class ServersScreen extends StatelessWidget {
  const ServersScreen(this.app, {super.key});
  final AppState app;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: app,
      builder: (context, _) => Scaffold(
        appBar: AppBar(title: const Text('Servers'), actions: [
          IconButton(
            tooltip: 'Check again',
            icon: const Icon(Icons.refresh),
            onPressed: () => Future.wait([app.checkServers(), app.loadDevices()]),
          ),
        ]),
        floatingActionButton: FloatingActionButton.extended(
          icon: const Icon(Icons.add),
          label: const Text('Add server'),
          onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => AddServerScreen(app))),
        ),
        body: ListView(padding: const EdgeInsets.only(bottom: 88), children: [
          Card(
            margin: const EdgeInsets.fromLTRB(12, 8, 12, 4),
            child: ListTile(
              leading: const Icon(Icons.smartphone),
              title: Text(app.deviceName ?? 'This phone has no name'),
              subtitle: const Text('The name the people running your servers see for this phone'),
              trailing: TextButton(onPressed: () => _rename(context), child: const Text('Rename')),
            ),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Text('The app uses whichever server answers. With servers in two places, '
                'alerts keep coming if one loses power, and you still get each alert only once.'),
          ),
          for (final s in app.servers) _ServerTile(app, s),
        ]),
      ),
    );
  }
}

extension on ServersScreen {
  Future<void> _rename(BuildContext context) async {
    final controller = TextEditingController(text: app.deviceName ?? '');
    final name = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Name this phone'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 80,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(hintText: 'Jon\'s iPhone'),
          onSubmitted: (v) => Navigator.pop(c, v),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, controller.text), child: const Text('Save')),
        ],
      ),
    );
    if (name == null || name.trim().isEmpty) return;
    final failed = await app.renameDevice(name);
    if (context.mounted && failed.isNotEmpty) {
      showMessage(context, 'Renamed, but ${failed.map((s) => s.label).join(', ')} didn\'t answer. Try again later.');
    }
  }
}

class _ServerTile extends StatelessWidget {
  const _ServerTile(this.app, this.server);
  final AppState app;
  final ServerEntry server;

  @override
  Widget build(BuildContext context) {
    final h = app.health[server.url];
    final syncError = app.syncErrors[server.url];
    final device = app.devices[server.url];
    final invite = device == null || !device.hasInvite
        ? null
        : 'Joined with the ${device.inviteLabel == null ? 'invite' : '"${device.inviteLabel}"'} code'
            '${device.inviteMax == null ? '' : ' · ${device.inviteUsed} of ${device.inviteMax} phones'}';
    final colors = Theme.of(context).colorScheme;
    final (icon, color, line) = switch (h) {
      null => (Icons.help_outline, colors.outline, 'Not checked yet'),
      ServerHealth(reachable: false) => (Icons.cloud_off, colors.error, 'Not answering: ${h.error}'),
      ServerHealth(status: final s?) when !s.pushEnabled => (Icons.check_circle_outline, colors.primary, 'Working. Push alerts aren\'t set up on this server'),
      ServerHealth(status: final s?) when !s.alertsOk => (Icons.warning_amber, colors.error, 'Answering, but its alert checks have stopped'),
      ServerHealth(status: final s?) => (Icons.check_circle, colors.primary, 'Working. Alerts checked ${ago(s.alertsLastCheckedAt)}'),
      ServerHealth() => (Icons.help_outline, colors.outline, 'Unknown'), // can't happen: answered with no status
    };
    return ListTile(
      leading: Icon(icon, color: color),
      title: Text(server.label),
      subtitle: Text([
        Uri.parse(server.url).host,
        line,
        ?invite,
        if (syncError != null) 'Places not copied yet: $syncError',
      ].join('\n')),
      isThreeLine: true,
      trailing: IconButton(
        tooltip: 'Remove',
        icon: const Icon(Icons.delete_outline),
        onPressed: () async {
          final ok = await confirm(context, 'Remove ${server.label}?',
              'This phone will stop using it and it will stop sending alerts here. You\'ll need a new invite code to add it again.');
          if (ok) await app.removeServer(server);
        },
      ),
    );
  }
}

class AddServerScreen extends StatefulWidget {
  const AddServerScreen(this.app, {super.key, this.firstRun = false});
  final AppState app;
  final bool firstRun;

  @override
  State<AddServerScreen> createState() => _AddServerScreenState();
}

class _AddServerScreenState extends State<AddServerScreen> {
  final address = TextEditingController();
  final invite = TextEditingController();
  final name = TextEditingController();
  bool busy = false;
  String? error;

  @override
  void initState() {
    super.initState();
    // The web app is normally served by a weather server, so start with that server's address.
    final here = Uri.base;
    if (kIsWeb && widget.firstRun && here.scheme == 'https') address.text = here.host;
  }

  Future<void> submit() async {
    setState(() { busy = true; error = null; });
    try {
      await widget.app.addServer(address.text, invite.text, platform: thisPlatform, deviceName: name.text.trim());
      if (mounted && !widget.firstRun) Navigator.pop(context);
    } on ApiException catch (e) {
      setState(() => error = e.message);
    } on ArgumentError catch (e) {
      setState(() => error = e.message.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.firstRun ? 'Welcome to Home Front' : 'Add a server')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        if (widget.firstRun) ...[
          Text('Ad-free weather from the National Weather Service, through a weather server you or someone you know runs.',
              style: Theme.of(context).textTheme.bodyLarge),
          const SizedBox(height: 8),
          const Text('Ask the person who runs it for the server address and an invite code.'),
          const SizedBox(height: 24),
        ],
        TextField(
          controller: address,
          decoration: const InputDecoration(labelText: 'Server address', hintText: 'weather.example.com', border: OutlineInputBorder()),
          keyboardType: TextInputType.url,
          autocorrect: false,
        ),
        const SizedBox(height: 16),
        TextField(
          controller: invite,
          decoration: const InputDecoration(labelText: 'Invite code', hintText: 'ABCD-EFGH-JKLM', border: OutlineInputBorder()),
          textCapitalization: TextCapitalization.characters,
          autocorrect: false,
        ),
        const SizedBox(height: 16),
        TextField(
          controller: name,
          decoration: const InputDecoration(
              labelText: 'Name for this phone (optional)', hintText: 'Jon\'s iPhone', border: OutlineInputBorder()),
        ),
        const SizedBox(height: 24),
        if (error != null) ...[
          Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          const SizedBox(height: 16),
        ],
        FilledButton(
          onPressed: busy ? null : submit,
          child: busy ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2)) : const Text('Connect'),
        ),
        const SizedBox(height: 24),
        const Text('Don\'t rely on this as your only warning. Keep your phone\'s emergency alerts on.',
            style: TextStyle(fontStyle: FontStyle.italic)),
      ]),
    );
  }
}
