import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'models.dart';
import 'presets.dart';
import 'store.dart';
import 'ui_helpers.dart';

class AgentsScreen extends StatefulWidget {
  const AgentsScreen({super.key, required this.store});
  final AppStore store;
  @override
  State<AgentsScreen> createState() => _AgentsScreenState();
}

class _AgentsScreenState extends State<AgentsScreen> {
  AppStore get store => widget.store;

  @override
  Widget build(BuildContext context) {
    final l = L10n(store.language);
    return Scaffold(
      appBar: AppBar(title: Text(l.t('agents'))),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _edit(null),
        icon: const Icon(Icons.add),
        label: const Text('New agent'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: store.agents
            .map((a) => Card(
                  child: ListTile(
                    leading: CircleAvatar(child: Text(a.emoji)),
                    title: Text(a.name),
                    subtitle: Text(
                        '${a.codingMode ? 'Coding agent' : 'Chat agent'} · '
                        '${store.providerById(a.providerId)?.name ?? 'any provider'}'
                        '${a.model.isNotEmpty ? ' · ${a.model}' : ''}\n'
                        '${a.systemPrompt}',
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis),
                    isThreeLine: true,
                    trailing: const Icon(Icons.edit_outlined),
                    onTap: () => _edit(a),
                  ),
                ))
            .toList(),
      ),
    );
  }

