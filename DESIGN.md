# Kilat Engine storefront design

## Direction

Kilat Engine is a single-product Indonesian flash-sale demo. The Shopee Indonesia reference supplied for this project informs the red-orange masthead, compact campaign area, white modules on a gray canvas, and dark countdown tiles. Use Kilat's wordmark, Rona Mini photography, and the navigation the demo supports. Let the campaign introduce the product, then put the current round, stock, and claim action in a consistent reading order.

Use Indonesian for storefront copy and the `id-ID` locale for display values. The timer uses server-supplied times and shows the remaining duration. Any displayed opening time includes a timezone. Mark the sale as a simulation in a single line near the claim action.

The storefront has bold energy in the header and campaign, balanced rhythm between the campaign and compact modules, and minimal motion. Only the stock fill animates to show a real change.

## Visual system

Store shared tokens in [the storefront stylesheet](resources/css/app.css).

| Role | Token | Value | Use |
| --- | --- | --- | --- |
| Canvas and surface | `--canvas`, `--surface` | `#F4F4F4`, `#FFFFFF` | Gray gutters frame white modules, forms, and the mobile action bar |
| Ink and muted | `--ink`, `--muted` | `#222222`, `#595959` | Titles, dark timer tiles, and secondary labels |
| Brand | `--kilat-brand` | `#F34627` | Masthead edge, demo section rule, navigation progress, and stock fill |
| Action | `--action` | `#D02F17` | Red-orange masthead and primary buttons with white text, links and focus rings on light surfaces |
| Hover and active | `--action-hover`, `--action-active` | `#A82512`, `#8F1D0E` | Darken actions on interaction |
| Tint | `--tint` | `#FFF0EC` | Countdown strip, stock track, and public demo credentials |
| Divider and field border | `--divider`, `--field-border` | `#E5E5E5`, `#858585` | Thin separators and visible input outlines |
| Success | `--success`, `--success-surface` | `#17623C`, `#EDF7F0` | Connected status dot and claim confirmation panel |

Use a system sans for concise marketplace typography. Set the campaign title at 30–60 px, product title at 24–36 px, section headings at 20–30 px, body text at 16 px, and supporting labels at 14 px. Use 12 px for the units beneath the tabular timer digits. Controls use 4 px corners and panels use 6 px corners. Keep modules flat with 1 px separators. Set gutters to 16–24 px and group related controls within 8–16 px.

Use the existing Kilat product photo with its 4:3 dimensions reserved. The campaign uses the action color beneath white copy and brightens toward the photo when both columns fit. Use a white primary action inside the campaign and a red-orange primary action on light surfaces. Reverse the focus ring to white on the masthead and campaign. Verify 4.5:1 contrast for normal text and 3:1 for the input outline.

## Layout

- **Shared header.** Place the Kilat wordmark and session action in a red-orange masthead. Align them with the content below. Keep navigation limited to available destinations.
- **Landing.** Present a compact campaign with a product photo, demo entry, and direct round preview. Set campaign copy and photography side by side from 620 px. Stack the campaign on narrower screens, and place demo instructions, credentials, and technical context in white modules below. Use two columns in the lower modules from 880 px when credentials fit comfortably.
- **Sale.** Center a product panel up to 1200 px wide. On desktop, use the left column for the photo and the right column for the title, countdown, stock, claim, and feedback. Use dark numeric tiles on the orange-tinted countdown strip. Below 768 px, put the title and countdown first. Stick the stock summary and primary action above the safe area when viewport space permits, and keep the result visible when feedback is present.
- **Sign-in.** Reuse the masthead, focus patterns, and action colors. Put the form in a single white module with a return link to the round. Show validation beside fields and move focus to the first actionable error. Keep the form usable with the on-screen keyboard open.

## States and language

| State | Display | Action |
| --- | --- | --- |
| Scheduled | “Dimulai dalam” and countdown | Disabled with opening time |
| Live guest | “Stok tersisa” with a numeric count | “Masuk untuk klaim” |
| Live signed in | “Berakhir dalam” and numeric stock above a progress bar | “Klaim 1 unit” |
| Pending | “Memproses klaim…” inline with the action | Disable repeated submission |
| Confirmed | “Klaim berhasil” with the confirmation in the panel | Keep the result after refresh or reconnect |
| Sold out | “Stok habis” | Disable new claims |
| Ended | “Sesi berakhir” | Disable new claims |
| Reconnecting | “Menghubungkan ulang…” near stock. Indicate stale data if a snapshot also fails. | Keep server-validated claims available during an open window |
| Retryable error | “Klaim belum terkonfirmasi. Coba lagi.” | Retry the same round, preserving an existing confirmation |

A confirmed claim takes priority over sold-out and ended messaging in the participant's result area. Show an explicit status label alongside color. Use a polite live region for significant status changes and claim results, with no per-second countdown announcements or announcement for every stock event. Keep focus visible, make controls at least 44 px high, and verify normal text contrast of at least 4.5:1. Preserve visible text and focus when actions become unavailable. Honor reduced-motion settings and use motion only for short stock-bar changes and direct feedback.

## Review evidence

Review landing, sign-in, and the main sale states at 320, 390, 768, and 1440 px. Check the transitions around 620 and 880 px, keyboard focus on orange and white surfaces, text and input contrast, zoom, announcements, and mobile action bar overlap. Verify guest sign-in, return to the intended round, real stock connection, and a claim retained after reload.
