# Parity matrix results

7251 cell results under `Results/`. Thresholds (specification 15.7): at most 0.5% of pixels differ and no differing pixel exceeds ΔE 2 (CIEDE2000); layout metrics within 0.5 pt; event logs and accessibility trees identical; text-to-token animation within one frame (16.7 ms) with the same final frame.

## Coverage

The matrix of specification 12.5 has 800 cells per iOS version and device.

| iOS | Device | Results | Ran | Passed | Failed | Not runnable | Not applicable |
|---|---|---:|---:|---:|---:|---:|---:|
| 15.5 | iPad (10th generation) | 800 | 0 | 0 | 0 | 800 | 0 |
| 15.5 | iPhone 15 | 800 | 0 | 0 | 0 | 800 | 0 |
| 15.5 | iPhone 15 Pro Max | 800 | 0 | 0 | 0 | 800 | 0 |
| 15.5 | iPhone SE (3rd generation) | 800 | 0 | 0 | 0 | 800 | 0 |
| 16.4 | iPad (10th generation) | 800 | 0 | 0 | 0 | 800 | 0 |
| 16.4 | iPhone 15 | 800 | 0 | 0 | 0 | 800 | 0 |
| 16.4 | iPhone 15 Pro Max | 800 | 0 | 0 | 0 | 800 | 0 |
| 16.4 | iPhone SE (3rd generation) | 800 | 0 | 0 | 0 | 800 | 0 |
| 17.5 | iPad (10th generation) | 11 | 11 | 0 | 11 | 0 | 0 |
| 17.5 | iPhone 15 | 160 | 124 | 35 | 89 | 36 | 0 |
| 17.5 | iPhone SE (3rd generation) | 40 | 31 | 0 | 31 | 9 | 0 |
| 18.0 | iPhone 15 | 40 | 31 | 17 | 14 | 9 | 0 |
| 18.2 | iPhone 15 | 40 | 31 | 15 | 16 | 9 | 0 |
| 18.4 | iPhone 15 | 40 | 31 | 16 | 15 | 9 | 0 |
| 18.5 | iPhone 15 | 40 | 31 | 17 | 14 | 9 | 0 |
| 18.6 | iPhone 15 | 160 | 124 | 35 | 89 | 36 | 0 |
| 26.0 | iPhone 15 | 40 | 35 | 0 | 35 | 5 | 0 |
| 26.1 | iPhone 15 | 40 | 30 | 0 | 30 | 10 | 0 |
| 26.2 | iPhone 15 | 40 | 31 | 0 | 31 | 9 | 0 |
| 26.5 | iPhone 15 | 40 | 31 | 0 | 31 | 9 | 0 |
| 27.0 | iPhone 15 | 160 | 126 | 0 | 126 | 34 | 0 |

No result at all (never attempted): iOS 17.5 / iPhone 15 Pro Max, iOS 18.6 / iPhone SE (3rd generation), iOS 18.6 / iPhone 15 Pro Max, iOS 18.6 / iPad (10th generation), iOS 27.0 / iPhone SE (3rd generation), iOS 27.0 / iPhone 15 Pro Max, iOS 27.0 / iPad (10th generation).

## Comparators

Cells that ran, as passed/compared per comparator, with the worst numbers of the group.

| iOS | Device | Pixels | Metrics | Event log | Accessibility | Animation | State | Worst pixel % | Worst ΔE | Worst metric (pt) |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 17.5 | iPad (10th generation) | 0/11 | 11/11 | 10/11 | 10/11 | 0/1 | 10/11 | 16.142 | 92.46 | 0.50 |
| 17.5 | iPhone 15 | 35/124 | 44/124 | 121/124 | 96/124 | 4/12 | 121/124 | 55.394 | 100.00 | 154.67 |
| 17.5 | iPhone SE (3rd generation) | 0/30 | 20/30 | 30/30 | 30/30 | 0/3 | 30/30 | 21.752 | 100.00 | 50.50 |
| 18.0 | iPhone 15 | 17/31 | 21/31 | 28/31 | 30/31 | 2/3 | 30/31 | 20.623 | 100.00 | 50.00 |
| 18.2 | iPhone 15 | 18/31 | 21/31 | 28/31 | 31/31 | 0/3 | 31/31 | 20.623 | 100.00 | 50.00 |
| 18.4 | iPhone 15 | 17/31 | 21/31 | 28/31 | 30/31 | 1/3 | 30/31 | 20.623 | 100.00 | 50.00 |
| 18.5 | iPhone 15 | 17/31 | 21/31 | 28/31 | 30/31 | 2/3 | 30/31 | 20.623 | 100.00 | 50.00 |
| 18.6 | iPhone 15 | 35/124 | 44/124 | 113/124 | 96/124 | 4/12 | 121/124 | 55.317 | 100.00 | 154.67 |
| 26.0 | iPhone 15 | 0/35 | 0/35 | 26/35 | 29/35 | 0/3 | 29/35 | 98.528 | 100.00 | 39965.67 |
| 26.1 | iPhone 15 | 0/30 | 0/30 | 21/30 | 20/30 | 0/3 | 22/30 | 98.528 | 100.00 | 39965.67 |
| 26.2 | iPhone 15 | 0/31 | 0/31 | 22/31 | 20/31 | 0/3 | 23/31 | 98.530 | 100.00 | 39965.67 |
| 26.5 | iPhone 15 | 0/31 | 0/31 | 23/31 | 21/31 | 0/3 | 24/31 | 98.532 | 99.30 | 39965.67 |
| 27.0 | iPhone 15 | 0/126 | 0/126 | 92/126 | 4/126 | 0/12 | 100/126 | 99.563 | 100.00 | 1698.67 |

## Tolerated deviations applied

Cells in which the harness applied one of the deviations specification 12.5 allows.

- 12.5 text selection: 144 cells
- 12.5 range selection: 120 cells

## Cells that could not run

| Cells | Reason |
|---:|---|
| 3200 | The iOS 15.5 simulator runtime is not supported on hosts after macOS 26.99.99. |
| 3200 | no iOS 16.4 simulator runtime is installed on this Mac; iOS 16.0 is installed, but: The iOS 16.0 simulator runtime is not supported on hosts after macOS 26.99.99. |
| 80 | the driver could not deliver the script's keys to either field: reference: XCUITest did not deliver the hardware keyboard's delete key to the reference; clone: XCUITest did not deliver the hardware keyboard's delete key to the clone |
| 80 | the driver could not deliver the script's keys to either field: reference: the on-screen keyboard shows no "m" key; clone: the on-screen keyboard shows no "m" key |
| 21 | the driver could not deliver the script's keys to either field: reference: the on-screen keyboard shows no "x" key; clone: the on-screen keyboard shows no "x" key |
| 2 | the script was cut short: clone: the app stopped reporting itself idle: XCUITest waited more than 30 s for it before tapField |
| 1 | the script was cut short: reference: the app stopped reporting itself idle: XCUITest waited more than 30 s for it before tapCancel |

## Failing cells

532 cells; `summary.csv` lists all of them and each result file lists every failure.

