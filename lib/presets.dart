import 'models.dart';

/// A known provider preset. Base URLs are the providers' official API
/// endpoints; example models change over time and are always editable.
class ProviderPreset {
  const ProviderPreset({
    required this.id,
    required this.name,
    required this.kind,
    required this.baseUrl,
    required this.exampleModels,
    required this.keyUrl,
    required this.notes,
    this.needsKey = true,
  });
  final String id;
  final String name;
  final ApiKind kind;
  final String baseUrl;
  final List<String> exampleModels;
  final String keyUrl;
  final String notes;
  final bool needsKey;
}

const providerPresets = <ProviderPreset>[
  ProviderPreset(
    id: 'openai',
    name: 'OpenAI',
    kind: ApiKind.openAiCompatible,
    baseUrl: 'https://api.openai.com/v1',
    exampleModels: ['gpt-5-mini', 'gpt-5', 'gpt-4.1-mini', 'o4-mini'],
    keyUrl: 'https://platform.openai.com/api-keys',
    notes: 'Streaming, tools and vision supported on most chat models.',
  ),
  ProviderPreset(
    id: 'anthropic',
    name: 'Anthropic',
    kind: ApiKind.anthropic,
    baseUrl: 'https://api.anthropic.com',
    exampleModels: ['claude-sonnet-4-5', 'claude-haiku-4-5', 'claude-opus-4-5'],
    keyUrl: 'https://console.anthropic.com/settings/keys',
    notes: 'Native Messages API adapter. Tools and vision supported.',
  ),
  ProviderPreset(
    id: 'gemini',
    name: 'Google Gemini',
    kind: ApiKind.gemini,
    baseUrl: 'https://generativelanguage.googleapis.com',
    exampleModels: ['gemini-2.5-flash', 'gemini-2.5-pro'],
    keyUrl: 'https://aistudio.google.com/app/apikey',
    notes: 'Native Gemini adapter. Function calling and vision supported.',
  ),
  ProviderPreset(
    id: 'openrouter',
    name: 'OpenRouter',
    kind: ApiKind.openAiCompatible,
    baseUrl: 'https://openrouter.ai/api/v1',
    exampleModels: [
      'openai/gpt-5-mini',
      'anthropic/claude-sonnet-4.5',
      'google/gemini-2.5-flash',
      'deepseek/deepseek-chat'
    ],
    keyUrl: 'https://openrouter.ai/keys',
    notes: 'One key, hundreds of models. Tool support varies by model.',
  ),
  ProviderPreset(
    id: 'groq',
    name: 'Groq',
    kind: ApiKind.openAiCompatible,
    baseUrl: 'https://api.groq.com/openai/v1',
    exampleModels: ['llama-3.3-70b-versatile', 'openai/gpt-oss-120b'],
    keyUrl: 'https://console.groq.com/keys',
    notes: 'Very fast open-model inference.',
  ),
  ProviderPreset(
    id: 'deepseek',
    name: 'DeepSeek',
    kind: ApiKind.openAiCompatible,
    baseUrl: 'https://api.deepseek.com/v1',
    exampleModels: ['deepseek-chat', 'deepseek-reasoner'],
    keyUrl: 'https://platform.deepseek.com/api_keys',
    notes: 'Low-cost chat and reasoning models.',
  ),
  ProviderPreset(
    id: 'mistral',
    name: 'Mistral',
    kind: ApiKind.openAiCompatible,
    baseUrl: 'https://api.mistral.ai/v1',
    exampleModels: ['mistral-large-latest', 'mistral-small-latest', 'codestral-latest'],
    keyUrl: 'https://console.mistral.ai/api-keys',
    notes: 'Codestral is a strong coding option.',
  ),
  ProviderPreset(
    id: 'xai',
    name: 'xAI',
    kind: ApiKind.openAiCompatible,
    baseUrl: 'https://api.x.ai/v1',
    exampleModels: ['grok-4', 'grok-4-fast'],
    keyUrl: 'https://console.x.ai',
    notes: 'Grok models via OpenAI-compatible API.',
  ),
  ProviderPreset(
    id: 'together',
    name: 'Together',
    kind: ApiKind.openAiCompatible,
    baseUrl: 'https://api.together.xyz/v1',
    exampleModels: ['meta-llama/Llama-3.3-70B-Instruct-Turbo'],
    keyUrl: 'https://api.together.ai/settings/api-keys',
    notes: 'Open models, serverless endpoints.',
  ),
  ProviderPreset(
    id: 'perplexity',
    name: 'Perplexity',
    kind: ApiKind.openAiCompatible,
    baseUrl: 'https://api.perplexity.ai',
    exampleModels: ['sonar', 'sonar-pro'],
    keyUrl: 'https://www.perplexity.ai/settings/api',
    notes: 'Search-grounded answers. Tool calling is limited.',
  ),
  ProviderPreset(
    id: 'ollama',
    name: 'Ollama / local server',
    kind: ApiKind.openAiCompatible,
    baseUrl: 'http://127.0.0.1:11434/v1',
    exampleModels: ['llama3.1', 'qwen2.5-coder', 'deepseek-r1'],
    keyUrl: 'https://ollama.com',
    notes: 'Run models on your PC or phone-local server. No key needed; '
        'use your computer LAN IP instead of 127.0.0.1 when Ollama runs there.',
    needsKey: false,
  ),
  ProviderPreset(
    id: 'custom',
    name: 'Custom (any OpenAI-compatible API)',
    kind: ApiKind.openAiCompatible,
    baseUrl: 'https://example.com/v1',
    exampleModels: [],
    keyUrl: '',
    notes: 'Any third-party API that speaks the OpenAI chat format: '
        'set base URL, key, custom headers and any model name.',
  ),
];