  Future<void> _edit(AgentPersona? existing) async {
    final agent = existing ??
        AgentPersona(
            id: newId(), name: 'New agent', emoji: '🤖', systemPrompt: '');
    final name = TextEditingController(text: agent.name);
    final emoji = TextEditingController(text: agent.emoji);
    final prompt = TextEditingController(text: agent.systemPrompt);
    final model = TextEditingController(text: agent.model);
    var coding = agent.codingMode;
    var tools = agent.toolsEnabled;
    String? providerId = agent.providerId;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setLocal) => AlertDialog(
          title: Text(existing == null ? 'New agent' : 'Edit agent'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Row(children: [
                SizedBox(
                    width: 64,
                    child: TextField(
                        controller: emoji,
                        decoration: const InputDecoration(labelText: 'Emoji'))),
                const SizedBox(width: 10),
                Expanded(
                    child: TextField(
                        controller: name,
                        decoration: const InputDecoration(labelText: 'Name'))),
              ]),
              TextField(
                  controller: prompt,
                  maxLines: 4,
                  decoration:
                      const InputDecoration(labelText: 'System prompt')),
              DropdownButtonFormField<String?>(
                initialValue: providerId,
                decoration: const InputDecoration(labelText: 'Provider'),
                items: [
                  const DropdownMenuItem(
                      value: null, child: Text('First available')),
                  ...store.providers.map((p) =>
                      DropdownMenuItem(value: p.id, child: Text(p.name))),
                ],
                onChanged: (v) => setLocal(() => providerId = v),
              ),
              TextField(
                  controller: model,
                  decoration: const InputDecoration(
                      labelText: 'Model (empty = provider default)')),
              SwitchListTile(
                title: const Text('Coding mode (folder workspace)'),
                value: coding,
                onChanged: (v) => setLocal(() => coding = v),
              ),
              SwitchListTile(
                title: const Text('Tools enabled'),
                value: tools,
                onChanged: (v) => setLocal(() => tools = v),
              ),
            ]),
          ),
          actions: [
            if (existing != null)
              TextButton(
                onPressed: () async {
                  store.agents.remove(existing);
                  await store.save();
                  if (context.mounted) Navigator.pop(context, false);
                },
                child: const Text('Delete'),
              ),
            TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Cancel')),
            FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Save')),
          ],
        ),
      ),
    );
    if (ok != true) {
      setState(() {});
      return;
    }
    agent
      ..name = name.text.trim()
      ..emoji = emoji.text.trim().isEmpty ? '🤖' : emoji.text.trim()
      ..systemPrompt = prompt.text
      ..model = model.text.trim()
      ..codingMode = coding
      ..toolsEnabled = tools
      ..providerId = providerId;
    if (existing == null) store.agents.add(agent);
    await store.save();
    setState(() {});
  }
}

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, required this.store});
  final AppStore store;
  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  AppStore get store => widget.store;

  @override
  Widget build(BuildContext context) {
    final l = L10n(store.language);
    final totalCost = store.usage.fold<double>(0, (a, u) => a + u.costUsd);
    final totalTokens = store.usage
        .fold<int>(0, (a, u) => a + u.inputTokens + u.outputTokens);
    return Scaffold(
      appBar: AppBar(title: Text(l.t('settings'))),
      body: ListView(padding: const EdgeInsets.all(12), children: [
        ListTile(
          title: Text(l.t('providers'),
              style: const TextStyle(fontWeight: FontWeight.bold)),
          subtitle: const Text(
              'Any third-party API. Keys stay in secure storage on this phone.'),
          trailing: FilledButton.tonal(
              onPressed: _addProvider, child: Text(l.t('addProvider'))),
        ),
        ...store.providers.map((p) => Card(
              child: ListTile(
                leading: const Icon(Icons.cloud_outlined, color: Brand.violet),
                title: Text(p.name),
                subtitle: Text(
                    '${p.kind.label} · ${p.baseUrl}\nModel: ${p.defaultModel.isEmpty ? '(set one)' : p.defaultModel}'),
                isThreeLine: true,
                trailing: const Icon(Icons.edit_outlined),
                onTap: () => _editProvider(p),
              ),
            )),
        const Divider(),
        ListTile(
          leading: const Icon(Icons.bar_chart),
          title: Text(l.t('usage')),
          subtitle: Text(
              '$totalTokens tokens · \$${totalCost.toStringAsFixed(4)} estimated'),
          onTap: () => Navigator.push(context,
              MaterialPageRoute(builder: (_) => UsageScreen(store: store))),
        ),
        ListTile(
          leading: const Icon(Icons.note_alt_outlined),
          title: Text(l.t('notesTasks')),
          onTap: () => Navigator.push(
              context,
              MaterialPageRoute(
                  builder: (_) => NotesTasksScreen(store: store))),
        ),
        ListTile(
          leading: const Icon(Icons.history),
          title: Text(l.t('activity')),
          subtitle: Text('${store.activity.length} entries'),
          onTap: () => Navigator.push(context,
              MaterialPageRoute(builder: (_) => ActivityScreen(store: store))),
        ),
        const Divider(),
        ListTile(
          title: const Text('Theme'),
          trailing: DropdownButton<String>(
            value: store.themeMode,
            items: const [
              DropdownMenuItem(value: 'dark', child: Text('Dark')),
              DropdownMenuItem(value: 'light', child: Text('Light')),
              DropdownMenuItem(value: 'system', child: Text('System')),
            ],
            onChanged: (v) async {
              store.themeMode = v ?? 'dark';
              await store.save();
              setState(() {});
            },
          ),
        ),
        ListTile(
          title: const Text('Language / ভাষা'),
          trailing: DropdownButton<String>(
            value: store.language,
            items: const [
              DropdownMenuItem(value: 'en', child: Text('English')),
              DropdownMenuItem(value: 'bn', child: Text('বাংলা')),
            ],
            onChanged: (v) async {
              store.language = v ?? 'en';
              await store.save();
              setState(() {});
            },
          ),
        ),
        ListTile(
          title: const Text('Web search API URL (optional)'),
          subtitle: Text(store.searchApiUrl.isEmpty
              ? 'Use {query} placeholder; enables the web_search tool'
              : store.searchApiUrl),
          trailing: const Icon(Icons.edit_outlined),
          onTap: () async {
            final v = await _textDialog(
                'Search API URL', store.searchApiUrl,
                hint: 'https://api.example.com/search?q={query}');
            if (v != null) {
              store.searchApiUrl = v;
              await store.save();
              setState(() {});
            }
          },
        ),
        ListTile(
          title: const Text('pkg index URL'),
          subtitle: Text(store.pkgIndexUrl),
          trailing: const Icon(Icons.edit_outlined),
          onTap: () async {
            final v = await _textDialog('pkg index URL', store.pkgIndexUrl);
            if (v != null && v.isNotEmpty) {
              store.pkgIndexUrl = v;
              await store.save();
              setState(() {});
            }
          },
        ),
        const Divider(),
        ListTile(
          leading: const Icon(Icons.upload_file),
          title: const Text('Export chats + settings'),
          subtitle: const Text('API keys are never included.'),
          onTap: () {
            Clipboard.setData(ClipboardData(text: store.exportJson()));
            ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                content: Text('Export copied to clipboard (no keys).')));
          },
        ),
        ListTile(
          leading: const Icon(Icons.download),
          title: const Text('Import'),
          onTap: () async {
            final messenger = ScaffoldMessenger.of(context);
            final v = await _textDialog('Paste export JSON', '');
            if (v == null || v.isEmpty) return;
            try {
              store.importJson(v);
              messenger.showSnackBar(
                  const SnackBar(content: Text('Imported.')));
              setState(() {});
            } catch (e) {
              messenger.showSnackBar(
                  SnackBar(content: Text('Import failed: $e')));
            }
          },
        ),
        const ListTile(
          leading: Icon(Icons.info_outline),
          title: Text('PocketAgent 1.0.0'),
          subtitle: Text(
              'Phone coding agent · any AI API · folder workspace · '
              'connectors · in-app CLI. No backend, no account, no telemetry.'),
        ),
      ]),
    );
  }

  Future<String?> _textDialog(String title, String initial,
      {String? hint}) async {
    final ctrl = TextEditingController(text: initial);
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: ctrl,
          maxLines: 4,
          decoration: InputDecoration(hintText: hint),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Save')),
        ],
      ),
    );
    return ok == true ? ctrl.text.trim() : null;
  }

  Future<void> _addProvider() async {
    final preset = await showModalBottomSheet<ProviderPreset>(
      context: context,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            const ListTile(title: Text('Choose a provider preset')),
            ...providerPresets.map((p) => ListTile(
                  leading: const Icon(Icons.cloud_outlined),
                  title: Text(p.name),
                  subtitle: Text(p.notes),
                  onTap: () => Navigator.pop(context, p),
                )),
          ],
        ),
      ),
    );
    if (preset == null) return;
    final profile = ProviderProfile(
      id: newId(),
      name: preset.name,
      kind: preset.kind,
      baseUrl: preset.baseUrl,
      defaultModel:
          preset.exampleModels.isEmpty ? '' : preset.exampleModels.first,
      presetId: preset.id,
    );
    await _editProvider(profile, isNew: true);
  }

  Future<void> _editProvider(ProviderProfile p, {bool isNew = false}) async {
    final name = TextEditingController(text: p.name);
    final base = TextEditingController(text: p.baseUrl);
    final model = TextEditingController(text: p.defaultModel);
    final key = TextEditingController(text: store.keyFor(p.id));
    final headers = TextEditingController(
        text: p.customHeaders.entries.map((e) => '${e.key}: ${e.value}').join('\n'));
    final inPrice =
        TextEditingController(text: p.inputPricePerM.toString());
    final outPrice =
        TextEditingController(text: p.outputPricePerM.toString());
    var kind = p.kind;
    var status = '';
    List<String> fetchedModels = [];
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setLocal) => AlertDialog(
          title: Text(isNew ? 'Add provider' : 'Edit provider'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(
                  controller: name,
                  decoration: const InputDecoration(labelText: 'Name')),
              DropdownButtonFormField<ApiKind>(
                initialValue: kind,
                decoration: const InputDecoration(labelText: 'API type'),
                items: ApiKind.values
                    .map((k) =>
                        DropdownMenuItem(value: k, child: Text(k.label)))
                    .toList(),
                onChanged: (v) => setLocal(() => kind = v ?? kind),
              ),
              TextField(
                  controller: base,
                  decoration: const InputDecoration(
                      labelText: 'Base URL',
                      hintText: 'https://api.example.com/v1')),
              TextField(
                controller: key,
                obscureText: true,
                decoration: const InputDecoration(
                    labelText: 'API key (stored on-device only)'),
              ),
              Row(children: [
                Expanded(
                  child: TextField(
                      controller: model,
                      decoration: const InputDecoration(
                          labelText: 'Model (any name)')),
                ),
                IconButton(
                  icon: const Icon(Icons.list),
                  tooltip: 'Fetch model list',
                  onPressed: () async {
                    final draft = p.copy()
                      ..baseUrl = base.text.trim()
                      ..kind = kind;
                    try {
                      fetchedModels =
                          await store.api.fetchModels(draft, key.text.trim());
                      setLocal(() =>
                          status = '${fetchedModels.length} models found. '
                              'Tap one below or type any model name.');
                    } catch (e) {
                      setLocal(() => status = 'Model fetch failed: $e');
                    }
                  },
                ),
              ]),
              if (fetchedModels.isNotEmpty)
                SizedBox(
                  height: 140,
                  child: ListView(
                    children: fetchedModels
                        .map((m) => ListTile(
                              dense: true,
                              title: Text(m,
                                  style: const TextStyle(fontSize: 12)),
                              onTap: () => setLocal(() => model.text = m),
                            ))
                        .toList(),
                  ),
                ),
              TextField(
                  controller: headers,
                  maxLines: 2,
                  decoration: const InputDecoration(
                      labelText: 'Custom headers (one "Name: value" per line)')),
              Row(children: [
                Expanded(
                    child: TextField(
                        controller: inPrice,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                            labelText: 'Input USD/1M tokens'))),
                const SizedBox(width: 10),
                Expanded(
                    child: TextField(
                        controller: outPrice,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                            labelText: 'Output USD/1M tokens'))),
              ]),
              if (status.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(status, style: const TextStyle(fontSize: 12)),
                ),
              TextButton.icon(
                icon: const Icon(Icons.wifi_tethering),
                label: const Text('Test connection'),
                onPressed: () async {
                  final draft = p.copy()
                    ..baseUrl = base.text.trim()
                    ..kind = kind
                    ..defaultModel = model.text.trim();
                  setLocal(() => status = 'Testing…');
                  try {
                    final result = await store.api.testConnection(
                        draft, key.text.trim(), model.text.trim());
                    setLocal(() => status = result);
                  } catch (e) {
                    setLocal(() => status = 'Failed: $e');
                  }
                },
              ),
            ]),
          ),
          actions: [
            if (!isNew)
              TextButton(
                onPressed: () async {
                  store.providers.remove(p);
                  await store.setKey(p.id, '');
                  await store.save();
                  if (context.mounted) Navigator.pop(context, false);
                },
                child: const Text('Delete'),
              ),
            TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Cancel')),
            FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Save')),
          ],
        ),
      ),
    );
    if (ok != true) {
      setState(() {});
      return;
    }
    p
      ..name = name.text.trim()
      ..kind = kind
      ..baseUrl = base.text.trim()
      ..defaultModel = model.text.trim()
      ..inputPricePerM = double.tryParse(inPrice.text) ?? 0
      ..outputPricePerM = double.tryParse(outPrice.text) ?? 0
      ..customHeaders = {
        for (final line in headers.text.split('\n'))
          if (line.contains(':'))
            line.split(':').first.trim():
                line.substring(line.indexOf(':') + 1).trim(),
      };
    if (isNew) store.providers.add(p);
    await store.setKey(p.id, key.text.trim());
    await store.save();
    setState(() {});
  }
}

