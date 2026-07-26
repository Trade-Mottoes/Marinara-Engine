// ──────────────────────────────────────────────
// Routes: Scene Conclude — Preview / Commit
// ──────────────────────────────────────────────
// A two-step alternative to upstream's atomic POST /api/scene/conclude that
// lets the user vet (and reshape) the summary before it becomes a permanent
// character memory:
//
//   POST /api/scene/conclude/preview  — assemble prompts, optionally run the
//     LLM, return a candidate summary. No side effects; the scene stays "active".
//   POST /api/scene/conclude/commit   — take a finalised summary text and do
//     the side-effects (narrator message into the origin, character memory,
//     scene concluded, disconnect). No LLM call.
//
// Lives in its own file so upstream keeps sole ownership of scene.routes.ts —
// upstream owns POST /api/scene/conclude; we own /conclude/preview + /commit.
// It REUSES upstream's helpers (resolveChatSummaryConnection, the exported
// context builders from scene.routes.ts) rather than duplicating them, so it
// tracks upstream's connection-resolution and prompt-context logic instead of
// drifting from it.
// ──────────────────────────────────────────────
import type { FastifyInstance } from "fastify";
import { logger } from "../lib/logger.js";
import { createChatsStorage } from "../services/storage/chats.storage.js";
import { createConnectionsStorage } from "../services/storage/connections.storage.js";
import { createCharactersStorage } from "../services/storage/characters.storage.js";
import { resolveChatSummaryConnection } from "../services/chat-summary/connection-resolution.js";
import { resolveBaseUrl as resolveSceneConnectionBaseUrl } from "./generate/generate-route-utils.js";
import {
  buildCharacterContext,
  buildPersonaContext,
  getCharacterName,
  getErrorMessage,
  getRecentMessages,
  parseCharacterIds,
  parseMetadata,
} from "./scene.routes.js";
import type { ChatMessage } from "../services/llm/base-provider.js";
import type {
  SceneConcludePreviewRequest,
  SceneConcludePreviewResponse,
  SceneConcludeCommitRequest,
  SceneConcludeCommitResponse,
} from "@marinara-engine/shared";

// Generous output ceiling — length is driven by the instruction block, not this.
// Kept high so a richer user-authored instruction block isn't truncated.
const DEFAULT_MAX_TOKENS = 8192;
const DEFAULT_TEMPERATURE = 0.8;

// Default instruction block — mirrors upstream's one-shot /conclude so that
// "preview then accept" produces the same summary by default; the dialog lets
// the user reshape it (longer, different tone, etc.).
const DEFAULT_USER_INSTRUCTIONS = [
  `Write a vivid but concise narrative summary of what happened during this scene (max 200 words).`,
  `Write in past tense, third person. Include the emotional beats and key moments.`,
  `This summary will become a permanent memory for the character(s) involved.`,
  `Do NOT use asterisks, em-dashes, or markdown formatting. Write natural prose.`,
  `Start directly with the narrative — no preamble like "Here's a summary".`,
].join("\n");

