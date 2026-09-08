# Moyeo Invite Link Design System

## 1. Atmosphere & Identity

A calm, trustworthy handoff from a shared Korean travel invitation into the Moyeo mobile app. The signature is a paper-like invitation ticket: a softly elevated white surface, restrained indigo accents, and a perforation cue that makes the invite code feel tangible without adding decorative clutter.

## 2. Color

| Role | Token | Value | Usage |
|---|---|---:|---|
| Page background | `--color-background` | `#F9FAFB` | Document canvas |
| Surface | `--color-surface` | `#FFFFFF` | Invitation card and controls |
| Surface muted | `--color-surface-muted` | `#F3F4F6` | Code well and unavailable state |
| Primary | `--color-primary` | `#4F46E5` | App-open action, links, focus |
| Primary hover | `--color-primary-hover` | `#4338CA` | Primary action hover |
| Primary soft | `--color-primary-soft` | `#EEF2FF` | Brand mark backing and guidance |
| Text primary | `--color-text-primary` | `#111827` | Headings and body |
| Text secondary | `--color-text-secondary` | `#6B7280` | Supporting copy |
| Text light | `--color-text-light` | `#9CA3AF` | Disabled labels |
| Border | `--color-border` | `#E5E7EB` | Surface and control boundaries |
| Success | `--color-success` | `#047857` | Copy confirmation |
| Error | `--color-error` | `#B91C1C` | Invalid link state |
| Error soft | `--color-error-soft` | `#FEF2F2` | Invalid icon backing |

Only these tokens may appear in CSS. Accent color is reserved for interaction and the small identity mark.

## 3. Typography

- Primary family: platform-native Korean sans (`-apple-system`, `BlinkMacSystemFont`, `Apple SD Gothic Neo`, `Noto Sans KR`, system sans). This keeps the handoff dependency-free while matching SUIT’s clean mobile UI character.
- Mono family: `ui-monospace`, `SFMono-Regular`, `Menlo`, monospace, used only for the invite code.
- Display: `--text-display` (`clamp(1.75rem, 7vw, 2.5rem)`), 700, 1.25.
- Title: `--text-title` (`1.125rem`), 700, 1.35.
- Body: `--text-body` (`0.9375rem`), 400, 1.6.
- Label: `--text-label` (`0.875rem`), 600, 1.45.
- Caption: `--text-caption` (`0.75rem`), 500, 1.5.
- Essential Korean copy wraps and grows; it is never ellipsized.

## 4. Spacing & Layout