class UsageScreen extends StatelessWidget {
  const UsageScreen({super.key, required this.store});
  final AppStore store;

  @override
  Widget build(BuildContext context) {
    final byProvider = <String, ({int tokens, double cost})>{};
    for (final u in store.usage) {
      final prev = byProvider[u.providerName] ?? (tokens: 0, cost: 0.0);
      byProvider[u.providerName] = (
        tokens: prev.tokens + u.inputTokens + u.outputTokens,
        cost: prev.cost + u.costUsd,
      );
    }
    final maxTokens = byProvider.values
        .fold<int>(1, (a, v) => v.tokens > a ? v.tokens : a);
    return Scaffold(
      appBar: AppBar(title: const Text('Usage & cost')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        if (byProvider.isEmpty)
          const Text('No usage yet. Send a message to an agent.'),
        ...byProvider.entries.map((e) => Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                        '${e.key} · ${e.value.tokens} tokens · '
                        '\$${e.value.cost.toStringAsFixed(4)}'),
                    const SizedBox(height: 4),
                    LinearProgressIndicator(
                        value: e.value.tokens / maxTokens, minHeight: 10),
                  ]),
            )),
        const Divider(),
        ...store.usage.take(50).map((u) => ListTile(
              dense: true,
              title: Text('${u.providerName} · ${u.model}'),
              subtitle: Text(
                  '${u.at.toLocal()} · ${u.inputTokens}→${u.outputTokens} tok · '
                  '\$${u.costUsd.toStringAsFixed(5)}'),
            )),
      ]),
    );
  }
}

