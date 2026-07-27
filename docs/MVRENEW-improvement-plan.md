# MVRENEW — Improvement and Modernization Plan

This document is a prioritized, actionable plan for improving `MVRENEW`. It covers both low-risk patches to the existing COBOL and a longer-term path to modernizing the logic into a maintainable form. Recommendations are ordered by risk, effort, and urgency.

---

## Things to know before touching anything

### 1. This program is probably still running in production

The header says "DO NOT RECOMPILE WITHOUT NOTIFYING FINANCE." That is not bureaucratic caution — it means the compiled object module on the mainframe (or wherever this runs) may differ from this source file. Patches may have been applied directly to the compiled binary, or the source may have drifted from what is actually executing. **Before any change, verify the running binary against this source.** If they differ, you need to know which is authoritative.

### 2. J.R. is gone and there is no institutional memory

The original author retired in 2009. Nobody currently active wrote this. The "patched many times" note means there is almost certainly knowledge baked into the binary or into tribal memory that is not in this file. Talk to Finance and to whoever interfaces with the calling batch job before assuming this source is complete.

### 3. The county surcharge table is a compliance risk right now

County code `WS-CNTY-CD` is compared against a 4-entry table from a 1991 memo. If New Mexico has added, changed, or removed county surcharges since 1991, those changes are silently ignored — the program returns $0 for any county not in the table. **This is not a future risk; it may be wrong today.** Verify with Finance before anything else.

### 4. The antique vehicle year is already wrong

The antique threshold is computed as `2026 - WS-VEH-YEAR > 25`. It's now July 2026, so this is currently correct by accident. On January 1, 2027, a vehicle from 2001 will be calculated as 25 years old and will lose its antique discount — one year too early. This should be treated as an active defect.

### 5. WS-DAYS-LATE can go negative and nothing handles it

If `WS-TODAY-YYMMDD` is before `WS-EXP-YYMMDD` (renewal before expiration — the normal case), `WS-DAYS-LATE` is negative. The penalty section checks `< 30` first, which catches negative values correctly — so the behavior is accidentally right. But `WS-DAYS-LATE` is declared `PIC S9(05)` (signed), so this is at least partially intentional. It should be made explicit.

### 6. The 360-day calendar creates real penalty-tier errors

The approximation `years×360 + months×30 + days` diverges from the real calendar in predictable ways. A renewal expiring January 31 renewed on March 2 is actually 30 days late (entering the first penalty tier). The 360-day math gives 29 days (still in grace). The reverse is also true — a renewal that is actually 29 days late can calculate as 30. This affects money collected and potentially creates grounds for disputes.

---

## Prioritized recommendations

### Priority 1 — Fix immediately, no recompile required

These can be resolved without touching the COBOL at all.

| # | Action | Who | Notes |
|---|---|---|---|
| 1a | Confirm the running binary matches this source | IT / Ops | Diff object module against a fresh compile of this source. Document any divergence. |
| 1b | Audit the county surcharge table against current Finance records | Finance | Verify county codes 01, 02, 13 are still correct; check if any counties have been added or changed since Memo 91-07 |
| 1c | Confirm penalty tiers against current NMSA § 66-3-19 | Legal / Finance | The tiers ($10/$25/$25+$1/day) may have been amended since 1987 |

---

### Priority 2 — Patch the existing COBOL (low risk, targeted)

These are minimal surgical changes to the source that correct active defects without restructuring anything. Each change is independent and can be made one at a time.

#### 2a — Replace hardcoded `2026` with a dynamic current year

**Current:**
```cobol
COMPUTE WS-YRS = 2026 - WS-VEH-YEAR
```

**Replacement:**
```cobol
MOVE FUNCTION CURRENT-DATE (1:4) TO WS-CUR-YEAR
COMPUTE WS-YRS = WS-CUR-YEAR - WS-VEH-YEAR
```

Requires adding `WS-CUR-YEAR PIC 9(04) VALUE 0` to WS-WORK. `FUNCTION CURRENT-DATE` is standard COBOL-85 and is available in every modern COBOL compiler. This makes the antique threshold correct in perpetuity.

---

#### 2b — Externalize the county surcharge table

