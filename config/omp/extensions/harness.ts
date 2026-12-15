import type { ExtensionAPI } from "@oh-my-pi/pi-coding-agent";

const MAX_NUDGES = 3;

const BLOCKED_BASH_PATTERNS: Array<{ re: RegExp; reason: string }> = [
	{ re: /(?:^|[;&|]\s*)sudo\b/, reason: "Never run sudo; ask the user to run privileged commands." },
	{ re: /(?:^|[;&|]\s*)doas\b/, reason: "Never run doas; ask the user to run privileged commands." },
	{ re: /\b(?:nh\s+os\s+switch|nixos-rebuild\s+switch)\b/, reason: "Never run a NixOS switch yourself; ask the user to run `nh os switch ~/dots`." },
	{ re: /(?:^|[;&|]\s*)(?:reboot|poweroff|shutdown)\b/, reason: "Never reboot or power off the machine." },
	{ re: /\brm\s+-[^\n]*r[^\n]*f[^\n]*\s+\/(?:\s|$)/, reason: "Refusing destructive rm -rf on root." },
	{ re: /\bgit\s+push\b[^\n]*(?:--force|-f)\b/, reason: "Refusing force-push without explicit user confirmation." },
	{ re: /\bgit\s+reset\s+--hard\b/, reason: "Refusing `git reset --hard` without explicit user confirmation." },
];

const SECRET_PATHS = [
	"/var/lib/sops-nix/key.txt",
	"/persist/var/lib/sops-nix/key.txt",
	".config/sops/age/keys.txt",
];

const EDIT_TOOLS = new Set(["edit", "write", "ast_edit"]);

const VERIFY_CMD_RE =
	/\b(zig\s+(?:build|test)|nix\s+(?:build|flake\s+check|eval)|pre-commit|audit\.sh|cargo\s+(?:test|check|clippy)|pytest|ruff|pyright|mypy|npm\s+(?:test|run\s+(?:test|lint|build|check))|bun\s+test|go\s+(?:test|vet|build)|make\s+(?:test|check)|tsc\b|eslint\b|shellcheck\b|qml-check)\b/;

const PREMATURE_PUNT_RE =
	/\b(left as an exercise|you can now run (?:the )?(?:tests?|build)|rest of the (?:file|implementation) remains|i(?:'ll| will) stop here|remaining (?:items?|tasks?) can be done|todo:\s*implement)\b/i;

function extractAssistantText(messages: unknown): string {
	if (!Array.isArray(messages)) return "";
	for (let i = messages.length - 1; i >= 0; i--) {
		const msg = messages[i] as { role?: string; content?: unknown } | null;
		if (!msg || msg.role !== "assistant") continue;
		if (typeof msg.content === "string") return msg.content;
		if (Array.isArray(msg.content)) {
			return msg.content
				.map(part => {
					const p = part as { type?: string; text?: string } | null;
					return p && p.type === "text" && typeof p.text === "string" ? p.text : "";
				})
				.join("\n");
		}
		return "";
	}
	return "";
}

function getStringField(input: Record<string, unknown>, keys: string[]): string {
	for (const k of keys) {
		const v = input[k];
		if (typeof v === "string" && v.length > 0) return v;
	}
	return "";
}

export default function harness(pi: ExtensionAPI): void {
	pi.setLabel("Dots Harness");

	let strictMode = true;
	let needsVerification = false;
	let nudges = 0;
	let isAutoContinuation = false;
	const editedFiles = new Set<string>();
	const pendingVerifyIds = new Set<string>();

	const resetRunState = () => {
		needsVerification = false;
		nudges = 0;
		editedFiles.clear();
		pendingVerifyIds.clear();
	};

	pi.on("session_clear", () => {
		resetRunState();
	});

	pi.on("before_agent_start", () => {
		if (!isAutoContinuation) {
			nudges = 0;
		}
		isAutoContinuation = false;
	});

	pi.on("tool_call", async event => {
		const input = (event.input ?? {}) as Record<string, unknown>;

		if (event.toolName === "bash") {
			const cmd = getStringField(input, ["command", "cmd"]);
			for (const rule of BLOCKED_BASH_PATTERNS) {
				if (rule.re.test(cmd)) {
					return { block: true, reason: rule.reason };
				}
			}
			for (const secret of SECRET_PATHS) {
				if (cmd.includes(secret)) {
					return { block: true, reason: `Blocked access to secret key path: ${secret}` };
				}
			}
			if (VERIFY_CMD_RE.test(cmd) && typeof event.toolCallId === "string") {
				pendingVerifyIds.add(event.toolCallId);
			}
			return;
		}

		const path = getStringField(input, ["path", "file_path", "filePath"]);
		if (path) {
			for (const secret of SECRET_PATHS) {
				if (path.includes(secret)) {
					return { block: true, reason: `Blocked access to secret key path: ${secret}` };
				}
			}
		}
	});

	pi.on("tool_result", async event => {
		const id = typeof event.toolCallId === "string" ? event.toolCallId : "";
		if (EDIT_TOOLS.has(event.toolName) && !event.isError) {
			needsVerification = true;
			const input = (event.input ?? {}) as Record<string, unknown>;
			const path = getStringField(input, ["path", "file_path", "filePath"]);
			if (path) editedFiles.add(path);
			return;
		}

		if (id && pendingVerifyIds.delete(id)) {
			if (!event.isError) {
				needsVerification = false;
				editedFiles.clear();
			} else {
				return {
					additionalContext:
						"Verification failed. Fix the underlying error and re-run verification before concluding.",
				};
			}
		}
	});

	pi.on("agent_end", async (event, ctx) => {
		const agentKind = (ctx as { agent?: { kind?: string } }).agent?.kind;
		if (!strictMode || agentKind === "sub" || ctx.hasPendingMessages()) return;
		if (nudges >= MAX_NUDGES) return;

		const finalText = extractAssistantText((event as { messages?: unknown }).messages);
		const hasPunt = PREMATURE_PUNT_RE.test(finalText);
		if (!needsVerification && !hasPunt) return;

		nudges += 1;
		isAutoContinuation = true;

		const files = Array.from(editedFiles).slice(0, 8).join(", ");
		const reasons: string[] = [];
		if (needsVerification) {
			reasons.push(
				files
					? `You edited files (${files}) without running a passing build/test/lint check afterward.`
					: "You made edits without running a passing build/test/lint check afterward.",
			);
		}
		if (hasPunt) {
			reasons.push("Your response punted remaining work instead of finishing it.");
		}

		pi.sendUserMessage(
			`[Harness gate ${nudges}/${MAX_NUDGES}] Do not stop yet. ${reasons.join(" ")} Finish all remaining work, run the project's real build/test/lint commands to verify, and only report done once everything passes.`,
			{ deliverAs: "nextTurn", triggerTurn: true },
		);
	});

	pi.registerCommand("harness", {
		description: "Inspect or toggle the Dots verification harness (on|off|reset|status)",
		handler: async (args, ctx) => {
			const cmd = String(args ?? "").trim().toLowerCase();
			if (cmd === "off") strictMode = false;
			else if (cmd === "on") strictMode = true;
			else if (cmd === "reset") resetRunState();
			ctx.ui.notify(
				`harness: strict=${strictMode ? "on" : "off"} dirty=${needsVerification} files=${editedFiles.size} nudges=${nudges}/${MAX_NUDGES}`,
				"info",
			);
		},
	});
}
