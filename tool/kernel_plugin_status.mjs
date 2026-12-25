import fs from 'node:fs';
import path from 'node:path';

// Copied into the staged SDK below. Keep this projection self-contained and
// allow-list scalar readings only. peek()/stats() do not consume quota or
// advance the character clock. Never serialize service objects or full config.
export function inspectRuntime(ctx) {
  const snapshot = {
    uptime: Math.floor(process.uptime()),
    memory: process.memoryUsage().rss,
    node: process.version,
  };
  try {
    const {energy, frozen, activities, interests, notes} = ctx.get('ondra-life-rhythm').stats();
    snapshot.life = {energy, frozen, activities, interests, notes};
  } catch { /* Optional service. */ }
  try {
    const gate = ctx.get('ondra-proactive-gate');
    const {buckets, budget, quietNow, circuitOpen, retryUntil, mutedUntil, at} = gate.peek();
    // The global rate limit and the budget for unsolicited conversation
    // count different things. A caller may also supply a rhythm override.
    snapshot.contact = {
      enabled: gate.available, quiet: quietNow, paused: circuitOpen,
      muted: mutedUntil > at, retrying: retryUntil > at,
      start: gate.settings.quietStart, end: gate.settings.quietEnd,
      dayUsed: buckets.day.used, dayCap: buckets.day.cap,
      used: budget.used, cap: budget.quota, remaining: budget.remaining,
    };
    const rhythm = ctx.get('ondra-proactive-quota');
    if (rhythm?.available) snapshot.contact.base = rhythm.quota(at).base;
  } catch { /* Optional service. */ }
  try {
    const {enable, maxChars, reviewEnabled, reviewMaxRounds} = ctx.get('ondra-filter-chain').settings;
    snapshot.filter = {enable, maxChars, reviewEnabled, reviewMaxRounds};
  } catch { /* Optional service. */ }
  try {
    const {enable, assistedRecall, fuse} = ctx.get('ondra-memory-recall').settings;
    snapshot.recall = {enable, assistedRecall, fuse};
  } catch { /* Optional service. */ }
  return snapshot;
}

// Reuse the loader's diagnostic projection. The SDK response deliberately
// leaves out configuration, source paths, prompts and service records.
export function installPluginStatus(root) {
  const module = name => path.join(root, '@deepseek-ai', name, 'lib', 'index.js');
  function replace(file, marker, patch) {
    const text = fs.readFileSync(file, 'utf8');
    if (text.split(marker).length !== 2) throw new Error('Unsupported DSH plugin diagnostics layout: ' + file);
    fs.writeFileSync(file, text.replace(marker, () => patch + marker));
  }
  const boot = module('dsh-app-boot');
  replace(boot, 'export { FAIL_LOUD_RELEASE_TIMEOUT_MS,', 'export { pluginState as ondraPluginState };\n');
  // Construct a local, unregistered wire adapter with the SDK's own
  // validation. Registering a second complete pi-ai plugin would duplicate
  // its catalog and prevent GGUF fallback while a user API is configured.
  const piAi = module('dsh-llm-pi-ai');
  replace(piAi, 'export { Config, PiAiAdapter,',
      'export { resolveProfiles as ondraResolveProfiles };\n');
  // Observe the same projected input that the adapter receives. Do not call
  // the withdrawal service again or fall back to the unprojected request.
  replace(module('dsh-llm'), 'iterator = dispatch(this.forAdapter(forRecipient, adapter))[Symbol.asyncIterator]();',
      'if (forRecipient.sessionId != null) {\n' +
      '\t\t\t\t\ttry { this.ctx.get("ondra-filter-chain")?.inspection?.dispatched?.(forRecipient); }\n' +
      '\t\t\t\t\tcatch { /* Diagnostics must never interrupt dispatch. */ }\n' +
      '\t\t\t\t}\n\t\t\t\t');
  const server = module('dsh-sdk-jsonrpc-server');
  // Arm only the exact, explicitly requested prompt. Do not change the message
  // source or store the inspection flag/content in the durable session.
  replace(server, 'rec.handle.agent.followup(message);', `if (params.ondraInspect === "summary" || params.ondraInspect === "content") {
                try {
                    const session = rec.handle.agent.session;
                    const sessionId = String(session.id);
                    const messageId = message.id;
                    this.ctx.get("ondra-filter-chain")?.inspection?.watch(session, messageId, params.ondraInspect,
                        report => this.transport.notify("ondra.inspection", {sessionId, messageId, report}));
                } catch { /* Missing observers must never prevent a message from being sent. */ }
            }
            `);
  replace(server, 'case "initialize": return this.initialize(params);', `case "ondra/reminders/receipts": {
                if (!this.initialized) throw new Error("Initialize the SDK first");
                const schedule = this.ctx.get("schedule");
                if (!schedule) return { receipts: [] };
                const receipts = [];
                for (const task of await schedule.entries()) {
                    const latest = task.lastDelivery;
                    if (!latest || params?.seen?.[task.id] === latest.messageId) continue;
                    const history = [];
                    let before;
                    do {
                        const page = await schedule.history({id: task.id, limit: 100, before});
                        if (!page.records) break;
                        history.push(...page.records);
                        before = page.nextBefore;
                    } while (before);
                    for (const delivery of history.reverse()) {
                        if (delivery.targetSessionId?.startsWith("ondra-")) receipts.push({
                            id: task.id, title: delivery.title ?? task.title,
                            messageId: delivery.messageId, at: delivery.deliveredAt
                        });
                    }
                }
                return {receipts};
            }
            case "ondra/model/warmup": {
                if (!this.initialized) throw new Error("Initialize the SDK first");
                const llm = this.ctx.get("llm");
                const signal = AbortSignal.timeout(45000);
                let received = false;
                let outputTokens = 0;
                let finish;
                for await (const chunk of llm.adapterStream({
                    provider: this.provider, model: this.model, signal, system: "", tools: [],
                    messages: [{ role: "user", content: [{ type: "text", text: "." }] }],
                    maxTokens: 1
                })) {
                    if (["text-delta", "reasoning-delta"].includes(chunk.type) && chunk.text) received = true;
                    if (chunk.type === "usage") outputTokens = chunk.usage?.outputTokens ?? 0;
                    if (chunk.type === "finish") {
                        finish = chunk.reason?.kind;
                        if (["error", "aborted"].includes(finish))
                            throw new Error(chunk.reason.failure?.message ?? "模型预热失败");
                    }
                }
                if (!received && !(finish === "length" && outputTokens > 0))
                    throw new Error("模型预热没有返回正文");
                return { ready: true };
            }
            case "ondra/memory/archive": {
                if (!this.initialized) throw new Error("Initialize the SDK first");
                const core = this.ctx.get("ondra-memory-core");
                if (!core?.available || !core.archivePage || !core.restoreArchived)
                    throw new Error("Memory archive unavailable");
                if (params?.action === "list") return core.archivePage(params);
                if (params?.action === "restore") return core.restoreArchived(params);
                throw new Error("Invalid memory archive action");
            }
            case "ondra/plugins/status": {
                if (!this.initialized) throw new Error("Initialize the SDK first");
                const { ondraPluginState, getDshRuntimeVersion } = await import("@deepseek-ai/dsh-app-boot");
                const plugins = Array.from(this.ctx.get("loader").entries(), entry => {
                    const { id, state, version } = ondraPluginState(this.ctx, entry);
                    return { id, state, version };
                });
                const result = { version: getDshRuntimeVersion(), plugins };
                if (params?.ondraInspect === true) {
                    result.inspection = (${inspectRuntime.toString()})(this.ctx);
                }
                return result;
            }
            `);
}
