import 'dart:convert';

String newId() =>
    DateTime.now().microsecondsSinceEpoch.toRadixString(36) +
    (DateTime.now().millisecond * 7919 % 100000).toString();

enum ApiKind { openAiCompatible, anthropic, gemini }

extension ApiKindX on ApiKind {
  String get label => switch (this) {
        ApiKind.openAiCompatible => 'OpenAI-compatible',
        ApiKind.anthropic => 'Anthropic',
        ApiKind.gemini => 'Google Gemini',
      };
}

class ProviderProfile {
  ProviderProfile({
    required this.id,
    required this.name,
    required this.kind,
    required this.baseUrl,
    this.defaultModel = '',
    this.customHeaders = const {},
    this.presetId,
    this.temperature = 0.7,
    this.maxTokens = 4096,
    this.inputPricePerM = 0,
    this.outputPricePerM = 0,
  });

  final String id;
  String name;
  ApiKind kind;
  String baseUrl;
  String defaultModel;
  Map<String, String> customHeaders;
  String? presetId;
  double temperature;
  int maxTokens;
  double inputPricePerM;
  double outputPricePerM;

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'kind': kind.name,
        'baseUrl': baseUrl,
        'defaultModel': defaultModel,
        'customHeaders': customHeaders,
        'presetId': presetId,
        'temperature': temperature,
        'maxTokens': maxTokens,
        'inputPricePerM': inputPricePerM,
        'outputPricePerM': outputPricePerM,
      };

  factory ProviderProfile.fromJson(Map<String, dynamic> j) => ProviderProfile(
        id: j['id'] as String,
        name: j['name'] as String? ?? 'Provider',
        kind: ApiKind.values.firstWhere(
          (k) => k.name == j['kind'],
          orElse: () => ApiKind.openAiCompatible,
        ),
        baseUrl: j['baseUrl'] as String? ?? '',
        defaultModel: j['defaultModel'] as String? ?? '',
        customHeaders: Map<String, String>.from(
            (j['customHeaders'] as Map?) ?? const {}),
        presetId: j['presetId'] as String?,
        temperature: (j['temperature'] as num?)?.toDouble() ?? 0.7,
        maxTokens: (j['maxTokens'] as num?)?.toInt() ?? 4096,
        inputPricePerM: (j['inputPricePerM'] as num?)?.toDouble() ?? 0,
        outputPricePerM: (j['outputPricePerM'] as num?)?.toDouble() ?? 0,
      );

  ProviderProfile copy() =>
      ProviderProfile.fromJson(jsonDecode(jsonEncode(toJson())));
}

class AgentPersona {
  AgentPersona({
    required this.id,
    required this.name,
    required this.emoji,
    required this.systemPrompt,
    this.providerId,
    this.model = '',
    this.toolsEnabled = true,
    this.codingMode = false,
  });

  final String id;
  String name;
  String emoji;
  String systemPrompt;
  String? providerId;
  String model;
  bool toolsEnabled;
  bool codingMode;

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'emoji': emoji,
        'systemPrompt': systemPrompt,
        'providerId': providerId,
        'model': model,
        'toolsEnabled': toolsEnabled,
        'codingMode': codingMode,
      };

  factory AgentPersona.fromJson(Map<String, dynamic> j) => AgentPersona(
        id: j['id'] as String,
        name: j['name'] as String? ?? 'Agent',
        emoji: j['emoji'] as String? ?? '🤖',
        systemPrompt: j['systemPrompt'] as String? ?? '',
        providerId: j['providerId'] as String?,
        model: j['model'] as String? ?? '',
        toolsEnabled: j['toolsEnabled'] as bool? ?? true,
        codingMode: j['codingMode'] as bool? ?? false,
      );
}

class ToolCallRecord {
  ToolCallRecord({
    required this.id,
    required this.name,
    required this.arguments,
    this.result,
    this.approved,
  });
  final String id;
  final String name;
  final Map<String, dynamic> arguments;
  String? result;
  bool? approved;

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'arguments': arguments,
        'result': result,
        'approved': approved,
      };
  factory ToolCallRecord.fromJson(Map<String, dynamic> j) => ToolCallRecord(
        id: j['id'] as String,
        name: j['name'] as String,
        arguments: Map<String, dynamic>.from((j['arguments'] as Map?) ?? {}),
        result: j['result'] as String?,
        approved: j['approved'] as bool?,
      );
}

class ChatMessage {
  ChatMessage({
    required this.id,
    required this.role,
    required this.content,
    DateTime? at,
    this.imageBase64,
    this.imageMime,
    this.toolCalls = const [],
    this.model,
    this.inputTokens,
    this.outputTokens,
  }) : at = at ?? DateTime.now();

  final String id;
  final String role; // user | assistant | system | tool
  String content;
  final DateTime at;
  String? imageBase64;
  String? imageMime;
  List<ToolCallRecord> toolCalls;
  String? model;
  int? inputTokens;
  int? outputTokens;

  Map<String, dynamic> toJson() => {
        'id': id,
        'role': role,
        'content': content,
        'at': at.toIso8601String(),
        'imageMime': imageMime,
        // Image bytes are not persisted in chat history JSON to keep storage
        // small; the attachment is sent once with the message.
        'toolCalls': toolCalls.map((t) => t.toJson()).toList(),
        'model': model,
        'inputTokens': inputTokens,
        'outputTokens': outputTokens,
      };

