# Slayer AI integration audit — base 6f8f121
Scope: source review of central chat, provider, workspace, tools, document, memory, automation and health modules. Prior Build and Memory/Omni CI runs passed; this does not establish live device behavior.

| Area | Status at base / change |
| --- | --- |
| Provider integration | AIClient handles streaming and tool loops, provider fallbacks; live provider tests still needed. Added per-response usage ledger; missing usage flagged; counts are not invoices. |
| Output budget | AIEngine.agent previously expands displayed limit by 4; assistant now opts into requested per-call cap. RPG retains its previous behavior. |
| Privacy | ChatRunner cross-chat search previously included personal-context-disabled chats. Filtered in both project and global search; explicitly shared project files still apply. |
| Documents | FileStore accepts up to 100 MB documents; Office extraction has internal bounds. Added literal source search with offset and bounded excerpts. Not semantic indexing or streaming extraction. |
| Memory | WorkspaceStore/MemoryStore immutable revisions, category/relationship retrieval, conflict detection and scope; real two-device tests pending. Not model retraining. |
| Media | MediaArchive retains original bytes and derived analyses; actual iCloud sync, audio/video extraction and file provider behavior require device test. |
| Apple integrations | HealthDashboard local read/write only with OS access; added opt-in EventKit chat read/create with per-call approval and readback. No update/delete, HealthKit chat access, Shortcuts or always-on monitoring. |
| Backup | Added user-selected folder copy with per-file SHA-256 and manifest, not atomic across shared edits; no automatic restore or keychain export. |
| Autonomy | ExpertEngine bounded model consultations, TaskJournal plans, AutomationCenter local reminder/diagnostic scheduling; not persistent independent agents or guaranteed background server execution. |
| Python | Requires separately configured and deployed runner; no live server tested. |
| GitHub | Existing scoped access, branch/PR and dispatch flows; not unlimited self-modification. |
| Web | Search/read/research present; no real interactive browser, arbitrary login or click tools. |
| Remaining | Native Numbers edit/read, semantic indexing, live voice/image generation, interactive app tools, persistent server/agent execution, local inference, generic MCP connectors, automatic backups/restore and full device E2E remain open. |

This audit is not a guarantee of full code review or runtime success. CI, user device permission and cloud sync tests must be checked separately.
