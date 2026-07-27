      *****************************************************************
      * PROGRAM: MVRENEW                                              *
      * SYSTEM : MVD VEHICLE REGISTRATION RENEWAL - FEE ENGINE        *
      * NOTES  : ORIG 1987. PATCHED MANY TIMES. DO NOT RECOMPILE      *
      *          WITHOUT NOTIFYING FINANCE. J.R. RETIRED 2009.        *
      *****************************************************************
       IDENTIFICATION DIVISION.
       PROGRAM-ID. MVRENEW.
       ENVIRONMENT DIVISION.
       DATA DIVISION.
       WORKING-STORAGE SECTION.
       01  WS-INPUT.
           05  WS-PLATE          PIC X(08).
           05  WS-VEH-WEIGHT     PIC 9(05).
           05  WS-VEH-YEAR       PIC 9(04).
           05  WS-CNTY-CD        PIC 9(02).
           05  WS-EXP-YYMMDD     PIC 9(06).
           05  WS-TODAY-YYMMDD   PIC 9(06).
       01  WS-WORK.
           05  WS-BASE           PIC 9(05)V99 VALUE 0.
           05  WS-WEIGHT-FEE     PIC 9(05)V99 VALUE 0.
           05  WS-CNTY-SUR       PIC 9(05)V99 VALUE 0.
           05  WS-PENALTY        PIC 9(05)V99 VALUE 0.
           05  WS-TOTAL          PIC 9(06)V99 VALUE 0.
           05  WS-DAYS-LATE      PIC S9(05)   VALUE 0.
           05  WS-EXP-DAYS       PIC 9(07)    VALUE 0.
           05  WS-TDY-DAYS       PIC 9(07)    VALUE 0.
           05  WS-YY             PIC 9(04)    VALUE 0.
           05  WS-MM             PIC 9(02)    VALUE 0.
           05  WS-DD             PIC 9(02)    VALUE 0.
           05  WS-YRS            PIC 9(04)    VALUE 0.
           05  WS-K              PIC 9(02)    VALUE 0.
      *    COUNTY SURCHARGE TABLE. CD(2) + AMT(4). SEE MEMO 91-07.
       01  WS-CNTY-TAB.
           05  FILLER PIC X(06) VALUE "010350".
           05  FILLER PIC X(06) VALUE "020500".
           05  FILLER PIC X(06) VALUE "130500".
           05  FILLER PIC X(06) VALUE "990000".
       01  WS-CNTY-RED REDEFINES WS-CNTY-TAB.
           05  WS-CNTY OCCURS 4 TIMES.
               10  WS-CT-CD      PIC X(02).
               10  WS-CT-AMT     PIC 9(03)V9.
       PROCEDURE DIVISION.
       0000-MAIN.
           PERFORM 1000-BASE-FEE
           PERFORM 2000-WEIGHT-FEE
           PERFORM 3000-COUNTY-SUR
           PERFORM 4000-COMPUTE-LATE
           PERFORM 5000-PENALTY
           COMPUTE WS-TOTAL =
               WS-BASE + WS-WEIGHT-FEE + WS-CNTY-SUR + WS-PENALTY
           GOBACK.
      *----------------------------------------------------------------
       1000-BASE-FEE.
      *    FLAT REGISTRATION. RAISED FROM 25.00 PER HB-142 (2004).
           MOVE 27.00 TO WS-BASE
      *    ANTIQUE VEHICLES (25+ YRS) GET REDUCED BASE.
           COMPUTE WS-YRS = 2026 - WS-VEH-YEAR
           IF WS-YRS > 25
               MOVE 10.00 TO WS-BASE
           END-IF.
      *----------------------------------------------------------------
       2000-WEIGHT-FEE.
      *    TIERED BY GROSS WEIGHT. RATES PER FINANCE MEMO 91-07.
           IF WS-VEH-WEIGHT < 2000
               MOVE 18.00 TO WS-WEIGHT-FEE
           ELSE
               IF WS-VEH-WEIGHT < 3000
                   MOVE 28.00 TO WS-WEIGHT-FEE
               ELSE
                   IF WS-VEH-WEIGHT < 5000
                       MOVE 42.00 TO WS-WEIGHT-FEE
                   ELSE
                       MOVE 62.00 TO WS-WEIGHT-FEE
                   END-IF
               END-IF
           END-IF.
      *----------------------------------------------------------------
       3000-COUNTY-SUR.
           MOVE 0 TO WS-CNTY-SUR
           PERFORM VARYING WS-K FROM 1 BY 1 UNTIL WS-K > 4
               IF WS-CT-CD (WS-K) = WS-CNTY-CD
                   MOVE WS-CT-AMT (WS-K) TO WS-CNTY-SUR
               END-IF
           END-PERFORM.
      *----------------------------------------------------------------
       4000-COMPUTE-LATE.
      *    CRUDE DAY COUNT: YEARS*360 + MONTHS*30 + DAYS.
      *    GOOD ENOUGH PER J.R. NOBODY DOES EXACT CALENDARS HERE.
           DIVIDE WS-EXP-YYMMDD BY 10000 GIVING WS-YY
           COMPUTE WS-MM = FUNCTION MOD (WS-EXP-YYMMDD / 100, 100)
           COMPUTE WS-DD = FUNCTION MOD (WS-EXP-YYMMDD, 100)
           COMPUTE WS-EXP-DAYS = (WS-YY * 360) + (WS-MM * 30) + WS-DD
           DIVIDE WS-TODAY-YYMMDD BY 10000 GIVING WS-YY
           COMPUTE WS-MM = FUNCTION MOD (WS-TODAY-YYMMDD / 100, 100)
           COMPUTE WS-DD = FUNCTION MOD (WS-TODAY-YYMMDD, 100)
           COMPUTE WS-TDY-DAYS = (WS-YY * 360) + (WS-MM * 30) + WS-DD
           COMPUTE WS-DAYS-LATE = WS-TDY-DAYS - WS-EXP-DAYS.
      *----------------------------------------------------------------
       5000-PENALTY.
      *    NO PENALTY IN GRACE. TIERS PER STATUTE 66-3-19.
           MOVE 0 TO WS-PENALTY
           IF WS-DAYS-LATE < 30
               GO TO 5000-EXIT
           END-IF
           IF WS-DAYS-LATE < 60
               MOVE 10.00 TO WS-PENALTY
               GO TO 5000-EXIT
           END-IF
           IF WS-DAYS-LATE < 90
               MOVE 25.00 TO WS-PENALTY
               GO TO 5000-EXIT
           END-IF
      *    OVER 90 DAYS: FLAT 25 PLUS 1.00 PER DAY BEYOND 90.
           COMPUTE WS-PENALTY = 25.00 + (WS-DAYS-LATE - 90) * 1.00.
       5000-EXIT.
           EXIT.
