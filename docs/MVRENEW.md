# MVRENEW — MVD Vehicle Registration Renewal Fee Engine

## Overview

`MVRENEW` is a COBOL batch program that calculates the total fee due when a vehicle owner renews their registration through the New Mexico Motor Vehicle Division (MVD). It was originally written in **1987**, has been patched multiple times since, and carries a standing warning in its header:

> *"DO NOT RECOMPILE WITHOUT NOTIFYING FINANCE. J.R. RETIRED 2009."*

The program is a pure **fee calculator** — it takes vehicle and owner data as input and returns a total dollar amount. It has no file I/O and no screen interaction; it is called as a subroutine from a larger batch system.

---

## Source file

[`legacy/MVRENEW.cbl`](../legacy/MVRENEW.cbl)

---

## Inputs (WS-INPUT)

| Field | Picture | Description |
|---|---|---|
| `WS-PLATE` | `X(08)` | License plate number (not used in fee calculation — carried for caller reference) |
| `WS-VEH-WEIGHT` | `9(05)` | Gross vehicle weight in pounds |
| `WS-VEH-YEAR` | `9(04)` | Vehicle model year (4-digit) |
| `WS-CNTY-CD` | `9(02)` | County code (2-digit) |
| `WS-EXP-YYMMDD` | `9(06)` | Registration expiration date in YYMMDD format |
| `WS-TODAY-YYMMDD` | `9(06)` | Today's date in YYMMDD format |

---

## Output

| Field | Picture | Description |
|---|---|---|
| `WS-TOTAL` | `9(06)V99` | Total fee due (dollars and cents) |

`WS-TOTAL` remains in working storage when the program returns via `GOBACK`. The calling program reads it directly.

---

## Fee calculation — four components

### 1. Base registration fee (`1000-BASE-FEE`)

A flat fee applied to every renewal.

| Condition | Fee |
|---|---|
| Standard vehicle | **$27.00** |
| Antique vehicle (25+ years old) | **$10.00** |

**Legislative history:** The standard fee was raised from $25.00 to $27.00 by HB-142 (2004).

**Antique vehicle test:**
```cobol
COMPUTE WS-YRS = 2026 - WS-VEH-YEAR
IF WS-YRS > 25
    MOVE 10.00 TO WS-BASE
END-IF.
```

> ⚠️ **Known issue:** The year `2026` is hardcoded. This means a vehicle's antique status is evaluated as of 2026, regardless of when the program actually runs. The threshold drifts by one year every January 1st without a patch.

---

### 2. Weight fee (`2000-WEIGHT-FEE`)

Tiered by gross vehicle weight. Rates sourced from Finance Memo 91-07 (1991).

| Gross weight (lbs) | Fee |
|---|---|
| < 2,000 | **$18.00** |
| 2,000 – 2,999 | **$28.00** |
| 3,000 – 4,999 | **$42.00** |
| ≥ 5,000 | **$62.00** |

---

### 3. County surcharge (`3000-COUNTY-SUR`)

A fixed surcharge applied to vehicles registered in certain counties. The table is hardcoded in working storage from Finance Memo 91-07.

| County Code | Surcharge |
|---|---|
| 01 | $3.50 |
| 02 | $5.00 |
| 13 | $5.00 |
| 99 | $0.00 (sentinel — no surcharge) |

The program walks the 4-entry table linearly. Any county code not found in the table results in **$0.00 surcharge with no error or warning** — silent fallthrough.

> ⚠️ **Known issue:** The table has not been updated since 1991. Any county surcharge changes since then are not reflected.

---

### 4. Late penalty (`4000-COMPUTE-LATE` + `5000-PENALTY`)

Penalty is assessed when today's date is more than 30 days past the expiration date. Governed by **NMSA § 66-3-19**.

**Day count method:**

The program uses a **360-day year / 30-day month approximation**:

```
days = (YY × 360) + (MM × 30) + DD
WS-DAYS-LATE = today_days − expiration_days
```

The comment in the source reads: *"Crude day count. Good enough per J.R. Nobody does exact calendars here."*

> ⚠️ **Known issue:** This approximation can be off by up to ~5 days near month-end and year-end boundaries, which can incorrectly place a renewal in a different penalty tier.

**Penalty tiers:**

| Days late | Penalty |
|---|---|
| < 30 (grace period) | **$0.00** |
| 30 – 59 | **$10.00** |
| 60 – 89 | **$25.00** |
| ≥ 90 | **$25.00 + $1.00 per day beyond 90** |

---

## Execution flow

```
0000-MAIN
  ├── 1000-BASE-FEE       Set flat base; apply antique discount
  ├── 2000-WEIGHT-FEE     Look up weight tier
  ├── 3000-COUNTY-SUR     Walk county table
  ├── 4000-COMPUTE-LATE   Calculate days late (360-day approximation)
  ├── 5000-PENALTY        Apply penalty tier
  └── COMPUTE WS-TOTAL    Sum all four components → GOBACK
```

---

## Known issues and risks

| # | Issue | Location | Impact |
|---|---|---|---|
| 1 | Hardcoded year `2026` in antique vehicle test | `1000-BASE-FEE` | Antique threshold drifts; vehicles gain/lose discount incorrectly after year rollover |
| 2 | 360-day year approximation for late days | `4000-COMPUTE-LATE` | Day count can be off ±5 days; may push a renewal into the wrong penalty tier |
| 3 | County surcharge table frozen at 1991 rates | `WS-CNTY-TAB` | Counties added or changed since 1991 silently receive $0 surcharge |
| 4 | No input validation | All sections | Zero weight, future expiration dates, invalid county codes all process silently |
| 5 | `GO TO` in penalty section | `5000-PENALTY` | Structured but fragile — adding a new tier requires careful placement to avoid falling through |
| 6 | `WS-PLATE` is never used | `WS-INPUT` | Carried for the caller — confirms this module is pure calculation, not a complete transaction |

---

## Legislative and policy references

| Reference | Description |
|---|---|
| HB-142 (2004) | Raised base registration fee from $25.00 to $27.00 |
| Finance Memo 91-07 (1991) | Established weight-fee tiers and county surcharge table |
| NMSA § 66-3-19 | Governs late renewal penalty tiers |

---

## Modernization notes

If this program is ever rewritten or replaced, the following must be verified before go-live:

1. **Antique threshold** — replace the hardcoded `2026` with a dynamic current-year computation
2. **Day count** — use a proper calendar library (ISO 8601 day difference, not 360-day approximation)
3. **County table** — externalize to a database or configuration file; confirm current surcharge values with Finance
4. **Input validation** — add guards for zero/negative weight, past-only dates, unknown county codes
5. **Penalty tiers** — confirm § 66-3-19 values are still current; statute may have been amended since 1987
6. **Notify Finance** — the original warning should be honored; Finance owns the fee rules

---

*brian.beals@lrs.com — Made with BOB*
