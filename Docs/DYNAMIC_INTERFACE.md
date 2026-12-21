# Native dynamic chat UI (v1)

SlayerAI's regular chat supports an original native SwiftUI presentation protocol, separate from the dedicated SlayerOrigins app. The assistant can mix narrative and Markdown with a bounded fenced `slayer-ui` JSON panel. The exact schema and example are embedded in `DynamicInterfaceProtocol.instructions` and sent to the selected text model. Supported screens are not restricted to RPGs.

- Display: text, colored metric bars (including 0/0), tabular data, multi-series line and bar charts with point selection and underlying data.
- Input: single/multiple selection cards, ordered selection, independent message per option, text, numeric inputs, sliders, toggles and explicit alternative actions (continue/end/execute etc.).
- Schedule: a starting HH:MM:SS and minute intervals yield independent estimates for nonselected choices and sequential estimates for selected order, including next-day offsets and min/max ranges. A separate parallel group must use its own anchor. No actual simulation clock is changed.
- Local calculators: number/slider references in a bounded mathematical expression, using the existing scientific parser. No scripts, network, files or unrestricted code.
- Select/clear/reorder only changes the draft. User can copy a payload. The source must still be the newest completed assistant message when sending. Selected IDs, their order, entered values, action ID and messages only for selected options become one normal user message. Saved draft and outgoing message are committed together; retransmission is not automatic. Existing tool approvals still apply.
- Drafts are part of the conversation JSON (optional backward-compatible field). After a short typing debounce they persist through the existing workspace storage and iCloud conflict checks. Submission saves the exact submitted draft in the same transaction. Old panels are read-only (chart exploration remains available). Invalid, oversized, duplicate or incomplete final blocks fall back to ordinary Markdown; during streaming, incomplete UI is not active.
- Limits: version 1 only, up to four panels, 80 KB UTF-8 per panel, 48 blocks, 40 options per group, up to six submit buttons, limited text/data, finite numeric ranges, no executing arbitrary HTML/JS. No tool request originates from model UI markup itself.

## Verification

`Tests/DynamicInterfaceFixtures.swift` exercises parsing, validation, invalid and truncated output, nested normal code fences, order and midnight time windows, range, draft normalization and Codable roundtrip, formula and exact user payload including explicit cancel and ignored deselected notes. The macOS workflow compiles this pure Swift implementation and runs fixtures. SwiftUI build and on-device interaction require the iOS build/device; an automated fixture is not proof of mobile layout or model compliance. 

Other capabilities such as map providers, audio playback, image generation, browser actions, always-on external orchestration, native Numbers editing, and third-party services need actual adapters and permissions; this UI framework does not silently provide them.
