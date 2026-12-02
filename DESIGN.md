# Flash Sale Engine design

## Direction

An Indonesian flash-sale storefront with white surfaces, a warm paper background, and an orange purchase accent inspired by marketplace campaigns. Use an original Flash Sale Lab wordmark, product photography, and a single-product layout. The page should feel busy only at the moment the round opens. Give the photo room, make the round state immediately legible, and place the claim action beside the stock it affects.

Use Indonesian for storefront copy and the `id-ID` locale for display values. The timer uses server-supplied times and shows the remaining duration. Any displayed opening time includes a timezone. Mark the sale as a simulation in a single line near the claim action.

## Visual system

| Role | Value | Use |
| --- | --- | --- |
| Page | `#FAF7F3` | Warm canvas with white product and details surfaces |
| Surface | `#FFFFFF` | Product details, sign-in, and mobile action bar |
| Ink | `#211915` | Titles, timer, and main text |
| Muted | `#62564E` | Secondary information and disabled explanations |
| Signal orange | `#F4511E` | Stock bar fill and small live accent |
| Action orange | `#BF360C` | Primary action with white label, accessible text and focus outline on light surfaces |
| Warm tint | `#FFF0E8` | Countdown strip and stock track |
| Divider | `#E9DED6` | Decorative separators and surface edges |

Use a humanist sans such as DM Sans, with system sans fallbacks and tabular numerals for the timer and stock. Use a fluid 24–36 px product title, 16 px body, and 14 px supporting labels. Prefer 12 px corners on the photo and 8 px on inputs and buttons. Use an 8 px base spacing scale, with tighter grouping for timer labels and a larger gap between product and status content. Use one warm, well-lit product photo with a 4:3 crop and reserved dimensions. Use original or licensed imagery and record the source in the implementation.

## Layout

- **Desktop.** Use a narrow header with the wordmark and account controls. Center a sale panel up to 1120 px wide. Put the product photo on the left and the product title, countdown, stock, claim action, and feedback on the right. A warm countdown strip is the visual signature.
- **Mobile.** At widths below 768 px, place the title and countdown before the image so the round is readable on arrival. Stock, claim feedback, and the primary action share the same state at every width. Put the primary action and stock summary in a safe-area-aware sticky bottom bar when space permits. Keep content and focused controls clear of the bar at 320 px and at high zoom. Keep sign-in usable while the on-screen keyboard is open.
- **Sign-in.** Reuse the wordmark and colors, with a focused form and a clear return path to the round. Show validation beside fields and move focus to the first actionable error.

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

Capture the main sale states at 320, 390, 768, and 1440 px. Review keyboard navigation, visible focus, zoom, contrast, screen-reader announcements, unstable network transitions, and content overlap. Use the repository's anti-slop core, UI, and mobile skills when implementing or reviewing the screens. Preserve visual evidence with FS-05.