  factory ChatMessage.fromJson(Map<String, dynamic> j) => ChatMessage(
        id: j['id'] as String,
        role: j['role'] as String,
        content: j['content'] as String? ?? '',
        at: DateTime.tryParse(j['at'] as String? ?? '') ?? DateTime.now(),
        imageMime: j['imageMime'] as String?,
        toolCalls: ((j['toolCalls'] as List?) ?? [])
            .map((e) => ToolCallRecord.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
        model: j['model'] as String?,
        inputTokens: (j['inputTokens'] as num?)?.toInt(),
        outputTokens: (j['outputTokens'] as num?)?.toInt(),
      );
}

class Chat {
  Chat({
    required this.id,
    required this.title,
    required this.agentId,
    this.folder = 'Inbox',
    List<ChatMessage>? messages,
    DateTime? updatedAt,
    this.workspaceId,
  })  : messages = messages ?? [],
        updatedAt = updatedAt ?? DateTime.now();

  final String id;
  String title;
  String agentId;
  String folder;
  List<ChatMessage> messages;
  DateTime updatedAt;
  String? workspaceId;

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'agentId': agentId,
        'folder': folder,
        'messages': messages.map((m) => m.toJson()).toList(),
        'updatedAt': updatedAt.toIso8601String(),
        'workspaceId': workspaceId,
      };

  factory Chat.fromJson(Map<String, dynamic> j) => Chat(
        id: j['id'] as String,
        title: j['title'] as String? ?? 'Chat',
        agentId: j['agentId'] as String? ?? '',
        folder: j['folder'] as String? ?? 'Inbox',
        messages: ((j['messages'] as List?) ?? [])
            .map((e) => ChatMessage.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
        updatedAt:
            DateTime.tryParse(j['updatedAt'] as String? ?? '') ?? DateTime.now(),
        workspaceId: j['workspaceId'] as String?,
      );
}

class UsageRecord {
  UsageRecord({
    required this.at,
    required this.providerName,
    required this.model,
    required this.inputTokens,
    required this.outputTokens,
    required this.costUsd,
  });
  final DateTime at;
  final String providerName;
  final String model;
  final int inputTokens;
  final int outputTokens;
  final double costUsd;

  Map<String, dynamic> toJson() => {
        'at': at.toIso8601String(),
        'providerName': providerName,
        'model': model,
        'inputTokens': inputTokens,
        'outputTokens': outputTokens,
        'costUsd': costUsd,
      };
  factory UsageRecord.fromJson(Map<String, dynamic> j) => UsageRecord(
        at: DateTime.tryParse(j['at'] as String? ?? '') ?? DateTime.now(),
        providerName: j['providerName'] as String? ?? '',
        model: j['model'] as String? ?? '',
        inputTokens: (j['inputTokens'] as num?)?.toInt() ?? 0,
        outputTokens: (j['outputTokens'] as num?)?.toInt() ?? 0,
        costUsd: (j['costUsd'] as num?)?.toDouble() ?? 0,
      );
}

class NoteItem {
  NoteItem({required this.id, required this.title, required this.body, DateTime? at})
      : at = at ?? DateTime.now();
  final String id;
  String title;
  String body;
  final DateTime at;
  Map<String, dynamic> toJson() =>
      {'id': id, 'title': title, 'body': body, 'at': at.toIso8601String()};
  factory NoteItem.fromJson(Map<String, dynamic> j) => NoteItem(
        id: j['id'] as String,
        title: j['title'] as String? ?? '',
        body: j['body'] as String? ?? '',
        at: DateTime.tryParse(j['at'] as String? ?? ''),
      );
}

class TaskItem {
  TaskItem({required this.id, required this.title, this.done = false, DateTime? at})
      : at = at ?? DateTime.now();
  final String id;
  String title;
  bool done;
  final DateTime at;
  Map<String, dynamic> toJson() =>
      {'id': id, 'title': title, 'done': done, 'at': at.toIso8601String()};
  factory TaskItem.fromJson(Map<String, dynamic> j) => TaskItem(
        id: j['id'] as String,
        title: j['title'] as String? ?? '',
        done: j['done'] as bool? ?? false,
        at: DateTime.tryParse(j['at'] as String? ?? ''),
      );
}

class PromptTemplate {
  PromptTemplate({required this.id, required this.title, required this.body});
  final String id;
  String title;
  String body;
  Map<String, dynamic> toJson() => {'id': id, 'title': title, 'body': body};
  factory PromptTemplate.fromJson(Map<String, dynamic> j) => PromptTemplate(
        id: j['id'] as String,
        title: j['title'] as String? ?? '',
        body: j['body'] as String? ?? '',
      );
}

class WorkspaceInfo {
  WorkspaceInfo({
    required this.id,
    required this.name,
    required this.uri,
    this.autoApproveWrites = false,
    this.isDemo = false,
  });
  final String id;
  String name;
  final String uri; // SAF tree URI, or 'demo://' for the in-app demo project
  bool autoApproveWrites;
  bool isDemo;

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'uri': uri,
        'autoApproveWrites': autoApproveWrites,
        'isDemo': isDemo,
      };
  factory WorkspaceInfo.fromJson(Map<String, dynamic> j) => WorkspaceInfo(
        id: j['id'] as String,
        name: j['name'] as String? ?? 'Workspace',
        uri: j['uri'] as String? ?? '',
        autoApproveWrites: j['autoApproveWrites'] as bool? ?? false,
        isDemo: j['isDemo'] as bool? ?? false,
      );
}

class ActivityEntry {
  ActivityEntry({required this.at, required this.action, required this.detail});
  final DateTime at;
  final String action;
  final String detail;
  Map<String, dynamic> toJson() =>
      {'at': at.toIso8601String(), 'action': action, 'detail': detail};
  factory ActivityEntry.fromJson(Map<String, dynamic> j) => ActivityEntry(
        at: DateTime.tryParse(j['at'] as String? ?? '') ?? DateTime.now(),
        action: j['action'] as String? ?? '',
        detail: j['detail'] as String? ?? '',
      );
}
