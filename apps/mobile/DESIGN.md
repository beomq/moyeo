# Moyeo Mobile Design System

## 1. Product character

Moyeo is a calm, mobile-first Korean travel companion. Interfaces should feel trustworthy and organized, with travel data presented as a personal record rather than a gamified dashboard. New work preserves the existing SUIT typography, indigo primary color, white or near-black surfaces, and restrained elevation.

Global-trip implementation uses a new confirmed-personal-history map and history entry. The old trip-description-derived map remains deferred and must not become evidence of a personal visit.

## 2. Color system

- Focal accents (text, icons, selection, progress, links) use the themed `primary` token (`#4F46E5` light, `#6B66CC` dark).
- Filled action buttons with a white label use `buttonBackground` (`#4F46E5` light, `#6051D5` dark). The Filled and Elevated button themes already apply it; name the token only where a button sets its own background. Icon-only buttons keep `primary`.
- Positive or secondary accents use `secondary`/`success` (`#10B981`). Information uses `info` (`#3B82F6`); warnings and errors use their semantic tokens.
- Page backgrounds use `background` (`#F9FAFB` light, `#0D0D0F` dark). Cards use `surface` (white light, `#161619` dark).
- App appearance defaults to the operating-system setting and also offers explicit light/dark overrides. Android 12+ persists the selected override through `UiModeManager` so the system splash resolves the same `-night` resources.
- Text must use `textPrimary`, `textSecondary`, or `textLight`; borders use the themed `border`. Never introduce fixed colors when a semantic theme token exists.
- City travel regions use simplified OpenStreetMap administrative-boundary polygons with a translucent primary fill and visible border. Circular area approximations are not used. Map tiles remain third-party cartography and must retain visible attribution.

## 3. Typography

- SUIT is the sole application family.
- Identity-provider buttons are the exception: their labels use the platform system typeface required by each provider's branding guidance.
- Page titles use `AppTextStyles.titleLarge`; section titles use `titleMedium` or bold `bodySmall`; body and explanatory copy use `bodyMedium`, `bodySmall`, or `caption`.
- Existing English eyebrow labels use bold `caption`, letter spacing `0.8`, and uppercase. They identify a card or page section but never replace the Korean user-facing heading.
- My Page respects Dynamic Type up to a deliberate 1.35x ceiling so text remains useful without reproducing the reported oversized UI. Within that ceiling, text must not clip; prefer wrapping and vertical growth over shrinking or ellipsis for essential amounts, trip names, and accessibility labels.

## 4. Spacing and layout

- Use the 4 px `AppSpacing` scale. Default screen horizontal inset is 24 px on My Page; card internals use 20 px.
- Related elements use 4–12 px gaps; cards and major sections use 16–24 px gaps.
- My Page is one vertically scrolling column. Cards stretch to the available width and should not create nested vertical scrolling.
- My Page contains only a compact, tappable map preview with a concise title/affordance; city summaries and trip markers belong to the dedicated travel-map screen.
- The dedicated travel-map screen owns the interactive map, attribution, polygon legend, city markers, and progressive disclosure of trips for the selected city.

## 5. Shape, borders, and elevation

- My Page cards use `AppDecorations.borderXLarge` (24 px), a half-opacity themed border, and the existing subtle 10 px/4 px shadow treatment.
- Interactive controls follow the global 12 px button radius and minimum 44 px touch target.
- Avoid decorative floating cards inside cards. Map controls and city-region fills should be few, purposeful, and visually tied to the containing card.

## 6. Components and states

- Reuse `ProfileInfoCard`, `ProfileBudgetCard`, statistics cards, `LoadingIndicator`, and `AppErrorState` conventions.
- Social sign-in buttons preserve provider colors and marks. The Google button uses its white/light treatment on both app themes so it remains a white rectangle on the dark login surface.
- Loading, empty, success, and failure are explicit. A statistics failure must not hide independently available trip-location history.
- The budget card discloses when approved reference rates fill missing live rates; it never implies that the figure is a real-time quote.
- The My Page travel-map preview groups trips by the city recorded in trip metadata, fills one polygon per resolved city, exposes a 44 px tap target, and navigates to the dedicated map screen.
- The dedicated travel-map screen renders the same polygons and one marker per colored city. A marker identifies the city and visit count; tapping it opens the city’s trip titles, and each trip can open its workspace.
- Loading and empty states are explicit on both surfaces. Statistics errors must not hide independently resolved travel-map regions.

## 7. Motion and interaction

