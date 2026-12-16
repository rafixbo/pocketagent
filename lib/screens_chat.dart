import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:image_picker/image_picker.dart';
import 'package:speech_to_text/speech_to_text.dart';

import 'api.dart';
import 'models.dart';
import 'store.dart';
import 'ui_helpers.dart';

class ChatsScreen extends StatefulWidget {
  const ChatsScreen({super.key, required this.store});
  final AppStore store;
  @override
  State<ChatsScreen> createState() => _ChatsScreenState();
}

class _ChatsScreenState extends State<ChatsScreen> {
  String _query = '';
  AppStore get store => widget.store;

  @override
  Widget build(BuildContext context) {
    final l = L10n(store.language);
    final chats = store.chats.where((c) {
      if (_query.isEmpty) return true;
      final q = _query.toLowerCase();
      return c.title.toLowerCase().contains(q) ||
          c.messages.any((m) => m.content.toLowerCase().contains(q));
    }).toList()
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return Scaffold(
      appBar: AppBar(title: Text(l.t('chats'))),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _newChat(context),
        icon: const Icon(Icons.add),
        label: Text(l.t('newChat')),
      ),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: SearchBar(
            hintText: 'Search chats…',
            leading: const Icon(Icons.search),
            onChanged: (v) => setState(() => _query = v),
          ),
        ),
        if (store.providers.isEmpty)
          Card(
            margin: const EdgeInsets.symmetric(horizontal: 12),
            child: ListTile(
              leading: const Icon(Icons.key, color: Brand.violet),
              title: const Text('Add any AI API to start'),
              subtitle: const Text(
                  'OpenAI, Claude, Gemini, OpenRouter, Groq, Ollama, or any '
                  'custom endpoint. Keys stay on this phone.'),
              trailing: const Icon(Icons.arrow_forward_ios, size: 16),
              onTap: () => DefaultTabController.of(context).animateTo(3),
            ),
          ),
        Expanded(
          child: chats.isEmpty
              ? const Center(
                  child: Text('No chats yet. Start one with an agent.'))
              : ListView.builder(
                  itemCount: chats.length,
                  itemBuilder: (context, i) {
                    final chat = chats[i];
                    final agent = store.agentById(chat.agentId);
                    return ListTile(
                      leading: CircleAvatar(child: Text(agent.emoji)),
                      title: Text(chat.title,
                          maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: Text(
                          '${agent.name} · ${chat.folder} · ${chat.messages.length} messages',
                          maxLines: 1),
                      trailing: PopupMenuButton<String>(
                        onSelected: (v) async {
                          if (v == 'delete') {
                            store.chats.remove(chat);
                          } else if (v == 'folder') {
                            chat.folder = chat.folder == 'Inbox'
                                ? 'Coding'
                                : 'Inbox';
                          }
                          await store.save();
                          setState(() {});
                        },
                        itemBuilder: (_) => const [
                          PopupMenuItem(
                              value: 'folder', child: Text('Move folder')),
                          PopupMenuItem(
                              value: 'delete', child: Text('Delete')),
                        ],
                      ),
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (_) =>
                                ChatScreen(store: store, chat: chat)),
                      ).then((_) => setState(() {})),
                    );
                  },
                ),
        ),
      ]),
    );
  }

  Future<void> _newChat(BuildContext context) async {
    final agent = await showModalBottomSheet<AgentPersona>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const ListTile(title: Text('Choose an agent')),
          ...store.agents.map((a) => ListTile(
                leading: CircleAvatar(child: Text(a.emoji)),
                title: Text(a.name),
                subtitle: Text(a.codingMode
                    ? 'Coding agent · folder workspace'
                    : 'Chat agent'),
                onTap: () => Navigator.pop(context, a),
              )),
        ]),
      ),
    );
    if (agent == null || !context.mounted) return;
    final chat = Chat(
      id: newId(),
      title: 'New chat',
      agentId: agent.id,
      folder: agent.codingMode ? 'Coding' : 'Inbox',
      workspaceId: store.activeWorkspaceId,
    );
    store.chats.insert(0, chat);
    await store.save();
    if (!context.mounted) return;
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => ChatScreen(store: store, chat: chat)),
    ).then((_) => setState(() {}));
  }
}

