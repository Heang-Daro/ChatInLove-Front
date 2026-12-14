import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:love_in_chat/model/Response/BotResponse.dart';
import 'package:love_in_chat/theme/app_colors.dart';
import 'package:love_in_chat/util/BotBadge.dart';

/// Opens the Bot Developer Helper & AI Prompt Kit Modal Bottom Sheet.
Future<void> showBotDeveloperHelperSheet(
  BuildContext context,
  BotResponse bot,
) {
  return showModalBottomSheet<void>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: Theme.of(context).colorScheme.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (_) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.85,
      maxChildSize: 0.95,
      minChildSize: 0.5,
      builder: (ctx, scrollController) => _BotDeveloperHelperContent(
        bot: bot,
        scrollController: scrollController,
      ),
    ),
  );
}

class _BotDeveloperHelperContent extends StatefulWidget {
  final BotResponse bot;
  final ScrollController scrollController;

  const _BotDeveloperHelperContent({
    required this.bot,
    required this.scrollController,
  });

  @override
  State<_BotDeveloperHelperContent> createState() =>
      __BotDeveloperHelperContentState();
}

class __BotDeveloperHelperContentState
    extends State<_BotDeveloperHelperContent> {
  static const String _botGatewayUrl = 'https://api.bot-3cc.workers.dev';
  int _selectedStackIndex = 0;
  final List<String> _stacks = [
    'Node.js / Express',
    'Python / FastAPI',
    'Java / Spring Boot',
    'C# / .NET 10',
  ];

  String _buildCodeSnippet(String stack, BotResponse bot) {
    switch (stack) {
      case 'Python / FastAPI':
        return '''# FastAPI AI Bot Agent for @${bot.username}
from fastapi import FastAPI, BackgroundTasks
import httpx, os

app = FastAPI()
BOT_TOKEN = os.getenv("BOT_TOKEN", "<YOUR_BOT_API_TOKEN>")
API_BASE = "$_botGatewayUrl/api/bot-api"

@app.post("/webhook")
async def webhook(payload: dict, background_tasks: BackgroundTasks):
    message = payload.get("message", {})
    text = message.get("text", "")
    chat_id = message.get("chatId")
    
    if text and chat_id:
        background_tasks.add_task(process_message, chat_id, text)
    return {"status": "ok"}

async def process_message(chat_id: str, text: str):
    async with httpx.AsyncClient() as client:
        reply_text = f"Hello! I am ${bot.name} (@${bot.username}). Received: {text}"
        await client.post(
            f"{API_BASE}/sendMessage",
            json={"chatId": chat_id, "text": reply_text},
            headers={"X-Bot-Token": BOT_TOKEN}
        )''';

      case 'Java / Spring Boot':
        return '''// Spring Boot AI Bot Agent for @${bot.username}
@RestController
@RequestMapping("/webhook")
public class BotAgentController {
    private static final String BOT_TOKEN = "<YOUR_BOT_API_TOKEN>";
    private static final String API_URL = "$_botGatewayUrl/api/bot-api/sendMessage";
    private final RestTemplate restTemplate = new RestTemplate();

    @PostMapping
    public ResponseEntity<Void> onWebhook(@RequestBody Map<String, Object> payload) {
        Map<String, Object> message = (Map<String, Object>) payload.get("message");
        if (message != null) {
            String chatId = (String) message.get("chatId");
            String text = (String) message.get("text");
            CompletableFuture.runAsync(() -> reply(chatId, text));
        }
        return ResponseEntity.ok().build();
    }

    private void reply(String chatId, String text) {
        HttpHeaders headers = new HttpHeaders();
        headers.set("X-Bot-Token", BOT_TOKEN);
        headers.setContentType(MediaType.APPLICATION_JSON);
        Map<String, Object> body = Map.of("chatId", chatId, "text", "Response from @${bot.username}: " + text);
        restTemplate.postForEntity(API_URL, new HttpEntity<>(body, headers), String.class);
    }
}''';

      case 'C# / .NET 10':
        return '''// .NET 10 Minimal API Bot Agent for @${bot.username}
var builder = WebApplication.CreateBuilder(args);
var app = builder.Build();

const string botToken = "<YOUR_BOT_API_TOKEN>";
const string apiBase = "$_botGatewayUrl/api/bot-api";

app.MapPost("/webhook", async (HttpContext ctx, HttpClient http) => {
    var payload = await ctx.Request.ReadFromJsonAsync<BotPayload>();
    _ = Task.Run(async () => {
        if (payload?.Message is { } msg) {
            var req = new HttpRequestMessage(HttpMethod.Post, "\$apiBase/sendMessage");
            req.Headers.Add("X-Bot-Token", botToken);
            req.Content = JsonContent.Create(new { chatId = msg.ChatId, text = "Response from @${bot.username}" });
            await http.SendAsync(req);
        }
    });
    return Results.Ok();
});

app.Run();''';

      case 'Node.js / Express':
      default:
        return '''// Express.js AI Bot Agent for @${bot.username}
const express = require('express');
const axios = require('axios');

const app = express();
app.use(express.json());

const BOT_TOKEN = process.env.BOT_TOKEN || '<YOUR_BOT_API_TOKEN>';
const API_BASE = '$_botGatewayUrl/api/bot-api';

app.post('/webhook', async (req, res) => {
  res.status(200).send('OK'); // Acknowledge within 5s
  const { updateId, message } = req.body || {};
  if (!message || !message.text) return;

  console.log(`[Message] From \${message.sender?.name}: \${message.text}`);

  if (message.text.startsWith('/start')) {
    await sendMessage(message.chatId, `Hello! I am ${bot.name} (@${bot.username}).`);
  }
});

async function sendMessage(chatId, text) {
  try {
    await axios.post(`\${API_BASE}/sendMessage`, { chatId, text }, {
      headers: { 'X-Bot-Token': BOT_TOKEN }
    });
  } catch (err) {
    console.error('Send message error:', err.response?.data || err.message);
  }
}

app.listen(3000, () => console.log('Bot Agent running on port 3000'));''';
    }
  }

  String _buildFullAiPrompt(BotResponse bot, String techStack) {
    return '''You are an expert AI Bot Developer building an automated Bot Agent for ChatInLove.

## Bot Details:
- Display Name: ${bot.name}
- Username: @${bot.username}
- Bot User ID: ${bot.botUserId}
- Active Status: ${bot.isActive ? "ACTIVE" : "PAUSED"}

## API Specifications & Endpoints:
- Base API URL: $_botGatewayUrl
- Outbound Send Message Endpoint: POST $_botGatewayUrl/api/bot-api/sendMessage
- Outbound Send Media/PDF Endpoint: POST $_botGatewayUrl/api/bot-api/sendMedia (multipart/form-data: chatId, file, optional caption, messageType, buttons)
- Required Authentication Header: X-Bot-Token: <YOUR_BOT_API_TOKEN>
- Get Bot Profile Endpoint: GET $_botGatewayUrl/api/bot-api/getMe
- User Entitlement & Quota Endpoints:
  - GET $_botGatewayUrl/api/bot-api/users/{userId}/entitlement
  - POST $_botGatewayUrl/api/bot-api/users/{userId}/consume-quota

## Outbound Request Body Schema (POST /api/bot-api/sendMessage):
{
  "chatId": "<conversationId_or_user_id>",
  "text": "Hello world from AI Bot!",
  "buttons": [
    [
      { "text": "Option A", "callbackData": "btn_a" },
      { "text": "Option B", "callbackData": "btn_b" }
    ]
  ]
}

## Inbound Webhook Update Schema (POST <your_webhook_url>):
{
  "updateId": "upd_12345",
  "message": {
    "messageId": "msg_67890",
    "chatId": "conv_uuid",
    "conversationId": "conv_uuid",
    "sender": {
      "id": "user_uuid",
      "name": "john_doe",
      "plan": "FREE"
    },
    "text": "/start",
    "messageType": "TEXT",
    "fileUrl": null,
    "fileName": null,
    "mimeType": null,
    "fileSize": null,
    "callbackData": null,
    "sentAt": "2026-10-07T14:30:00Z"
  }
}

## Integration Rules:
1. Always authenticate with header: X-Bot-Token: <YOUR_BOT_API_TOKEN>
2. If a webhook secret is configured, ChatInLove sends it in header: X-Bot-Webhook-Secret
3. Webhooks must respond with HTTP 200 OK within 5 seconds.
4. Ignore updates sent by other bots or by self (loop prevention).
5. Timestamps use UTC ISO-8601 format.

Please write a complete production-grade bot service implementation in $techStack.
''';
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final bot = widget.bot;
    final selectedStack = _stacks[_selectedStackIndex];
    final codeSnippet = _buildCodeSnippet(selectedStack, bot);
    final fullAiPrompt = _buildFullAiPrompt(bot, selectedStack);

    return ListView(
      controller: widget.scrollController,
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
      children: [
        // ── Header Title & Bot Info ─────────────────────────────────────────
        Row(
          children: [
            Container(
              padding: const EdgeInsets.all(2.5),
              decoration: const BoxDecoration(
                gradient: AppColors.brandGradient,
                shape: BoxShape.circle,
              ),
              child: const CircleAvatar(
                radius: 20,
                backgroundColor: Colors.white,
                child: Icon(Icons.smart_toy_rounded, color: AppColors.primary, size: 22),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          bot.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                        ),
                      ),
                      const SizedBox(width: 4),
                      const BotBadge(),
                    ],
                  ),
                  Text(
                    '@${bot.username} · Developer Guide & AI Kit',
                    style: TextStyle(fontSize: 12, color: colorScheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),

        // ── Section 1: Integration Rules & API Contract Card ────────────────
        _SectionLabel(title: '1. INTEGRATION RULES & API CONTRACT'),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: colorScheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: colorScheme.outlineVariant.withValues(alpha: 0.3)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _RuleRow(
                icon: Icons.key_rounded,
                title: 'Authentication Header',
                description: 'X-Bot-Token: <YOUR_BOT_API_TOKEN>',
              ),
              const Divider(height: 16),
              _RuleRow(
                icon: Icons.send_rounded,
                title: 'Outbound Send Message API',
                description: 'POST $_botGatewayUrl/api/bot-api/sendMessage',
              ),
              const Divider(height: 16),
              _RuleRow(
                icon: Icons.timer_outlined,
                title: 'Webhook Response Timeout',
                description: 'Must acknowledge with HTTP 200 OK within 5 seconds.',
              ),
              const Divider(height: 16),
              _RuleRow(
                icon: Icons.loop_rounded,
                title: 'Loop Prevention Rule',
                description: 'Ignore updates where sender.id belongs to a bot.',
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),

        // ── Section 2: Tech Stack Selector & Monospace Code Preview ─────────
        _SectionLabel(title: '2. CODE SNIPPET & TECH STACK'),
        const SizedBox(height: 8),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (int i = 0; i < _stacks.length; i++) ...[
                if (i > 0) const SizedBox(width: 8),
                ChoiceChip(
                  label: Text(_stacks[i]),
                  selected: _selectedStackIndex == i,
                  selectedColor: AppColors.primary.withValues(alpha: 0.18),
                  side: BorderSide.none,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  onSelected: (_) => setState(() => _selectedStackIndex = i),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 10),

        // Monospace Code Container
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: colorScheme.surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: colorScheme.outlineVariant.withValues(alpha: 0.3)),
          ),
          child: SelectableText(
            codeSnippet,
            style: const TextStyle(
              fontFamily: 'monospace',
              fontSize: 12,
              height: 1.4,
            ),
          ),
        ),
        const SizedBox(height: 20),

        // ── Section 3: Prominent Copy AI Prompt CTA ─────────────────────────
        _SectionLabel(title: '3. COPY COMPLETE AI AGENT PROMPT'),
        const SizedBox(height: 8),
        FilledButton.icon(
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.primary,
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(vertical: 14),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          ),
          onPressed: () {
            Clipboard.setData(ClipboardData(text: fullAiPrompt));
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: const Text(
                  'AI Agent Prompt copied to clipboard!',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                backgroundColor: AppColors.primary,
                behavior: SnackBarBehavior.floating,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
            );
          },
          icon: const Icon(Icons.copy_rounded, size: 18),
          label: Text(
            'Copy $selectedStack AI Prompt',
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
          ),
        ),
      ],
    );
  }
}

class _SectionLabel extends StatelessWidget {
  final String title;

  const _SectionLabel({required this.title});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 4),
      child: Text(
        title,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.bold,
          letterSpacing: 0.8,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

class _RuleRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String description;

  const _RuleRow({
    required this.icon,
    required this.title,
    required this.description,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, color: AppColors.primary, size: 20),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5),
              ),
              const SizedBox(height: 2),
              SelectableText(
                description,
                style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  height: 1.35,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