- Base unit: 4 px.
- Scale: `--space-1` 4 px, `--space-2` 8 px, `--space-3` 12 px, `--space-4` 16 px, `--space-5` 20 px, `--space-6` 24 px, `--space-8` 32 px, `--space-10` 40 px, `--space-12` 48 px.
- Page gutter: `--page-gutter`, fluid from 16 px to 32 px.
- Content width: `--content-max` 480 px for the invitation task; footer may use the same limiter.
- Pattern: StyleGallery `cover` (https://github.com/changeroa/StyleGallery/blob/main/patterns/viewport-shell/cover.md), composed with `content-limiter` and `stack`.
- Scroll owner: the document; there are no internal scroll containers or fixed regions.
- At wider widths the card uses more breathing room, while the task remains one column. At 375 px it remains a single readable column without horizontal overflow.

## 5. Components

### Brand Lockup
- **Structure**: linked or static official Moyeo wordmark image.
- **Variants**: header only.
- **Spacing**: `--space-2`, `--space-3`.
- **States**: static.
- **Accessibility**: meaningful `alt="Moyeo"`, fixed intrinsic dimensions.
- **Motion**: none.
- **Layout**: cluster.

### Action Button
- **Structure**: semantic anchor for navigation or button for clipboard action, icon plus label.
- **Variants**: primary, secondary, unavailable.
- **Spacing**: `--space-3`, `--space-4`, `--space-5`.
- **States**: default, hover, active, focus-visible, disabled; copy action additionally has success and error feedback.
- **Accessibility**: minimum 44 px target, visible focus, state copy in an `aria-live="polite"` region, SVG is decorative.
- **Motion**: action-swap mechanism adapted from beui.dev: 160 ms opacity/transform swap for copy state; reduced motion removes transforms. Primary press scales to 0.98.
- **Layout**: full-width cluster centered in the card.

### Invite Code Well
- **Structure**: labelled region, code text, copy action.
- **Variants**: valid only.
- **Spacing**: `--space-2`, `--space-3`, `--space-4`.
- **States**: default; nested action success/error.
- **Accessibility**: token rendered with `textContent`, wraps with `overflow-wrap: anywhere`, copy button has a complete accessible name.
- **Motion**: none beyond nested action state.
- **Layout**: wrapping cluster; code may shrink before the action.

### Status Panel
- **Structure**: icon backing, heading, explanation.
- **Variants**: guidance, invalid, store unavailable.
- **Spacing**: `--space-2`, `--space-3`, `--space-4`.
- **States**: informational and error.
- **Accessibility**: not color-only; icon and explicit Korean copy communicate state.
- **Motion**: none.
- **Layout**: media object or stack at narrow widths.

### Invitation Card
- **Structure**: eyebrow, heading, explanation, action stack, divider, code well, guidance.
- **Variants**: valid and invalid.
- **Spacing**: `--space-3` through `--space-8`.
- **States**: valid, invalid, long/unbroken input stress.
- **Accessibility**: one `h1`, logical reading order, no automatic navigation or acceptance.
- **Motion**: a single 400 ms initial opacity/translate reveal; disabled under reduced motion.
- **Layout**: stack inside the document-scroll cover.

## 6. Motion & Interaction

| Token | Value | Usage |
|---|---|---|
| `--duration-micro` | 120 ms | Press and color feedback |
| `--duration-standard` | 160 ms | Copy label/icon state swap |
| `--duration-entry` | 400 ms | Initial card reveal |
| `--ease-out` | `cubic-bezier(0.16, 1, 0.3, 1)` | Transform and opacity |

Only `transform`, `opacity`, and `filter` may animate. Motion indicates load completion or an interaction state. `prefers-reduced-motion: reduce` removes transforms and transition/animation durations. No app opening, invite acceptance, or store navigation occurs automatically.

## 7. Depth & Surface

Strategy: restrained mixed surface treatment inherited from Moyeo mobile. The invitation card uses a white surface, border, and the mobile card’s two-layer low-opacity shadow. Nested controls use tonal shifts and borders rather than additional floating cards. No gradients, glass, or decorative animation.

- `--radius-control`: 12 px.
- `--radius-card`: 24 px.
- `--shadow-card`: `0 16px 40px rgba(17, 24, 39, 0.06), 0 4px 12px rgba(17, 24, 39, 0.04)`.

## 8. Accessibility Constraints & Accepted Debt

### Constraints

- WCAG 2.2 AA: 4.5:1 body contrast, 3:1 large text and non-text UI, visible focus on every interactive element.
- Full keyboard reachability, 44 px targets, semantic landmarks, status announcements, reduced-motion support, 200% text zoom resilience, and no horizontal content scroll at 375 px.
- Invalid and unavailable states name the recovery action. Untrusted URL data is validated before use and inserted only as text or URL-encoded path data.

### Accepted Debt

| Item | Location | Why accepted | Owner / Exit |
|---|---|---|---|
| Store downloads unavailable | `config.js`, invitation page | Production identifiers are configured, but both public listing checks returned HTTP 404 on 2026-09-08; active URLs would mislead users | Release owner verifies each public listing, then enables only its matching flag |
| Physical-device link dispatch | Fresh signed iOS and Android installs | Direct association files, Apple CDN, and Google Digital Asset Links verification passed, but OS dispatch was not exercised on physical devices | Release owner tests canonical HTTPS invites on fresh signed installs before release |
| Browser visual/Lighthouse QA pending | rendered static page | Browser-driving tools are unavailable to this child task | Parent runs real-browser QA at 375/768/1280 px and mobile/desktop Lighthouse |
