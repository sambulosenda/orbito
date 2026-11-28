---
target: site/index.html
total_score: 20
max_score: 32
na_heuristics: 7,10
p0_count: 0
p1_count: 3
target_identity: "file:/Users/sambulosenda/Developer/demo-animator/site/index.html"
target_fingerprint: "sha256:2c9614abb70aaa12ea2d3bec61c770d9e847f3137f68db9448d9f97438371591"
target_path: /Users/sambulosenda/Developer/demo-animator/site/index.html
timestamp: 2026-11-28T19-57-25Z
slug: site-index-html
---
# Critique: site/index.html (orbitostudio.app home)

Method: dual-agent (A: design review · B: detector + browser overlay)

## Design health: 20/32 (n/a: 7, 10), Acceptable (63%)
| # | Heuristic | Score | Key issue |
|---|---|---|---|
| 1 | Visibility of system status | 3 | First Pass tour, Templates, Edit auto-advance without a progress cue; no sign a pick stopped the cycle |
| 2 | Match with real world | 3 | NLE jargon (Source/Program, keyframes, HEVC, 10-bit, ProRes 4444, MCP) for non-editors; invented "of 1:00.00" |
| 3 | User control & freedom | 2 | Looping videos without pause (WCAG 2.2.2); a pick can't return to auto-play |
| 4 | Consistency & standards | 2 | Nav (7) / dock (12) / footer disagree; Film and Templates in none; five selected-state styles; primary CTA ink vs amber |
| 5 | Error prevention | 2 | Phones offered "Download free for Mac" ×5; Apple-silicon limit only in 12px small print |
| 6 | Recognition over recall | 3 | 6/12 dock labels truncated; unlabelled slivers on phone |
| 7 | Flexibility & efficiency | n/a | Persuade surface |
| 8 | Aesthetic & minimalist | 2 | 14 sections, ~21 phone screens; repeated claims |
| 9 | Error recovery | 3 | Copy falls back to select; posters without JS |
| 10 | Help & documentation | n/a | FAQ + support |

## Specificity
Authored (page as an edit: Source/Program, clip labels, timeline dock, First Pass camera tour). Weakness: one section skeleton ×12; five catalogues in a row; Everything repeats them. Detector: 17 CLI / 26 browser. Real: .pin white-on-#F25555 3.4:1 + red glow (5 dark-glow), skipped heading (.fact h3 before h2), kicker-above-heading ×12, 10px dock text, 7 stragglers. False positives: buried-raster ×5 (Looks crossfade), stripes (chart data), cramped-padding ×7 (suppressed; suppression value "*" too broad), .wall contrast at desktop (large text). Spring easing flagged as bounce: on-brand.

## Priority issues
1. [P1] Hero proof late and empty: stage ~730px down under the dock at 1440×900; Program loop opens on a blank frame ~1s. Fix: trim hero stack (stage top ≤560px), start loop ~0.8s in, reveal dock after hero. /impeccable layout
2. [P1] Phones offered a Mac DMG ×5. Fix: "Send to my Mac" on phones + a one-line note. /impeccable adapt
3. [P1] Monotone architecture, valley before Price. Fix: merge Looks+Templates into tabbed Styles, motion wall to 8 + "31 more", fold Everything into a "What $49 gets you" strip, vary layouts, ≤8 sections. /impeccable distill
4. [P2] Navigation disagrees: 12 truncated dock clips, phone slivers, fake 1:00.00. Fix: one ~6-item list for all three, phone dock = progress + Download, drop fake duration. /impeccable layout
5. [P2] Autoplay without control; reassurance misplaced. Fix: pause on every monitor, progress on auto-advance, film unmute with music, refund/3 Macs/commercial inside the $49 card, update policy, post-download page. /impeccable harden, /impeccable clarify

## Persona red flags
Jordan: "No keyframes needed" jargon; step 01 zooms to a window title; "How do I record my app?" is FAQ #10; nothing after Download.
Riley: film 3.4s vs "4K ≈ real time" (film resolution unstated); "1×" rounds 15.5s; polar.sh/screencraft brand at licence management; "39 ways" plays 8, not Grand Entrance; Teams price "Five or more".
Casey: ~2.5MB hero preload, 10MB+ full scroll; DMG ×5 on phone; 8–19px dock targets; off-screen monitor changes; unmarked horizontal-scroll timeline.

## Minor
Red overloaded (record, playhead, selected); amber overloaded; Studio/Floating thumbs near-identical; timeline image text ~6px; Agents command cut without scroll cue; QUESTIONS label above Questions.; speed replay 15.5s, no skip.

## Questions to consider
1. Who is the Source/Program/timecode metaphor for, if buyers aren't video editors?
2. Why four catalogues instead of one 30-second film with sound?
3. Could the proof be a downloadable sample recording and "reproduce the hero in two minutes"?
