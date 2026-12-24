# Parity matrix results

8780 cell results under `Results/`. Thresholds (specification 15.7): at most 0.5% of pixels differ and no differing pixel exceeds ΔE 2 (CIEDE2000); layout metrics within 0.5 pt; event logs and accessibility trees identical; text-to-token animation within one frame (16.7 ms) with the same final frame.

## Coverage

The matrix of specification 12.5 has 1120 cells per iOS version and device.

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
| 17.5 | iPad (10th generation) | 280 | 280 | 0 | 280 | 0 | 0 |
| 17.5 | iPhone 15 | 345 | 336 | 90 | 246 | 9 | 0 |
| 17.5 | iPhone SE (3rd generation) | 40 | 31 | 0 | 31 | 9 | 0 |
| 18.0 | iPhone 15 | 40 | 31 | 17 | 14 | 9 | 0 |
| 18.2 | iPhone 15 | 40 | 31 | 15 | 16 | 9 | 0 |
| 18.4 | iPhone 15 | 40 | 31 | 16 | 15 | 9 | 0 |
| 18.5 | iPhone 15 | 40 | 31 | 17 | 14 | 9 | 0 |
| 18.6 | iPad (10th generation) | 280 | 280 | 0 | 280 | 0 | 0 |
| 18.6 | iPhone 15 | 355 | 355 | 92 | 263 | 0 | 0 |
| 18.6 | iPhone SE (3rd generation) | 40 | 31 | 0 | 31 | 9 | 0 |
| 26.0 | iPad (10th generation) | 8 | 0 | 0 | 0 | 8 | 0 |
| 26.0 | iPhone 15 | 40 | 35 | 0 | 35 | 5 | 0 |
| 26.1 | iPhone 15 | 40 | 30 | 0 | 30 | 10 | 0 |
| 26.2 | iPhone 15 | 40 | 31 | 0 | 31 | 9 | 0 |
| 26.5 | iPad (10th generation) | 56 | 56 | 0 | 56 | 0 | 0 |
| 26.5 | iPhone 15 | 40 | 31 | 0 | 31 | 9 | 0 |
| 27.0 | iPad (10th generation) | 280 | 280 | 0 | 280 | 0 | 0 |
| 27.0 | iPhone 15 | 336 | 327 | 7 | 320 | 9 | 0 |
| 27.0 | iPhone SE (3rd generation) | 40 | 31 | 0 | 31 | 9 | 0 |

No result at all (never attempted): iOS 17.5 / iPhone 15 Pro Max, iOS 18.6 / iPhone 15 Pro Max, iOS 27.0 / iPhone 15 Pro Max.

## Comparators

Cells that ran, as passed/compared per comparator, with the worst numbers of the group.

| iOS | Device | Pixels | Metrics | Event log | Accessibility | Animation | State | Worst pixel % | Worst ΔE | Worst metric (pt) |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 17.5 | iPad (10th generation) | 0/278 | 217/278 | 220/280 | 255/278 | 0/40 | 256/278 | 31.695 | 100.00 | 1165.37 |
| 17.5 | iPhone 15 | 105/336 | 286/336 | 329/336 | 331/336 | 0/46 | 329/336 | 33.381 | 100.00 | 52.33 |
| 17.5 | iPhone SE (3rd generation) | 0/30 | 20/30 | 30/30 | 30/30 | 0/3 | 30/30 | 21.752 | 100.00 | 50.50 |
| 18.0 | iPhone 15 | 17/31 | 21/31 | 28/31 | 30/31 | 2/3 | 30/31 | 20.623 | 100.00 | 50.00 |
| 18.2 | iPhone 15 | 18/31 | 21/31 | 28/31 | 31/31 | 0/3 | 31/31 | 20.623 | 100.00 | 50.00 |
| 18.4 | iPhone 15 | 17/31 | 21/31 | 28/31 | 30/31 | 1/3 | 30/31 | 20.623 | 100.00 | 50.00 |
| 18.5 | iPhone 15 | 17/31 | 21/31 | 28/31 | 30/31 | 2/3 | 30/31 | 20.623 | 100.00 | 50.00 |
| 18.6 | iPad (10th generation) | 0/279 | 230/279 | 276/280 | 279/279 | 0/40 | 279/279 | 21.047 | 92.46 | 1.00 |
| 18.6 | iPhone 15 | 108/354 | 281/354 | 340/355 | 296/354 | 0/48 | 350/354 | 33.285 | 100.00 | 90.00 |
| 18.6 | iPhone SE (3rd generation) | 0/31 | 21/31 | 28/31 | 31/31 | 0/3 | 31/31 | 21.665 | 100.00 | 50.50 |
| 26.0 | iPhone 15 | 0/35 | 0/35 | 26/35 | 29/35 | 0/3 | 29/35 | 98.528 | 100.00 | 39965.67 |
| 26.1 | iPhone 15 | 0/30 | 0/30 | 21/30 | 20/30 | 0/3 | 22/30 | 98.528 | 100.00 | 39965.67 |
| 26.2 | iPhone 15 | 0/31 | 0/31 | 22/31 | 20/31 | 0/3 | 23/31 | 98.530 | 100.00 | 39965.67 |
| 26.5 | iPad (10th generation) | 0/56 | 30/56 | 46/56 | 50/56 | 0/8 | 50/56 | 52.380 | 100.00 | 39279.50 |
| 26.5 | iPhone 15 | 0/31 | 0/31 | 23/31 | 21/31 | 0/3 | 24/31 | 98.532 | 99.30 | 39965.67 |
| 27.0 | iPad (10th generation) | 0/255 | 89/255 | 237/280 | 221/255 | 0/31 | 235/255 | 55.624 | 100.00 | 1709.50 |
| 27.0 | iPhone 15 | 7/327 | 105/327 | 299/327 | 262/327 | 0/45 | 303/327 | 98.357 | 100.00 | 1709.67 |
| 27.0 | iPhone SE (3rd generation) | 0/31 | 0/31 | 22/31 | 0/31 | 0/3 | 24/31 | 97.753 | 99.38 | 890.00 |

## Tolerated deviations applied

Cells in which the harness applied one of the deviations specification 12.5 allows.

- 12.5 text selection: 593 cells
- 12.5 range selection: 353 cells

## Cells that could not run

| Cells | Reason |
|---:|---|
| 3200 | The iOS 15.5 simulator runtime is not supported on hosts after macOS 26.99.99. |
| 3200 | no iOS 16.4 simulator runtime is installed on this Mac; iOS 16.0 is installed, but: The iOS 16.0 simulator runtime is not supported on hosts after macOS 26.99.99. |
| 50 | the driver could not deliver the script's keys to either field: reference: XCUITest did not deliver the hardware keyboard's delete key to the reference; clone: XCUITest did not deliver the hardware keyboard's delete key to the clone |
| 49 | the driver could not deliver the script's keys to either field: reference: the on-screen keyboard shows no "m" key; clone: the on-screen keyboard shows no "m" key |
| 13 | the driver could not deliver the script's keys to either field: reference: the on-screen keyboard shows no "x" key; clone: the on-screen keyboard shows no "x" key |
| 8 | no iOS 26.0 simulator runtime is installed on this Mac |
| 1 | the script was cut short: reference: the app stopped reporting itself idle: XCUITest waited more than 30 s for it before tapCancel |
| 1 | the script was cut short: clone: the app stopped reporting itself idle: XCUITest waited more than 30 s for it before tapField |

## Failing cells

2004 cells; `summary.csv` lists all of them and each result file lists every failure.

