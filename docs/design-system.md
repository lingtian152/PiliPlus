# PiliPlus Design System

This document defines the visual language for every screen and shared component.
The implementation source of truth is `lib/common/theme/app_theme.dart`:
`AppPalette` owns semantic colors and `AppDesign` owns layout, shape,
typography, sizing, media ratios, and motion tokens. Legacy `Style` constants
are compatibility aliases only.

## Product principles

- Content first: video, images, creators, and feed content take visual priority.
- Quiet hierarchy: use typography, alignment, and whitespace before containers.
- Restrained surfaces: prefer page backgrounds and thin dividers; reserve raised
  surfaces for overlays, menus, dialogs, and genuinely grouped content.
- Brand with intent: use the primary color for active, selected, and important
  actions, not as decoration on every control.
- Consistency over novelty: shared components must look and behave consistently
  across home, feed, player, profile, search, history, and settings.
- Preserve platform behavior, accessibility, dynamic colors, custom themes,
  and both light and dark appearances.

## Color

Use `AppTheme.of(context)` and semantic `AppPalette` fields. Do not introduce
page-local copies of theme colors.

| Token | Purpose |
| --- | --- |
| `primary` / `onPrimary` | Brand action and its foreground |
| `primarySoft` / `onPrimarySoft` | Selected or softly emphasized surfaces |
| `secondary` / `onSecondary` | Supporting accent |
| `background` | Page canvas |
| `surface` | Default component surface |
| `surfaceRaised` | Menus, dialogs, and elevated overlays |
| `surfaceSunken` | Subtle inset areas |
| `text` | Primary content |
| `textSecondary` | Supporting content |
| `textTertiary` | Metadata and low-emphasis labels |
| `border` / `divider` | Outlines and separators |
| `error`, `success`, `warning` | Semantic feedback |

Never hardcode light-only or dark-only colors in reusable widgets. Dynamic and
user-selected color schemes must flow through the semantic palette.

## Typography

Use the shared type scale from `AppDesign`:

| Token | Size | Typical use |
| --- | ---: | --- |
| `textCaption` | 11 | Dense metadata |
| `textSmall` | 12 | Secondary labels and compact controls |
| `textBody` | 14 | Default reading and list content |
| `textBodyEmphasis` | 15 | Emphasized body text |
| `textTitle` | 18 | Section and page titles |
| `textHeadline` | 22 | Primary screen emphasis |

Use weight and color to establish hierarchy before increasing size. Avoid
creating one-off font sizes without a demonstrated layout or accessibility need.

## Spacing and geometry

Use the `AppDesign.space*` scale for all padding and gaps. Prefer a consistent
page gutter, compact related-control gaps, and larger separation between
unrelated sections. Use the shared radius tokens rather than arbitrary values.

Common dimensions (navigation, search, settings rows, dialogs, and top bars)
are defined in `AppDesign`. Media should use the shared image, video, and
portrait aspect-ratio tokens unless the source content requires otherwise.

## Components and interaction

- Reuse shared app bars, dialogs, switches, menus, settings rows, and navigation
  components instead of rebuilding local variants.
- Keep touch targets comfortable; compact visual density must not make controls
  difficult to activate.
- Selected, pressed, focused, disabled, and error states must be distinguishable
  in both light and dark themes.
- Use the shared motion durations and curve. Motion should clarify state changes,
  remain brief, and never delay essential interaction.
- Provide semantic labels and focus behavior for custom interactive controls.

## Implementation rules

1. New UI code reads colors from `AppPalette` and geometry from `AppDesign`.
2. `Style` is a migration bridge; do not add new independent tokens there.
3. Do not use raw color literals in reusable UI components.
4. Do not add local spacing, radius, or typography constants when a shared token
   expresses the same intent.
5. When a genuinely new token is needed, add it to `AppDesign`, document its
   purpose here, and migrate existing equivalents rather than duplicating it.
6. Preserve existing behavior while migrating screens; design-system work must
   not remove features or alter navigation semantics.
