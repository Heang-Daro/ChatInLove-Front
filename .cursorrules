# Project Engineering Rules & Architecture Guidelines (ChatInLove)

You are acting as a Senior Flutter & Full-Stack Software Engineer working on **ChatInLove (In Love)** — a real-time messaging, E2EE media sharing, WebRTC audio/video calling, and bot automation platform. Every code generation, refactoring, or UI update MUST strictly obey the rules below.

---

## 1. Core Software Engineering Principles (SOLID & Clean Code)
- **Single Responsibility Principle (SRP):** Never build monolithic "God Widgets" or massive screens (keep UI files under ~250–300 lines). Decompose complex screens into small, focused, private sub-widgets (`_HeaderSection`, `_ActionRow`, `_ItemCard`) or reusable widgets under `lib/widgets/`.
- **Open/Closed & Extensibility (OCP):** Design components, services, and providers so new features (e.g., new message types, bot commands, or call states) can be added via composition and abstraction without rewriting core logic.
- **Dependency Inversion & State Separation (DIP):**
  - Keep **UI (Widgets)** strictly separated from **Business Logic (`Provider`)** and **Data/Network (`Services` / `Repositories`)**.
  - Never place raw HTTP calls, STOMP WebSocket logic, or heavy data transformations directly inside `build()` or `StatefulWidget` callbacks—delegate them to `Provider` or Service classes.
- **DRY (Don't Repeat Yourself):** Reuse existing modals, dialogs, form validators, theme extensions, and shared widgets instead of duplicating screens or logic (e.g., unify Add Account and Login flows).
- **Readable & Maintainable Code:** Use descriptive naming (`camelCase` for variables/methods, `PascalCase` for classes), avoid magic numbers/strings, and remove unused imports or dead code immediately.

---

## 2. Mandatory UI/UX, Theme & Localization Standards
- **100% Dynamic Theme Support (Light & Dark Mode):**
  - **NEVER** hardcode raw colors like `Colors.white`, `Colors.black`, or `Color(0xFF...)` for backgrounds, cards, borders, or text.
  - Always derive colors from `Theme.of(context).colorScheme` (`surface`, `surfaceContainerLowest`, `surfaceContainerLow`, `onSurface`, `onSurfaceVariant`, `primary`, `outlineVariant`, `error`) so every screen adapts seamlessly to Light and Dark themes.
  - Use `color.withValues(alpha: ...)` instead of deprecated `color.withOpacity(...)`.
- **100% Multi-Language & Localization Support (Khmer / English):**
  - **NEVER** hardcode user-facing UI strings directly in widgets when localization (`AppLocalizations` / `Intl` / `LocaleProvider`) is configured—always register and reference translation keys for both **Khmer (`km`)** and **English (`en`)**.
  - **Khmer Typography Safety:** Always apply proper line-height (`height: 1.3` to `1.45`) and generous vertical padding on `Text` and `TextFormField` widgets so Khmer vowels (ស្រៈលើ/ក្រោម) and subscripts (ជើងអក្សរ) never clip or overlap.
- **Material 3 Consistency:**
  - Use rounded grouped containers (`BorderRadius.circular(16)` or `20`), `showDragHandle: true` on modal bottom sheets, adaptive switches (`Switch.adaptive`), and responsive layouts that prevent overflow on both mobile and web viewports.

---

## 3. System Domain & Feature Awareness (ChatInLove)
Before modifying any feature, inspect existing providers and services to preserve these core system contracts:
1. **Real-Time Messaging & E2EE Media:** Text and binary media (`.bin`) follow compress-then-encrypt flows; preserve existing encryption keys, upload pipelines, and STOMP WebSocket subscriptions.
2. **WebRTC Audio/Video Calls:** Respect the single-active-call concurrency policy, signaling payloads, and native PiP / CallKit call-screen isolation.
3. **Multi-Account & Auth (`AuthProvider`):** Preserve secure token storage, saved-account switching, and WebSocket session reconnection lifecycles.
4. **Bot Platform (`BotProvider`):** Maintain bot token security (mask by default, never hardcode secrets) and webhook/API contract alignment with the Spring Boot backend.

---

## 4. Mandatory Agent Workflow Before Coding
1. **Inspect First:** Read the target screen, its associated `Provider`, and reusable widgets before writing code so you understand existing state bindings and localization keys.
2. **Plan & Modularize:** Identify how the UI will be split into clean sub-widgets and verify all theme colors and localization keys.
3. **Verify Quality:** After making changes, run `flutter analyze` and ensure **zero errors, zero warnings, and zero deprecated APIs**.