The 4-entry hardcoded table should become a parameter file or database table read at runtime, so Finance can update surcharge values without a recompile. Until that infrastructure exists, at minimum document the table in a separate configuration record that Finance can review and sign off on annually.

If a runtime parameter file is not feasible, add a comment with the date of last Finance review directly above `WS-CNTY-TAB`.

---

#### 2c — Add a guard for negative days-late

Make the implicit behavior explicit:
```cobol
5000-PENALTY.
    MOVE 0 TO WS-PENALTY
    IF WS-DAYS-LATE <= 0
        GO TO 5000-EXIT
    END-IF
    IF WS-DAYS-LATE < 30
    ...
```

This documents the intent, catches genuine data errors (today before expiration date), and removes the dependency on a lucky ordering of conditions.

---

#### 2d — Add basic input validation

Add a short validation section before `0000-MAIN` calls the fee paragraphs:

```cobol
0100-VALIDATE.
    IF WS-VEH-WEIGHT = 0
        MOVE -1 TO WS-TOTAL
        GOBACK
    END-IF
    IF WS-VEH-YEAR = 0
        MOVE -1 TO WS-TOTAL
        GOBACK
    END-IF
    IF WS-TODAY-YYMMDD = 0
        MOVE -1 TO WS-TOTAL
        GOBACK
    END-IF.
```

Using `-1` as a sentinel error return is consistent with how mainframe batch programs typically signal invalid input to callers. Confirm the convention with the calling system before implementing.

---

### Priority 3 — Replace the 360-day calendar (moderate risk)

The day-count approximation in `4000-COMPUTE-LATE` is the most consequential defect. Replacing it requires more careful testing because any change to how days-late is calculated directly affects which penalty tier is applied and therefore how much money is collected.

**Option A — Use COBOL intrinsic date functions (preferred)**

Modern COBOL (COBOL-2002 and later) provides `FUNCTION INTEGER-OF-DATE`, which converts a YYYYMMDD date to a sequential day number based on the proleptic Gregorian calendar. This gives exact day differences.

```cobol
4000-COMPUTE-LATE.
    MOVE WS-EXP-YYMMDD   TO WS-EXP-CCYYMMDD    *> expand to 8-digit
    MOVE WS-TODAY-YYMMDD TO WS-TDY-CCYYMMDD    *> expand to 8-digit
    COMPUTE WS-EXP-DAYS =
        FUNCTION INTEGER-OF-DATE (WS-EXP-CCYYMMDD)
    COMPUTE WS-TDY-DAYS =
        FUNCTION INTEGER-OF-DATE (WS-TDY-CCYYMMDD)
    COMPUTE WS-DAYS-LATE = WS-TDY-DAYS - WS-EXP-DAYS.
```

Note: `WS-EXP-YYMMDD` is a 6-digit YYMMDD field. You need to expand it to 8-digit CCYYMMDD (e.g., prepend `20` for years 00–99, or use a century window). Document the century assumption explicitly.

**Option B — Keep the approximation but document and accept it**

If a recompile is not feasible, add a comment above `4000-COMPUTE-LATE` documenting the maximum possible error (±5 days) and note that Finance has accepted this tolerance. This converts a silent defect into a documented, accepted limitation.

---

### Priority 4 — Refactor for maintainability (longer term)

These changes improve the code's long-term maintainability but carry higher regression risk. Do them only after Priorities 1–3 are complete and the program has a test harness.

#### 4a — Replace GO TO with structured EVALUATE

The `5000-PENALTY` section uses `GO TO 5000-EXIT` as an early-exit pattern. This is common and not dangerous, but can be replaced with a single `EVALUATE` block that is easier to extend when new penalty tiers are added:

```cobol
5000-PENALTY.
    EVALUATE TRUE
        WHEN WS-DAYS-LATE <= 0
            MOVE 0 TO WS-PENALTY
        WHEN WS-DAYS-LATE < 30
            MOVE 0 TO WS-PENALTY
        WHEN WS-DAYS-LATE < 60
            MOVE 10.00 TO WS-PENALTY
        WHEN WS-DAYS-LATE < 90
            MOVE 25.00 TO WS-PENALTY
        WHEN OTHER
            COMPUTE WS-PENALTY = 25.00 + (WS-DAYS-LATE - 90) * 1.00
    END-EVALUATE.
```