| iOS | Device | Appearance | Size | Dir | Input | Script | Failed comparators | Pixel % | ΔE | Metric (pt) | First failure |
|---|---|---|---|---|---|---|---|---:|---:|---:|---|
| 17.5 | iPad (10th generation) | dark | L | ltr | hardware | backspace-delete | pixels | 1.660 | 39.60 | 0.50 | initial pixels: 1.660% differ (limit 0.5%), max ΔE 39.60 (limit 2.0), 1550 px over the limit |
| 17.5 | iPad (10th generation) | dark | L | ltr | hardware | backspace-select | pixels | 1.660 | 45.43 | 0.50 | initial pixels: 1.660% differ (limit 0.5%), max ΔE 39.60 (limit 2.0), 1550 px over the limit |
| 17.5 | iPad (10th generation) | dark | L | ltr | hardware | binding-insert | pixels | 1.646 | 39.60 | 0.50 | initial pixels: 1.078% differ (limit 0.5%), max ΔE 39.60 (limit 2.0), 1015 px over the limit |
| 17.5 | iPad (10th generation) | dark | L | ltr | hardware | binding-remove | pixels | 1.660 | 39.60 | 0.50 | initial pixels: 1.660% differ (limit 0.5%), max ΔE 39.60 (limit 2.0), 1550 px over the limit |
| 17.5 | iPad (10th generation) | dark | L | ltr | hardware | cancel | pixels, metrics, eventLog, accessibility | 10.714 | 84.66 | 64.00 | driver: clone: the clone shows no Cancel button to tap |
| 17.5 | iPad (10th generation) | dark | L | ltr | hardware | clear | pixels | 1.993 | 84.66 | 0.50 | initial pixels: 1.993% differ (limit 0.5%), max ΔE 84.66 (limit 2.0), 2006 px over the limit |
| 17.5 | iPad (10th generation) | dark | L | ltr | hardware | deletion-veto | pixels | 1.100 | 45.05 | 0.50 | initial pixels: 1.078% differ (limit 0.5%), max ΔE 39.60 (limit 2.0), 1015 px over the limit |
| 17.5 | iPad (10th generation) | dark | L | ltr | hardware | focus-round-trip | pixels | 0.762 | 44.32 | 0.50 | initial pixels: 0.762% differ (limit 0.5%), max ΔE 44.32 (limit 2.0), 780 px over the limit |
| 17.5 | iPad (10th generation) | dark | L | ltr | hardware | programmatic-conversion | pixels, eventLog, accessibility, animation, state | 3.296 | 84.66 | 0.50 | initial pixels: 0.762% differ (limit 0.5%), max ΔE 44.32 (limit 2.0), 780 px over the limit |
| 17.5 | iPad (10th generation) | dark | L | ltr | hardware | submit | pixels, eventLog, accessibility, state | 0.762 | 84.66 | 0.50 | initial pixels: 0.762% differ (limit 0.5%), max ΔE 44.32 (limit 2.0), 780 px over the limit |
| 17.5 | iPad (10th generation) | dark | L | ltr | hardware | tap-select | pixels | 1.660 | 45.43 | 0.50 | initial pixels: 1.660% differ (limit 0.5%), max ΔE 39.60 (limit 2.0), 1550 px over the limit |
| 17.5 | iPad (10th generation) | dark | L | ltr | hardware | text-to-token | pixels, eventLog, animation | 0.762 | 84.66 | 0.50 | initial pixels: 0.762% differ (limit 0.5%), max ΔE 44.32 (limit 2.0), 780 px over the limit |
| 17.5 | iPad (10th generation) | dark | L | ltr | hardware | token-overflow | pixels, metrics, eventLog | 26.188 | 84.66 | 254.50 | initial pixels: 12.513% differ (limit 0.5%), max ΔE 39.60 (limit 2.0), 10198 px over the limit |
| 17.5 | iPad (10th generation) | dark | L | ltr | hardware | type | pixels, eventLog | 1.676 | 84.66 | 0.50 | initial pixels: 1.078% differ (limit 0.5%), max ΔE 39.60 (limit 2.0), 1015 px over the limit |
| 17.5 | iPad (10th generation) | dark | L | ltr | software | backspace-delete | pixels | 1.660 | 39.60 | 0.50 | initial pixels: 1.660% differ (limit 0.5%), max ΔE 39.60 (limit 2.0), 1550 px over the limit |
| 17.5 | iPad (10th generation) | dark | L | ltr | software | backspace-select | pixels | 1.660 | 45.43 | 0.50 | initial pixels: 1.660% differ (limit 0.5%), max ΔE 39.60 (limit 2.0), 1550 px over the limit |
| 17.5 | iPad (10th generation) | dark | L | ltr | software | binding-insert | pixels | 1.646 | 39.60 | 0.50 | initial pixels: 1.078% differ (limit 0.5%), max ΔE 39.60 (limit 2.0), 1015 px over the limit |
| 17.5 | iPad (10th generation) | dark | L | ltr | software | binding-remove | pixels | 1.660 | 39.60 | 0.50 | initial pixels: 1.660% differ (limit 0.5%), max ΔE 39.60 (limit 2.0), 1550 px over the limit |
| 17.5 | iPad (10th generation) | dark | L | ltr | software | cancel | pixels | 1.676 | 84.66 | 0.50 | initial pixels: 1.078% differ (limit 0.5%), max ΔE 39.60 (limit 2.0), 1015 px over the limit |
| 17.5 | iPad (10th generation) | dark | L | ltr | software | clear | pixels | 1.993 | 84.66 | 0.50 | initial pixels: 1.993% differ (limit 0.5%), max ΔE 84.66 (limit 2.0), 2006 px over the limit |
| 17.5 | iPad (10th generation) | dark | L | ltr | software | deletion-veto | pixels | 1.100 | 45.05 | 0.50 | initial pixels: 1.078% differ (limit 0.5%), max ΔE 39.60 (limit 2.0), 1015 px over the limit |
| 17.5 | iPad (10th generation) | dark | L | ltr | software | focus-round-trip | pixels | 0.762 | 44.32 | 0.50 | initial pixels: 0.762% differ (limit 0.5%), max ΔE 44.32 (limit 2.0), 780 px over the limit |
| 17.5 | iPad (10th generation) | dark | L | ltr | software | programmatic-conversion | pixels, animation | 0.762 | 84.66 | 0.50 | initial pixels: 0.762% differ (limit 0.5%), max ΔE 44.32 (limit 2.0), 780 px over the limit |
| 17.5 | iPad (10th generation) | dark | L | ltr | software | submit | pixels | 0.762 | 84.66 | 0.50 | initial pixels: 0.762% differ (limit 0.5%), max ΔE 44.32 (limit 2.0), 780 px over the limit |
| 17.5 | iPad (10th generation) | dark | L | ltr | software | tap-select | pixels | 1.660 | 45.43 | 0.50 | initial pixels: 1.660% differ (limit 0.5%), max ΔE 39.60 (limit 2.0), 1550 px over the limit |
| 17.5 | iPad (10th generation) | dark | L | ltr | software | text-to-token | pixels, animation | 0.762 | 84.66 | 0.50 | initial pixels: 0.762% differ (limit 0.5%), max ΔE 44.32 (limit 2.0), 780 px over the limit |
| 17.5 | iPad (10th generation) | dark | L | ltr | software | token-overflow | pixels | 16.208 | 84.66 | 0.50 | initial pixels: 12.513% differ (limit 0.5%), max ΔE 39.60 (limit 2.0), 10198 px over the limit |
| 17.5 | iPad (10th generation) | dark | L | ltr | software | type | pixels | 1.676 | 84.66 | 0.50 | initial pixels: 1.078% differ (limit 0.5%), max ΔE 39.60 (limit 2.0), 1015 px over the limit |
| 17.5 | iPad (10th generation) | dark | L | rtl | hardware | backspace-delete | pixels | 2.215 | 43.46 | 0.50 | initial pixels: 2.215% differ (limit 0.5%), max ΔE 43.46 (limit 2.0), 2215 px over the limit |
| 17.5 | iPad (10th generation) | dark | L | rtl | hardware | backspace-select | pixels | 2.215 | 43.46 | 0.50 | initial pixels: 2.215% differ (limit 0.5%), max ΔE 43.46 (limit 2.0), 2215 px over the limit |
| 17.5 | iPad (10th generation) | dark | L | rtl | hardware | binding-insert | pixels | 2.161 | 43.46 | 0.50 | initial pixels: 1.563% differ (limit 0.5%), max ΔE 43.46 (limit 2.0), 1545 px over the limit |
| 17.5 | iPad (10th generation) | dark | L | rtl | hardware | binding-remove | pixels | 2.215 | 43.46 | 0.50 | initial pixels: 2.215% differ (limit 0.5%), max ΔE 43.46 (limit 2.0), 2215 px over the limit |
| 17.5 | iPad (10th generation) | dark | L | rtl | hardware | cancel | pixels, metrics, eventLog, accessibility | 8.227 | 84.66 | 41.00 | driver: clone: the clone shows no Cancel button to tap |
| 17.5 | iPad (10th generation) | dark | L | rtl | hardware | clear | pixels | 2.371 | 84.66 | 0.50 | initial pixels: 2.143% differ (limit 0.5%), max ΔE 84.66 (limit 2.0), 2140 px over the limit |
| 17.5 | iPad (10th generation) | dark | L | rtl | hardware | deletion-veto | pixels | 1.584 | 45.43 | 0.50 | initial pixels: 1.563% differ (limit 0.5%), max ΔE 43.46 (limit 2.0), 1545 px over the limit |
| 17.5 | iPad (10th generation) | dark | L | rtl | hardware | focus-round-trip | pixels | 0.762 | 44.32 | 0.50 | initial pixels: 0.762% differ (limit 0.5%), max ΔE 44.32 (limit 2.0), 780 px over the limit |
| 17.5 | iPad (10th generation) | dark | L | rtl | hardware | programmatic-conversion | pixels, eventLog, accessibility, animation, state | 3.775 | 84.66 | 0.50 | initial pixels: 0.762% differ (limit 0.5%), max ΔE 44.32 (limit 2.0), 780 px over the limit |
| 17.5 | iPad (10th generation) | dark | L | rtl | hardware | submit | pixels, eventLog, state | 0.762 | 84.66 | 0.50 | initial pixels: 0.762% differ (limit 0.5%), max ΔE 44.32 (limit 2.0), 780 px over the limit |
| 17.5 | iPad (10th generation) | dark | L | rtl | hardware | tap-select | pixels | 2.215 | 43.46 | 0.50 | initial pixels: 2.215% differ (limit 0.5%), max ΔE 43.46 (limit 2.0), 2215 px over the limit |
| 17.5 | iPad (10th generation) | dark | L | rtl | hardware | text-to-token | pixels, eventLog, animation | 0.992 | 84.66 | 0.50 | initial pixels: 0.762% differ (limit 0.5%), max ΔE 44.32 (limit 2.0), 780 px over the limit |
| 17.5 | iPad (10th generation) | dark | L | rtl | hardware | token-overflow | pixels, eventLog | 0.847 | 43.46 | 0.50 | driver: reference: the hardware keyboard delivered nothing to the reference for type("x") |
| 17.5 | iPad (10th generation) | dark | L | rtl | hardware | type | pixels, metrics, eventLog | 2.330 | 84.66 | 0.75 | initial pixels: 1.563% differ (limit 0.5%), max ΔE 43.46 (limit 2.0), 1545 px over the limit |
| 17.5 | iPad (10th generation) | dark | L | rtl | software | backspace-delete | pixels | 2.215 | 43.46 | 0.50 | initial pixels: 2.215% differ (limit 0.5%), max ΔE 43.46 (limit 2.0), 2215 px over the limit |
| 17.5 | iPad (10th generation) | dark | L | rtl | software | backspace-select | pixels | 2.215 | 43.46 | 0.50 | initial pixels: 2.215% differ (limit 0.5%), max ΔE 43.46 (limit 2.0), 2215 px over the limit |
| 17.5 | iPad (10th generation) | dark | L | rtl | software | binding-insert | pixels | 2.161 | 43.46 | 0.50 | initial pixels: 1.563% differ (limit 0.5%), max ΔE 43.46 (limit 2.0), 1545 px over the limit |
| 17.5 | iPad (10th generation) | dark | L | rtl | software | binding-remove | pixels | 2.215 | 43.46 | 0.50 | initial pixels: 2.215% differ (limit 0.5%), max ΔE 43.46 (limit 2.0), 2215 px over the limit |
| 17.5 | iPad (10th generation) | dark | L | rtl | software | cancel | pixels, metrics | 2.444 | 84.66 | 0.75 | initial pixels: 1.563% differ (limit 0.5%), max ΔE 43.46 (limit 2.0), 1545 px over the limit |
| 17.5 | iPad (10th generation) | dark | L | rtl | software | clear | pixels | 2.371 | 84.66 | 0.50 | initial pixels: 2.143% differ (limit 0.5%), max ΔE 84.66 (limit 2.0), 2140 px over the limit |
| 17.5 | iPad (10th generation) | dark | L | rtl | software | deletion-veto | pixels | 1.584 | 45.43 | 0.50 | initial pixels: 1.563% differ (limit 0.5%), max ΔE 43.46 (limit 2.0), 1545 px over the limit |
| 17.5 | iPad (10th generation) | dark | L | rtl | software | focus-round-trip | pixels | 0.762 | 44.32 | 0.50 | initial pixels: 0.762% differ (limit 0.5%), max ΔE 44.32 (limit 2.0), 780 px over the limit |
| 17.5 | iPad (10th generation) | dark | L | rtl | software | programmatic-conversion | pixels, animation | 0.992 | 84.66 | 0.50 | initial pixels: 0.762% differ (limit 0.5%), max ΔE 44.32 (limit 2.0), 780 px over the limit |
| 17.5 | iPad (10th generation) | dark | L | rtl | software | submit | pixels | 0.762 | 84.66 | 0.50 | initial pixels: 0.762% differ (limit 0.5%), max ΔE 44.32 (limit 2.0), 780 px over the limit |
| 17.5 | iPad (10th generation) | dark | L | rtl | software | tap-select | pixels | 2.215 | 43.46 | 0.50 | initial pixels: 2.215% differ (limit 0.5%), max ΔE 43.46 (limit 2.0), 2215 px over the limit |
| 17.5 | iPad (10th generation) | dark | L | rtl | software | text-to-token | pixels, animation | 0.762 | 84.66 | 0.50 | driver: reference: the on-screen keyboard shows no "space" key |
| 17.5 | iPad (10th generation) | dark | L | rtl | software | token-overflow | pixels, metrics | 15.428 | 43.46 | 0.52 | initial pixels: 0.847% differ (limit 0.5%), max ΔE 43.46 (limit 2.0), 259 px over the limit |
| 17.5 | iPad (10th generation) | dark | L | rtl | software | type | pixels, metrics | 2.330 | 84.66 | 0.75 | initial pixels: 1.563% differ (limit 0.5%), max ΔE 43.46 (limit 2.0), 1545 px over the limit |
| 17.5 | iPad (10th generation) | light | AX5 | ltr | hardware | backspace-delete | pixels | 4.226 | 28.75 | 0.50 | initial pixels: 4.226% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 12143 px over the limit |
| 17.5 | iPad (10th generation) | light | AX5 | ltr | hardware | backspace-select | pixels | 4.349 | 43.91 | 0.50 | initial pixels: 4.226% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 12143 px over the limit |
| 17.5 | iPad (10th generation) | light | AX5 | ltr | hardware | binding-insert | pixels | 4.235 | 28.75 | 0.50 | initial pixels: 3.634% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 10765 px over the limit |
| 17.5 | iPad (10th generation) | light | AX5 | ltr | hardware | binding-remove | pixels | 4.235 | 28.75 | 0.50 | initial pixels: 4.226% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 12143 px over the limit |
| 17.5 | iPad (10th generation) | light | AX5 | ltr | hardware | cancel | pixels, metrics, eventLog, accessibility | 12.962 | 41.55 | 64.00 | driver: clone: the clone shows no Cancel button to tap |
| 17.5 | iPad (10th generation) | light | AX5 | ltr | hardware | clear | pixels, metrics | 4.370 | 28.75 | 0.50 | initial pixels: 3.634% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 10765 px over the limit |
| 17.5 | iPad (10th generation) | light | AX5 | ltr | hardware | deletion-veto | pixels | 3.651 | 43.91 | 0.50 | initial pixels: 3.634% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 10765 px over the limit |
| 17.5 | iPad (10th generation) | light | AX5 | ltr | hardware | focus-round-trip | pixels, metrics | 4.370 | 28.75 | 0.50 | initial pixels: 1.073% differ (limit 0.5%), max ΔE 28.55 (limit 2.0), 2919 px over the limit |
| 17.5 | iPad (10th generation) | light | AX5 | ltr | hardware | programmatic-conversion | pixels, eventLog, accessibility, animation, state | 7.933 | 43.49 | 0.50 | initial pixels: 1.073% differ (limit 0.5%), max ΔE 28.55 (limit 2.0), 2919 px over the limit |
| 17.5 | iPad (10th generation) | light | AX5 | ltr | hardware | submit | pixels, eventLog, state | 1.073 | 28.75 | 0.50 | initial pixels: 1.073% differ (limit 0.5%), max ΔE 28.55 (limit 2.0), 2919 px over the limit |
| 17.5 | iPad (10th generation) | light | AX5 | ltr | hardware | tap-select | pixels | 4.235 | 43.91 | 0.50 | initial pixels: 4.226% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 12143 px over the limit |
| 17.5 | iPad (10th generation) | light | AX5 | ltr | hardware | text-to-token | pixels, eventLog, animation | 1.073 | 43.91 | 0.50 | initial pixels: 1.073% differ (limit 0.5%), max ΔE 28.55 (limit 2.0), 2919 px over the limit |
| 17.5 | iPad (10th generation) | light | AX5 | ltr | hardware | token-overflow | pixels, metrics, eventLog | 23.368 | 96.18 | 1165.00 | initial pixels: 15.296% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 34704 px over the limit |
| 17.5 | iPad (10th generation) | light | AX5 | ltr | hardware | type | pixels, eventLog | 3.646 | 28.75 | 0.50 | initial pixels: 3.634% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 10765 px over the limit |
| 17.5 | iPad (10th generation) | light | AX5 | ltr | software | backspace-delete | pixels | 4.226 | 28.75 | 0.50 | initial pixels: 4.226% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 12143 px over the limit |
| 17.5 | iPad (10th generation) | light | AX5 | ltr | software | backspace-select | pixels | 4.349 | 43.91 | 0.50 | initial pixels: 4.226% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 12143 px over the limit |
| 17.5 | iPad (10th generation) | light | AX5 | ltr | software | binding-insert | pixels | 4.235 | 28.75 | 0.50 | initial pixels: 3.634% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 10765 px over the limit |
| 17.5 | iPad (10th generation) | light | AX5 | ltr | software | binding-remove | pixels | 4.235 | 28.75 | 0.50 | initial pixels: 4.226% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 12143 px over the limit |
| 17.5 | iPad (10th generation) | light | AX5 | ltr | software | cancel | pixels | 3.646 | 28.75 | 0.50 | initial pixels: 3.634% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 10765 px over the limit |
| 17.5 | iPad (10th generation) | light | AX5 | ltr | software | clear | pixels, metrics | 4.370 | 28.75 | 0.50 | initial pixels: 3.634% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 10765 px over the limit |
| 17.5 | iPad (10th generation) | light | AX5 | ltr | software | deletion-veto | pixels | 3.651 | 43.91 | 0.50 | initial pixels: 3.634% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 10765 px over the limit |
| 17.5 | iPad (10th generation) | light | AX5 | ltr | software | focus-round-trip | pixels, metrics | 4.370 | 28.75 | 0.50 | initial pixels: 1.073% differ (limit 0.5%), max ΔE 28.55 (limit 2.0), 2919 px over the limit |
| 17.5 | iPad (10th generation) | light | AX5 | ltr | software | programmatic-conversion | pixels, animation | 1.073 | 43.91 | 0.50 | initial pixels: 1.073% differ (limit 0.5%), max ΔE 28.55 (limit 2.0), 2919 px over the limit |
| 17.5 | iPad (10th generation) | light | AX5 | ltr | software | submit | pixels | 1.073 | 28.75 | 0.50 | initial pixels: 1.073% differ (limit 0.5%), max ΔE 28.55 (limit 2.0), 2919 px over the limit |
| 17.5 | iPad (10th generation) | light | AX5 | ltr | software | tap-select | pixels | 4.235 | 43.91 | 0.50 | initial pixels: 4.226% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 12143 px over the limit |
| 17.5 | iPad (10th generation) | light | AX5 | ltr | software | text-to-token | pixels, animation | 1.073 | 43.91 | 0.50 | initial pixels: 1.073% differ (limit 0.5%), max ΔE 28.55 (limit 2.0), 2919 px over the limit |
| 17.5 | iPad (10th generation) | light | AX5 | ltr | software | token-overflow | pixels | 15.296 | 82.35 | 0.50 | initial pixels: 15.296% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 34704 px over the limit |
| 17.5 | iPad (10th generation) | light | AX5 | ltr | software | type | pixels | 3.646 | 28.75 | 0.50 | initial pixels: 3.634% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 10765 px over the limit |
| 17.5 | iPad (10th generation) | light | AX5 | rtl | hardware | backspace-delete | pixels | 4.144 | 28.75 | 0.50 | initial pixels: 4.144% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 12197 px over the limit |
| 17.5 | iPad (10th generation) | light | AX5 | rtl | hardware | backspace-select | pixels | 4.266 | 28.75 | 0.50 | initial pixels: 4.144% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 12197 px over the limit |
| 17.5 | iPad (10th generation) | light | AX5 | rtl | hardware | binding-insert | pixels | 4.158 | 28.75 | 0.50 | initial pixels: 3.608% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 10984 px over the limit |
| 17.5 | iPad (10th generation) | light | AX5 | rtl | hardware | binding-remove | pixels | 4.158 | 28.75 | 0.50 | initial pixels: 4.144% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 12197 px over the limit |
| 17.5 | iPad (10th generation) | light | AX5 | rtl | hardware | cancel | pixels, metrics, eventLog, accessibility | 10.551 | 41.55 | 41.50 | driver: clone: the clone shows no Cancel button to tap |
| 17.5 | iPad (10th generation) | light | AX5 | rtl | hardware | clear | pixels, metrics | 4.505 | 91.63 | 0.50 | initial pixels: 3.609% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 10982 px over the limit |
| 17.5 | iPad (10th generation) | light | AX5 | rtl | hardware | deletion-veto | pixels | 3.621 | 43.91 | 0.50 | initial pixels: 3.608% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 10984 px over the limit |
| 17.5 | iPad (10th generation) | light | AX5 | rtl | hardware | focus-round-trip | pixels, metrics | 4.480 | 28.75 | 0.50 | initial pixels: 1.073% differ (limit 0.5%), max ΔE 28.55 (limit 2.0), 2919 px over the limit |
| 17.5 | iPad (10th generation) | light | AX5 | rtl | hardware | programmatic-conversion | pixels, eventLog, accessibility, animation, state | 8.568 | 31.12 | 0.50 | initial pixels: 1.073% differ (limit 0.5%), max ΔE 28.55 (limit 2.0), 2919 px over the limit |
| 17.5 | iPad (10th generation) | light | AX5 | rtl | hardware | submit | pixels, eventLog, state | 1.073 | 28.75 | 0.50 | initial pixels: 1.073% differ (limit 0.5%), max ΔE 28.55 (limit 2.0), 2919 px over the limit |
| 17.5 | iPad (10th generation) | light | AX5 | rtl | hardware | tap-select | pixels | 4.162 | 43.91 | 0.50 | initial pixels: 4.144% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 12197 px over the limit |
| 17.5 | iPad (10th generation) | light | AX5 | rtl | hardware | text-to-token | pixels, eventLog, animation | 1.073 | 28.75 | 0.50 | initial pixels: 1.073% differ (limit 0.5%), max ΔE 28.55 (limit 2.0), 2919 px over the limit |
| 17.5 | iPad (10th generation) | light | AX5 | rtl | hardware | token-overflow | pixels, metrics, eventLog | 24.222 | 96.18 | 1165.37 | initial pixels: 14.121% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 37500 px over the limit |
| 17.5 | iPad (10th generation) | light | AX5 | rtl | hardware | type | pixels, eventLog | 3.787 | 28.75 | 0.50 | initial pixels: 3.608% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 10984 px over the limit |
| 17.5 | iPad (10th generation) | light | AX5 | rtl | software | backspace-delete | pixels | 4.144 | 28.75 | 0.50 | initial pixels: 4.144% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 12197 px over the limit |
| 17.5 | iPad (10th generation) | light | AX5 | rtl | software | backspace-select | pixels | 4.266 | 28.75 | 0.50 | initial pixels: 4.144% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 12197 px over the limit |
| 17.5 | iPad (10th generation) | light | AX5 | rtl | software | binding-insert | pixels | 4.158 | 28.75 | 0.50 | initial pixels: 3.608% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 10984 px over the limit |
| 17.5 | iPad (10th generation) | light | AX5 | rtl | software | binding-remove | pixels | 4.158 | 28.75 | 0.50 | initial pixels: 4.144% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 12197 px over the limit |
| 17.5 | iPad (10th generation) | light | AX5 | rtl | software | cancel | pixels | 3.827 | 39.67 | 0.50 | initial pixels: 3.608% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 10984 px over the limit |
| 17.5 | iPad (10th generation) | light | AX5 | rtl | software | clear | pixels, metrics | 4.505 | 91.63 | 0.50 | initial pixels: 3.609% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 10982 px over the limit |
| 17.5 | iPad (10th generation) | light | AX5 | rtl | software | deletion-veto | pixels | 3.621 | 43.91 | 0.50 | initial pixels: 3.608% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 10984 px over the limit |
| 17.5 | iPad (10th generation) | light | AX5 | rtl | software | focus-round-trip | pixels, metrics | 4.480 | 28.75 | 0.50 | initial pixels: 1.073% differ (limit 0.5%), max ΔE 28.55 (limit 2.0), 2919 px over the limit |
| 17.5 | iPad (10th generation) | light | AX5 | rtl | software | programmatic-conversion | pixels, animation | 1.073 | 28.75 | 0.50 | initial pixels: 1.073% differ (limit 0.5%), max ΔE 28.55 (limit 2.0), 2919 px over the limit |
| 17.5 | iPad (10th generation) | light | AX5 | rtl | software | submit | pixels | 1.073 | 28.75 | 0.50 | initial pixels: 1.073% differ (limit 0.5%), max ΔE 28.55 (limit 2.0), 2919 px over the limit |
| 17.5 | iPad (10th generation) | light | AX5 | rtl | software | tap-select | pixels | 4.162 | 43.91 | 0.50 | initial pixels: 4.144% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 12197 px over the limit |
| 17.5 | iPad (10th generation) | light | AX5 | rtl | software | text-to-token | pixels, animation | 1.073 | 28.75 | 0.50 | driver: reference: the on-screen keyboard shows no "space" key |
| 17.5 | iPad (10th generation) | light | AX5 | rtl | software | token-overflow | pixels | 15.535 | 28.75 | 0.50 | initial pixels: 14.121% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 37500 px over the limit |
| 17.5 | iPad (10th generation) | light | AX5 | rtl | software | type | pixels | 3.787 | 28.75 | 0.50 | initial pixels: 3.608% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 10984 px over the limit |
| 17.5 | iPad (10th generation) | light | L | ltr | hardware | backspace-delete | pixels | 1.658 | 27.58 | 0.50 | initial pixels: 1.658% differ (limit 0.5%), max ΔE 27.58 (limit 2.0), 1540 px over the limit |
| 17.5 | iPad (10th generation) | light | L | ltr | hardware | backspace-select | pixels | 1.658 | 41.55 | 0.50 | initial pixels: 1.658% differ (limit 0.5%), max ΔE 27.58 (limit 2.0), 1540 px over the limit |
| 17.5 | iPad (10th generation) | light | L | ltr | hardware | binding-insert | pixels | 1.643 | 27.58 | 0.50 | initial pixels: 1.077% differ (limit 0.5%), max ΔE 27.58 (limit 2.0), 1009 px over the limit |
| 17.5 | iPad (10th generation) | light | L | ltr | hardware | binding-remove | pixels | 1.658 | 27.58 | 0.50 | initial pixels: 1.658% differ (limit 0.5%), max ΔE 27.58 (limit 2.0), 1540 px over the limit |
| 17.5 | iPad (10th generation) | light | L | ltr | hardware | cancel | pixels, metrics, eventLog, accessibility | 10.532 | 92.46 | 64.00 | driver: clone: the clone shows no Cancel button to tap |
| 17.5 | iPad (10th generation) | light | L | ltr | hardware | clear | pixels | 1.992 | 92.46 | 0.50 | initial pixels: 1.992% differ (limit 0.5%), max ΔE 92.46 (limit 2.0), 1986 px over the limit |
| 17.5 | iPad (10th generation) | light | L | ltr | hardware | deletion-veto | pixels | 1.100 | 42.02 | 0.50 | initial pixels: 1.077% differ (limit 0.5%), max ΔE 27.58 (limit 2.0), 1009 px over the limit |
| 17.5 | iPad (10th generation) | light | L | ltr | hardware | focus-round-trip | pixels | 0.762 | 28.74 | 0.50 | initial pixels: 0.762% differ (limit 0.5%), max ΔE 28.74 (limit 2.0), 733 px over the limit |
| 17.5 | iPad (10th generation) | light | L | ltr | hardware | programmatic-conversion | pixels, eventLog, accessibility, animation, state | 3.296 | 92.46 | 0.50 | initial pixels: 0.762% differ (limit 0.5%), max ΔE 28.74 (limit 2.0), 733 px over the limit |
| 17.5 | iPad (10th generation) | light | L | ltr | hardware | submit | pixels, eventLog, state | 0.762 | 92.46 | 0.50 | initial pixels: 0.762% differ (limit 0.5%), max ΔE 28.74 (limit 2.0), 733 px over the limit |
| 17.5 | iPad (10th generation) | light | L | ltr | hardware | tap-select | pixels | 1.658 | 41.78 | 0.50 | initial pixels: 1.658% differ (limit 0.5%), max ΔE 27.58 (limit 2.0), 1540 px over the limit |
| 17.5 | iPad (10th generation) | light | L | ltr | hardware | text-to-token | pixels, eventLog, animation | 0.762 | 92.46 | 0.50 | initial pixels: 0.762% differ (limit 0.5%), max ΔE 28.74 (limit 2.0), 733 px over the limit |
| 17.5 | iPad (10th generation) | light | L | ltr | hardware | token-overflow | pixels, metrics, eventLog | 26.164 | 94.06 | 254.50 | initial pixels: 12.354% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 10128 px over the limit |
| 17.5 | iPad (10th generation) | light | L | ltr | hardware | type | pixels, eventLog | 1.675 | 92.46 | 0.50 | initial pixels: 1.077% differ (limit 0.5%), max ΔE 27.58 (limit 2.0), 1009 px over the limit |
| 17.5 | iPad (10th generation) | light | L | ltr | software | backspace-delete | pixels | 1.658 | 27.58 | 0.50 | initial pixels: 1.658% differ (limit 0.5%), max ΔE 27.58 (limit 2.0), 1540 px over the limit |
| 17.5 | iPad (10th generation) | light | L | ltr | software | backspace-select | pixels | 1.658 | 41.55 | 0.50 | initial pixels: 1.658% differ (limit 0.5%), max ΔE 27.58 (limit 2.0), 1540 px over the limit |
| 17.5 | iPad (10th generation) | light | L | ltr | software | binding-insert | pixels | 1.643 | 27.58 | 0.50 | initial pixels: 1.077% differ (limit 0.5%), max ΔE 27.58 (limit 2.0), 1009 px over the limit |
| 17.5 | iPad (10th generation) | light | L | ltr | software | binding-remove | pixels | 1.658 | 27.58 | 0.50 | initial pixels: 1.658% differ (limit 0.5%), max ΔE 27.58 (limit 2.0), 1540 px over the limit |
| 17.5 | iPad (10th generation) | light | L | ltr | software | cancel | pixels | 1.675 | 92.46 | 0.50 | initial pixels: 1.077% differ (limit 0.5%), max ΔE 27.58 (limit 2.0), 1009 px over the limit |
| 17.5 | iPad (10th generation) | light | L | ltr | software | clear | pixels | 1.992 | 92.46 | 0.50 | initial pixels: 1.992% differ (limit 0.5%), max ΔE 92.46 (limit 2.0), 1986 px over the limit |
| 17.5 | iPad (10th generation) | light | L | ltr | software | deletion-veto | pixels | 1.100 | 42.02 | 0.50 | initial pixels: 1.077% differ (limit 0.5%), max ΔE 27.58 (limit 2.0), 1009 px over the limit |
| 17.5 | iPad (10th generation) | light | L | ltr | software | focus-round-trip | pixels | 0.762 | 28.74 | 0.50 | initial pixels: 0.762% differ (limit 0.5%), max ΔE 28.74 (limit 2.0), 733 px over the limit |
| 17.5 | iPad (10th generation) | light | L | ltr | software | programmatic-conversion | pixels, animation | 0.762 | 92.46 | 0.50 | initial pixels: 0.762% differ (limit 0.5%), max ΔE 28.74 (limit 2.0), 733 px over the limit |
| 17.5 | iPad (10th generation) | light | L | ltr | software | submit | pixels | 0.762 | 92.46 | 0.50 | initial pixels: 0.762% differ (limit 0.5%), max ΔE 28.74 (limit 2.0), 733 px over the limit |
| 17.5 | iPad (10th generation) | light | L | ltr | software | tap-select | pixels | 1.658 | 41.78 | 0.50 | initial pixels: 1.658% differ (limit 0.5%), max ΔE 27.58 (limit 2.0), 1540 px over the limit |
| 17.5 | iPad (10th generation) | light | L | ltr | software | text-to-token | pixels, animation | 0.762 | 92.46 | 0.50 | initial pixels: 0.762% differ (limit 0.5%), max ΔE 28.74 (limit 2.0), 733 px over the limit |
| 17.5 | iPad (10th generation) | light | L | ltr | software | token-overflow | pixels | 16.142 | 92.46 | 0.50 | initial pixels: 12.354% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 10128 px over the limit |
| 17.5 | iPad (10th generation) | light | L | ltr | software | type | pixels | 1.675 | 92.46 | 0.50 | initial pixels: 1.077% differ (limit 0.5%), max ΔE 27.58 (limit 2.0), 1009 px over the limit |
| 17.5 | iPad (10th generation) | light | L | rtl | hardware | backspace-delete | pixels | 2.231 | 28.53 | 0.50 | initial pixels: 2.231% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 2201 px over the limit |
| 17.5 | iPad (10th generation) | light | L | rtl | hardware | backspace-select | pixels | 2.231 | 28.53 | 0.50 | initial pixels: 2.231% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 2201 px over the limit |
| 17.5 | iPad (10th generation) | light | L | rtl | hardware | binding-insert | pixels | 2.178 | 28.53 | 0.50 | initial pixels: 1.575% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 1531 px over the limit |
| 17.5 | iPad (10th generation) | light | L | rtl | hardware | binding-remove | pixels | 2.231 | 28.53 | 0.50 | initial pixels: 2.231% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 2201 px over the limit |
| 17.5 | iPad (10th generation) | light | L | rtl | hardware | cancel | pixels, metrics, eventLog, accessibility | 8.076 | 92.46 | 41.00 | driver: clone: the clone shows no Cancel button to tap |
| 17.5 | iPad (10th generation) | light | L | rtl | hardware | clear | pixels | 2.382 | 92.46 | 0.50 | initial pixels: 2.154% differ (limit 0.5%), max ΔE 92.46 (limit 2.0), 2110 px over the limit |
| 17.5 | iPad (10th generation) | light | L | rtl | hardware | deletion-veto | pixels | 1.591 | 43.91 | 0.50 | initial pixels: 1.575% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 1531 px over the limit |
| 17.5 | iPad (10th generation) | light | L | rtl | hardware | focus-round-trip | pixels | 0.762 | 28.74 | 0.50 | initial pixels: 0.762% differ (limit 0.5%), max ΔE 28.74 (limit 2.0), 733 px over the limit |
| 17.5 | iPad (10th generation) | light | L | rtl | hardware | programmatic-conversion | pixels, eventLog, accessibility, animation, state | 3.780 | 92.46 | 0.50 | initial pixels: 0.762% differ (limit 0.5%), max ΔE 28.74 (limit 2.0), 733 px over the limit |
| 17.5 | iPad (10th generation) | light | L | rtl | hardware | submit | pixels, eventLog, state | 0.762 | 92.46 | 0.50 | initial pixels: 0.762% differ (limit 0.5%), max ΔE 28.74 (limit 2.0), 733 px over the limit |
| 17.5 | iPad (10th generation) | light | L | rtl | hardware | tap-select | pixels | 2.231 | 40.45 | 0.50 | initial pixels: 2.231% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 2201 px over the limit |
| 17.5 | iPad (10th generation) | light | L | rtl | hardware | text-to-token | pixels, eventLog, animation | 1.001 | 92.46 | 0.50 | initial pixels: 0.762% differ (limit 0.5%), max ΔE 28.74 (limit 2.0), 733 px over the limit |
| 17.5 | iPad (10th generation) | light | L | rtl | hardware | token-overflow | pixels, metrics, eventLog | 25.879 | 93.52 | 254.52 | initial pixels: 1.028% differ (limit 0.5%), max ΔE 28.05 (limit 2.0), 246 px over the limit |
| 17.5 | iPad (10th generation) | light | L | rtl | hardware | type | eventLog | 0.000 | 0.00 | 0.00 | driver: reference: the app stopped reporting itself idle: XCUITest waited more than 30 s for it before type("map") |
| 17.5 | iPad (10th generation) | light | L | rtl | software | backspace-delete | pixels | 2.231 | 28.53 | 0.50 | initial pixels: 2.231% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 2201 px over the limit |
| 17.5 | iPad (10th generation) | light | L | rtl | software | backspace-select | pixels | 2.231 | 28.53 | 0.50 | initial pixels: 2.231% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 2201 px over the limit |
| 17.5 | iPad (10th generation) | light | L | rtl | software | binding-insert | pixels | 2.178 | 28.53 | 0.50 | initial pixels: 1.575% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 1531 px over the limit |
| 17.5 | iPad (10th generation) | light | L | rtl | software | binding-remove | pixels | 2.231 | 28.53 | 0.50 | initial pixels: 2.231% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 2201 px over the limit |
| 17.5 | iPad (10th generation) | light | L | rtl | software | cancel | pixels, metrics | 2.455 | 92.46 | 0.75 | initial pixels: 1.575% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 1531 px over the limit |
| 17.5 | iPad (10th generation) | light | L | rtl | software | clear | pixels | 2.382 | 92.46 | 0.50 | initial pixels: 2.154% differ (limit 0.5%), max ΔE 92.46 (limit 2.0), 2110 px over the limit |
| 17.5 | iPad (10th generation) | light | L | rtl | software | deletion-veto | pixels | 1.591 | 43.91 | 0.50 | initial pixels: 1.575% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 1531 px over the limit |
| 17.5 | iPad (10th generation) | light | L | rtl | software | focus-round-trip | pixels | 0.762 | 28.74 | 0.50 | initial pixels: 0.762% differ (limit 0.5%), max ΔE 28.74 (limit 2.0), 733 px over the limit |
| 17.5 | iPad (10th generation) | light | L | rtl | software | programmatic-conversion | pixels, animation | 1.001 | 92.46 | 0.50 | initial pixels: 0.762% differ (limit 0.5%), max ΔE 28.74 (limit 2.0), 733 px over the limit |
| 17.5 | iPad (10th generation) | light | L | rtl | software | submit | pixels | 0.762 | 92.46 | 0.50 | initial pixels: 0.762% differ (limit 0.5%), max ΔE 28.74 (limit 2.0), 733 px over the limit |
| 17.5 | iPad (10th generation) | light | L | rtl | software | tap-select | pixels | 2.231 | 40.45 | 0.50 | initial pixels: 2.231% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 2201 px over the limit |
| 17.5 | iPad (10th generation) | light | L | rtl | software | text-to-token | pixels, animation | 0.762 | 92.46 | 0.50 | driver: reference: the on-screen keyboard shows no "space" key |
| 17.5 | iPad (10th generation) | light | L | rtl | software | token-overflow | pixels, metrics | 15.407 | 28.53 | 0.52 | initial pixels: 1.028% differ (limit 0.5%), max ΔE 28.05 (limit 2.0), 246 px over the limit |
| 17.5 | iPad (10th generation) | light | L | rtl | software | type | pixels, metrics | 2.341 | 92.46 | 0.75 | initial pixels: 1.575% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 1531 px over the limit |
| 17.5 | iPad (10th generation) | light | XS | ltr | hardware | backspace-delete | pixels, metrics | 2.428 | 28.53 | 1.00 | initial pixels: 2.428% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 2027 px over the limit |
| 17.5 | iPad (10th generation) | light | XS | ltr | hardware | backspace-select | pixels, metrics | 2.428 | 28.53 | 1.00 | initial pixels: 2.428% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 2027 px over the limit |
| 17.5 | iPad (10th generation) | light | XS | ltr | hardware | binding-insert | pixels, metrics | 2.365 | 28.53 | 1.00 | initial pixels: 1.760% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 1476 px over the limit |
| 17.5 | iPad (10th generation) | light | XS | ltr | hardware | binding-remove | pixels, metrics | 2.428 | 28.53 | 1.00 | initial pixels: 2.428% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 2027 px over the limit |
| 17.5 | iPad (10th generation) | light | XS | ltr | hardware | cancel | pixels, metrics, eventLog, accessibility | 10.699 | 91.17 | 64.00 | driver: clone: the clone shows no Cancel button to tap |
| 17.5 | iPad (10th generation) | light | XS | ltr | hardware | clear | pixels, metrics | 2.518 | 92.02 | 1.00 | initial pixels: 2.518% differ (limit 0.5%), max ΔE 92.02 (limit 2.0), 2162 px over the limit |
| 17.5 | iPad (10th generation) | light | XS | ltr | hardware | deletion-veto | pixels, metrics | 1.780 | 43.91 | 1.00 | initial pixels: 1.760% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 1476 px over the limit |
| 17.5 | iPad (10th generation) | light | XS | ltr | hardware | focus-round-trip | pixels | 1.028 | 28.55 | 0.50 | initial pixels: 1.028% differ (limit 0.5%), max ΔE 28.55 (limit 2.0), 869 px over the limit |
| 17.5 | iPad (10th generation) | light | XS | ltr | hardware | programmatic-conversion | pixels, metrics, eventLog, accessibility, animation, state | 3.426 | 91.17 | 1.00 | initial pixels: 1.028% differ (limit 0.5%), max ΔE 28.55 (limit 2.0), 869 px over the limit |
| 17.5 | iPad (10th generation) | light | XS | ltr | hardware | submit | pixels, metrics, eventLog, state | 1.028 | 91.17 | 1.00 | initial pixels: 1.028% differ (limit 0.5%), max ΔE 28.55 (limit 2.0), 869 px over the limit |
| 17.5 | iPad (10th generation) | light | XS | ltr | hardware | tap-select | pixels, metrics | 2.428 | 40.46 | 1.00 | initial pixels: 2.428% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 2027 px over the limit |
| 17.5 | iPad (10th generation) | light | XS | ltr | hardware | text-to-token | pixels, metrics, eventLog, animation | 1.231 | 91.17 | 1.00 | initial pixels: 1.028% differ (limit 0.5%), max ΔE 28.55 (limit 2.0), 869 px over the limit |
| 17.5 | iPad (10th generation) | light | XS | ltr | hardware | token-overflow | pixels, metrics, eventLog | 28.670 | 93.01 | 121.00 | initial pixels: 16.464% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 10919 px over the limit |
| 17.5 | iPad (10th generation) | light | XS | ltr | hardware | type | driver | 0.000 | 0.00 | 0.00 | driver: reference: the app stopped reporting itself idle: XCUITest waited more than 30 s for it before tapField |
| 17.5 | iPad (10th generation) | light | XS | ltr | software | backspace-delete | pixels, metrics | 2.428 | 28.53 | 1.00 | initial pixels: 2.428% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 2027 px over the limit |
| 17.5 | iPad (10th generation) | light | XS | ltr | software | backspace-select | pixels, metrics | 2.428 | 28.53 | 1.00 | initial pixels: 2.428% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 2027 px over the limit |
| 17.5 | iPad (10th generation) | light | XS | ltr | software | binding-insert | pixels, metrics | 2.365 | 28.53 | 1.00 | initial pixels: 1.760% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 1476 px over the limit |
| 17.5 | iPad (10th generation) | light | XS | ltr | software | binding-remove | pixels, metrics | 2.428 | 28.53 | 1.00 | initial pixels: 2.428% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 2027 px over the limit |
| 17.5 | iPad (10th generation) | light | XS | ltr | software | cancel | pixels, metrics | 2.238 | 91.17 | 1.00 | initial pixels: 1.760% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 1476 px over the limit |
| 17.5 | iPad (10th generation) | light | XS | ltr | software | clear | pixels, metrics | 2.518 | 92.02 | 1.00 | initial pixels: 2.518% differ (limit 0.5%), max ΔE 92.02 (limit 2.0), 2162 px over the limit |
| 17.5 | iPad (10th generation) | light | XS | ltr | software | deletion-veto | pixels, metrics | 1.780 | 43.91 | 1.00 | initial pixels: 1.760% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 1476 px over the limit |
| 17.5 | iPad (10th generation) | light | XS | ltr | software | focus-round-trip | pixels | 1.028 | 28.55 | 0.50 | initial pixels: 1.028% differ (limit 0.5%), max ΔE 28.55 (limit 2.0), 869 px over the limit |
| 17.5 | iPad (10th generation) | light | XS | ltr | software | programmatic-conversion | pixels, metrics, eventLog, accessibility, animation, state | 2.237 | 100.00 | 15.50 | initial pixels: 1.028% differ (limit 0.5%), max ΔE 28.55 (limit 2.0), 869 px over the limit |
| 17.5 | iPad (10th generation) | light | XS | ltr | software | submit | pixels, metrics | 1.028 | 91.17 | 1.00 | initial pixels: 1.028% differ (limit 0.5%), max ΔE 28.55 (limit 2.0), 869 px over the limit |
| 17.5 | iPad (10th generation) | light | XS | ltr | software | tap-select | pixels, metrics | 2.428 | 40.46 | 1.00 | initial pixels: 2.428% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 2027 px over the limit |
| 17.5 | iPad (10th generation) | light | XS | ltr | software | text-to-token | pixels, metrics, animation | 1.231 | 91.17 | 1.00 | initial pixels: 1.028% differ (limit 0.5%), max ΔE 28.55 (limit 2.0), 869 px over the limit |
| 17.5 | iPad (10th generation) | light | XS | ltr | software | token-overflow | pixels, metrics | 16.464 | 92.46 | 1.00 | initial pixels: 16.464% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 10919 px over the limit |
| 17.5 | iPad (10th generation) | light | XS | ltr | software | type | pixels, metrics | 2.238 | 91.17 | 1.00 | initial pixels: 1.760% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 1476 px over the limit |
| 17.5 | iPad (10th generation) | light | XS | rtl | hardware | backspace-delete | pixels, metrics | 2.461 | 28.53 | 1.00 | initial pixels: 2.461% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 1902 px over the limit |
| 17.5 | iPad (10th generation) | light | XS | rtl | hardware | backspace-select | pixels | 2.461 | 28.53 | 0.50 | initial pixels: 2.461% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 1902 px over the limit |
| 17.5 | iPad (10th generation) | light | XS | rtl | hardware | binding-insert | pixels | 2.387 | 28.53 | 0.50 | initial pixels: 1.690% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 1252 px over the limit |
| 17.5 | iPad (10th generation) | light | XS | rtl | hardware | binding-remove | pixels | 2.461 | 28.53 | 0.50 | initial pixels: 2.461% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 1902 px over the limit |
| 17.5 | iPad (10th generation) | light | XS | rtl | hardware | cancel | pixels, metrics, eventLog, accessibility | 7.896 | 92.46 | 41.00 | driver: clone: the clone shows no Cancel button to tap |
| 17.5 | iPad (10th generation) | light | XS | rtl | hardware | clear | pixels | 2.541 | 92.46 | 0.50 | initial pixels: 2.541% differ (limit 0.5%), max ΔE 92.46 (limit 2.0), 2030 px over the limit |
| 17.5 | iPad (10th generation) | light | XS | rtl | hardware | deletion-veto | pixels | 1.703 | 43.91 | 0.50 | initial pixels: 1.690% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 1252 px over the limit |
| 17.5 | iPad (10th generation) | light | XS | rtl | hardware | focus-round-trip | pixels | 1.076 | 28.75 | 0.50 | initial pixels: 1.076% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 830 px over the limit |
| 17.5 | iPad (10th generation) | light | XS | rtl | hardware | programmatic-conversion | pixels, eventLog, accessibility, animation, state | 3.399 | 92.46 | 0.50 | initial pixels: 1.076% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 830 px over the limit |
| 17.5 | iPad (10th generation) | light | XS | rtl | hardware | submit | pixels, eventLog, state | 1.076 | 92.46 | 0.50 | initial pixels: 1.076% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 830 px over the limit |
| 17.5 | iPad (10th generation) | light | XS | rtl | hardware | tap-select | pixels | 2.461 | 43.91 | 0.50 | initial pixels: 2.461% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 1902 px over the limit |
| 17.5 | iPad (10th generation) | light | XS | rtl | hardware | text-to-token | pixels, eventLog, animation | 1.120 | 92.46 | 0.50 | initial pixels: 1.076% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 830 px over the limit |
| 17.5 | iPad (10th generation) | light | XS | rtl | hardware | token-overflow | pixels, metrics, eventLog | 31.695 | 93.56 | 121.31 | initial pixels: 21.355% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 15871 px over the limit |
| 17.5 | iPad (10th generation) | light | XS | rtl | hardware | type | pixels, eventLog | 2.201 | 92.46 | 0.50 | initial pixels: 1.690% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 1252 px over the limit |
| 17.5 | iPad (10th generation) | light | XS | rtl | software | backspace-delete | pixels, metrics | 2.461 | 28.53 | 1.00 | initial pixels: 2.461% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 1902 px over the limit |
| 17.5 | iPad (10th generation) | light | XS | rtl | software | backspace-select | pixels | 2.461 | 28.53 | 0.50 | initial pixels: 2.461% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 1902 px over the limit |
| 17.5 | iPad (10th generation) | light | XS | rtl | software | binding-insert | pixels | 2.387 | 28.53 | 0.50 | initial pixels: 1.690% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 1252 px over the limit |
| 17.5 | iPad (10th generation) | light | XS | rtl | software | binding-remove | pixels | 2.461 | 28.53 | 0.50 | initial pixels: 2.461% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 1902 px over the limit |
| 17.5 | iPad (10th generation) | light | XS | rtl | software | cancel | pixels | 2.333 | 92.46 | 0.50 | initial pixels: 1.690% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 1252 px over the limit |
| 17.5 | iPad (10th generation) | light | XS | rtl | software | clear | pixels | 2.541 | 92.46 | 0.50 | initial pixels: 2.541% differ (limit 0.5%), max ΔE 92.46 (limit 2.0), 2030 px over the limit |
| 17.5 | iPad (10th generation) | light | XS | rtl | software | deletion-veto | pixels | 1.703 | 43.91 | 0.50 | initial pixels: 1.690% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 1252 px over the limit |
| 17.5 | iPad (10th generation) | light | XS | rtl | software | focus-round-trip | pixels | 1.076 | 28.75 | 0.50 | initial pixels: 1.076% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 830 px over the limit |
| 17.5 | iPad (10th generation) | light | XS | rtl | software | programmatic-conversion | pixels, animation | 1.120 | 92.46 | 0.50 | initial pixels: 1.076% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 830 px over the limit |
| 17.5 | iPad (10th generation) | light | XS | rtl | software | submit | pixels | 1.076 | 92.46 | 0.50 | initial pixels: 1.076% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 830 px over the limit |
| 17.5 | iPad (10th generation) | light | XS | rtl | software | tap-select | pixels | 2.461 | 43.91 | 0.50 | initial pixels: 2.461% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 1902 px over the limit |
| 17.5 | iPad (10th generation) | light | XS | rtl | software | text-to-token | pixels, animation | 1.076 | 92.46 | 0.50 | driver: reference: the on-screen keyboard shows no "space" key |
| 17.5 | iPad (10th generation) | light | XS | rtl | software | token-overflow | pixels, metrics | 21.355 | 28.53 | 1.00 | initial pixels: 21.355% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 15871 px over the limit |
| 17.5 | iPad (10th generation) | light | XS | rtl | software | type | pixels | 2.201 | 92.46 | 0.50 | initial pixels: 1.690% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 1252 px over the limit |
| 17.5 | iPad (10th generation) | light | XXXL | ltr | hardware | backspace-delete | pixels | 2.711 | 28.53 | 0.50 | initial pixels: 2.711% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 3051 px over the limit |
| 17.5 | iPad (10th generation) | light | XXXL | ltr | hardware | backspace-select | pixels | 2.711 | 43.91 | 0.50 | initial pixels: 2.711% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 3051 px over the limit |
| 17.5 | iPad (10th generation) | light | XXXL | ltr | hardware | binding-insert | pixels | 2.669 | 28.53 | 0.50 | initial pixels: 2.003% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 2225 px over the limit |
| 17.5 | iPad (10th generation) | light | XXXL | ltr | hardware | binding-remove | pixels | 2.711 | 28.53 | 0.50 | initial pixels: 2.711% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 3051 px over the limit |
| 17.5 | iPad (10th generation) | light | XXXL | ltr | hardware | cancel | pixels, metrics, eventLog, accessibility | 10.840 | 41.55 | 64.00 | driver: clone: the clone shows no Cancel button to tap |
| 17.5 | iPad (10th generation) | light | XXXL | ltr | hardware | clear | pixels | 2.010 | 28.53 | 0.50 | initial pixels: 2.003% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 2225 px over the limit |
| 17.5 | iPad (10th generation) | light | XXXL | ltr | hardware | deletion-veto | pixels | 2.029 | 43.91 | 0.50 | initial pixels: 2.003% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 2225 px over the limit |
| 17.5 | iPad (10th generation) | light | XXXL | ltr | hardware | focus-round-trip | pixels | 1.075 | 28.35 | 0.50 | initial pixels: 1.075% differ (limit 0.5%), max ΔE 28.35 (limit 2.0), 1257 px over the limit |
| 17.5 | iPad (10th generation) | light | XXXL | ltr | hardware | programmatic-conversion | pixels, eventLog, accessibility, animation, state | 4.462 | 92.46 | 0.50 | initial pixels: 1.075% differ (limit 0.5%), max ΔE 28.35 (limit 2.0), 1257 px over the limit |
| 17.5 | iPad (10th generation) | light | XXXL | ltr | hardware | submit | pixels, eventLog, state | 1.075 | 92.46 | 0.50 | initial pixels: 1.075% differ (limit 0.5%), max ΔE 28.35 (limit 2.0), 1257 px over the limit |
| 17.5 | iPad (10th generation) | light | XXXL | ltr | hardware | tap-select | pixels | 2.711 | 42.92 | 0.50 | initial pixels: 2.711% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 3051 px over the limit |
| 17.5 | iPad (10th generation) | light | XXXL | ltr | hardware | text-to-token | pixels, eventLog, animation | 1.334 | 92.46 | 0.50 | initial pixels: 1.075% differ (limit 0.5%), max ΔE 28.35 (limit 2.0), 1257 px over the limit |
| 17.5 | iPad (10th generation) | light | XXXL | ltr | hardware | token-overflow | pixels, metrics, eventLog | 24.586 | 94.10 | 524.50 | initial pixels: 11.535% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 11664 px over the limit |
| 17.5 | iPad (10th generation) | light | XXXL | ltr | hardware | type | pixels, eventLog | 2.010 | 28.53 | 0.50 | initial pixels: 2.003% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 2225 px over the limit |
| 17.5 | iPad (10th generation) | light | XXXL | ltr | software | backspace-delete | pixels | 2.711 | 28.53 | 0.50 | initial pixels: 2.711% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 3051 px over the limit |
| 17.5 | iPad (10th generation) | light | XXXL | ltr | software | backspace-select | pixels | 2.711 | 43.91 | 0.50 | initial pixels: 2.711% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 3051 px over the limit |
| 17.5 | iPad (10th generation) | light | XXXL | ltr | software | binding-insert | pixels | 2.669 | 28.53 | 0.50 | initial pixels: 2.003% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 2225 px over the limit |
| 17.5 | iPad (10th generation) | light | XXXL | ltr | software | binding-remove | pixels | 2.711 | 28.53 | 0.50 | initial pixels: 2.711% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 3051 px over the limit |
| 17.5 | iPad (10th generation) | light | XXXL | ltr | software | cancel | pixels | 2.010 | 28.53 | 0.50 | initial pixels: 2.003% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 2225 px over the limit |
| 17.5 | iPad (10th generation) | light | XXXL | ltr | software | clear | pixels | 2.010 | 28.53 | 0.50 | initial pixels: 2.003% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 2225 px over the limit |
| 17.5 | iPad (10th generation) | light | XXXL | ltr | software | deletion-veto | pixels | 2.029 | 43.91 | 0.50 | initial pixels: 2.003% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 2225 px over the limit |
| 17.5 | iPad (10th generation) | light | XXXL | ltr | software | focus-round-trip | pixels | 1.075 | 28.35 | 0.50 | initial pixels: 1.075% differ (limit 0.5%), max ΔE 28.35 (limit 2.0), 1257 px over the limit |
| 17.5 | iPad (10th generation) | light | XXXL | ltr | software | programmatic-conversion | pixels, animation | 1.334 | 92.46 | 0.50 | initial pixels: 1.075% differ (limit 0.5%), max ΔE 28.35 (limit 2.0), 1257 px over the limit |
| 17.5 | iPad (10th generation) | light | XXXL | ltr | software | submit | pixels | 1.075 | 92.46 | 0.50 | initial pixels: 1.075% differ (limit 0.5%), max ΔE 28.35 (limit 2.0), 1257 px over the limit |
| 17.5 | iPad (10th generation) | light | XXXL | ltr | software | tap-select | pixels | 2.711 | 42.92 | 0.50 | initial pixels: 2.711% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 3051 px over the limit |
| 17.5 | iPad (10th generation) | light | XXXL | ltr | software | text-to-token | pixels, animation | 1.334 | 92.46 | 0.50 | initial pixels: 1.075% differ (limit 0.5%), max ΔE 28.35 (limit 2.0), 1257 px over the limit |
| 17.5 | iPad (10th generation) | light | XXXL | ltr | software | token-overflow | pixels | 13.843 | 28.53 | 0.50 | initial pixels: 11.535% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 11664 px over the limit |
| 17.5 | iPad (10th generation) | light | XXXL | ltr | software | type | pixels | 2.010 | 28.53 | 0.50 | initial pixels: 2.003% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 2225 px over the limit |
| 17.5 | iPad (10th generation) | light | XXXL | rtl | hardware | backspace-delete | pixels | 0.879 | 24.04 | 0.50 | initial pixels: 0.879% differ (limit 0.5%), max ΔE 24.04 (limit 2.0), 540 px over the limit |
| 17.5 | iPad (10th generation) | light | XXXL | rtl | hardware | backspace-select | pixels | 0.879 | 24.04 | 0.50 | initial pixels: 0.879% differ (limit 0.5%), max ΔE 24.04 (limit 2.0), 540 px over the limit |
| 17.5 | iPad (10th generation) | light | XXXL | rtl | hardware | binding-insert | pixels | 0.872 | 24.04 | 0.50 | initial pixels: 0.743% differ (limit 0.5%), max ΔE 24.04 (limit 2.0), 540 px over the limit |
| 17.5 | iPad (10th generation) | light | XXXL | rtl | hardware | binding-remove | pixels | 0.879 | 24.04 | 0.50 | initial pixels: 0.879% differ (limit 0.5%), max ΔE 24.04 (limit 2.0), 540 px over the limit |
| 17.5 | iPad (10th generation) | light | XXXL | rtl | hardware | cancel | pixels, metrics, eventLog, accessibility | 6.720 | 41.55 | 41.00 | driver: clone: the clone shows no Cancel button to tap |
| 17.5 | iPad (10th generation) | light | XXXL | rtl | hardware | clear | pixels | 1.801 | 92.46 | 0.50 | initial pixels: 1.552% differ (limit 0.5%), max ΔE 91.15 (limit 2.0), 1625 px over the limit |
| 17.5 | iPad (10th generation) | light | XXXL | rtl | hardware | deletion-veto | pixels | 0.763 | 24.04 | 0.50 | initial pixels: 0.743% differ (limit 0.5%), max ΔE 24.04 (limit 2.0), 540 px over the limit |
| 17.5 | iPad (10th generation) | light | XXXL | rtl | hardware | focus-round-trip | pixels | 1.075 | 28.35 | 0.50 | initial pixels: 1.075% differ (limit 0.5%), max ΔE 28.35 (limit 2.0), 1257 px over the limit |
| 17.5 | iPad (10th generation) | light | XXXL | rtl | hardware | programmatic-conversion | pixels, eventLog, accessibility, animation, state | 4.673 | 92.46 | 0.50 | initial pixels: 1.075% differ (limit 0.5%), max ΔE 28.35 (limit 2.0), 1257 px over the limit |
| 17.5 | iPad (10th generation) | light | XXXL | rtl | hardware | submit | pixels, eventLog, state | 1.075 | 92.46 | 0.50 | initial pixels: 1.075% differ (limit 0.5%), max ΔE 28.35 (limit 2.0), 1257 px over the limit |
| 17.5 | iPad (10th generation) | light | XXXL | rtl | hardware | tap-select | pixels | 0.879 | 24.04 | 0.50 | initial pixels: 0.879% differ (limit 0.5%), max ΔE 24.04 (limit 2.0), 540 px over the limit |
| 17.5 | iPad (10th generation) | light | XXXL | rtl | hardware | text-to-token | pixels, metrics, eventLog, accessibility, animation, state | 2.471 | 92.46 | 19.00 | initial pixels: 1.075% differ (limit 0.5%), max ΔE 28.35 (limit 2.0), 1257 px over the limit |
| 17.5 | iPad (10th generation) | light | XXXL | rtl | hardware | token-overflow | pixels, metrics, eventLog | 27.172 | 94.10 | 523.91 | initial pixels: 5.975% differ (limit 0.5%), max ΔE 24.04 (limit 2.0), 540 px over the limit |
| 17.5 | iPad (10th generation) | light | XXXL | rtl | hardware | type | pixels, eventLog | 0.743 | 24.04 | 0.50 | initial pixels: 0.743% differ (limit 0.5%), max ΔE 24.04 (limit 2.0), 540 px over the limit |
| 17.5 | iPad (10th generation) | light | XXXL | rtl | software | backspace-delete | pixels | 0.879 | 24.04 | 0.50 | initial pixels: 0.879% differ (limit 0.5%), max ΔE 24.04 (limit 2.0), 540 px over the limit |
| 17.5 | iPad (10th generation) | light | XXXL | rtl | software | backspace-select | pixels | 0.879 | 24.04 | 0.50 | initial pixels: 0.879% differ (limit 0.5%), max ΔE 24.04 (limit 2.0), 540 px over the limit |
| 17.5 | iPad (10th generation) | light | XXXL | rtl | software | binding-insert | pixels | 0.872 | 24.04 | 0.50 | initial pixels: 0.743% differ (limit 0.5%), max ΔE 24.04 (limit 2.0), 540 px over the limit |
| 17.5 | iPad (10th generation) | light | XXXL | rtl | software | binding-remove | pixels | 0.879 | 24.04 | 0.50 | initial pixels: 0.879% differ (limit 0.5%), max ΔE 24.04 (limit 2.0), 540 px over the limit |
| 17.5 | iPad (10th generation) | light | XXXL | rtl | software | cancel | pixels | 1.075 | 39.67 | 0.50 | initial pixels: 0.743% differ (limit 0.5%), max ΔE 24.04 (limit 2.0), 540 px over the limit |
| 17.5 | iPad (10th generation) | light | XXXL | rtl | software | clear | pixels | 1.801 | 92.46 | 0.50 | initial pixels: 1.552% differ (limit 0.5%), max ΔE 91.15 (limit 2.0), 1625 px over the limit |
| 17.5 | iPad (10th generation) | light | XXXL | rtl | software | deletion-veto | pixels | 0.763 | 24.04 | 0.50 | initial pixels: 0.743% differ (limit 0.5%), max ΔE 24.04 (limit 2.0), 540 px over the limit |
| 17.5 | iPad (10th generation) | light | XXXL | rtl | software | focus-round-trip | pixels | 1.075 | 28.35 | 0.50 | initial pixels: 1.075% differ (limit 0.5%), max ΔE 28.35 (limit 2.0), 1257 px over the limit |
| 17.5 | iPad (10th generation) | light | XXXL | rtl | software | programmatic-conversion | pixels, animation | 1.075 | 92.46 | 0.50 | initial pixels: 1.075% differ (limit 0.5%), max ΔE 28.35 (limit 2.0), 1257 px over the limit |
| 17.5 | iPad (10th generation) | light | XXXL | rtl | software | submit | pixels | 1.075 | 92.46 | 0.50 | initial pixels: 1.075% differ (limit 0.5%), max ΔE 28.35 (limit 2.0), 1257 px over the limit |
| 17.5 | iPad (10th generation) | light | XXXL | rtl | software | tap-select | pixels | 0.879 | 24.04 | 0.50 | initial pixels: 0.879% differ (limit 0.5%), max ΔE 24.04 (limit 2.0), 540 px over the limit |
| 17.5 | iPad (10th generation) | light | XXXL | rtl | software | text-to-token | pixels, animation | 1.075 | 92.46 | 0.50 | driver: reference: the on-screen keyboard shows no "space" key |
| 17.5 | iPad (10th generation) | light | XXXL | rtl | software | token-overflow | pixels | 5.975 | 24.04 | 0.50 | initial pixels: 5.975% differ (limit 0.5%), max ΔE 24.04 (limit 2.0), 540 px over the limit |
| 17.5 | iPad (10th generation) | light | XXXL | rtl | software | type | pixels | 0.743 | 24.04 | 0.50 | initial pixels: 0.743% differ (limit 0.5%), max ΔE 24.04 (limit 2.0), 540 px over the limit |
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
| 17.5 | iPhone 15 | dark | L | ltr | hardware | cancel | pixels, eventLog, accessibility, state | 1.118 | 84.66 | 0.00 | editing state: text: reference "ap", clone "map" |
| 17.5 | iPhone 15 | dark | L | ltr | hardware | programmatic-conversion | animation | 0.002 | 0.79 | 0.00 | animation: reference 17 ms (2 changed frames), clone 0 ms (1), difference 16.7 ms, final frame same; a gap of 74.0 ms between two samples, longer t... |
| 17.5 | iPhone 15 | dark | L | ltr | hardware | text-to-token | animation | 0.002 | 0.79 | 0.00 | animation: reference 17 ms (2 changed frames), clone 0 ms (1), difference 16.7 ms, final frame same; a gap of 44.4 ms between two samples, longer t... |
| 17.5 | iPhone 15 | dark | L | ltr | hardware | type | pixels, eventLog, accessibility, state | 1.120 | 84.66 | 0.00 | typed state: text: reference "ap", clone "map" |
| 17.5 | iPhone 15 | dark | L | ltr | software | programmatic-conversion | animation | 0.002 | 0.79 | 0.00 | animation: reference 0 ms (1 changed frames), clone 0 ms (1), difference 0.0 ms, final frame same; a gap of 52.1 ms between two samples, longer tha... |
| 17.5 | iPhone 15 | dark | L | ltr | software | text-to-token | animation | 0.002 | 0.79 | 0.00 | animation: reference 0 ms (1 changed frames), clone 0 ms (1), difference 0.0 ms, final frame same; a gap of 54.9 ms between two samples, longer tha... |
| 17.5 | iPhone 15 | dark | L | rtl | hardware | cancel | pixels | 0.172 | 47.40 | 0.08 | editing pixels: 0.172% differ (limit 0.5%), max ΔE 47.40 (limit 2.0), 167 px over the limit |
| 17.5 | iPhone 15 | dark | L | rtl | hardware | clear | pixels | 1.523 | 84.66 | 0.00 | editing pixels: 1.523% differ (limit 0.5%), max ΔE 84.66 (limit 2.0), 1652 px over the limit |
| 17.5 | iPhone 15 | dark | L | rtl | hardware | programmatic-conversion | animation | 0.251 | 1.20 | 0.00 | animation: reference 0 ms (1 changed frames), clone 0 ms (1), difference 0.0 ms, final frame same; a gap of 44.3 ms between two samples, longer tha... |
| 17.5 | iPhone 15 | dark | L | rtl | hardware | text-to-token | pixels, metrics, eventLog, accessibility, animation, state | 3.096 | 84.66 | 14.33 | typed state: text: reference "map", clone "ap" |
| 17.5 | iPhone 15 | dark | L | rtl | hardware | token-overflow | pixels | 3.463 | 1.31 | 0.15 | initial pixels: 0.607% differ (limit 0.5%), max ΔE 1.22 (limit 2.0), 0 px over the limit |
| 17.5 | iPhone 15 | dark | L | rtl | software | cancel | pixels | 0.172 | 47.40 | 0.08 | editing pixels: 0.172% differ (limit 0.5%), max ΔE 47.40 (limit 2.0), 167 px over the limit |
| 17.5 | iPhone 15 | dark | L | rtl | software | clear | pixels | 1.523 | 84.66 | 0.00 | editing pixels: 1.523% differ (limit 0.5%), max ΔE 84.66 (limit 2.0), 1652 px over the limit |
| 17.5 | iPhone 15 | dark | L | rtl | software | programmatic-conversion | animation | 0.251 | 1.20 | 0.00 | animation: reference 0 ms (1 changed frames), clone 0 ms (0), difference 0.0 ms, final frame same; no change was recorded on the clone |
| 17.5 | iPhone 15 | dark | L | rtl | software | text-to-token | animation | 0.251 | 1.20 | 0.00 | animation: reference 0 ms (1 changed frames), clone 0 ms (1), difference 0.0 ms, final frame same; a gap of 54.3 ms between two samples, longer tha... |
| 17.5 | iPhone 15 | dark | L | rtl | software | token-overflow | pixels | 3.463 | 1.31 | 0.15 | initial pixels: 0.607% differ (limit 0.5%), max ΔE 1.22 (limit 2.0), 0 px over the limit |
| 17.5 | iPhone 15 | dark | XS | ltr | hardware | backspace-delete | pixels | 5.043 | 40.02 | 0.33 | initial pixels: 5.043% differ (limit 0.5%), max ΔE 40.02 (limit 2.0), 2300 px over the limit |
| 17.5 | iPhone 15 | dark | XS | ltr | hardware | backspace-select | pixels | 5.043 | 40.02 | 0.33 | initial pixels: 5.043% differ (limit 0.5%), max ΔE 40.02 (limit 2.0), 2300 px over the limit |
| 17.5 | iPhone 15 | dark | XS | ltr | hardware | binding-insert | pixels | 4.994 | 40.02 | 0.33 | initial pixels: 3.998% differ (limit 0.5%), max ΔE 40.02 (limit 2.0), 1477 px over the limit |
| 17.5 | iPhone 15 | dark | XS | ltr | hardware | cancel | pixels | 4.393 | 84.13 | 0.33 | initial pixels: 3.998% differ (limit 0.5%), max ΔE 40.02 (limit 2.0), 1477 px over the limit |
| 17.5 | iPhone 15 | dark | XS | ltr | hardware | clear | pixels | 5.144 | 84.13 | 0.33 | initial pixels: 5.126% differ (limit 0.5%), max ΔE 84.13 (limit 2.0), 2544 px over the limit |
| 17.5 | iPhone 15 | dark | XS | ltr | hardware | focus-round-trip | pixels | 2.278 | 31.55 | 0.00 | initial pixels: 2.262% differ (limit 0.5%), max ΔE 31.55 (limit 2.0), 261 px over the limit |
| 17.5 | iPhone 15 | dark | XS | ltr | hardware | submit | pixels | 2.542 | 31.55 | 0.00 | initial pixels: 2.262% differ (limit 0.5%), max ΔE 31.55 (limit 2.0), 261 px over the limit |
| 17.5 | iPhone 15 | dark | XS | ltr | hardware | tap-select | pixels | 5.043 | 40.02 | 0.33 | initial pixels: 5.043% differ (limit 0.5%), max ΔE 40.02 (limit 2.0), 2300 px over the limit |
| 17.5 | iPhone 15 | dark | XS | ltr | hardware | text-to-token | pixels, animation | 2.761 | 31.55 | 0.00 | initial pixels: 2.262% differ (limit 0.5%), max ΔE 31.55 (limit 2.0), 261 px over the limit |
| 17.5 | iPhone 15 | dark | XS | ltr | hardware | token-overflow | pixels, metrics | 13.635 | 40.02 | 0.67 | initial pixels: 13.635% differ (limit 0.5%), max ΔE 40.02 (limit 2.0), 6856 px over the limit |
| 17.5 | iPhone 15 | dark | XS | ltr | hardware | type | pixels | 4.744 | 84.13 | 0.33 | initial pixels: 3.998% differ (limit 0.5%), max ΔE 40.02 (limit 2.0), 1477 px over the limit |
| 17.5 | iPhone 15 | dark | XS | ltr | software | backspace-delete | pixels | 5.043 | 40.02 | 0.33 | initial pixels: 5.043% differ (limit 0.5%), max ΔE 40.02 (limit 2.0), 2300 px over the limit |
| 17.5 | iPhone 15 | dark | XS | ltr | software | backspace-select | pixels | 5.043 | 40.02 | 0.33 | initial pixels: 5.043% differ (limit 0.5%), max ΔE 40.02 (limit 2.0), 2300 px over the limit |
| 17.5 | iPhone 15 | dark | XS | ltr | software | binding-insert | pixels | 4.994 | 40.02 | 0.33 | initial pixels: 3.998% differ (limit 0.5%), max ΔE 40.02 (limit 2.0), 1477 px over the limit |
| 17.5 | iPhone 15 | dark | XS | ltr | software | binding-remove | pixels | 5.043 | 40.02 | 0.33 | initial pixels: 5.043% differ (limit 0.5%), max ΔE 40.02 (limit 2.0), 2300 px over the limit |
| 17.5 | iPhone 15 | dark | XS | ltr | software | cancel | pixels | 4.393 | 84.13 | 0.33 | initial pixels: 3.998% differ (limit 0.5%), max ΔE 40.02 (limit 2.0), 1477 px over the limit |
| 17.5 | iPhone 15 | dark | XS | ltr | software | clear | pixels | 5.144 | 84.13 | 0.33 | initial pixels: 5.126% differ (limit 0.5%), max ΔE 84.13 (limit 2.0), 2544 px over the limit |
| 17.5 | iPhone 15 | dark | XS | ltr | software | deletion-veto | pixels | 4.019 | 45.34 | 0.33 | initial pixels: 3.998% differ (limit 0.5%), max ΔE 40.02 (limit 2.0), 1477 px over the limit |
| 17.5 | iPhone 15 | dark | XS | ltr | software | focus-round-trip | pixels | 2.278 | 31.55 | 0.00 | initial pixels: 2.262% differ (limit 0.5%), max ΔE 31.55 (limit 2.0), 261 px over the limit |
| 17.5 | iPhone 15 | dark | XS | ltr | software | programmatic-conversion | pixels, animation | 2.761 | 31.55 | 0.00 | initial pixels: 2.262% differ (limit 0.5%), max ΔE 31.55 (limit 2.0), 261 px over the limit |
| 17.5 | iPhone 15 | dark | XS | ltr | software | submit | pixels | 2.542 | 31.55 | 0.00 | initial pixels: 2.262% differ (limit 0.5%), max ΔE 31.55 (limit 2.0), 261 px over the limit |
| 17.5 | iPhone 15 | dark | XS | ltr | software | tap-select | pixels | 5.043 | 40.02 | 0.33 | initial pixels: 5.043% differ (limit 0.5%), max ΔE 40.02 (limit 2.0), 2300 px over the limit |
| 17.5 | iPhone 15 | dark | XS | ltr | software | text-to-token | pixels, animation | 2.761 | 31.55 | 0.00 | initial pixels: 2.262% differ (limit 0.5%), max ΔE 31.55 (limit 2.0), 261 px over the limit |
| 17.5 | iPhone 15 | dark | XS | ltr | software | token-overflow | pixels, metrics | 13.635 | 40.02 | 0.67 | initial pixels: 13.635% differ (limit 0.5%), max ΔE 40.02 (limit 2.0), 6856 px over the limit |
| 17.5 | iPhone 15 | dark | XS | ltr | software | type | pixels | 4.744 | 84.13 | 0.33 | initial pixels: 3.998% differ (limit 0.5%), max ΔE 40.02 (limit 2.0), 1477 px over the limit |
| 17.5 | iPhone 15 | light | AX5 | ltr | hardware | backspace-delete | pixels | 7.846 | 28.53 | 0.13 | initial pixels: 7.846% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 24866 px over the limit |
| 17.5 | iPhone 15 | light | AX5 | ltr | hardware | backspace-select | pixels | 8.952 | 28.53 | 0.13 | initial pixels: 7.846% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 24866 px over the limit |
| 17.5 | iPhone 15 | light | AX5 | ltr | hardware | binding-insert | pixels | 7.896 | 28.53 | 0.13 | initial pixels: 7.085% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 23140 px over the limit |
| 17.5 | iPhone 15 | light | AX5 | ltr | hardware | binding-remove | pixels | 7.896 | 28.53 | 0.13 | initial pixels: 7.846% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 24866 px over the limit |
| 17.5 | iPhone 15 | light | AX5 | ltr | hardware | cancel | pixels | 7.240 | 91.62 | 0.33 | initial pixels: 7.085% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 23140 px over the limit |
| 17.5 | iPhone 15 | light | AX5 | ltr | hardware | clear | pixels, metrics, eventLog, state | 18.182 | 92.46 | 7.67 | initial pixels: 8.738% differ (limit 0.5%), max ΔE 91.90 (limit 2.0), 28449 px over the limit |
| 17.5 | iPhone 15 | light | AX5 | ltr | hardware | deletion-veto | pixels | 7.098 | 43.91 | 0.13 | initial pixels: 7.085% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 23140 px over the limit |
| 17.5 | iPhone 15 | light | AX5 | ltr | hardware | focus-round-trip | pixels, metrics | 8.982 | 28.75 | 0.00 | focused pixels: 8.982% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 29698 px over the limit |
| 17.5 | iPhone 15 | light | AX5 | ltr | hardware | programmatic-conversion | pixels, animation | 1.091 | 21.84 | 0.13 | typed pixels: 0.305% differ (limit 0.5%), max ΔE 21.84 (limit 2.0), 838 px over the limit |
| 17.5 | iPhone 15 | light | AX5 | ltr | hardware | submit | pixels | 0.305 | 21.84 | 0.00 | submitted pixels: 0.305% differ (limit 0.5%), max ΔE 21.84 (limit 2.0), 838 px over the limit |
| 17.5 | iPhone 15 | light | AX5 | ltr | hardware | tap-select | pixels | 8.111 | 43.91 | 0.13 | initial pixels: 7.846% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 24866 px over the limit |
| 17.5 | iPhone 15 | light | AX5 | ltr | hardware | text-to-token | pixels, animation | 1.091 | 21.84 | 0.13 | typed pixels: 0.305% differ (limit 0.5%), max ΔE 21.84 (limit 2.0), 838 px over the limit |
| 17.5 | iPhone 15 | light | AX5 | ltr | hardware | token-overflow | pixels | 11.150 | 28.53 | 0.13 | initial pixels: 8.680% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 26442 px over the limit |
| 17.5 | iPhone 15 | light | AX5 | ltr | hardware | type | pixels | 7.140 | 28.53 | 0.13 | initial pixels: 7.085% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 23140 px over the limit |
| 17.5 | iPhone 15 | light | AX5 | ltr | software | backspace-delete | pixels | 7.846 | 28.53 | 0.13 | initial pixels: 7.846% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 24866 px over the limit |
| 17.5 | iPhone 15 | light | AX5 | ltr | software | backspace-select | pixels | 8.952 | 28.53 | 0.13 | initial pixels: 7.846% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 24866 px over the limit |
| 17.5 | iPhone 15 | light | AX5 | ltr | software | binding-insert | pixels | 7.896 | 28.53 | 0.13 | initial pixels: 7.085% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 23140 px over the limit |
| 17.5 | iPhone 15 | light | AX5 | ltr | software | binding-remove | pixels | 7.896 | 28.53 | 0.13 | initial pixels: 7.846% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 24866 px over the limit |
| 17.5 | iPhone 15 | light | AX5 | ltr | software | cancel | pixels | 7.240 | 91.62 | 0.33 | initial pixels: 7.085% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 23140 px over the limit |
| 17.5 | iPhone 15 | light | AX5 | ltr | software | clear | pixels, metrics, eventLog, state | 18.182 | 92.46 | 7.67 | initial pixels: 8.738% differ (limit 0.5%), max ΔE 91.90 (limit 2.0), 28449 px over the limit |
| 17.5 | iPhone 15 | light | AX5 | ltr | software | deletion-veto | pixels | 7.098 | 43.91 | 0.13 | initial pixels: 7.085% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 23140 px over the limit |
| 17.5 | iPhone 15 | light | AX5 | ltr | software | focus-round-trip | pixels, metrics | 8.982 | 28.75 | 0.00 | focused pixels: 8.982% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 29698 px over the limit |
| 17.5 | iPhone 15 | light | AX5 | ltr | software | programmatic-conversion | pixels, animation | 1.091 | 21.84 | 0.13 | typed pixels: 0.305% differ (limit 0.5%), max ΔE 21.84 (limit 2.0), 838 px over the limit |
| 17.5 | iPhone 15 | light | AX5 | ltr | software | submit | pixels | 0.305 | 21.84 | 0.00 | submitted pixels: 0.305% differ (limit 0.5%), max ΔE 21.84 (limit 2.0), 838 px over the limit |
| 17.5 | iPhone 15 | light | AX5 | ltr | software | tap-select | pixels | 8.111 | 43.91 | 0.13 | initial pixels: 7.846% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 24866 px over the limit |
| 17.5 | iPhone 15 | light | AX5 | ltr | software | text-to-token | pixels, animation | 1.091 | 21.84 | 0.13 | typed pixels: 0.305% differ (limit 0.5%), max ΔE 21.84 (limit 2.0), 838 px over the limit |
| 17.5 | iPhone 15 | light | AX5 | ltr | software | token-overflow | pixels | 11.150 | 28.53 | 0.13 | initial pixels: 8.680% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 26442 px over the limit |
| 17.5 | iPhone 15 | light | AX5 | ltr | software | type | pixels | 7.140 | 28.53 | 0.13 | initial pixels: 7.085% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 23140 px over the limit |
| 17.5 | iPhone 15 | light | AX5 | rtl | hardware | backspace-delete | pixels | 8.139 | 28.75 | 0.33 | initial pixels: 8.139% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 26250 px over the limit |
| 17.5 | iPhone 15 | light | AX5 | rtl | hardware | backspace-select | pixels | 9.061 | 43.91 | 0.33 | initial pixels: 8.139% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 26250 px over the limit |
| 17.5 | iPhone 15 | light | AX5 | rtl | hardware | binding-insert | pixels | 8.098 | 28.75 | 0.33 | initial pixels: 7.334% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 23921 px over the limit |
| 17.5 | iPhone 15 | light | AX5 | rtl | hardware | binding-remove | pixels | 8.139 | 28.75 | 0.33 | initial pixels: 8.139% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 26250 px over the limit |
| 17.5 | iPhone 15 | light | AX5 | rtl | hardware | cancel | pixels | 7.605 | 41.94 | 0.33 | initial pixels: 7.334% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 23921 px over the limit |
| 17.5 | iPhone 15 | light | AX5 | rtl | hardware | clear | pixels, metrics, eventLog, accessibility, state | 33.381 | 92.46 | 7.00 | initial pixels: 8.872% differ (limit 0.5%), max ΔE 91.90 (limit 2.0), 29231 px over the limit |
| 17.5 | iPhone 15 | light | AX5 | rtl | hardware | deletion-veto | pixels | 7.334 | 43.91 | 0.33 | initial pixels: 7.334% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 23921 px over the limit |
| 17.5 | iPhone 15 | light | AX5 | rtl | hardware | focus-round-trip | pixels, metrics | 9.256 | 28.75 | 0.00 | initial pixels: 1.174% differ (limit 0.5%), max ΔE 28.74 (limit 2.0), 3308 px over the limit |
| 17.5 | iPhone 15 | light | AX5 | rtl | hardware | programmatic-conversion | pixels, animation | 1.376 | 43.91 | 0.33 | initial pixels: 1.174% differ (limit 0.5%), max ΔE 28.74 (limit 2.0), 3308 px over the limit |
| 17.5 | iPhone 15 | light | AX5 | rtl | hardware | submit | pixels | 1.174 | 28.75 | 0.33 | initial pixels: 1.174% differ (limit 0.5%), max ΔE 28.74 (limit 2.0), 3308 px over the limit |
| 17.5 | iPhone 15 | light | AX5 | rtl | hardware | tap-select | pixels | 8.621 | 43.91 | 0.33 | initial pixels: 8.139% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 26250 px over the limit |
| 17.5 | iPhone 15 | light | AX5 | rtl | hardware | text-to-token | pixels, animation | 1.376 | 43.91 | 0.33 | initial pixels: 1.174% differ (limit 0.5%), max ΔE 28.74 (limit 2.0), 3308 px over the limit |
| 17.5 | iPhone 15 | light | AX5 | rtl | hardware | token-overflow | pixels | 13.543 | 28.75 | 0.33 | initial pixels: 13.492% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 35691 px over the limit |
| 17.5 | iPhone 15 | light | AX5 | rtl | hardware | type | pixels | 7.550 | 28.75 | 0.33 | initial pixels: 7.334% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 23921 px over the limit |
| 17.5 | iPhone 15 | light | AX5 | rtl | software | backspace-delete | pixels | 8.139 | 28.75 | 0.33 | initial pixels: 8.139% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 26250 px over the limit |
| 17.5 | iPhone 15 | light | AX5 | rtl | software | backspace-select | pixels | 9.061 | 43.91 | 0.33 | initial pixels: 8.139% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 26250 px over the limit |
| 17.5 | iPhone 15 | light | AX5 | rtl | software | binding-insert | pixels | 8.098 | 28.75 | 0.33 | initial pixels: 7.334% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 23921 px over the limit |
| 17.5 | iPhone 15 | light | AX5 | rtl | software | binding-remove | pixels | 8.139 | 28.75 | 0.33 | initial pixels: 8.139% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 26250 px over the limit |
| 17.5 | iPhone 15 | light | AX5 | rtl | software | cancel | pixels | 7.605 | 41.94 | 0.33 | initial pixels: 7.334% differ (limit 0.5%), max ΔE 28.75 (limit 2.0), 23921 px over the limit |
| 17.5 | iPhone 15 | light | AX5 | rtl | software | clear | pixels, metrics, eventLog, accessibility, state | 33.381 | 92.46 | 7.00 | initial pixels: 8.872% differ (limit 0.5%), max ΔE 91.90 (limit 2.0), 29231 px over the limit |

...and 1604 more in `summary.csv`.