- Motion is restrained: platform scrolling, refresh, and standard theme transitions are sufficient.
- iOS and Android 11-or-lower use one fixed dark Moyeo launch surface because those native launch stages cannot read the Flutter theme preference. Android 12+ selects light/dark launch resources from the persisted application night mode.
- iOS and Android 11-or-lower use one fixed dark Moyeo launch surface because those native launch stages cannot read the Flutter theme preference. Android 12+ selects light/dark launch resources from the persisted application night mode.
- The My Page map preview disables pan/zoom so its whole surface communicates navigation. The dedicated screen enables standard map pan and pinch zoom without decorative motion.
- Neither map requests device location, infers a city from individual place coordinates, geocodes at runtime, prefetches tiles, or adds attention-seeking animation.
- Pull-to-refresh remains the single refresh gesture for profile, stats, and map data. Repeated refreshes must not duplicate city regions.
- Account deletion uses a destructive confirmation dialog and an inline status surface derived only from `AccountDeletionState`. The action has idle, owner-trip-blocked, recent-auth-required, pending, retryable-error, and completed states; pending copy never implies completion. Standard Material dialog/press transitions are sufficient, with no decorative motion.

## 8. Accessibility and content

- Preserve Korean copy and concise explanations. Error text names the recovery action when one exists.
- Use semantic containers and labels for city regions and trip summaries. Do not rely on region color alone.
- Maintain readable contrast in light and dark themes, 44 px touch targets, and layouts that tolerate the My Page 1.35x Dynamic Type ceiling without clipping.
- The `AccountDeletionSection` is a reusable passive profile primitive: it receives state and callbacks, uses semantic danger tokens, keeps destructive and cancel actions distinct, announces async/error status as a live region, and always names the recovery action. Account deletion is discoverable under the Korean `개인정보 및 계정` heading rather than hidden behind an external web page.
- External map tiles use HTTPS with an application user agent and visible `© OpenStreetMap contributors` attribution. No device-location permission is required.

## 9. Map data and accepted debt

- Supported-city boundaries are a checked-in, simplified snapshot generated from OpenStreetMap/Nominatim administrative geometry. Runtime screens read only the local boundary data; updating boundaries is an explicit development task.
- Each supported city keeps the boundary polygon containing the app’s canonical city center. Remote islands and disconnected administrative fragments are intentionally omitted so the highlighted area stays aligned with the city record and map framing.
- Unknown or malformed city metadata remains unhighlighted rather than falling back to a place coordinate or fabricated polygon.
- Account-erasure reauthentication is available only when the authenticated identity/session supports Supabase reauthentication. OAuth-only identities that cannot complete the in-app nonce flow are not falsely presented with a working reauthentication control; stale unsupported sessions receive an explicit sign-in-again recovery message. This is accepted provider-capability debt, not a claim that recent authentication was performed.

## 10. Global-trip implementation contract

Reference: `design/moyeo_design_system.pen`, `07_Global_Trip_Flows`, with current country/city selector export `.omo/evidence/global-trip/city-selector-exports/s9lFM.png`. Preserve the existing theme in both light and dark modes.

- New phone surfaces use 24 dp content inset, neutral bordered 16 dp cards, 52 dp primary actions and at least 44 dp interaction targets. Cards have no decorative colored left stripe.
- Country navigation is its own left column; continents never appear as country rows. City results belong to the active country. Ordered multi-selection survives country changes, search and paging; removable summary pills and the add action show the full selected count.
- Compact chips have an intrinsic 32 dp visual pill, 13 pt type and approximately 10.5 dp horizontal padding inside a separate 44 dp touch target. Long country/city names must wrap or disclose their full accessible label.
- Stop cards support ordered/repeated destinations, atomic reorder and nullable dates. Overlaps are explained, not rejected. A transfer is one schedule between two stops, never two duplicated events.
- Schedule and wishlist controls keep scope filtering separate from category filtering. Wishlist confirmation retains its identity, memo and votes.
- Membership, stop attendance, event attendance and expense beneficiaries are distinct. An 18:00 arrival must not silently attend a 09:00 event or rewrite its financial split.
- Currency cards show original amount/code, explicit direct rate, base amount and provenance. Missing FX stays a draft; incomplete summaries are visibly labelled and never presented as final settlement. Use exact minor units.
- Personal history is private. Manual entry collects destinations and one overall day/month/year/unknown period, not another collaborative trip, per-city dates, members or expenses. Imported records remain immutable after their source trip disappears.
- The global map consumes confirmed personal visit data only. Frequency color depends on visit count; selecting a country adds an outline rather than changing that frequency. Unknown geometry is not replaced with a fabricated polygon.
- Share previews default to countries only and nickname off. City pins/names appear only after explicit country-and-city selection; trip titles, dates, companions, expenses and memos never enter the export. Support 4:5 and 1:1 previews.
- Loading, empty, retryable error, validation, saving and completed states are explicit. New global-feature failures must not hide independently available legacy trip/profile data.