#### 4b — Add a program comment block with patch history

The header has "PATCHED MANY TIMES" with no record of what changed. Add a change log block immediately after the existing header:

```cobol
      *-----------------------------------------------------------------*
      * CHANGE LOG                                                       *
      * DATE       WHO   WHAT                                            *
      * 2004-??-?? ??    BASE FEE 25.00 -> 27.00 PER HB-142             *
      * 20??-??-?? ??    (UNKNOWN PATCHES)                               *
      * 2026-07-27 BB    DOCUMENTED. NO CODE CHANGE.                     *
      *-----------------------------------------------------------------*
```

Fill in what is known. Leave blanks where it is genuinely unknown rather than inventing history.

#### 4c — Extract fee amounts to named constants

Every dollar amount in the program is a literal embedded in procedure code. Moving them to named working-storage items (or a COPY member if the environment supports it) makes future fee changes a one-line data edit rather than a code change:

```cobol
01  WS-FEE-CONSTANTS.
    05  WS-BASE-STANDARD    PIC 9(03)V99 VALUE 27.00.
    05  WS-BASE-ANTIQUE     PIC 9(03)V99 VALUE 10.00.
    05  WS-ANTIQUE-YRS      PIC 9(02)    VALUE 25.
    05  WS-WT-TIER-1        PIC 9(03)V99 VALUE 18.00.
    05  WS-WT-TIER-2        PIC 9(03)V99 VALUE 28.00.
    05  WS-WT-TIER-3        PIC 9(03)V99 VALUE 42.00.
    05  WS-WT-TIER-4        PIC 9(03)V99 VALUE 62.00.
    05  WS-PEN-TIER-1       PIC 9(03)V99 VALUE 10.00.
    05  WS-PEN-TIER-2       PIC 9(03)V99 VALUE 25.00.
    05  WS-PEN-PER-DAY      PIC 9(03)V99 VALUE 1.00.
```

This still requires a recompile for any fee change, but the change is in data rather than logic — easier to find, easier to review, and less likely to accidentally break something.

---

### Priority 5 — Full modernization path (optional, strategic)

If the goal is to eventually replace MVRENEW entirely, the recommended path is:

1. **Write a test harness first.** Before any rewrite, capture the current program's outputs for a representative set of inputs (various weights, counties, years, and late periods) and store them as a regression baseline. Any replacement must produce identical outputs for all baseline cases.

2. **Port to a modern language as a pure function.** The business logic maps cleanly to a single function with six inputs and one output. Python, JavaScript, Java, or any language works. The logic is about 50 lines.

3. **Expose as a callable service.** Wrap the function in a REST API so the batch system and any future web or mobile interface can call it without a mainframe dependency.

4. **Run in parallel.** For a period, run both the COBOL and the replacement on the same inputs and compare outputs. Only cut over when they agree on all cases.

5. **Keep the COBOL frozen.** Do not patch the COBOL further once a replacement is in parallel test. Any bug fixes go into the replacement only.

---

## Summary checklist

| # | Action | Risk | Requires recompile | Who |
|---|---|---|---|---|
| 1a | Verify binary matches source | Low | No | IT/Ops |
| 1b | Audit county surcharge table | Low | No | Finance |
| 1c | Confirm penalty tiers vs. § 66-3-19 | Low | No | Legal/Finance |
| 2a | Fix hardcoded year 2026 | Low | Yes | Developer |
| 2b | Externalize county table | Medium | Yes | Developer + Finance |
| 2c | Guard for negative days-late | Low | Yes | Developer |
| 2d | Add input validation | Low | Yes | Developer |
| 3 | Replace 360-day calendar | Medium | Yes | Developer + Finance |
| 4a | Replace GO TO with EVALUATE | Low | Yes | Developer |
| 4b | Add patch history comment block | Low | Yes | Developer |
| 4c | Extract fee amounts to constants | Low | Yes | Developer |
| 5 | Full modernization | High | No (new system) | Developer + Finance + IT |

---

*brian.beals@lrs.com — Made with BOB*