class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key, required this.store, required this.chat});
  final AppStore store;
  final Chat chat;
  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  bool _busy = false;
  String? _pendingImage;
  String? _pendingMime;
  final _tts = FlutterTts();
  final _speech = SpeechToText();
  bool _listening = false;

  AppStore get store => widget.store;
  Chat get chat => widget.chat;
  AgentPersona get agent => store.agentById(chat.agentId);

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _scrollDown() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(_scroll.position.maxScrollExtent,
            duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
      }
    });
  }

  Future<bool> _approve(String title, String detail, bool isWrite) async {
    final l = L10n(store.language);
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: SizedBox(
          width: double.maxFinite,
          child: SingleChildScrollView(
            child: SelectableText(detail,
                style: const TextStyle(fontFamily: 'monospace', fontSize: 12)),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(l.t('decline'))),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(l.t('approve'))),
        ],
      ),
    );
    return result ?? false;
  }

  Future<void> _send() async {
    final text = _input.text.trim();
    if (text.isEmpty || _busy) return;
    final provider = store.providerById(agent.providerId);
    if (provider == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Add an AI provider first (Settings tab).')));
      return;
    }
    final model = agent.model.isNotEmpty
        ? agent.model
        : provider.defaultModel;
    if (model.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Set a model for this provider/agent first.')));
      return;
    }
    _input.clear();
    final userMsg = ChatMessage(
      id: newId(),
      role: 'user',
      content: text,
      imageBase64: _pendingImage,
      imageMime: _pendingMime,
    );
    _pendingImage = null;
    _pendingMime = null;
    chat.messages.add(userMsg);
    if (chat.title == 'New chat') {
      chat.title = text.length > 42 ? '${text.substring(0, 42)}…' : text;
    }
    setState(() => _busy = true);
    _scrollDown();

    var system = agent.systemPrompt;
    if (agent.codingMode) {
      system += '\n\n${await store.projectContext(text)}';
    }

    try {
      for (var round = 0; round < 8; round++) {
        final assistant = ChatMessage(
            id: newId(), role: 'assistant', content: '', model: model);
        chat.messages.add(assistant);
        List<ApiToolCall> toolCalls = [];
        var errored = false;
        final tools = agent.toolsEnabled
            ? store.toolDefs(coding: agent.codingMode)
            : <ToolDef>[];
        await for (final event in store.api.streamChat(ChatRequest(
          profile: provider,
          apiKey: store.keyFor(provider.id),
          model: model,
          systemPrompt: system,
          messages: chat.messages
              .where((m) => m.id != assistant.id)
              .toList(),
          tools: tools,
        ))) {
          switch (event) {
            case TextDelta(:final text):
              assistant.content += text;
              if (mounted) setState(() {});
              _scrollDown();
            case ToolCallsReady(:final calls):
              toolCalls = calls;
            case UsageEvent(:final inputTokens, :final outputTokens):
              assistant.inputTokens = inputTokens;
              assistant.outputTokens = outputTokens;
              final cost = inputTokens / 1e6 * provider.inputPricePerM +
                  outputTokens / 1e6 * provider.outputPricePerM;
              store.usage.insert(
                  0,
                  UsageRecord(
                    at: DateTime.now(),
                    providerName: provider.name,
                    model: model,
                    inputTokens: inputTokens,
                    outputTokens: outputTokens,
                    costUsd: cost,
                  ));
            case ApiError(:final message):
              assistant.content += '\n\n⚠️ $message';
              errored = true;
              if (mounted) setState(() {});
          }
        }
        chat.updatedAt = DateTime.now();
        await store.save();
        if (errored || toolCalls.isEmpty) break;

        assistant.toolCalls = toolCalls
            .map((c) => ToolCallRecord(
                id: c.id, name: c.name, arguments: c.arguments))
            .toList();
        if (mounted) setState(() {});
        for (final record in assistant.toolCalls) {
          record.result = await store.executeTool(
            ApiToolCall(
                id: record.id,
                name: record.name,
                arguments: record.arguments),
            approve: _approve,
          );
          record.approved = !(record.result?.contains('declined') ?? false);
          if (mounted) setState(() {});
          _scrollDown();
        }
        chat.messages.add(ChatMessage(
          id: newId(),
          role: 'tool',
          content: '',
          toolCalls: assistant.toolCalls,
        ));
        await store.save();
      }
    } finally {
      if (mounted) setState(() => _busy = false);
      chat.updatedAt = DateTime.now();
      await store.save();
      _scrollDown();
    }
  }

  Future<void> _pickImage() async {
    final picker = ImagePicker();
    final file = await picker.pickImage(source: ImageSource.gallery);
    if (file == null) return;
    final bytes = await file.readAsBytes();
    setState(() {
      _pendingImage = base64Encode(bytes);
      _pendingMime = file.mimeType ?? 'image/jpeg';
    });
  }

  Future<void> _toggleVoice() async {
    if (_listening) {
      await _speech.stop();
      setState(() => _listening = false);
      return;
    }
    final ok = await _speech.initialize();
    if (!ok) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Speech recognition is not available here.')));
      }
      return;
    }
    setState(() => _listening = true);
    await _speech.listen(onResult: (result) {
      _input.text = result.recognizedWords;
      if (result.finalResult) setState(() => _listening = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final l = L10n(store.language);
    final provider = store.providerById(agent.providerId);
    return Scaffold(
      appBar: AppBar(
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${agent.emoji} ${agent.name}',
              style: const TextStyle(fontSize: 16)),
          Text(
            provider == null
                ? 'No provider yet'
                : '${provider.name} · ${agent.model.isNotEmpty ? agent.model : provider.defaultModel}',
            style: const TextStyle(fontSize: 11, color: Colors.grey),
          ),
        ]),
        actions: [
          IconButton(
            icon: const Icon(Icons.library_books_outlined),
            tooltip: l.t('prompts'),
            onPressed: () async {
              final prompt = await showModalBottomSheet<PromptTemplate>(
                context: context,
                builder: (context) => SafeArea(
                  child: ListView(
                    shrinkWrap: true,
                    children: store.prompts
                        .map((p) => ListTile(
                              title: Text(p.title),
                              subtitle: Text(p.body,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis),
                              onTap: () => Navigator.pop(context, p),
                            ))
                        .toList(),
                  ),
                ),
              );
              if (prompt != null) _input.text = prompt.body;
            },
          ),
          IconButton(
            icon: const Icon(Icons.ios_share),
            tooltip: 'Export chat',
            onPressed: () {
              final md = chat.messages
                  .map((m) => '**${m.role}**: ${m.content}')
                  .join('\n\n');
              Clipboard.setData(ClipboardData(text: md));
              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                  content: Text('Chat copied as markdown.')));
            },
          ),
        ],
      ),
      body: Column(children: [
        Expanded(
          child: ListView.builder(
            controller: _scroll,
            padding: const EdgeInsets.all(12),
            itemCount: chat.messages.length,
            itemBuilder: (context, i) {
              final m = chat.messages[i];
              if (m.role == 'tool') return const SizedBox.shrink();
              final mine = m.role == 'user';
              return Align(
                alignment:
                    mine ? Alignment.centerRight : Alignment.centerLeft,
                child: Container(
                  margin: const EdgeInsets.symmetric(vertical: 4),
                  padding: const EdgeInsets.all(12),
                  constraints: BoxConstraints(
                      maxWidth: MediaQuery.of(context).size.width * 0.88),
                  decoration: BoxDecoration(
                    color: mine
                        ? Brand.violet.withValues(alpha: 0.16)
                        : Theme.of(context).cardColor,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                        color: Theme.of(context).dividerColor),
                  ),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (m.content.isNotEmpty) MarkdownView(text: m.content),
                        if (m.content.isEmpty && _busy && !mine)
                          const Row(mainAxisSize: MainAxisSize.min, children: [
                            SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(
                                    strokeWidth: 2)),
                            SizedBox(width: 8),
                            Text('Thinking…'),
                          ]),
                        ...m.toolCalls.map((tc) => ExpansionTile(
                              tilePadding: EdgeInsets.zero,
                              leading: Icon(
                                  tc.approved == false
                                      ? Icons.block
                                      : Icons.build_circle_outlined,
                                  size: 18),
                              title: Text(tc.name,
                                  style: const TextStyle(
                                      fontFamily: 'monospace', fontSize: 12)),
                              children: [
                                SelectableText(
                                  'args: ${jsonEncode(tc.arguments)}\n\n${tc.result ?? 'running…'}',
                                  style: const TextStyle(
                                      fontFamily: 'monospace', fontSize: 11),
                                ),
                              ],
                            )),
                        Row(mainAxisSize: MainAxisSize.min, children: [
                          if (m.outputTokens != null)
                            Text('${m.inputTokens ?? 0}→${m.outputTokens} tok',
                                style: const TextStyle(
                                    fontSize: 10, color: Colors.grey)),
                          if (!mine && m.content.isNotEmpty) ...[
                            IconButton(
                              icon: const Icon(Icons.copy, size: 15),
                              onPressed: () => Clipboard.setData(
                                  ClipboardData(text: m.content)),
                            ),
                            IconButton(
                              icon: const Icon(Icons.volume_up, size: 15),
                              onPressed: () => _tts.speak(m.content),
                            ),
                          ],
                        ]),
                      ]),
                ),
              );
            },
          ),
        ),
        if (_pendingImage != null)
          const ListTile(
            leading: Icon(Icons.image),
            title: Text('Image attached (vision providers)'),
            dense: true,
          ),
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
            child: Row(children: [
              IconButton(
                  icon: const Icon(Icons.image_outlined),
                  tooltip: 'Attach image',
                  onPressed: _busy ? null : _pickImage),
              IconButton(
                  icon: Icon(_listening ? Icons.mic : Icons.mic_none),
                  tooltip: 'Voice input',
                  onPressed: _busy ? null : _toggleVoice),
              Expanded(
                child: TextField(
                  controller: _input,
                  minLines: 1,
                  maxLines: 5,
                  decoration: InputDecoration(
                    hintText: l.t('messageHint'),
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(24)),
                    contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16, vertical: 10),
                  ),
                  onSubmitted: (_) => _send(),
                ),
              ),
              const SizedBox(width: 6),
              FilledButton(
                onPressed: _busy ? null : _send,
                child: _busy
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.send),
              ),
            ]),
          ),
        ),
      ]),
    );
  }
}