ProviderPreset? presetById(String? id) {
  for (final p in providerPresets) {
    if (p.id == id) return p;
  }
  return null;
}

List<AgentPersona> defaultAgents() => [
      AgentPersona(
        id: 'agent-coder',
        name: 'Pocket Coder',
        emoji: '💻',
        codingMode: true,
        systemPrompt:
            'You are Pocket Coder, a coding agent working inside the folder the '
            'user granted on their phone. Plan briefly, read relevant files with '
            'tools before editing, make small correct edits, explain each change, '
            'and verify with the built-in terminal or run_js when useful. Never '
            'invent file contents you have not read. Respect AGENTS.md if present.',
      ),
      AgentPersona(
        id: 'agent-general',
        name: 'General Assistant',
        emoji: '🤖',
        systemPrompt:
            'You are a helpful, concise assistant. Use tools when they help. '
            'Answer in the user language.',
      ),
      AgentPersona(
        id: 'agent-study',
        name: 'Study Tutor',
        emoji: '📚',
        systemPrompt:
            'You are a patient tutor for HSC/science students. Teach from zero, '
            'one step at a time, show where every formula and number comes from, '
            'and check understanding with small questions.',
      ),
      AgentPersona(
        id: 'agent-writer',
        name: 'Writer',
        emoji: '✍️',
        systemPrompt:
            'You are a sharp writing partner: clear structure, strong openings, '
            'no fluff. Offer two variants when tone is uncertain.',
      ),
      AgentPersona(
        id: 'agent-researcher',
        name: 'Researcher',
        emoji: '🔎',
        systemPrompt:
            'You research carefully, separate facts from opinions, cite sources '
            'when tools provide them, and end with a short summary.',
      ),
    ];

List<PromptTemplate> defaultPrompts() => [
      PromptTemplate(
          id: 'p-explain',
          title: 'Explain like I am new',
          body: 'Explain this from absolute zero, step by step, with one example: '),
      PromptTemplate(
          id: 'p-review',
          title: 'Review my code',
          body: 'Review the selected file for bugs, security issues and simpler '
              'alternatives. List findings by severity.'),
      PromptTemplate(
          id: 'p-fix',
          title: 'Fix the bug',
          body: 'Find the bug, explain the root cause, then propose the smallest fix.'),
      PromptTemplate(
          id: 'p-plan',
          title: 'Make a plan',
          body: 'Make a concrete step-by-step plan with time estimates for: '),
      PromptTemplate(
          id: 'p-translate',
          title: 'Translate to Bangla',
          body: 'Translate the following into natural Bangla (Bengali script): '),
      PromptTemplate(
          id: 'p-summarize',
          title: 'Summarize',
          body: 'Summarize this in 5 bullet points, then one line takeaway: '),
    ];