function formatDate(d: Date): string {
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, "0")}-${String(d.getDate()).padStart(2, "0")}`;
}

/** Assemble the default system prompt (character + persona context + scene meta). */
function assembleSystemPrompt(args: {
  personaName: string;
  characterCtx: string;
  personaCtx: string;
  sceneDescription: string;
  sceneScenario: string;
  dateStr: string;
}): string {
  return [
    `You are summarizing a roleplay scene that just concluded between ${args.personaName} and the character(s).`,
    ``,
    `<characters>`,
    args.characterCtx,
    `</characters>`,
    ``,
    `<persona>`,
    args.personaCtx,
    `</persona>`,
    ``,
    `Scene description: ${args.sceneDescription}`,
    args.sceneScenario ? `Scene scenario: ${args.sceneScenario}` : "",
    `Date: ${args.dateStr}`,
  ]
    .filter(Boolean)
    .join("\n");
}

function assembleSceneTranscript(sceneText: string): string {
  return [`Here is the full scene that was roleplayed:`, ``, sceneText].join("\n");
}

function joinUserPrompt(sceneTranscript: string, userInstructions: string): string {
  return [sceneTranscript, "", userInstructions].join("\n");
}

/** Rough character/4 token estimate — a UI hint only. */
function estimateTokens(s: string): number {
  return Math.ceil(s.length / 4);
}

export async function sceneConcludePreviewRoutes(app: FastifyInstance) {
  const chats = createChatsStorage(app.db);
  const chars = createCharactersStorage(app.db);
  const connections = createConnectionsStorage(app.db);

  // ───────────────────────── PREVIEW ─────────────────────────
  app.post<{ Body: SceneConcludePreviewRequest }>("/preview", async (req, reply) => {
    const body = req.body;
    if (!body?.sceneChatId) return reply.status(400).send({ error: "sceneChatId is required" });

    const sceneChat = await chats.getById(body.sceneChatId);
    if (!sceneChat) return reply.status(404).send({ error: "Scene chat not found" });

    const sceneMeta = parseMetadata(sceneChat);
    if (sceneMeta.sceneStatus !== "active") {
      return reply.status(400).send({ error: "Scene is not active" });
    }

    const originChatId = typeof sceneMeta.sceneOriginChatId === "string" ? sceneMeta.sceneOriginChatId : null;
    const sceneOriginChat = originChatId ? await chats.getById(originChatId) : null;

    // Resolve the connection the same way upstream's /conclude does: feed the
    // per-call override in as summaryConnectionId so the chain (override →
    // default-for-agents → chat) honours it, with sidecar/image/video handling.
    const resolved = await resolveChatSummaryConnection({
      chatConnectionId: sceneChat.connectionId,
      chatMetadata: { ...sceneMeta, summaryConnectionId: body.connectionId ?? sceneMeta.summaryConnectionId },
      connections,
      resolveBaseUrl: resolveSceneConnectionBaseUrl,
    });
    if (!resolved.ok) {
      if (resolved.warnings.length > 0) {
        logger.warn(
          { sceneChatId: body.sceneChatId, warnings: resolved.warnings },
          "[scene/conclude/preview] Could not resolve summary connection",
        );
      }
      return reply.status(400).send({ error: resolved.error });
    }
    const { provider, connectionId: resolvedConnectionId } = resolved;
    const model = body.model ?? resolved.model;

    // Build prompt context (reusing upstream's exported builders).
    const characterIds = parseCharacterIds(sceneChat.characterIds);
    const characterCtx = await buildCharacterContext(chars, characterIds);
    const { personaName, personaCtx } = await buildPersonaContext(chars, sceneChat.personaId, sceneOriginChat?.mode);

    const sceneMessages = await getRecentMessages(chats, body.sceneChatId, 100);
    const sceneText = sceneMessages
      .map((m) => `${m.role === "user" ? personaName : "Character"}: ${m.content}`)
      .join("\n\n");
    const dateStr = formatDate(new Date());

    const systemPrompt =
      body.systemPrompt ??
      assembleSystemPrompt({
        personaName,
        characterCtx,
        personaCtx,
        sceneDescription: typeof sceneMeta.sceneDescription === "string" ? sceneMeta.sceneDescription : "",
        sceneScenario: typeof sceneMeta.sceneScenario === "string" ? sceneMeta.sceneScenario : "",
        dateStr,
      });
    const sceneTranscript = body.sceneTranscript ?? assembleSceneTranscript(sceneText);
    const userInstructions = body.userInstructions ?? DEFAULT_USER_INSTRUCTIONS;
    const maxTokens = body.maxTokens ?? DEFAULT_MAX_TOKENS;
    const temperature = body.temperature ?? DEFAULT_TEMPERATURE;
    const inputTokenEstimate =
      estimateTokens(systemPrompt) + estimateTokens(sceneTranscript) + estimateTokens(userInstructions);

    // Compose-only: return the assembled prompts without generating.
    if (body.compose) {
      return {
        summary: null,
        systemPrompt,
        sceneTranscript,
        userInstructions,
        connectionId: resolvedConnectionId,
        model,
        maxTokens,
        temperature,
        inputTokenEstimate,
      } satisfies SceneConcludePreviewResponse;
    }

    logger.info(
      "[scene/conclude/preview] generating: connection=%s model=%s maxTokens=%d",
      resolvedConnectionId,
      model,
      maxTokens,
    );

    const promptMessages: ChatMessage[] = [
      { role: "system", content: systemPrompt },
      { role: "user", content: joinUserPrompt(sceneTranscript, userInstructions) },
    ];

    let summary: string;
    try {
      const result = await provider.chatComplete(promptMessages, { model, temperature, maxTokens });
      summary = (result.content ?? "").trim();
    } catch (error) {
      logger.error({ err: error, sceneChatId: body.sceneChatId, model }, "[scene/conclude/preview] generation failed");
      return reply.status(502).send({ error: `Scene summary failed: ${getErrorMessage(error)}` });
    }
    if (!summary) {
      return reply.status(502).send({ error: "Scene summary failed: the model returned an empty response." });
    }

    return {
      summary,
      systemPrompt,
      sceneTranscript,
      userInstructions,
      connectionId: resolvedConnectionId,
      model,
      maxTokens,
      temperature,
      inputTokenEstimate,
    } satisfies SceneConcludePreviewResponse;
  });

  // ───────────────────────── COMMIT ─────────────────────────
  // Mirrors the 5-step save in upstream's /conclude (scene.routes.ts) but takes
  // the finalised summary instead of generating one. Kept in sync with that
  // block on rebuild — including skipVersionSnapshot on the memory write.
  app.post<{ Body: SceneConcludeCommitRequest }>("/commit", async (req, reply) => {
    const body = req.body;
    if (!body?.sceneChatId) return reply.status(400).send({ error: "sceneChatId is required" });
    if (!body?.summary || !body.summary.trim()) {
      return reply.status(400).send({ error: "summary is required" });
    }

    const sceneChat = await chats.getById(body.sceneChatId);
    if (!sceneChat) return reply.status(404).send({ error: "Scene chat not found" });

    const sceneMeta = parseMetadata(sceneChat);
    if (sceneMeta.sceneStatus !== "active") {
      return reply.status(400).send({ error: "Scene is not active" });
    }

    const originChatId = typeof sceneMeta.sceneOriginChatId === "string" ? sceneMeta.sceneOriginChatId : null;
    if (!originChatId) return reply.status(400).send({ error: "Not a scene chat (no origin)" });
    const sceneOriginChat = await chats.getById(originChatId);

    const summary = body.summary.trim();
    const characterIds = parseCharacterIds(sceneChat.characterIds);
    const { personaName } = await buildPersonaContext(chars, sceneChat.personaId, sceneOriginChat?.mode);
    const sceneInitiatorCharId =
      typeof sceneMeta.sceneInitiatorCharId === "string" ? sceneMeta.sceneInitiatorCharId : null;
    const initiatorCharId = sceneInitiatorCharId ?? characterIds[0] ?? null;
    const now = new Date();
    const dateStr = formatDate(now);

    // 1. Narrator message into the ORIGIN conversation.
    const narratorMessage = await chats.createMessage({
      chatId: originChatId,
      role: "narrator",
      characterId: null,
      content: `*${personaName} and ${await getCharacterName(chars, initiatorCharId ?? "")} returned from their scene...*\n\n${summary}`,
    });
    if (!narratorMessage) {
      return reply.status(500).send({ error: "Failed to create narrator message" });
    }

    // 2. Permanent memory on each participating character (skipVersionSnapshot
    //    matches upstream — a memory push shouldn't spawn a card version).
    for (const charId of characterIds) {
      try {
        const charRow = await chars.getById(charId);
        if (!charRow) continue;
        const charData = typeof charRow.data === "string" ? JSON.parse(charRow.data) : charRow.data;
        const extensions = { ...(charData.extensions ?? {}) };
        const existingMemories = extensions.characterMemories;
        const memories: Array<{ from: string; fromCharId: string; summary: string; createdAt: string }> =
          Array.isArray(existingMemories) ? [...existingMemories] : [];
        memories.push({
          from: personaName,
          fromCharId: "scene",
          summary: `[Scene on ${dateStr}] ${summary}`,
          createdAt: now.toISOString(),
        });
        extensions.characterMemories = memories;
        await chars.update(charId, { extensions } as any, undefined, { skipVersionSnapshot: true });
      } catch (error) {
        logger.warn({ err: error, sceneChatId: body.sceneChatId, charId }, "[scene/conclude/commit] memory write failed");
      }
    }

    // 3. Mark scene concluded.
    await chats.updateMetadata(body.sceneChatId, { ...sceneMeta, sceneStatus: "concluded" });

    // 4. Clean up origin chat metadata — remove scene-busy state.
    const originChat = await chats.getById(originChatId);
    if (originChat) {
      const originMeta = parseMetadata(originChat);
      delete originMeta.activeSceneChatId;
      delete originMeta.sceneBusyCharIds;
      await chats.updateMetadata(originChatId, originMeta);
    }

    // 5. Disconnect the chats — scene is over.
    await chats.disconnectChat(body.sceneChatId);

    return {
      narratorMessageId: narratorMessage.id,
      originChatId,
    } satisfies SceneConcludeCommitResponse;
  });
}