class NotesTasksScreen extends StatefulWidget {
  const NotesTasksScreen({super.key, required this.store});
  final AppStore store;
  @override
  State<NotesTasksScreen> createState() => _NotesTasksScreenState();
}

class _NotesTasksScreenState extends State<NotesTasksScreen> {
  AppStore get store => widget.store;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Notes & tasks')),
      body: ListView(padding: const EdgeInsets.all(12), children: [
        const ListTile(
            title: Text('Tasks',
                style: TextStyle(fontWeight: FontWeight.bold))),
        ...store.tasks.map((t) => CheckboxListTile(
              title: Text(t.title,
                  style: TextStyle(
                      decoration:
                          t.done ? TextDecoration.lineThrough : null)),
              value: t.done,
              onChanged: (v) async {
                t.done = v ?? false;
                await store.save();
                setState(() {});
              },
            )),
        const ListTile(
            title: Text('Notes',
                style: TextStyle(fontWeight: FontWeight.bold))),
        ...store.notes.map((n) => Card(
              child: ListTile(title: Text(n.title), subtitle: Text(n.body)),
            )),
        if (store.notes.isEmpty && store.tasks.isEmpty)
          const Text('Ask an agent to save a note or task with tools.'),
      ]),
    );
  }
}

class ActivityScreen extends StatelessWidget {
  const ActivityScreen({super.key, required this.store});
  final AppStore store;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Activity log')),
      body: store.activity.isEmpty
          ? const Center(child: Text('No activity yet.'))
          : ListView.builder(
              itemCount: store.activity.length,
              itemBuilder: (context, i) {
                final a = store.activity[i];
                return ListTile(
                  dense: true,
                  leading: const Icon(Icons.bolt_outlined, size: 18),
                  title: Text(a.action,
                      style: const TextStyle(fontFamily: 'monospace')),
                  subtitle: Text('${a.at.toLocal()} · ${a.detail}'),
                );
              },
            ),
    );
  }
}
