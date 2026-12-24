# Design and Code Guidelines

This document defines the shared conventions for PiliPlus. Prefer extending an existing token or reusable component over introducing a page-specific variant.

## Design system

### Foundations
- Use the active Material 3 `ColorScheme` for surfaces, content, borders, and interaction states. Avoid hard-coded colors in reusable UI.
- Use `Style` in `lib/common/style.dart` for shared spacing, dimensions, aspect ratios, and corner radii.
- Use `AppMotion` in `lib/common/motion/app_motion.dart` for durations and curves. Keep motion short, purposeful, and non-essential to task completion.
- Respect the configured typography and font preferences. Use semantic `TextTheme` styles before defining one-off text sizes.

### Components and layout
- Prefer shared widgets in `lib/common/widgets/` for patterns used by multiple features.
- Use consistent page gutters, section spacing, control heights, and radius tokens. A one-off value is acceptable only when the layout has a clear content-specific reason.
- Use surface-container roles to establish hierarchy; do not add decorative gradients, shadows, or borders without a functional purpose.
- Interactive elements must expose clear pressed, focused, hovered, selected, disabled, and loading states where applicable.
- Keep touch targets usable and preserve existing accessibility semantics, labels, and focus behavior.
- Clip media to the same radius as its containing card. Preserve Hero tags and other navigation/transition behavior when changing presentation.
- Do not change established navigation, gestures, or business behavior as part of a visual-only refactor.

## Dart and Flutter code conventions

### Structure
- Keep feature-specific screens, controllers, and widgets within their feature directory.
- Put genuinely reusable presentation components in `lib/common/widgets/`; put shared design tokens and motion values in their existing common locations.
- Keep API/data transformations out of build methods. Extract non-trivial calculations and repeated widget trees into named helpers or focused widgets.
- Prefer small, cohesive widgets over deeply nested build expressions. Avoid abstractions that are used only once unless they materially clarify complex logic.

### Style and correctness
- Follow `analysis_options.yaml` and the repository's Dart formatter settings. Do not suppress analyzer diagnostics broadly.
- Use package imports for project code, meaningful names, explicit return types for declarations, and immutable/final values when reassignment is unnecessary.
- Prefer `const` constructors and literals when possible; avoid redundant containers and unnecessary intermediate collections.
- Keep asynchronous work, subscriptions, controllers, focus nodes, and animation resources paired with appropriate cancellation/disposal.
- Guard asynchronous UI updates against disposed state. Handle expected failures at the boundary and provide user-visible feedback where appropriate.
- Keep callbacks lightweight; move multi-step operations into named methods.
- Add or update tests when behavior changes. Pure presentation refactors should preserve behavior and avoid unrelated logic changes.

## Change workflow

1. Search for an existing token, component, helper, or feature pattern before adding another.
2. Make the smallest coherent change and keep formatting consistent with adjacent code.
3. Review the diff for behavior changes, duplicate constants, accidental dependency changes, and unrelated edits.
4. Run the relevant formatter, analyzer, and tests when a local Flutter toolchain is available; report checks that were not run rather than implying they passed.
5. Keep commits focused and describe the intent in imperative, specific commit messages.

## Scope boundaries

- Do not update dependency versions or modify vendored/third-party code as part of routine UI or style cleanup.
- Do not mix broad formatting churn with functional changes.
- Preserve platform-specific behavior unless a deliberate cross-platform change is part of the task.