| iOS | Device | Appearance | Size | Dir | Input | Script | Failed comparators | Pixel % | ΔE | Metric (pt) | First failure |
|---|---|---|---|---|---|---|---|---:|---:|---:|---|
| 17.5 | iPad (10th generation) | light | L | ltr | hardware | type | pixels, eventLog, accessibility, state | 1.639 | 92.46 | 0.50 | initial pixels: 1.077% differ (limit 0.5%), max ΔE 27.58 (limit 2.0), 1009 px over the limit |
| 17.5 | iPad (10th generation) | light | L | ltr | software | backspace-delete | pixels | 1.658 | 27.58 | 0.50 | initial pixels: 1.658% differ (limit 0.5%), max ΔE 27.58 (limit 2.0), 1540 px over the limit |
| 17.5 | iPad (10th generation) | light | L | ltr | software | backspace-select | pixels | 1.658 | 41.55 | 0.50 | initial pixels: 1.658% differ (limit 0.5%), max ΔE 27.58 (limit 2.0), 1540 px over the limit |
| 17.5 | iPad (10th generation) | light | L | ltr | software | cancel | pixels | 1.675 | 92.46 | 0.50 | initial pixels: 1.077% differ (limit 0.5%), max ΔE 27.58 (limit 2.0), 1009 px over the limit |
| 17.5 | iPad (10th generation) | light | L | ltr | software | clear | pixels | 1.992 | 92.46 | 0.50 | initial pixels: 1.992% differ (limit 0.5%), max ΔE 92.46 (limit 2.0), 1986 px over the limit |
| 17.5 | iPad (10th generation) | light | L | ltr | software | focus-round-trip | pixels | 0.762 | 28.74 | 0.50 | initial pixels: 0.762% differ (limit 0.5%), max ΔE 28.74 (limit 2.0), 733 px over the limit |
| 17.5 | iPad (10th generation) | light | L | ltr | software | submit | pixels | 0.762 | 92.46 | 0.50 | initial pixels: 0.762% differ (limit 0.5%), max ΔE 28.74 (limit 2.0), 733 px over the limit |
| 17.5 | iPad (10th generation) | light | L | ltr | software | tap-select | pixels | 1.658 | 41.78 | 0.50 | initial pixels: 1.658% differ (limit 0.5%), max ΔE 27.58 (limit 2.0), 1540 px over the limit |
| 17.5 | iPad (10th generation) | light | L | ltr | software | text-to-token | pixels, animation | 0.762 | 92.46 | 0.50 | initial pixels: 0.762% differ (limit 0.5%), max ΔE 28.74 (limit 2.0), 733 px over the limit |
| 17.5 | iPad (10th generation) | light | L | ltr | software | token-overflow | pixels | 16.142 | 92.46 | 0.50 | initial pixels: 12.354% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 10128 px over the limit |
| 17.5 | iPad (10th generation) | light | L | ltr | software | type | pixels | 1.675 | 92.46 | 0.50 | initial pixels: 1.077% differ (limit 0.5%), max ΔE 27.58 (limit 2.0), 1009 px over the limit |
| 17.5 | iPhone 15 | bold-text | L | ltr | hardware | cancel | pixels, metrics | 3.435 | 91.90 | 1.00 | initial pixels: 2.842% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 2772 px over the limit |
| 17.5 | iPhone 15 | bold-text | L | ltr | hardware | clear | pixels, metrics | 3.984 | 91.90 | 1.00 | initial pixels: 3.984% differ (limit 0.5%), max ΔE 91.90 (limit 2.0), 3942 px over the limit |
| 17.5 | iPhone 15 | bold-text | L | ltr | hardware | focus-round-trip | pixels, metrics | 1.526 | 28.74 | 0.67 | initial pixels: 1.526% differ (limit 0.5%), max ΔE 28.74 (limit 2.0), 1543 px over the limit |
| 17.5 | iPhone 15 | bold-text | L | ltr | hardware | submit | pixels, metrics | 1.677 | 91.90 | 1.00 | initial pixels: 1.526% differ (limit 0.5%), max ΔE 28.74 (limit 2.0), 1543 px over the limit |
| 17.5 | iPhone 15 | bold-text | L | ltr | hardware | tap-select | pixels, metrics | 3.804 | 39.47 | 1.00 | initial pixels: 3.804% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 3729 px over the limit |
| 17.5 | iPhone 15 | bold-text | L | ltr | hardware | text-to-token | pixels, metrics, animation | 1.964 | 91.90 | 1.00 | initial pixels: 1.526% differ (limit 0.5%), max ΔE 28.74 (limit 2.0), 1543 px over the limit |
| 17.5 | iPhone 15 | bold-text | L | ltr | hardware | token-overflow | pixels, metrics | 15.629 | 28.75 | 5.67 | initial pixels: 15.629% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 11503 px over the limit |
| 17.5 | iPhone 15 | bold-text | L | ltr | hardware | type | pixels, metrics | 3.435 | 91.90 | 1.00 | initial pixels: 2.842% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 2772 px over the limit |
| 17.5 | iPhone 15 | bold-text | L | ltr | software | backspace-delete | pixels, metrics | 3.804 | 28.75 | 1.00 | initial pixels: 3.804% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 3729 px over the limit |
| 17.5 | iPhone 15 | bold-text | L | ltr | software | backspace-select | pixels, metrics | 3.804 | 28.75 | 1.00 | initial pixels: 3.804% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 3729 px over the limit |
| 17.5 | iPhone 15 | bold-text | L | ltr | software | cancel | pixels, metrics | 3.435 | 91.90 | 1.00 | initial pixels: 2.842% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 2772 px over the limit |
| 17.5 | iPhone 15 | bold-text | L | ltr | software | clear | pixels, metrics | 3.984 | 91.90 | 1.00 | initial pixels: 3.984% differ (limit 0.5%), max ΔE 91.90 (limit 2.0), 3942 px over the limit |
| 17.5 | iPhone 15 | bold-text | L | ltr | software | focus-round-trip | pixels, metrics | 1.526 | 28.74 | 0.67 | initial pixels: 1.526% differ (limit 0.5%), max ΔE 28.74 (limit 2.0), 1543 px over the limit |
| 17.5 | iPhone 15 | bold-text | L | ltr | software | submit | pixels, metrics | 1.677 | 91.90 | 1.00 | initial pixels: 1.526% differ (limit 0.5%), max ΔE 28.74 (limit 2.0), 1543 px over the limit |
| 17.5 | iPhone 15 | bold-text | L | ltr | software | tap-select | pixels, metrics | 3.804 | 39.47 | 1.00 | initial pixels: 3.804% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 3729 px over the limit |
| 17.5 | iPhone 15 | bold-text | L | ltr | software | text-to-token | pixels, metrics, animation | 1.964 | 91.90 | 1.00 | initial pixels: 1.526% differ (limit 0.5%), max ΔE 28.74 (limit 2.0), 1543 px over the limit |
| 17.5 | iPhone 15 | bold-text | L | ltr | software | token-overflow | pixels, metrics | 15.629 | 28.75 | 5.67 | initial pixels: 15.629% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 11503 px over the limit |
| 17.5 | iPhone 15 | bold-text | L | ltr | software | type | pixels, metrics | 3.435 | 91.90 | 1.00 | initial pixels: 2.842% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 2772 px over the limit |
| 17.5 | iPhone 15 | bold-text | L | rtl | hardware | cancel | pixels, metrics | 6.474 | 92.46 | 2.00 | initial pixels: 4.483% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 4766 px over the limit |
| 17.5 | iPhone 15 | bold-text | L | rtl | hardware | clear | pixels, metrics | 22.308 | 100.00 | 52.33 | initial pixels: 22.308% differ (limit 0.5%), max ΔE 100.00 (limit 2.0), 26751 px over the limit |
| 17.5 | iPhone 15 | bold-text | L | rtl | hardware | focus-round-trip | pixels, metrics | 1.807 | 28.75 | 0.67 | initial pixels: 1.807% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 1882 px over the limit |
| 17.5 | iPhone 15 | bold-text | L | rtl | hardware | submit | pixels, metrics | 1.807 | 92.46 | 1.00 | initial pixels: 1.807% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 1882 px over the limit |
| 17.5 | iPhone 15 | bold-text | L | rtl | hardware | tap-select | pixels, metrics | 6.627 | 43.91 | 2.00 | initial pixels: 6.627% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 7095 px over the limit |
| 17.5 | iPhone 15 | bold-text | L | rtl | hardware | text-to-token | pixels, metrics, animation | 2.567 | 92.46 | 2.00 | initial pixels: 1.807% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 1882 px over the limit |
| 17.5 | iPhone 15 | bold-text | L | rtl | hardware | token-overflow | pixels, metrics | 16.521 | 90.59 | 4.67 | initial pixels: 16.437% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 13305 px over the limit |
| 17.5 | iPhone 15 | bold-text | L | rtl | hardware | type | pixels, metrics | 5.339 | 92.46 | 2.00 | initial pixels: 4.483% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 4766 px over the limit |
| 17.5 | iPhone 15 | bold-text | L | rtl | software | backspace-delete | pixels, metrics | 6.627 | 28.75 | 2.00 | initial pixels: 6.627% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 7095 px over the limit |
| 17.5 | iPhone 15 | bold-text | L | rtl | software | backspace-select | pixels, metrics | 6.627 | 41.55 | 2.00 | initial pixels: 6.627% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 7095 px over the limit |
| 17.5 | iPhone 15 | bold-text | L | rtl | software | clear | pixels, metrics | 22.308 | 100.00 | 52.33 | initial pixels: 22.308% differ (limit 0.5%), max ΔE 100.00 (limit 2.0), 26751 px over the limit |
| 17.5 | iPhone 15 | bold-text | L | rtl | software | focus-round-trip | pixels, metrics | 1.807 | 28.75 | 0.67 | initial pixels: 1.807% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 1882 px over the limit |
| 17.5 | iPhone 15 | bold-text | L | rtl | software | tap-select | pixels, metrics | 6.627 | 43.91 | 2.00 | initial pixels: 6.627% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 7095 px over the limit |
| 17.5 | iPhone 15 | dark | L | rtl | hardware | cancel | pixels, metrics | 4.511 | 84.66 | 2.00 | initial pixels: 3.592% differ (limit 0.5%), max ΔE 43.89 (limit 2.0), 3798 px over the limit |
| 17.5 | iPhone 15 | dark | L | rtl | hardware | clear | pixels, metrics | 20.217 | 84.66 | 50.00 | initial pixels: 20.217% differ (limit 0.5%), max ΔE 84.66 (limit 2.0), 24360 px over the limit |
| 17.5 | iPhone 15 | dark | L | rtl | hardware | focus-round-trip | pixels | 1.081 | 44.32 | 0.33 | initial pixels: 1.081% differ (limit 0.5%), max ΔE 44.32 (limit 2.0), 1158 px over the limit |
| 17.5 | iPhone 15 | dark | L | rtl | hardware | submit | pixels | 1.102 | 84.66 | 0.33 | initial pixels: 1.081% differ (limit 0.5%), max ΔE 44.32 (limit 2.0), 1158 px over the limit |
| 17.5 | iPhone 15 | dark | L | rtl | hardware | tap-select | pixels, metrics | 5.366 | 45.43 | 2.00 | initial pixels: 5.366% differ (limit 0.5%), max ΔE 43.89 (limit 2.0), 5664 px over the limit |
| 17.5 | iPhone 15 | dark | L | rtl | hardware | text-to-token | pixels, metrics, animation | 2.137 | 84.66 | 2.00 | initial pixels: 1.081% differ (limit 0.5%), max ΔE 44.32 (limit 2.0), 1158 px over the limit |
| 17.5 | iPhone 15 | dark | L | rtl | hardware | token-overflow | pixels, metrics | 15.689 | 84.66 | 2.00 | initial pixels: 15.324% differ (limit 0.5%), max ΔE 43.89 (limit 2.0), 13781 px over the limit |
| 17.5 | iPhone 15 | dark | L | rtl | hardware | type | pixels, metrics | 4.356 | 84.66 | 2.00 | initial pixels: 3.592% differ (limit 0.5%), max ΔE 43.89 (limit 2.0), 3798 px over the limit |
| 17.5 | iPhone 15 | dark | L | rtl | software | backspace-delete | pixels, metrics | 5.366 | 43.89 | 2.00 | initial pixels: 5.366% differ (limit 0.5%), max ΔE 43.89 (limit 2.0), 5664 px over the limit |
| 17.5 | iPhone 15 | dark | L | rtl | software | backspace-select | pixels, metrics | 5.366 | 45.43 | 2.00 | initial pixels: 5.366% differ (limit 0.5%), max ΔE 43.89 (limit 2.0), 5664 px over the limit |
| 17.5 | iPhone 15 | dark | L | rtl | software | clear | pixels, metrics | 20.217 | 84.66 | 50.00 | initial pixels: 20.217% differ (limit 0.5%), max ΔE 84.66 (limit 2.0), 24360 px over the limit |
| 17.5 | iPhone 15 | dark | L | rtl | software | focus-round-trip | pixels | 1.081 | 44.32 | 0.33 | initial pixels: 1.081% differ (limit 0.5%), max ΔE 44.32 (limit 2.0), 1158 px over the limit |
| 17.5 | iPhone 15 | dark | L | rtl | software | tap-select | pixels, metrics | 5.366 | 45.43 | 2.00 | initial pixels: 5.366% differ (limit 0.5%), max ΔE 43.89 (limit 2.0), 5664 px over the limit |
| 17.5 | iPhone 15 | light | AX5 | ltr | hardware | cancel | pixels, metrics, accessibility | 7.240 | 91.62 | 0.33 | initial pixels: 7.085% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 23140 px over the limit |
| 17.5 | iPhone 15 | light | AX5 | ltr | hardware | clear | pixels, metrics, eventLog, accessibility, state | 34.807 | 92.46 | 0.13 | driver: reference: the reference shows no clear button to tap |
| 17.5 | iPhone 15 | light | AX5 | ltr | hardware | focus-round-trip | pixels | 9.018 | 28.75 | 0.00 | initial pixels: 0.334% differ (limit 0.5%), max ΔE 27.52 (limit 2.0), 897 px over the limit |
| 17.5 | iPhone 15 | light | AX5 | ltr | hardware | submit | pixels, metrics, accessibility | 0.334 | 27.52 | 0.00 | initial pixels: 0.334% differ (limit 0.5%), max ΔE 27.52 (limit 2.0), 897 px over the limit |
| 17.5 | iPhone 15 | light | AX5 | ltr | hardware | tap-select | pixels, metrics, accessibility | 8.111 | 43.91 | 0.13 | initial pixels: 7.846% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 24866 px over the limit |
| 17.5 | iPhone 15 | light | AX5 | ltr | hardware | text-to-token | pixels, metrics, accessibility, animation | 1.091 | 27.52 | 0.13 | initial pixels: 0.334% differ (limit 0.5%), max ΔE 27.52 (limit 2.0), 897 px over the limit |
| 17.5 | iPhone 15 | light | AX5 | ltr | hardware | token-overflow | pixels, metrics, accessibility | 11.150 | 28.53 | 0.13 | initial pixels: 8.680% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 26442 px over the limit |
| 17.5 | iPhone 15 | light | AX5 | ltr | hardware | type | pixels, metrics, accessibility | 7.140 | 28.53 | 0.13 | initial pixels: 7.085% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 23140 px over the limit |
| 17.5 | iPhone 15 | light | AX5 | ltr | software | backspace-delete | pixels, metrics, accessibility | 7.846 | 28.53 | 0.13 | initial pixels: 7.846% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 24866 px over the limit |
| 17.5 | iPhone 15 | light | AX5 | ltr | software | backspace-select | pixels, metrics, accessibility | 8.952 | 28.53 | 0.13 | initial pixels: 7.846% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 24866 px over the limit |
| 17.5 | iPhone 15 | light | AX5 | ltr | software | cancel | pixels, metrics, accessibility | 7.240 | 91.62 | 0.33 | initial pixels: 7.085% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 23140 px over the limit |
| 17.5 | iPhone 15 | light | AX5 | ltr | software | clear | pixels, metrics, eventLog, accessibility, state | 34.807 | 92.46 | 0.13 | driver: reference: the reference shows no clear button to tap |
| 17.5 | iPhone 15 | light | AX5 | ltr | software | focus-round-trip | pixels | 9.018 | 28.75 | 0.00 | initial pixels: 0.334% differ (limit 0.5%), max ΔE 27.52 (limit 2.0), 897 px over the limit |
| 17.5 | iPhone 15 | light | AX5 | ltr | software | submit | pixels, metrics, accessibility | 0.334 | 27.52 | 0.00 | initial pixels: 0.334% differ (limit 0.5%), max ΔE 27.52 (limit 2.0), 897 px over the limit |
| 17.5 | iPhone 15 | light | AX5 | ltr | software | tap-select | pixels, metrics, accessibility | 8.111 | 43.91 | 0.13 | initial pixels: 7.846% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 24866 px over the limit |
| 17.5 | iPhone 15 | light | AX5 | ltr | software | text-to-token | pixels, metrics, accessibility, animation | 1.091 | 27.52 | 0.13 | initial pixels: 0.334% differ (limit 0.5%), max ΔE 27.52 (limit 2.0), 897 px over the limit |
| 17.5 | iPhone 15 | light | AX5 | ltr | software | token-overflow | pixels, metrics, accessibility | 11.150 | 28.53 | 0.13 | initial pixels: 8.680% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 26442 px over the limit |
| 17.5 | iPhone 15 | light | AX5 | ltr | software | type | pixels, metrics, accessibility | 7.140 | 28.53 | 0.13 | initial pixels: 7.085% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 23140 px over the limit |
| 17.5 | iPhone 15 | light | AX5 | rtl | hardware | cancel | pixels, metrics, accessibility | 10.931 | 92.46 | 5.67 | initial pixels: 9.651% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 31182 px over the limit |
| 17.5 | iPhone 15 | light | AX5 | rtl | hardware | clear | pixels, metrics, accessibility | 55.394 | 100.00 | 154.67 | initial pixels: 53.763% differ (limit 0.5%), max ΔE 100.00 (limit 2.0), 179423 px over the limit |
| 17.5 | iPhone 15 | light | AX5 | rtl | hardware | focus-round-trip | pixels, metrics | 9.346 | 28.75 | 0.67 | initial pixels: 2.386% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 7354 px over the limit |
| 17.5 | iPhone 15 | light | AX5 | rtl | hardware | submit | pixels, metrics, accessibility | 2.386 | 92.46 | 0.67 | initial pixels: 2.386% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 7354 px over the limit |
| 17.5 | iPhone 15 | light | AX5 | rtl | hardware | tap-select | pixels, metrics, accessibility | 12.702 | 43.91 | 5.67 | initial pixels: 12.542% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 39861 px over the limit |
| 17.5 | iPhone 15 | light | AX5 | rtl | hardware | text-to-token | pixels, metrics, accessibility, animation | 3.243 | 92.46 | 5.67 | initial pixels: 2.386% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 7354 px over the limit |
| 17.5 | iPhone 15 | light | AX5 | rtl | hardware | token-overflow | pixels, metrics, accessibility | 17.749 | 92.46 | 5.67 | initial pixels: 17.337% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 48999 px over the limit |
| 17.5 | iPhone 15 | light | AX5 | rtl | hardware | type | pixels, metrics, accessibility | 10.873 | 92.46 | 5.67 | initial pixels: 9.651% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 31182 px over the limit |
| 17.5 | iPhone 15 | light | AX5 | rtl | software | backspace-delete | pixels, metrics, accessibility | 12.542 | 28.75 | 5.67 | initial pixels: 12.542% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 39861 px over the limit |
| 17.5 | iPhone 15 | light | AX5 | rtl | software | backspace-select | pixels, metrics, accessibility | 12.979 | 43.91 | 5.67 | initial pixels: 12.542% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 39861 px over the limit |
| 17.5 | iPhone 15 | light | AX5 | rtl | software | clear | pixels, metrics, accessibility | 55.394 | 100.00 | 154.67 | initial pixels: 53.763% differ (limit 0.5%), max ΔE 100.00 (limit 2.0), 179423 px over the limit |
| 17.5 | iPhone 15 | light | AX5 | rtl | software | focus-round-trip | pixels, metrics | 9.346 | 28.75 | 0.67 | initial pixels: 2.386% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 7354 px over the limit |
| 17.5 | iPhone 15 | light | AX5 | rtl | software | tap-select | pixels, metrics, accessibility | 12.702 | 43.91 | 5.67 | initial pixels: 12.542% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 39861 px over the limit |
| 17.5 | iPhone 15 | light | L | ltr | hardware | type | pixels, eventLog, accessibility, state | 0.533 | 92.46 | 0.00 | typed state: text: reference "mp", clone "map" |
| 17.5 | iPhone 15 | light | L | rtl | hardware | cancel | pixels, metrics | 4.507 | 92.46 | 2.00 | initial pixels: 3.589% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 3770 px over the limit |
| 17.5 | iPhone 15 | light | L | rtl | hardware | clear | pixels, metrics | 20.654 | 100.00 | 50.00 | initial pixels: 20.654% differ (limit 0.5%), max ΔE 100.00 (limit 2.0), 24877 px over the limit |
| 17.5 | iPhone 15 | light | L | rtl | hardware | focus-round-trip | pixels | 1.081 | 28.74 | 0.33 | initial pixels: 1.081% differ (limit 0.5%), max ΔE 28.74 (limit 2.0), 1100 px over the limit |
| 17.5 | iPhone 15 | light | L | rtl | hardware | submit | pixels | 1.099 | 92.46 | 0.33 | initial pixels: 1.081% differ (limit 0.5%), max ΔE 28.74 (limit 2.0), 1100 px over the limit |
| 17.5 | iPhone 15 | light | L | rtl | hardware | tap-select | pixels, metrics | 5.362 | 43.91 | 2.00 | initial pixels: 5.362% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 5628 px over the limit |
| 17.5 | iPhone 15 | light | L | rtl | hardware | text-to-token | pixels, metrics, animation | 2.133 | 92.46 | 2.00 | initial pixels: 1.081% differ (limit 0.5%), max ΔE 28.74 (limit 2.0), 1100 px over the limit |
| 17.5 | iPhone 15 | light | L | rtl | hardware | token-overflow | pixels, metrics | 15.373 | 92.46 | 2.00 | initial pixels: 14.751% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 13525 px over the limit |
| 17.5 | iPhone 15 | light | L | rtl | hardware | type | pixels, metrics | 4.353 | 92.46 | 2.00 | initial pixels: 3.589% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 3770 px over the limit |
| 17.5 | iPhone 15 | light | L | rtl | software | backspace-delete | pixels, metrics | 5.362 | 28.53 | 2.00 | initial pixels: 5.362% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 5628 px over the limit |
| 17.5 | iPhone 15 | light | L | rtl | software | backspace-select | pixels, metrics | 5.362 | 41.55 | 2.00 | initial pixels: 5.362% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 5628 px over the limit |
| 17.5 | iPhone 15 | light | L | rtl | software | clear | pixels, metrics | 20.654 | 100.00 | 50.00 | initial pixels: 20.654% differ (limit 0.5%), max ΔE 100.00 (limit 2.0), 24877 px over the limit |
| 17.5 | iPhone 15 | light | L | rtl | software | focus-round-trip | pixels | 1.081 | 28.74 | 0.33 | initial pixels: 1.081% differ (limit 0.5%), max ΔE 28.74 (limit 2.0), 1100 px over the limit |
| 17.5 | iPhone 15 | light | L | rtl | software | tap-select | pixels, metrics | 5.362 | 43.91 | 2.00 | initial pixels: 5.362% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 5628 px over the limit |
| 17.5 | iPhone SE (3rd generation) | light | L | ltr | hardware | cancel | pixels | 3.769 | 92.46 | 0.50 | initial pixels: 2.412% differ (limit 0.5%), max ΔE 27.58 (limit 2.0), 1009 px over the limit |
| 17.5 | iPhone SE (3rd generation) | light | L | ltr | hardware | clear | pixels | 4.461 | 92.46 | 0.50 | initial pixels: 4.461% differ (limit 0.5%), max ΔE 92.46 (limit 2.0), 1986 px over the limit |
| 17.5 | iPhone SE (3rd generation) | light | L | ltr | hardware | focus-round-trip | pixels | 1.706 | 28.74 | 0.50 | initial pixels: 1.706% differ (limit 0.5%), max ΔE 28.74 (limit 2.0), 733 px over the limit |
| 17.5 | iPhone SE (3rd generation) | light | L | ltr | hardware | submit | pixels | 1.706 | 92.46 | 0.50 | initial pixels: 1.706% differ (limit 0.5%), max ΔE 28.74 (limit 2.0), 733 px over the limit |
| 17.5 | iPhone SE (3rd generation) | light | L | ltr | hardware | tap-select | pixels | 3.712 | 41.78 | 0.50 | initial pixels: 3.712% differ (limit 0.5%), max ΔE 27.58 (limit 2.0), 1540 px over the limit |
| 17.5 | iPhone SE (3rd generation) | light | L | ltr | hardware | text-to-token | pixels, animation | 1.706 | 92.46 | 0.50 | initial pixels: 1.706% differ (limit 0.5%), max ΔE 28.74 (limit 2.0), 733 px over the limit |
| 17.5 | iPhone SE (3rd generation) | light | L | ltr | hardware | token-overflow | pixels | 15.373 | 92.46 | 0.50 | initial pixels: 14.935% differ (limit 0.5%), max ΔE 27.64 (limit 2.0), 3876 px over the limit |
| 17.5 | iPhone SE (3rd generation) | light | L | ltr | hardware | type | driver | 0.000 | 0.00 | 0.00 | driver: the host app did not answer finish within 30 s |
| 17.5 | iPhone SE (3rd generation) | light | L | ltr | software | backspace-delete | pixels | 3.712 | 27.58 | 0.50 | initial pixels: 3.712% differ (limit 0.5%), max ΔE 27.58 (limit 2.0), 1540 px over the limit |
| 17.5 | iPhone SE (3rd generation) | light | L | ltr | software | backspace-select | pixels | 3.712 | 41.55 | 0.50 | initial pixels: 3.712% differ (limit 0.5%), max ΔE 27.58 (limit 2.0), 1540 px over the limit |
| 17.5 | iPhone SE (3rd generation) | light | L | ltr | software | cancel | pixels | 3.769 | 92.46 | 0.50 | initial pixels: 2.412% differ (limit 0.5%), max ΔE 27.58 (limit 2.0), 1009 px over the limit |
| 17.5 | iPhone SE (3rd generation) | light | L | ltr | software | clear | pixels | 4.461 | 92.46 | 0.50 | initial pixels: 4.461% differ (limit 0.5%), max ΔE 92.46 (limit 2.0), 1986 px over the limit |
| 17.5 | iPhone SE (3rd generation) | light | L | ltr | software | focus-round-trip | pixels | 1.706 | 28.74 | 0.50 | initial pixels: 1.706% differ (limit 0.5%), max ΔE 28.74 (limit 2.0), 733 px over the limit |
| 17.5 | iPhone SE (3rd generation) | light | L | ltr | software | submit | pixels | 1.706 | 92.46 | 0.50 | initial pixels: 1.706% differ (limit 0.5%), max ΔE 28.74 (limit 2.0), 733 px over the limit |
| 17.5 | iPhone SE (3rd generation) | light | L | ltr | software | tap-select | pixels | 3.712 | 41.78 | 0.50 | initial pixels: 3.712% differ (limit 0.5%), max ΔE 27.58 (limit 2.0), 1540 px over the limit |
| 17.5 | iPhone SE (3rd generation) | light | L | ltr | software | text-to-token | pixels, animation | 1.706 | 92.46 | 0.50 | initial pixels: 1.706% differ (limit 0.5%), max ΔE 28.74 (limit 2.0), 733 px over the limit |
| 17.5 | iPhone SE (3rd generation) | light | L | ltr | software | token-overflow | pixels | 15.373 | 92.46 | 0.50 | initial pixels: 14.935% differ (limit 0.5%), max ΔE 27.64 (limit 2.0), 3876 px over the limit |
| 17.5 | iPhone SE (3rd generation) | light | L | ltr | software | type | pixels | 3.769 | 92.46 | 0.50 | initial pixels: 2.412% differ (limit 0.5%), max ΔE 27.58 (limit 2.0), 1009 px over the limit |
| 17.5 | iPhone SE (3rd generation) | light | L | rtl | hardware | cancel | pixels, metrics | 5.614 | 92.46 | 2.00 | initial pixels: 1.509% differ (limit 0.5%), max ΔE 26.07 (limit 2.0), 635 px over the limit |
| 17.5 | iPhone SE (3rd generation) | light | L | rtl | hardware | clear | pixels, metrics | 21.752 | 100.00 | 50.50 | initial pixels: 21.752% differ (limit 0.5%), max ΔE 100.00 (limit 2.0), 11011 px over the limit |
| 17.5 | iPhone SE (3rd generation) | light | L | rtl | hardware | focus-round-trip | pixels | 1.706 | 28.74 | 0.50 | initial pixels: 1.706% differ (limit 0.5%), max ΔE 28.74 (limit 2.0), 733 px over the limit |
| 17.5 | iPhone SE (3rd generation) | light | L | rtl | hardware | submit | pixels | 1.706 | 92.46 | 0.50 | initial pixels: 1.706% differ (limit 0.5%), max ΔE 28.74 (limit 2.0), 733 px over the limit |
| 17.5 | iPhone SE (3rd generation) | light | L | rtl | hardware | tap-select | pixels, metrics | 2.459 | 41.55 | 2.00 | initial pixels: 2.459% differ (limit 0.5%), max ΔE 26.07 (limit 2.0), 1028 px over the limit |
| 17.5 | iPhone SE (3rd generation) | light | L | rtl | hardware | text-to-token | pixels, metrics, animation | 1.706 | 92.46 | 2.00 | initial pixels: 1.706% differ (limit 0.5%), max ΔE 28.74 (limit 2.0), 733 px over the limit |
| 17.5 | iPhone SE (3rd generation) | light | L | rtl | hardware | token-overflow | pixels, metrics | 16.652 | 92.46 | 2.00 | initial pixels: 7.916% differ (limit 0.5%), max ΔE 26.37 (limit 2.0), 2439 px over the limit |
| 17.5 | iPhone SE (3rd generation) | light | L | rtl | hardware | type | pixels, metrics | 5.358 | 92.46 | 2.00 | initial pixels: 1.509% differ (limit 0.5%), max ΔE 26.07 (limit 2.0), 635 px over the limit |
| 17.5 | iPhone SE (3rd generation) | light | L | rtl | software | backspace-delete | pixels, metrics | 2.459 | 26.07 | 2.00 | initial pixels: 2.459% differ (limit 0.5%), max ΔE 26.07 (limit 2.0), 1028 px over the limit |
| 17.5 | iPhone SE (3rd generation) | light | L | rtl | software | backspace-select | pixels, metrics | 2.459 | 41.55 | 2.00 | initial pixels: 2.459% differ (limit 0.5%), max ΔE 26.07 (limit 2.0), 1028 px over the limit |
| 17.5 | iPhone SE (3rd generation) | light | L | rtl | software | clear | pixels, metrics | 21.752 | 100.00 | 50.50 | initial pixels: 21.752% differ (limit 0.5%), max ΔE 100.00 (limit 2.0), 11011 px over the limit |
| 17.5 | iPhone SE (3rd generation) | light | L | rtl | software | focus-round-trip | pixels | 1.706 | 28.74 | 0.50 | initial pixels: 1.706% differ (limit 0.5%), max ΔE 28.74 (limit 2.0), 733 px over the limit |
| 17.5 | iPhone SE (3rd generation) | light | L | rtl | software | tap-select | pixels, metrics | 2.459 | 41.55 | 2.00 | initial pixels: 2.459% differ (limit 0.5%), max ΔE 26.07 (limit 2.0), 1028 px over the limit |
| 18.0 | iPhone 15 | light | L | ltr | hardware | type | pixels, eventLog, accessibility, state | 0.528 | 92.46 | 0.00 | typed state: text: reference "mp", clone "map" |
| 18.0 | iPhone 15 | light | L | rtl | hardware | cancel | pixels, metrics | 4.383 | 92.46 | 2.00 | initial pixels: 3.391% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 3766 px over the limit |
| 18.0 | iPhone 15 | light | L | rtl | hardware | clear | pixels, metrics, eventLog | 20.623 | 100.00 | 50.00 | initial pixels: 20.623% differ (limit 0.5%), max ΔE 100.00 (limit 2.0), 24878 px over the limit |
| 18.0 | iPhone 15 | light | L | rtl | hardware | focus-round-trip | pixels | 1.083 | 28.74 | 0.33 | initial pixels: 1.083% differ (limit 0.5%), max ΔE 28.74 (limit 2.0), 1100 px over the limit |
| 18.0 | iPhone 15 | light | L | rtl | hardware | submit | pixels | 1.099 | 92.46 | 0.33 | initial pixels: 1.083% differ (limit 0.5%), max ΔE 28.74 (limit 2.0), 1100 px over the limit |
| 18.0 | iPhone 15 | light | L | rtl | hardware | tap-select | pixels, metrics | 5.053 | 43.91 | 2.00 | initial pixels: 5.053% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 5624 px over the limit |
| 18.0 | iPhone 15 | light | L | rtl | hardware | text-to-token | pixels, metrics, animation | 2.021 | 92.46 | 2.00 | initial pixels: 1.083% differ (limit 0.5%), max ΔE 28.74 (limit 2.0), 1100 px over the limit |
| 18.0 | iPhone 15 | light | L | rtl | hardware | token-overflow | pixels, metrics | 14.691 | 92.46 | 2.00 | initial pixels: 14.040% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 13513 px over the limit |
| 18.0 | iPhone 15 | light | L | rtl | hardware | type | pixels, metrics | 4.223 | 92.46 | 2.00 | initial pixels: 3.391% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 3766 px over the limit |
| 18.0 | iPhone 15 | light | L | rtl | software | backspace-delete | pixels, metrics | 5.053 | 28.53 | 2.00 | initial pixels: 5.053% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 5624 px over the limit |
| 18.0 | iPhone 15 | light | L | rtl | software | backspace-select | pixels, metrics | 5.053 | 41.55 | 2.00 | initial pixels: 5.053% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 5624 px over the limit |
| 18.0 | iPhone 15 | light | L | rtl | software | clear | pixels, metrics, eventLog | 20.623 | 100.00 | 50.00 | initial pixels: 20.623% differ (limit 0.5%), max ΔE 100.00 (limit 2.0), 24878 px over the limit |
| 18.0 | iPhone 15 | light | L | rtl | software | focus-round-trip | pixels | 1.083 | 28.74 | 0.33 | initial pixels: 1.083% differ (limit 0.5%), max ΔE 28.74 (limit 2.0), 1100 px over the limit |
| 18.0 | iPhone 15 | light | L | rtl | software | tap-select | pixels, metrics | 5.053 | 43.91 | 2.00 | initial pixels: 5.053% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 5624 px over the limit |
| 18.2 | iPhone 15 | light | L | ltr | hardware | text-to-token | animation | 0.004 | 0.57 | 0.00 | animation: reference 17 ms (2 changed frames), clone 50 ms (2), difference 33.3 ms, final frame same |
| 18.2 | iPhone 15 | light | L | ltr | software | text-to-token | animation | 0.004 | 0.57 | 0.00 | animation: reference 17 ms (2 changed frames), clone 50 ms (2), difference 33.3 ms, final frame same |
| 18.2 | iPhone 15 | light | L | ltr | software | token-overflow | eventLog | 0.186 | 1.21 | 0.00 | driver: reference: the software keyboard delivered nothing to the reference for type("x") |
| 18.2 | iPhone 15 | light | L | rtl | hardware | cancel | pixels, metrics | 4.383 | 92.46 | 2.00 | initial pixels: 3.391% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 3766 px over the limit |
| 18.2 | iPhone 15 | light | L | rtl | hardware | clear | pixels, metrics, eventLog | 20.623 | 100.00 | 50.00 | initial pixels: 20.623% differ (limit 0.5%), max ΔE 100.00 (limit 2.0), 24878 px over the limit |
| 18.2 | iPhone 15 | light | L | rtl | hardware | focus-round-trip | pixels | 1.083 | 28.74 | 0.33 | initial pixels: 1.083% differ (limit 0.5%), max ΔE 28.74 (limit 2.0), 1100 px over the limit |
| 18.2 | iPhone 15 | light | L | rtl | hardware | submit | pixels | 1.099 | 92.46 | 0.33 | initial pixels: 1.083% differ (limit 0.5%), max ΔE 28.74 (limit 2.0), 1100 px over the limit |
| 18.2 | iPhone 15 | light | L | rtl | hardware | tap-select | pixels, metrics | 5.053 | 43.91 | 2.00 | initial pixels: 5.053% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 5624 px over the limit |
| 18.2 | iPhone 15 | light | L | rtl | hardware | text-to-token | pixels, metrics, animation | 2.021 | 92.46 | 2.00 | initial pixels: 1.083% differ (limit 0.5%), max ΔE 28.74 (limit 2.0), 1100 px over the limit |
| 18.2 | iPhone 15 | light | L | rtl | hardware | token-overflow | pixels, metrics | 14.691 | 92.46 | 2.00 | initial pixels: 14.040% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 13513 px over the limit |
| 18.2 | iPhone 15 | light | L | rtl | hardware | type | pixels, metrics | 4.223 | 92.46 | 2.00 | initial pixels: 3.391% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 3766 px over the limit |
| 18.2 | iPhone 15 | light | L | rtl | software | backspace-delete | pixels, metrics | 5.053 | 28.53 | 2.00 | initial pixels: 5.053% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 5624 px over the limit |
| 18.2 | iPhone 15 | light | L | rtl | software | backspace-select | pixels, metrics | 5.053 | 41.55 | 2.00 | initial pixels: 5.053% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 5624 px over the limit |
| 18.2 | iPhone 15 | light | L | rtl | software | clear | pixels, metrics, eventLog | 20.623 | 100.00 | 50.00 | initial pixels: 20.623% differ (limit 0.5%), max ΔE 100.00 (limit 2.0), 24878 px over the limit |
| 18.2 | iPhone 15 | light | L | rtl | software | focus-round-trip | pixels | 1.083 | 28.74 | 0.33 | initial pixels: 1.083% differ (limit 0.5%), max ΔE 28.74 (limit 2.0), 1100 px over the limit |
| 18.2 | iPhone 15 | light | L | rtl | software | tap-select | pixels, metrics | 5.053 | 43.91 | 2.00 | initial pixels: 5.053% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 5624 px over the limit |
| 18.4 | iPhone 15 | light | L | ltr | hardware | type | pixels, eventLog, accessibility, state | 0.528 | 92.46 | 0.00 | typed state: text: reference "mp", clone "map" |
| 18.4 | iPhone 15 | light | L | ltr | software | text-to-token | animation | 0.004 | 0.57 | 0.00 | animation: reference 17 ms (2 changed frames), clone 50 ms (2), difference 33.3 ms, final frame same |
| 18.4 | iPhone 15 | light | L | rtl | hardware | cancel | pixels, metrics | 4.382 | 92.46 | 2.00 | initial pixels: 3.391% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 3766 px over the limit |
| 18.4 | iPhone 15 | light | L | rtl | hardware | clear | pixels, metrics, eventLog | 20.623 | 100.00 | 50.00 | initial pixels: 20.623% differ (limit 0.5%), max ΔE 100.00 (limit 2.0), 24878 px over the limit |
| 18.4 | iPhone 15 | light | L | rtl | hardware | focus-round-trip | pixels | 1.083 | 28.74 | 0.33 | initial pixels: 1.083% differ (limit 0.5%), max ΔE 28.74 (limit 2.0), 1100 px over the limit |
| 18.4 | iPhone 15 | light | L | rtl | hardware | submit | pixels | 1.099 | 92.46 | 0.33 | initial pixels: 1.083% differ (limit 0.5%), max ΔE 28.74 (limit 2.0), 1100 px over the limit |
| 18.4 | iPhone 15 | light | L | rtl | hardware | tap-select | pixels, metrics | 5.053 | 43.91 | 2.00 | initial pixels: 5.053% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 5624 px over the limit |
| 18.4 | iPhone 15 | light | L | rtl | hardware | text-to-token | pixels, metrics, animation | 2.021 | 92.46 | 2.00 | initial pixels: 1.083% differ (limit 0.5%), max ΔE 28.74 (limit 2.0), 1100 px over the limit |
| 18.4 | iPhone 15 | light | L | rtl | hardware | token-overflow | pixels, metrics | 16.329 | 91.77 | 2.00 | initial pixels: 14.040% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 13513 px over the limit |
| 18.4 | iPhone 15 | light | L | rtl | hardware | type | pixels, metrics | 4.223 | 92.46 | 2.00 | initial pixels: 3.391% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 3766 px over the limit |
| 18.4 | iPhone 15 | light | L | rtl | software | backspace-delete | pixels, metrics | 5.053 | 28.53 | 2.00 | initial pixels: 5.053% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 5624 px over the limit |
| 18.4 | iPhone 15 | light | L | rtl | software | backspace-select | pixels, metrics | 5.053 | 41.55 | 2.00 | initial pixels: 5.053% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 5624 px over the limit |
| 18.4 | iPhone 15 | light | L | rtl | software | clear | pixels, metrics, eventLog | 20.623 | 100.00 | 50.00 | initial pixels: 20.623% differ (limit 0.5%), max ΔE 100.00 (limit 2.0), 24878 px over the limit |
| 18.4 | iPhone 15 | light | L | rtl | software | focus-round-trip | pixels | 1.083 | 28.74 | 0.33 | initial pixels: 1.083% differ (limit 0.5%), max ΔE 28.74 (limit 2.0), 1100 px over the limit |
| 18.4 | iPhone 15 | light | L | rtl | software | tap-select | pixels, metrics | 5.053 | 43.91 | 2.00 | initial pixels: 5.053% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 5624 px over the limit |
| 18.5 | iPhone 15 | light | L | ltr | hardware | type | pixels, eventLog, accessibility, state | 0.528 | 92.46 | 0.00 | typed state: text: reference "mp", clone "map" |
| 18.5 | iPhone 15 | light | L | rtl | hardware | cancel | pixels, metrics | 4.382 | 92.46 | 2.00 | initial pixels: 3.391% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 3766 px over the limit |
| 18.5 | iPhone 15 | light | L | rtl | hardware | clear | pixels, metrics, eventLog | 20.623 | 100.00 | 50.00 | initial pixels: 20.623% differ (limit 0.5%), max ΔE 100.00 (limit 2.0), 24878 px over the limit |
| 18.5 | iPhone 15 | light | L | rtl | hardware | focus-round-trip | pixels | 1.083 | 28.74 | 0.33 | initial pixels: 1.083% differ (limit 0.5%), max ΔE 28.74 (limit 2.0), 1100 px over the limit |
| 18.5 | iPhone 15 | light | L | rtl | hardware | submit | pixels | 1.099 | 92.46 | 0.33 | initial pixels: 1.083% differ (limit 0.5%), max ΔE 28.74 (limit 2.0), 1100 px over the limit |
| 18.5 | iPhone 15 | light | L | rtl | hardware | tap-select | pixels, metrics | 5.053 | 43.91 | 2.00 | initial pixels: 5.053% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 5624 px over the limit |
| 18.5 | iPhone 15 | light | L | rtl | hardware | text-to-token | pixels, metrics, animation | 2.021 | 92.46 | 2.00 | initial pixels: 1.083% differ (limit 0.5%), max ΔE 28.74 (limit 2.0), 1100 px over the limit |
| 18.5 | iPhone 15 | light | L | rtl | hardware | token-overflow | pixels, metrics | 16.329 | 91.77 | 2.00 | initial pixels: 14.040% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 13513 px over the limit |
| 18.5 | iPhone 15 | light | L | rtl | hardware | type | pixels, metrics | 4.223 | 92.46 | 2.00 | initial pixels: 3.391% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 3766 px over the limit |
| 18.5 | iPhone 15 | light | L | rtl | software | backspace-delete | pixels, metrics | 5.053 | 28.53 | 2.00 | initial pixels: 5.053% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 5624 px over the limit |
| 18.5 | iPhone 15 | light | L | rtl | software | backspace-select | pixels, metrics | 5.053 | 41.55 | 2.00 | initial pixels: 5.053% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 5624 px over the limit |
| 18.5 | iPhone 15 | light | L | rtl | software | clear | pixels, metrics, eventLog | 20.623 | 100.00 | 50.00 | initial pixels: 20.623% differ (limit 0.5%), max ΔE 100.00 (limit 2.0), 24878 px over the limit |
| 18.5 | iPhone 15 | light | L | rtl | software | focus-round-trip | pixels | 1.083 | 28.74 | 0.33 | initial pixels: 1.083% differ (limit 0.5%), max ΔE 28.74 (limit 2.0), 1100 px over the limit |
| 18.5 | iPhone 15 | light | L | rtl | software | tap-select | pixels, metrics | 5.053 | 43.91 | 2.00 | initial pixels: 5.053% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 5624 px over the limit |
| 18.6 | iPhone 15 | bold-text | L | ltr | hardware | cancel | pixels, metrics | 3.411 | 91.90 | 1.00 | initial pixels: 2.665% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 2810 px over the limit |
| 18.6 | iPhone 15 | bold-text | L | ltr | hardware | clear | pixels, metrics | 3.810 | 91.90 | 1.00 | initial pixels: 3.806% differ (limit 0.5%), max ΔE 91.90 (limit 2.0), 3980 px over the limit |
| 18.6 | iPhone 15 | bold-text | L | ltr | hardware | focus-round-trip | pixels, metrics | 1.537 | 28.75 | 0.67 | initial pixels: 1.537% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 1542 px over the limit |
| 18.6 | iPhone 15 | bold-text | L | ltr | hardware | submit | pixels, metrics | 1.691 | 91.90 | 1.00 | initial pixels: 1.537% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 1542 px over the limit |
| 18.6 | iPhone 15 | bold-text | L | ltr | hardware | tap-select | pixels, metrics | 3.587 | 39.47 | 1.00 | initial pixels: 3.587% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 3768 px over the limit |
| 18.6 | iPhone 15 | bold-text | L | ltr | hardware | text-to-token | pixels, metrics, animation | 1.962 | 91.90 | 1.00 | initial pixels: 1.537% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 1542 px over the limit |
| 18.6 | iPhone 15 | bold-text | L | ltr | hardware | token-overflow | pixels, metrics | 15.354 | 28.75 | 5.67 | initial pixels: 15.354% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 11535 px over the limit |
| 18.6 | iPhone 15 | bold-text | L | ltr | hardware | type | pixels, metrics | 3.411 | 91.90 | 1.00 | initial pixels: 2.665% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 2810 px over the limit |
| 18.6 | iPhone 15 | bold-text | L | ltr | software | backspace-delete | pixels, metrics | 3.587 | 28.75 | 1.00 | initial pixels: 3.587% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 3768 px over the limit |
| 18.6 | iPhone 15 | bold-text | L | ltr | software | backspace-select | pixels, metrics | 3.587 | 28.75 | 1.00 | initial pixels: 3.587% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 3768 px over the limit |
| 18.6 | iPhone 15 | bold-text | L | ltr | software | cancel | pixels, metrics | 3.411 | 91.90 | 1.00 | initial pixels: 2.665% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 2810 px over the limit |
| 18.6 | iPhone 15 | bold-text | L | ltr | software | clear | pixels, metrics | 3.810 | 91.90 | 1.00 | initial pixels: 3.806% differ (limit 0.5%), max ΔE 91.90 (limit 2.0), 3980 px over the limit |
| 18.6 | iPhone 15 | bold-text | L | ltr | software | focus-round-trip | pixels, metrics | 1.537 | 28.75 | 0.67 | initial pixels: 1.537% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 1542 px over the limit |
| 18.6 | iPhone 15 | bold-text | L | ltr | software | submit | pixels, metrics | 1.691 | 91.90 | 1.00 | initial pixels: 1.537% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 1542 px over the limit |
| 18.6 | iPhone 15 | bold-text | L | ltr | software | tap-select | pixels, metrics | 3.587 | 39.47 | 1.00 | initial pixels: 3.587% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 3768 px over the limit |
| 18.6 | iPhone 15 | bold-text | L | ltr | software | text-to-token | pixels, metrics, animation | 1.962 | 91.90 | 1.00 | initial pixels: 1.537% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 1542 px over the limit |
| 18.6 | iPhone 15 | bold-text | L | ltr | software | token-overflow | pixels, metrics | 15.354 | 28.75 | 5.67 | initial pixels: 15.354% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 11535 px over the limit |
| 18.6 | iPhone 15 | bold-text | L | ltr | software | type | pixels, metrics | 3.411 | 91.90 | 1.00 | initial pixels: 2.665% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 2810 px over the limit |
| 18.6 | iPhone 15 | bold-text | L | rtl | hardware | cancel | pixels, metrics | 7.348 | 92.46 | 2.00 | initial pixels: 4.926% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 5548 px over the limit |
| 18.6 | iPhone 15 | bold-text | L | rtl | hardware | clear | pixels, metrics, eventLog | 22.302 | 100.00 | 52.33 | initial pixels: 22.302% differ (limit 0.5%), max ΔE 100.00 (limit 2.0), 26853 px over the limit |
| 18.6 | iPhone 15 | bold-text | L | rtl | hardware | focus-round-trip | pixels, metrics | 2.169 | 28.75 | 0.67 | initial pixels: 2.169% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 2325 px over the limit |
| 18.6 | iPhone 15 | bold-text | L | rtl | hardware | submit | pixels, metrics | 2.169 | 92.46 | 1.00 | initial pixels: 2.169% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 2325 px over the limit |
| 18.6 | iPhone 15 | bold-text | L | rtl | hardware | tap-select | pixels, metrics | 7.344 | 43.91 | 2.00 | initial pixels: 7.344% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 8287 px over the limit |
| 18.6 | iPhone 15 | bold-text | L | rtl | hardware | text-to-token | pixels, metrics, animation | 3.076 | 92.46 | 2.00 | initial pixels: 2.169% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 2325 px over the limit |
| 18.6 | iPhone 15 | bold-text | L | rtl | hardware | token-overflow | pixels, metrics | 19.327 | 92.46 | 4.39 | initial pixels: 18.736% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 16921 px over the limit |
| 18.6 | iPhone 15 | bold-text | L | rtl | hardware | type | pixels, metrics | 6.214 | 92.46 | 2.00 | initial pixels: 4.926% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 5548 px over the limit |
| 18.6 | iPhone 15 | bold-text | L | rtl | software | backspace-delete | pixels, metrics | 7.344 | 28.75 | 2.00 | initial pixels: 7.344% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 8287 px over the limit |
| 18.6 | iPhone 15 | bold-text | L | rtl | software | backspace-select | pixels, metrics | 7.344 | 41.55 | 2.00 | initial pixels: 7.344% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 8287 px over the limit |
| 18.6 | iPhone 15 | bold-text | L | rtl | software | clear | pixels, metrics, eventLog | 22.302 | 100.00 | 52.33 | initial pixels: 22.302% differ (limit 0.5%), max ΔE 100.00 (limit 2.0), 26853 px over the limit |
| 18.6 | iPhone 15 | bold-text | L | rtl | software | focus-round-trip | pixels, metrics | 2.169 | 28.75 | 0.67 | initial pixels: 2.169% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 2325 px over the limit |
| 18.6 | iPhone 15 | bold-text | L | rtl | software | tap-select | pixels, metrics | 7.344 | 43.91 | 2.00 | initial pixels: 7.344% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 8287 px over the limit |
| 18.6 | iPhone 15 | dark | L | rtl | hardware | cancel | pixels, metrics | 4.379 | 84.66 | 2.00 | initial pixels: 3.393% differ (limit 0.5%), max ΔE 43.89 (limit 2.0), 3797 px over the limit |
| 18.6 | iPhone 15 | dark | L | rtl | hardware | clear | pixels, metrics, eventLog | 20.182 | 84.66 | 50.00 | initial pixels: 20.182% differ (limit 0.5%), max ΔE 84.66 (limit 2.0), 24367 px over the limit |
| 18.6 | iPhone 15 | dark | L | rtl | hardware | focus-round-trip | pixels | 1.081 | 44.32 | 0.33 | initial pixels: 1.081% differ (limit 0.5%), max ΔE 44.32 (limit 2.0), 1158 px over the limit |
| 18.6 | iPhone 15 | dark | L | rtl | hardware | submit | pixels | 1.100 | 84.66 | 0.33 | initial pixels: 1.081% differ (limit 0.5%), max ΔE 44.32 (limit 2.0), 1158 px over the limit |
| 18.6 | iPhone 15 | dark | L | rtl | hardware | tap-select | pixels, metrics | 5.055 | 45.43 | 2.00 | initial pixels: 5.055% differ (limit 0.5%), max ΔE 43.89 (limit 2.0), 5663 px over the limit |
| 18.6 | iPhone 15 | dark | L | rtl | hardware | text-to-token | pixels, metrics, animation | 2.023 | 84.66 | 2.00 | initial pixels: 1.081% differ (limit 0.5%), max ΔE 44.32 (limit 2.0), 1158 px over the limit |
| 18.6 | iPhone 15 | dark | L | rtl | hardware | token-overflow | pixels, metrics | 16.934 | 84.13 | 2.00 | initial pixels: 14.669% differ (limit 0.5%), max ΔE 43.89 (limit 2.0), 13771 px over the limit |
| 18.6 | iPhone 15 | dark | L | rtl | hardware | type | pixels, metrics | 4.224 | 84.66 | 2.00 | initial pixels: 3.393% differ (limit 0.5%), max ΔE 43.89 (limit 2.0), 3797 px over the limit |
| 18.6 | iPhone 15 | dark | L | rtl | software | backspace-delete | pixels, metrics | 5.055 | 43.89 | 2.00 | initial pixels: 5.055% differ (limit 0.5%), max ΔE 43.89 (limit 2.0), 5663 px over the limit |
| 18.6 | iPhone 15 | dark | L | rtl | software | backspace-select | pixels, metrics | 5.055 | 45.43 | 2.00 | initial pixels: 5.055% differ (limit 0.5%), max ΔE 43.89 (limit 2.0), 5663 px over the limit |
| 18.6 | iPhone 15 | dark | L | rtl | software | clear | pixels, metrics, eventLog | 20.182 | 84.66 | 50.00 | initial pixels: 20.182% differ (limit 0.5%), max ΔE 84.66 (limit 2.0), 24367 px over the limit |
| 18.6 | iPhone 15 | dark | L | rtl | software | focus-round-trip | pixels | 1.081 | 44.32 | 0.33 | initial pixels: 1.081% differ (limit 0.5%), max ΔE 44.32 (limit 2.0), 1158 px over the limit |
| 18.6 | iPhone 15 | dark | L | rtl | software | tap-select | pixels, metrics | 5.055 | 45.43 | 2.00 | initial pixels: 5.055% differ (limit 0.5%), max ΔE 43.89 (limit 2.0), 5663 px over the limit |
| 18.6 | iPhone 15 | light | AX5 | ltr | hardware | cancel | pixels, metrics, accessibility | 6.959 | 91.62 | 0.33 | initial pixels: 6.808% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 22457 px over the limit |
| 18.6 | iPhone 15 | light | AX5 | ltr | hardware | clear | pixels, metrics, eventLog, accessibility, state | 34.822 | 92.46 | 0.13 | driver: reference: the reference shows no clear button to tap |
| 18.6 | iPhone 15 | light | AX5 | ltr | hardware | focus-round-trip | pixels | 8.984 | 28.75 | 0.00 | initial pixels: 0.189% differ (limit 0.5%), max ΔE 7.37 (limit 2.0), 120 px over the limit |
| 18.6 | iPhone 15 | light | AX5 | ltr | hardware | submit | pixels, metrics, accessibility | 0.189 | 7.54 | 0.00 | initial pixels: 0.189% differ (limit 0.5%), max ΔE 7.37 (limit 2.0), 120 px over the limit |
| 18.6 | iPhone 15 | light | AX5 | ltr | hardware | tap-select | pixels, metrics, accessibility | 7.636 | 43.91 | 0.13 | initial pixels: 7.489% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 24183 px over the limit |
| 18.6 | iPhone 15 | light | AX5 | ltr | hardware | text-to-token | pixels, metrics, accessibility, animation | 0.809 | 21.72 | 0.13 | initial pixels: 0.189% differ (limit 0.5%), max ΔE 7.37 (limit 2.0), 120 px over the limit |
| 18.6 | iPhone 15 | light | AX5 | ltr | hardware | token-overflow | pixels, metrics, accessibility | 10.757 | 28.53 | 0.13 | initial pixels: 8.358% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 25754 px over the limit |
| 18.6 | iPhone 15 | light | AX5 | ltr | hardware | type | pixels, metrics, accessibility | 6.860 | 28.53 | 0.13 | initial pixels: 6.808% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 22457 px over the limit |
| 18.6 | iPhone 15 | light | AX5 | ltr | software | backspace-delete | pixels, metrics, accessibility | 7.489 | 28.53 | 0.13 | initial pixels: 7.489% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 24183 px over the limit |
| 18.6 | iPhone 15 | light | AX5 | ltr | software | backspace-select | pixels, metrics, accessibility | 8.512 | 28.53 | 0.13 | initial pixels: 7.489% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 24183 px over the limit |
| 18.6 | iPhone 15 | light | AX5 | ltr | software | cancel | pixels, metrics, accessibility | 6.959 | 91.62 | 0.33 | initial pixels: 6.808% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 22457 px over the limit |
| 18.6 | iPhone 15 | light | AX5 | ltr | software | clear | pixels, metrics, eventLog, accessibility, state | 34.822 | 92.46 | 0.13 | driver: reference: the reference shows no clear button to tap |
| 18.6 | iPhone 15 | light | AX5 | ltr | software | focus-round-trip | pixels | 8.984 | 28.75 | 0.00 | initial pixels: 0.189% differ (limit 0.5%), max ΔE 7.37 (limit 2.0), 120 px over the limit |
| 18.6 | iPhone 15 | light | AX5 | ltr | software | submit | pixels, metrics, accessibility | 0.189 | 7.54 | 0.00 | initial pixels: 0.189% differ (limit 0.5%), max ΔE 7.37 (limit 2.0), 120 px over the limit |
| 18.6 | iPhone 15 | light | AX5 | ltr | software | tap-select | pixels, metrics, accessibility | 7.636 | 43.91 | 0.13 | initial pixels: 7.489% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 24183 px over the limit |
| 18.6 | iPhone 15 | light | AX5 | ltr | software | text-to-token | pixels, metrics, accessibility, animation | 0.809 | 21.72 | 0.13 | initial pixels: 0.189% differ (limit 0.5%), max ΔE 7.37 (limit 2.0), 120 px over the limit |
| 18.6 | iPhone 15 | light | AX5 | ltr | software | token-overflow | pixels, metrics, accessibility | 10.757 | 28.53 | 0.13 | initial pixels: 8.358% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 25754 px over the limit |
| 18.6 | iPhone 15 | light | AX5 | ltr | software | type | pixels, metrics, accessibility | 6.860 | 28.53 | 0.13 | initial pixels: 6.808% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 22457 px over the limit |
| 18.6 | iPhone 15 | light | AX5 | rtl | hardware | cancel | pixels, metrics, accessibility | 11.090 | 92.46 | 5.67 | initial pixels: 9.378% differ (limit 0.5%), max ΔE 28.74 (limit 2.0), 31345 px over the limit |
| 18.6 | iPhone 15 | light | AX5 | rtl | hardware | clear | pixels, metrics, eventLog, accessibility | 55.317 | 100.00 | 154.67 | initial pixels: 53.641% differ (limit 0.5%), max ΔE 100.00 (limit 2.0), 179241 px over the limit |
| 18.6 | iPhone 15 | light | AX5 | rtl | hardware | focus-round-trip | pixels, metrics | 9.378 | 28.75 | 1.00 | initial pixels: 2.698% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 8130 px over the limit |
| 18.6 | iPhone 15 | light | AX5 | rtl | hardware | submit | pixels, metrics, accessibility | 2.698 | 92.46 | 1.00 | initial pixels: 2.698% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 8130 px over the limit |
| 18.6 | iPhone 15 | light | AX5 | rtl | hardware | tap-select | pixels, metrics, accessibility | 12.676 | 43.91 | 5.67 | initial pixels: 12.437% differ (limit 0.5%), max ΔE 28.74 (limit 2.0), 41483 px over the limit |
| 18.6 | iPhone 15 | light | AX5 | rtl | hardware | text-to-token | pixels, metrics, accessibility, animation | 3.543 | 92.46 | 5.67 | initial pixels: 2.698% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 8130 px over the limit |
| 18.6 | iPhone 15 | light | AX5 | rtl | hardware | token-overflow | pixels, metrics, accessibility | 17.806 | 92.46 | 5.67 | initial pixels: 17.272% differ (limit 0.5%), max ΔE 28.74 (limit 2.0), 50055 px over the limit |
| 18.6 | iPhone 15 | light | AX5 | rtl | hardware | type | pixels, metrics, accessibility | 11.030 | 92.46 | 5.67 | initial pixels: 9.378% differ (limit 0.5%), max ΔE 28.74 (limit 2.0), 31345 px over the limit |
| 18.6 | iPhone 15 | light | AX5 | rtl | software | backspace-delete | pixels, metrics, accessibility | 12.437 | 28.74 | 5.67 | initial pixels: 12.437% differ (limit 0.5%), max ΔE 28.74 (limit 2.0), 41483 px over the limit |
| 18.6 | iPhone 15 | light | AX5 | rtl | software | backspace-select | pixels, metrics, accessibility | 13.147 | 43.91 | 5.67 | initial pixels: 12.437% differ (limit 0.5%), max ΔE 28.74 (limit 2.0), 41483 px over the limit |
| 18.6 | iPhone 15 | light | AX5 | rtl | software | clear | pixels, metrics, eventLog, accessibility | 55.317 | 100.00 | 154.67 | initial pixels: 53.641% differ (limit 0.5%), max ΔE 100.00 (limit 2.0), 179241 px over the limit |
| 18.6 | iPhone 15 | light | AX5 | rtl | software | focus-round-trip | pixels, metrics | 9.378 | 28.75 | 1.00 | initial pixels: 2.698% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 8130 px over the limit |
| 18.6 | iPhone 15 | light | AX5 | rtl | software | tap-select | pixels, metrics, accessibility | 12.676 | 43.91 | 5.67 | initial pixels: 12.437% differ (limit 0.5%), max ΔE 28.74 (limit 2.0), 41483 px over the limit |
| 18.6 | iPhone 15 | light | L | ltr | hardware | type | pixels, eventLog, accessibility, state | 0.528 | 92.46 | 0.00 | typed state: text: reference "mp", clone "map" |
| 18.6 | iPhone 15 | light | L | rtl | hardware | cancel | pixels, metrics | 4.382 | 92.46 | 2.00 | initial pixels: 3.391% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 3766 px over the limit |
| 18.6 | iPhone 15 | light | L | rtl | hardware | clear | pixels, metrics, eventLog | 20.623 | 100.00 | 50.00 | initial pixels: 20.623% differ (limit 0.5%), max ΔE 100.00 (limit 2.0), 24878 px over the limit |
| 18.6 | iPhone 15 | light | L | rtl | hardware | focus-round-trip | pixels | 1.083 | 28.74 | 0.33 | initial pixels: 1.083% differ (limit 0.5%), max ΔE 28.74 (limit 2.0), 1100 px over the limit |
| 18.6 | iPhone 15 | light | L | rtl | hardware | submit | pixels | 1.099 | 92.46 | 0.33 | initial pixels: 1.083% differ (limit 0.5%), max ΔE 28.74 (limit 2.0), 1100 px over the limit |
| 18.6 | iPhone 15 | light | L | rtl | hardware | tap-select | pixels, metrics | 5.053 | 43.91 | 2.00 | initial pixels: 5.053% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 5624 px over the limit |
| 18.6 | iPhone 15 | light | L | rtl | hardware | text-to-token | pixels, metrics, animation | 2.021 | 92.46 | 2.00 | initial pixels: 1.083% differ (limit 0.5%), max ΔE 28.74 (limit 2.0), 1100 px over the limit |
| 18.6 | iPhone 15 | light | L | rtl | hardware | token-overflow | pixels, metrics | 16.329 | 91.77 | 2.00 | initial pixels: 14.040% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 13513 px over the limit |
| 18.6 | iPhone 15 | light | L | rtl | hardware | type | pixels, metrics | 4.223 | 92.46 | 2.00 | initial pixels: 3.391% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 3766 px over the limit |
| 18.6 | iPhone 15 | light | L | rtl | software | backspace-delete | pixels, metrics | 5.053 | 28.53 | 2.00 | initial pixels: 5.053% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 5624 px over the limit |
| 18.6 | iPhone 15 | light | L | rtl | software | backspace-select | pixels, metrics | 5.053 | 41.55 | 2.00 | initial pixels: 5.053% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 5624 px over the limit |
| 18.6 | iPhone 15 | light | L | rtl | software | clear | pixels, metrics, eventLog | 20.623 | 100.00 | 50.00 | initial pixels: 20.623% differ (limit 0.5%), max ΔE 100.00 (limit 2.0), 24878 px over the limit |
| 18.6 | iPhone 15 | light | L | rtl | software | focus-round-trip | pixels | 1.083 | 28.74 | 0.33 | initial pixels: 1.083% differ (limit 0.5%), max ΔE 28.74 (limit 2.0), 1100 px over the limit |
| 18.6 | iPhone 15 | light | L | rtl | software | tap-select | pixels, metrics | 5.053 | 43.91 | 2.00 | initial pixels: 5.053% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 5624 px over the limit |
| 26.0 | iPhone 15 | light | L | ltr | hardware | cancel | pixels, metrics, accessibility | 98.522 | 100.00 | 14.00 | initial pixels: 98.264% differ (limit 0.5%), max ΔE 31.48 (limit 2.0), 113552 px over the limit |
| 26.0 | iPhone 15 | light | L | ltr | hardware | clear | pixels, metrics | 98.504 | 99.27 | 9.00 | initial pixels: 98.094% differ (limit 0.5%), max ΔE 99.27 (limit 2.0), 113220 px over the limit |
| 26.0 | iPhone 15 | light | L | ltr | hardware | focus-round-trip | pixels, metrics | 98.522 | 31.48 | 8.00 | initial pixels: 98.522% differ (limit 0.5%), max ΔE 31.48 (limit 2.0), 121137 px over the limit |
| 26.0 | iPhone 15 | light | L | ltr | hardware | submit | pixels, metrics | 98.522 | 99.27 | 9.00 | initial pixels: 98.522% differ (limit 0.5%), max ΔE 31.48 (limit 2.0), 121137 px over the limit |
| 26.0 | iPhone 15 | light | L | ltr | hardware | tap-select | pixels, metrics | 98.274 | 43.91 | 9.33 | initial pixels: 98.159% differ (limit 0.5%), max ΔE 31.48 (limit 2.0), 108533 px over the limit |
| 26.0 | iPhone 15 | light | L | ltr | hardware | text-to-token | pixels, metrics, animation | 98.522 | 99.27 | 9.00 | initial pixels: 98.522% differ (limit 0.5%), max ΔE 31.48 (limit 2.0), 121137 px over the limit |
| 26.0 | iPhone 15 | light | L | ltr | hardware | token-overflow | pixels, metrics | 97.918 | 99.27 | 32.33 | initial pixels: 97.918% differ (limit 0.5%), max ΔE 31.48 (limit 2.0), 92107 px over the limit |
| 26.0 | iPhone 15 | light | L | ltr | hardware | type | pixels, metrics | 98.264 | 99.27 | 9.00 | initial pixels: 98.264% differ (limit 0.5%), max ΔE 31.48 (limit 2.0), 113552 px over the limit |
| 26.0 | iPhone 15 | light | L | ltr | software | backspace-delete | pixels, metrics | 98.244 | 31.48 | 9.33 | initial pixels: 98.159% differ (limit 0.5%), max ΔE 31.48 (limit 2.0), 108533 px over the limit |
| 26.0 | iPhone 15 | light | L | ltr | software | backspace-select | pixels, metrics | 98.162 | 43.63 | 9.33 | initial pixels: 98.159% differ (limit 0.5%), max ΔE 31.48 (limit 2.0), 108533 px over the limit |
| 26.0 | iPhone 15 | light | L | ltr | software | cancel | pixels, metrics, accessibility | 98.522 | 100.00 | 14.00 | initial pixels: 98.264% differ (limit 0.5%), max ΔE 31.48 (limit 2.0), 113552 px over the limit |
| 26.0 | iPhone 15 | light | L | ltr | software | clear | pixels, metrics | 98.504 | 99.27 | 9.00 | initial pixels: 98.094% differ (limit 0.5%), max ΔE 99.27 (limit 2.0), 113220 px over the limit |
| 26.0 | iPhone 15 | light | L | ltr | software | focus-round-trip | pixels, metrics | 98.522 | 31.48 | 8.00 | initial pixels: 98.522% differ (limit 0.5%), max ΔE 31.48 (limit 2.0), 121137 px over the limit |
| 26.0 | iPhone 15 | light | L | ltr | software | submit | pixels, metrics | 98.522 | 99.27 | 9.00 | initial pixels: 98.522% differ (limit 0.5%), max ΔE 31.48 (limit 2.0), 121137 px over the limit |
| 26.0 | iPhone 15 | light | L | ltr | software | tap-select | pixels, metrics | 98.274 | 43.91 | 9.33 | initial pixels: 98.159% differ (limit 0.5%), max ΔE 31.48 (limit 2.0), 108533 px over the limit |
| 26.0 | iPhone 15 | light | L | ltr | software | text-to-token | pixels, metrics, animation | 98.522 | 99.27 | 9.00 | initial pixels: 98.522% differ (limit 0.5%), max ΔE 31.48 (limit 2.0), 121137 px over the limit |
| 26.0 | iPhone 15 | light | L | ltr | software | token-overflow | pixels, metrics | 97.918 | 99.27 | 32.33 | initial pixels: 97.918% differ (limit 0.5%), max ΔE 31.48 (limit 2.0), 92107 px over the limit |
| 26.0 | iPhone 15 | light | L | ltr | software | type | pixels, metrics | 98.264 | 99.27 | 9.00 | initial pixels: 98.264% differ (limit 0.5%), max ΔE 31.48 (limit 2.0), 113552 px over the limit |
| 26.0 | iPhone 15 | light | L | rtl | hardware | backspace-delete | pixels, metrics | 98.498 | 31.48 | 183.33 | driver: reference: the reference does not have keyboard focus for backspace |
| 26.0 | iPhone 15 | light | L | rtl | hardware | backspace-select | pixels, metrics | 98.498 | 31.48 | 183.33 | driver: reference: the reference does not have keyboard focus for backspace |
| 26.0 | iPhone 15 | light | L | rtl | hardware | cancel | pixels, metrics, eventLog | 98.509 | 31.48 | 227.00 | driver: reference: the reference does not have keyboard focus for type("map") |
| 26.0 | iPhone 15 | light | L | rtl | hardware | clear | pixels, metrics, eventLog, accessibility, state | 98.509 | 99.27 | 225.67 | driver: reference: the reference shows no clear button to tap |
| 26.0 | iPhone 15 | light | L | rtl | hardware | focus-round-trip | pixels, metrics | 98.522 | 31.48 | 8.00 | initial pixels: 98.522% differ (limit 0.5%), max ΔE 31.48 (limit 2.0), 121108 px over the limit |
| 26.0 | iPhone 15 | light | L | rtl | hardware | submit | pixels, metrics | 98.522 | 99.27 | 8.67 | initial pixels: 98.522% differ (limit 0.5%), max ΔE 31.48 (limit 2.0), 121108 px over the limit |
| 26.0 | iPhone 15 | light | L | rtl | hardware | tap-select | pixels, metrics, eventLog, accessibility, state | 98.521 | 43.63 | 39890.00 | initial pixels: 98.498% differ (limit 0.5%), max ΔE 31.48 (limit 2.0), 118100 px over the limit |
| 26.0 | iPhone 15 | light | L | rtl | hardware | text-to-token | pixels, metrics, animation | 98.528 | 99.27 | 39965.67 | initial pixels: 98.522% differ (limit 0.5%), max ΔE 31.48 (limit 2.0), 121108 px over the limit |
| 26.0 | iPhone 15 | light | L | rtl | hardware | token-overflow | pixels, metrics | 98.483 | 99.27 | 38982.00 | initial pixels: 97.817% differ (limit 0.5%), max ΔE 31.48 (limit 2.0), 88678 px over the limit |
| 26.0 | iPhone 15 | light | L | rtl | hardware | type | pixels, metrics, eventLog, state | 98.509 | 31.48 | 227.00 | driver: reference: the reference does not have keyboard focus for type("map") |
| 26.0 | iPhone 15 | light | L | rtl | software | backspace-delete | pixels, metrics, eventLog | 98.498 | 31.48 | 183.33 | driver: reference: the reference does not have keyboard focus for backspace |
| 26.0 | iPhone 15 | light | L | rtl | software | backspace-select | pixels, metrics, eventLog | 98.498 | 31.48 | 183.33 | driver: reference: the reference does not have keyboard focus for backspace |
| 26.0 | iPhone 15 | light | L | rtl | software | cancel | pixels, metrics | 98.509 | 31.48 | 227.00 | driver: reference: the reference does not have keyboard focus for type("map") |
| 26.0 | iPhone 15 | light | L | rtl | software | clear | pixels, metrics, eventLog, accessibility, state | 98.509 | 99.27 | 225.67 | driver: reference: the reference shows no clear button to tap |
| 26.0 | iPhone 15 | light | L | rtl | software | focus-round-trip | pixels, metrics | 98.522 | 31.48 | 8.00 | initial pixels: 98.522% differ (limit 0.5%), max ΔE 31.48 (limit 2.0), 121108 px over the limit |
| 26.0 | iPhone 15 | light | L | rtl | software | tap-select | pixels, metrics, eventLog, accessibility, state | 98.521 | 43.63 | 39890.00 | initial pixels: 98.498% differ (limit 0.5%), max ΔE 31.48 (limit 2.0), 118100 px over the limit |
| 26.0 | iPhone 15 | light | L | rtl | software | type | pixels, metrics, eventLog, state | 98.509 | 31.48 | 227.00 | driver: reference: the reference does not have keyboard focus for type("map") |
| 26.1 | iPhone 15 | light | L | ltr | hardware | cancel | pixels, metrics, accessibility | 98.522 | 100.00 | 14.00 | initial pixels: 98.264% differ (limit 0.5%), max ΔE 31.48 (limit 2.0), 113552 px over the limit |
| 26.1 | iPhone 15 | light | L | ltr | hardware | clear | pixels, metrics | 98.504 | 99.27 | 9.00 | initial pixels: 98.094% differ (limit 0.5%), max ΔE 99.27 (limit 2.0), 113220 px over the limit |
| 26.1 | iPhone 15 | light | L | ltr | hardware | focus-round-trip | pixels, metrics | 98.522 | 31.48 | 8.00 | initial pixels: 98.522% differ (limit 0.5%), max ΔE 31.48 (limit 2.0), 121137 px over the limit |
| 26.1 | iPhone 15 | light | L | ltr | hardware | submit | pixels, metrics | 98.522 | 99.27 | 9.00 | initial pixels: 98.522% differ (limit 0.5%), max ΔE 31.48 (limit 2.0), 121137 px over the limit |
| 26.1 | iPhone 15 | light | L | ltr | hardware | tap-select | pixels, metrics | 98.274 | 43.91 | 9.33 | initial pixels: 98.159% differ (limit 0.5%), max ΔE 31.48 (limit 2.0), 108533 px over the limit |
| 26.1 | iPhone 15 | light | L | ltr | hardware | text-to-token | pixels, metrics, animation | 98.522 | 99.27 | 9.00 | initial pixels: 98.522% differ (limit 0.5%), max ΔE 31.48 (limit 2.0), 121137 px over the limit |
| 26.1 | iPhone 15 | light | L | ltr | hardware | token-overflow | pixels, metrics | 97.918 | 99.27 | 32.33 | initial pixels: 97.918% differ (limit 0.5%), max ΔE 31.48 (limit 2.0), 92107 px over the limit |
| 26.1 | iPhone 15 | light | L | ltr | hardware | type | pixels, metrics, eventLog, accessibility, state | 98.264 | 99.27 | 9.00 | initial pixels: 98.264% differ (limit 0.5%), max ΔE 31.48 (limit 2.0), 113552 px over the limit |
| 26.1 | iPhone 15 | light | L | ltr | software | backspace-delete | pixels, metrics | 98.244 | 31.48 | 9.33 | initial pixels: 98.159% differ (limit 0.5%), max ΔE 31.48 (limit 2.0), 108533 px over the limit |
| 26.1 | iPhone 15 | light | L | ltr | software | backspace-select | pixels, metrics | 98.162 | 43.63 | 9.33 | initial pixels: 98.159% differ (limit 0.5%), max ΔE 31.48 (limit 2.0), 108533 px over the limit |
| 26.1 | iPhone 15 | light | L | ltr | software | clear | pixels, metrics | 98.504 | 99.27 | 9.00 | initial pixels: 98.094% differ (limit 0.5%), max ΔE 99.27 (limit 2.0), 113220 px over the limit |
| 26.1 | iPhone 15 | light | L | ltr | software | focus-round-trip | pixels, metrics | 98.522 | 31.48 | 8.00 | initial pixels: 98.522% differ (limit 0.5%), max ΔE 31.48 (limit 2.0), 121137 px over the limit |
| 26.1 | iPhone 15 | light | L | ltr | software | submit | pixels, metrics | 98.522 | 99.27 | 9.00 | initial pixels: 98.522% differ (limit 0.5%), max ΔE 31.48 (limit 2.0), 121137 px over the limit |
| 26.1 | iPhone 15 | light | L | ltr | software | tap-select | pixels, metrics | 98.274 | 43.91 | 9.33 | initial pixels: 98.159% differ (limit 0.5%), max ΔE 31.48 (limit 2.0), 108533 px over the limit |
| 26.1 | iPhone 15 | light | L | ltr | software | text-to-token | pixels, metrics, animation | 98.522 | 99.27 | 9.00 | initial pixels: 98.522% differ (limit 0.5%), max ΔE 31.48 (limit 2.0), 121137 px over the limit |
| 26.1 | iPhone 15 | light | L | ltr | software | token-overflow | pixels, metrics | 97.918 | 99.27 | 32.33 | initial pixels: 97.918% differ (limit 0.5%), max ΔE 31.48 (limit 2.0), 92107 px over the limit |
| 26.1 | iPhone 15 | light | L | ltr | software | type | pixels, metrics | 98.264 | 99.27 | 9.00 | initial pixels: 98.264% differ (limit 0.5%), max ΔE 31.48 (limit 2.0), 113552 px over the limit |
| 26.1 | iPhone 15 | light | L | rtl | hardware | cancel | pixels, metrics, eventLog, accessibility | 98.521 | 100.00 | 227.00 | initial pixels: 98.509% differ (limit 0.5%), max ΔE 31.48 (limit 2.0), 119059 px over the limit |
| 26.1 | iPhone 15 | light | L | rtl | hardware | clear | pixels, metrics, eventLog, accessibility, state | 98.509 | 99.27 | 225.67 | driver: reference: the reference shows no clear button to tap |
| 26.1 | iPhone 15 | light | L | rtl | hardware | focus-round-trip | pixels, metrics | 98.521 | 31.48 | 8.00 | initial pixels: 98.521% differ (limit 0.5%), max ΔE 31.48 (limit 2.0), 121103 px over the limit |
| 26.1 | iPhone 15 | light | L | rtl | hardware | submit | pixels, metrics | 98.521 | 99.27 | 8.67 | initial pixels: 98.521% differ (limit 0.5%), max ΔE 31.48 (limit 2.0), 121103 px over the limit |
| 26.1 | iPhone 15 | light | L | rtl | hardware | tap-select | pixels, metrics, eventLog, accessibility, state | 98.521 | 43.63 | 39890.00 | initial pixels: 98.498% differ (limit 0.5%), max ΔE 31.48 (limit 2.0), 118100 px over the limit |
| 26.1 | iPhone 15 | light | L | rtl | hardware | text-to-token | pixels, metrics, animation | 98.528 | 99.27 | 39965.67 | initial pixels: 98.521% differ (limit 0.5%), max ΔE 31.48 (limit 2.0), 121103 px over the limit |
| 26.1 | iPhone 15 | light | L | rtl | hardware | token-overflow | pixels, metrics | 98.483 | 99.27 | 38982.00 | initial pixels: 97.817% differ (limit 0.5%), max ΔE 31.48 (limit 2.0), 88678 px over the limit |
| 26.1 | iPhone 15 | light | L | rtl | hardware | type | pixels, metrics, eventLog, accessibility, state | 98.509 | 99.27 | 39933.67 | initial pixels: 98.509% differ (limit 0.5%), max ΔE 31.48 (limit 2.0), 119059 px over the limit |
| 26.1 | iPhone 15 | light | L | rtl | software | backspace-delete | pixels, metrics, eventLog, accessibility, state | 98.498 | 40.83 | 183.33 | initial pixels: 98.498% differ (limit 0.5%), max ΔE 31.48 (limit 2.0), 118100 px over the limit |
| 26.1 | iPhone 15 | light | L | rtl | software | backspace-select | pixels, metrics, eventLog, accessibility, state | 98.498 | 43.91 | 183.33 | initial pixels: 98.498% differ (limit 0.5%), max ΔE 31.48 (limit 2.0), 118100 px over the limit |
| 26.1 | iPhone 15 | light | L | rtl | software | clear | pixels, metrics, eventLog, accessibility, state | 98.509 | 99.27 | 225.67 | driver: reference: the reference shows no clear button to tap |
| 26.1 | iPhone 15 | light | L | rtl | software | focus-round-trip | pixels, metrics | 98.521 | 31.48 | 8.00 | initial pixels: 98.521% differ (limit 0.5%), max ΔE 31.48 (limit 2.0), 121103 px over the limit |
| 26.1 | iPhone 15 | light | L | rtl | software | tap-select | pixels, metrics, eventLog, accessibility, state | 98.521 | 43.63 | 39890.00 | initial pixels: 98.498% differ (limit 0.5%), max ΔE 31.48 (limit 2.0), 118100 px over the limit |
| 26.2 | iPhone 15 | light | L | ltr | hardware | cancel | pixels, metrics, accessibility | 98.530 | 100.00 | 14.00 | initial pixels: 98.265% differ (limit 0.5%), max ΔE 92.46 (limit 2.0), 113614 px over the limit |
| 26.2 | iPhone 15 | light | L | ltr | hardware | clear | pixels, metrics | 98.511 | 99.27 | 9.00 | initial pixels: 98.096% differ (limit 0.5%), max ΔE 99.27 (limit 2.0), 113282 px over the limit |
| 26.2 | iPhone 15 | light | L | ltr | hardware | focus-round-trip | pixels, metrics | 98.530 | 92.46 | 8.00 | initial pixels: 98.530% differ (limit 0.5%), max ΔE 92.46 (limit 2.0), 121521 px over the limit |
| 26.2 | iPhone 15 | light | L | ltr | hardware | submit | pixels, metrics | 98.530 | 99.27 | 9.00 | initial pixels: 98.530% differ (limit 0.5%), max ΔE 92.46 (limit 2.0), 121521 px over the limit |
| 26.2 | iPhone 15 | light | L | ltr | hardware | tap-select | pixels, metrics | 98.274 | 92.46 | 9.33 | initial pixels: 98.161% differ (limit 0.5%), max ΔE 92.46 (limit 2.0), 108595 px over the limit |
| 26.2 | iPhone 15 | light | L | ltr | hardware | text-to-token | pixels, metrics, animation | 98.530 | 99.27 | 9.00 | initial pixels: 98.530% differ (limit 0.5%), max ΔE 92.46 (limit 2.0), 121521 px over the limit |
| 26.2 | iPhone 15 | light | L | ltr | hardware | token-overflow | pixels, metrics | 97.919 | 99.27 | 32.33 | initial pixels: 97.919% differ (limit 0.5%), max ΔE 92.46 (limit 2.0), 92169 px over the limit |
| 26.2 | iPhone 15 | light | L | ltr | hardware | type | pixels, metrics, eventLog, accessibility, state | 98.265 | 99.27 | 9.00 | initial pixels: 98.265% differ (limit 0.5%), max ΔE 92.46 (limit 2.0), 113614 px over the limit |
| 26.2 | iPhone 15 | light | L | ltr | software | backspace-delete | pixels, metrics | 98.245 | 92.46 | 9.33 | initial pixels: 98.161% differ (limit 0.5%), max ΔE 92.46 (limit 2.0), 108595 px over the limit |
| 26.2 | iPhone 15 | light | L | ltr | software | backspace-select | pixels, metrics | 98.164 | 92.46 | 9.33 | initial pixels: 98.161% differ (limit 0.5%), max ΔE 92.46 (limit 2.0), 108595 px over the limit |
| 26.2 | iPhone 15 | light | L | ltr | software | cancel | pixels, metrics, accessibility | 98.530 | 100.00 | 14.00 | initial pixels: 98.265% differ (limit 0.5%), max ΔE 92.46 (limit 2.0), 113614 px over the limit |
| 26.2 | iPhone 15 | light | L | ltr | software | clear | pixels, metrics | 98.511 | 99.27 | 9.00 | initial pixels: 98.096% differ (limit 0.5%), max ΔE 99.27 (limit 2.0), 113282 px over the limit |
| 26.2 | iPhone 15 | light | L | ltr | software | focus-round-trip | pixels, metrics | 98.530 | 92.46 | 8.00 | initial pixels: 98.530% differ (limit 0.5%), max ΔE 92.46 (limit 2.0), 121521 px over the limit |
| 26.2 | iPhone 15 | light | L | ltr | software | submit | pixels, metrics | 98.530 | 99.27 | 9.00 | initial pixels: 98.530% differ (limit 0.5%), max ΔE 92.46 (limit 2.0), 121521 px over the limit |
| 26.2 | iPhone 15 | light | L | ltr | software | tap-select | pixels, metrics | 98.274 | 92.46 | 9.33 | initial pixels: 98.161% differ (limit 0.5%), max ΔE 92.46 (limit 2.0), 108595 px over the limit |
| 26.2 | iPhone 15 | light | L | ltr | software | text-to-token | pixels, metrics, animation | 98.530 | 99.27 | 9.00 | initial pixels: 98.530% differ (limit 0.5%), max ΔE 92.46 (limit 2.0), 121521 px over the limit |
| 26.2 | iPhone 15 | light | L | ltr | software | token-overflow | pixels, metrics | 97.919 | 99.27 | 32.33 | initial pixels: 97.919% differ (limit 0.5%), max ΔE 92.46 (limit 2.0), 92169 px over the limit |
| 26.2 | iPhone 15 | light | L | ltr | software | type | pixels, metrics | 98.265 | 99.27 | 9.00 | initial pixels: 98.265% differ (limit 0.5%), max ΔE 92.46 (limit 2.0), 113614 px over the limit |
| 26.2 | iPhone 15 | light | L | rtl | hardware | cancel | pixels, metrics, eventLog, accessibility | 98.530 | 100.00 | 227.00 | initial pixels: 98.510% differ (limit 0.5%), max ΔE 92.46 (limit 2.0), 119108 px over the limit |
| 26.2 | iPhone 15 | light | L | rtl | hardware | clear | pixels, metrics, eventLog, accessibility, state | 98.510 | 99.27 | 225.67 | driver: reference: the reference shows no clear button to tap |
| 26.2 | iPhone 15 | light | L | rtl | hardware | focus-round-trip | pixels, metrics | 98.530 | 92.46 | 8.00 | initial pixels: 98.530% differ (limit 0.5%), max ΔE 92.46 (limit 2.0), 121515 px over the limit |
| 26.2 | iPhone 15 | light | L | rtl | hardware | submit | pixels, metrics | 98.530 | 99.27 | 8.67 | initial pixels: 98.530% differ (limit 0.5%), max ΔE 92.46 (limit 2.0), 121515 px over the limit |
| 26.2 | iPhone 15 | light | L | rtl | hardware | tap-select | pixels, metrics, eventLog, accessibility, state | 98.522 | 92.46 | 39890.00 | initial pixels: 98.499% differ (limit 0.5%), max ΔE 92.46 (limit 2.0), 118149 px over the limit |
| 26.2 | iPhone 15 | light | L | rtl | hardware | text-to-token | pixels, metrics, animation | 98.530 | 99.27 | 39965.67 | initial pixels: 98.530% differ (limit 0.5%), max ΔE 92.46 (limit 2.0), 121515 px over the limit |
| 26.2 | iPhone 15 | light | L | rtl | hardware | token-overflow | pixels, metrics | 98.483 | 99.27 | 38982.00 | initial pixels: 97.818% differ (limit 0.5%), max ΔE 92.46 (limit 2.0), 88727 px over the limit |
| 26.2 | iPhone 15 | light | L | rtl | hardware | type | pixels, metrics, eventLog, accessibility, state | 98.510 | 99.27 | 39933.67 | initial pixels: 98.510% differ (limit 0.5%), max ΔE 92.46 (limit 2.0), 119108 px over the limit |
| 26.2 | iPhone 15 | light | L | rtl | software | backspace-delete | pixels, metrics, eventLog, accessibility, state | 98.499 | 92.46 | 183.33 | initial pixels: 98.499% differ (limit 0.5%), max ΔE 92.46 (limit 2.0), 118149 px over the limit |
| 26.2 | iPhone 15 | light | L | rtl | software | backspace-select | pixels, metrics, eventLog, accessibility, state | 98.499 | 92.46 | 183.33 | initial pixels: 98.499% differ (limit 0.5%), max ΔE 92.46 (limit 2.0), 118149 px over the limit |
| 26.2 | iPhone 15 | light | L | rtl | software | clear | pixels, metrics, eventLog, accessibility, state | 98.510 | 99.27 | 225.67 | driver: reference: the reference shows no clear button to tap |
| 26.2 | iPhone 15 | light | L | rtl | software | focus-round-trip | pixels, metrics | 98.530 | 92.46 | 8.00 | initial pixels: 98.530% differ (limit 0.5%), max ΔE 92.46 (limit 2.0), 121515 px over the limit |
| 26.2 | iPhone 15 | light | L | rtl | software | tap-select | pixels, metrics, eventLog, accessibility, state | 98.522 | 92.46 | 39890.00 | initial pixels: 98.499% differ (limit 0.5%), max ΔE 92.46 (limit 2.0), 118149 px over the limit |
| 26.5 | iPhone 15 | light | L | ltr | hardware | cancel | pixels, metrics, accessibility | 98.532 | 99.30 | 14.00 | initial pixels: 98.268% differ (limit 0.5%), max ΔE 92.46 (limit 2.0), 114109 px over the limit |
| 26.5 | iPhone 15 | light | L | ltr | hardware | clear | pixels, metrics | 98.513 | 99.30 | 9.00 | initial pixels: 98.099% differ (limit 0.5%), max ΔE 99.30 (limit 2.0), 113777 px over the limit |
| 26.5 | iPhone 15 | light | L | ltr | hardware | focus-round-trip | pixels, metrics | 98.532 | 92.46 | 8.00 | initial pixels: 98.532% differ (limit 0.5%), max ΔE 92.46 (limit 2.0), 121524 px over the limit |
| 26.5 | iPhone 15 | light | L | ltr | hardware | submit | pixels, metrics | 98.532 | 99.30 | 9.00 | initial pixels: 98.532% differ (limit 0.5%), max ΔE 92.46 (limit 2.0), 121524 px over the limit |
| 26.5 | iPhone 15 | light | L | ltr | hardware | tap-select | pixels, metrics | 98.278 | 92.46 | 9.33 | initial pixels: 98.164% differ (limit 0.5%), max ΔE 92.46 (limit 2.0), 109090 px over the limit |
| 26.5 | iPhone 15 | light | L | ltr | hardware | text-to-token | pixels, metrics, animation | 98.532 | 99.30 | 9.00 | initial pixels: 98.532% differ (limit 0.5%), max ΔE 92.46 (limit 2.0), 121524 px over the limit |
| 26.5 | iPhone 15 | light | L | ltr | hardware | token-overflow | pixels, metrics | 97.926 | 99.30 | 32.33 | initial pixels: 97.926% differ (limit 0.5%), max ΔE 92.46 (limit 2.0), 92671 px over the limit |
| 26.5 | iPhone 15 | light | L | ltr | hardware | type | pixels, metrics | 98.268 | 99.30 | 9.00 | initial pixels: 98.268% differ (limit 0.5%), max ΔE 92.46 (limit 2.0), 114109 px over the limit |
| 26.5 | iPhone 15 | light | L | ltr | software | backspace-delete | pixels, metrics | 98.249 | 92.46 | 9.33 | initial pixels: 98.164% differ (limit 0.5%), max ΔE 92.46 (limit 2.0), 109090 px over the limit |
| 26.5 | iPhone 15 | light | L | ltr | software | backspace-select | pixels, metrics | 98.168 | 92.46 | 9.33 | initial pixels: 98.164% differ (limit 0.5%), max ΔE 92.46 (limit 2.0), 109090 px over the limit |
| 26.5 | iPhone 15 | light | L | ltr | software | cancel | pixels, metrics, accessibility | 98.532 | 99.30 | 14.00 | initial pixels: 98.268% differ (limit 0.5%), max ΔE 92.46 (limit 2.0), 114109 px over the limit |
| 26.5 | iPhone 15 | light | L | ltr | software | clear | pixels, metrics | 98.513 | 99.30 | 9.00 | initial pixels: 98.099% differ (limit 0.5%), max ΔE 99.30 (limit 2.0), 113777 px over the limit |
| 26.5 | iPhone 15 | light | L | ltr | software | focus-round-trip | pixels, metrics | 98.532 | 92.46 | 8.00 | initial pixels: 98.532% differ (limit 0.5%), max ΔE 92.46 (limit 2.0), 121524 px over the limit |
| 26.5 | iPhone 15 | light | L | ltr | software | submit | pixels, metrics | 98.532 | 99.30 | 9.00 | initial pixels: 98.532% differ (limit 0.5%), max ΔE 92.46 (limit 2.0), 121524 px over the limit |
| 26.5 | iPhone 15 | light | L | ltr | software | tap-select | pixels, metrics | 98.278 | 92.46 | 9.33 | initial pixels: 98.164% differ (limit 0.5%), max ΔE 92.46 (limit 2.0), 109090 px over the limit |
| 26.5 | iPhone 15 | light | L | ltr | software | text-to-token | pixels, metrics, animation | 98.532 | 99.30 | 9.00 | initial pixels: 98.532% differ (limit 0.5%), max ΔE 92.46 (limit 2.0), 121524 px over the limit |
| 26.5 | iPhone 15 | light | L | ltr | software | token-overflow | pixels, metrics | 97.926 | 99.30 | 32.33 | initial pixels: 97.926% differ (limit 0.5%), max ΔE 92.46 (limit 2.0), 92671 px over the limit |
| 26.5 | iPhone 15 | light | L | ltr | software | type | pixels, metrics | 98.268 | 99.30 | 9.00 | initial pixels: 98.268% differ (limit 0.5%), max ΔE 92.46 (limit 2.0), 114109 px over the limit |
| 26.5 | iPhone 15 | light | L | rtl | hardware | cancel | pixels, metrics, eventLog, accessibility | 98.532 | 99.30 | 227.00 | initial pixels: 98.514% differ (limit 0.5%), max ΔE 92.46 (limit 2.0), 119602 px over the limit |
| 26.5 | iPhone 15 | light | L | rtl | hardware | clear | pixels, metrics, eventLog, accessibility, state | 98.514 | 99.30 | 225.67 | driver: reference: the reference shows no clear button to tap |
| 26.5 | iPhone 15 | light | L | rtl | hardware | focus-round-trip | pixels, metrics | 98.532 | 92.46 | 8.00 | initial pixels: 98.532% differ (limit 0.5%), max ΔE 92.46 (limit 2.0), 121515 px over the limit |
| 26.5 | iPhone 15 | light | L | rtl | hardware | submit | pixels, metrics | 98.532 | 99.30 | 8.67 | initial pixels: 98.532% differ (limit 0.5%), max ΔE 92.46 (limit 2.0), 121515 px over the limit |
| 26.5 | iPhone 15 | light | L | rtl | hardware | tap-select | pixels, metrics, eventLog, accessibility, state | 98.526 | 92.46 | 39890.00 | initial pixels: 98.505% differ (limit 0.5%), max ΔE 92.46 (limit 2.0), 118643 px over the limit |
| 26.5 | iPhone 15 | light | L | rtl | hardware | text-to-token | pixels, metrics, animation | 98.532 | 99.30 | 39965.67 | initial pixels: 98.532% differ (limit 0.5%), max ΔE 92.46 (limit 2.0), 121515 px over the limit |
| 26.5 | iPhone 15 | light | L | rtl | hardware | token-overflow | pixels, metrics | 98.492 | 99.30 | 38982.00 | initial pixels: 97.834% differ (limit 0.5%), max ΔE 92.46 (limit 2.0), 89234 px over the limit |

...and 132 more in `summary.csv`.
