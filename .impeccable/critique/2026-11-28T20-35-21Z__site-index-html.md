---
target: site/index.html
total_score: 22
max_score: 32
na_heuristics: 7,10
p0_count: 1
p1_count: 1
target_identity: "file:/Users/sambulosenda/Developer/demo-animator/site/index.html"
target_fingerprint: "sha256:c35eaaf791a6f2d586b5bcb5ec5f656b77bb5db8745d1ae2aef0688f26a26782"
target_path: /Users/sambulosenda/Developer/demo-animator/site/index.html
timestamp: 2026-11-28T20-35-21Z
slug: site-index-html
closed: true
---
# Critique: site/index.html (orbitostudio.app home), after the critique fixes

Method: dual-agent (A: design review on the live site · B: detector + browser overlay)

## Design health: 22/32 (n/a: 7, 10), Acceptable (69%); previous 20/32
| # | Heuristic | Score | Key issue |
|---|---|---|---|
| 1 | Visibility of system status | 2 | Hero timecode runs while both monitors sit on frame 0 (media can't seek, see P0) |
| 2 | Match with real world | 3 | Unexplained: spring, keyframes, ducking, 10-bit, ProRes 4444, MCP; In/Out is editor language |
| 3 | User control & freedom | 3 | Pause everywhere, picks stop turns and can resume; scrubber doesn't seek |
| 4 | Consistency & standards | 3 | Four list+monitor widgets advance four ways; Buy label drift; Styles/Export vs app's Style/Share |
| 5 | Error prevention | 3 | Requirements under every CTA, phones get Send to my Mac; /start header Download not adapted for phones |
| 6 | Recognition over recall | 3 | First pass pins mapped by number; pins 3 and 4 beside the wrong panels |
| 7 | Flexibility & efficiency | n/a | Persuade surface |
| 8 | Aesthetic & minimalist | 2 | ~19 phone screens (14,766px); price ×6, formats ×3, nothing uploaded ×3; 31-name paragraph and 20-item index after price |
| 9 | Error recovery | 3 | Copy/share fallbacks; /start says a download started when none did |
| 10 | Help & documentation | n/a | Kept n/a for comparison with the first run (would score 3) |

## Specificity
Authored surface (In/Out monitors on one clock, two-tone headline, timeline dock, orbit closer, measured claims), stock SaaS section order; four list-beside-monitor widgets. Detector: CLI 7, all FP (buried-raster ×5 Looks crossfade, flat-type-hierarchy can't read clamp(), stripes = speed-chart reference bar); config ignore hides 9 cramped-padding, all re-verified FP. Overlay 2, both FP (bounce-easing on --spring with 0.75% overshoot; stripes misattributed). All TPs from the first run are gone.

## Priority issues
1. [P0] Media and DMG served without byte-range support (verified with curl: Range bytes=0-1 → 200 full body, no Accept-Ranges). Scrubber can't seek, loops flash empty, Safari may not play the videos, DMG downloads can't resume. Fix: 206 Range responses for /media and the DMG (Worker in front of assets, or R2 + custom domain); curl check in deploy-site.sh; test in Safari. /impeccable harden
2. [P1] Middle third teaches the menu (Motion 8+31, Styles 6+7, Edit 5, 8 chips, 20-item index, 12 FAQs) against "the first export is already good". Fix: cut the 31-name paragraph, name what the first pass picks, drop the post-price index, trim FAQ. /impeccable distill
3. [P2] Widgets behave four ways; tour advances every 2.7s vs ~5s read; second click zooms out; pins 3/4 misplaced; 3.2× zoom soft. Fix: one advance rule (clip end or ≥5s), pins inside boxes, larger screenshot. /impeccable polish
4. [P2] ~3.5MB on a phone before first scroll: hero videos preload auto, desktop poster fetched then replaced, no lazy loading, 58KB icon at 30px, max-age=0 on all assets. /impeccable optimize
5. [P2] Trust gaps: personal Gmail is the only contact (refunds, quotes); portal slug screencraft; no maker named; /start copy unconditional; speed only on M4 Pro. /impeccable clarify

## Persona red flags
Jordan: In/Out jargon; 11px mono dock reads as a timeline; tour moves on mid-sentence; spring/keyframes/39 names; first pass's choices never named.
Riley: scrubber freezes on blank orange (reads as faked); Gmail refund route, /screencraft/; no maker, version or size by Download; 15s race restates a number.
Casey: ~3.5MB before scroll; monitors at y=617 of 778; 117px scrubber with 4px thumb; 25px motion buttons; sticky monitors + dock cover 35–40%; footer Getting started says a download started.

## Minor
Dock visible at load on 1340px-tall screens; Looks→Templates jumps 271px; look thumbs barely differ; 9:16 smallest tile, PNG stills orphan, lone shapes pause; plan borders 1.26:1; key facts in 12px mono; Run at real speed fill 1.16:1; orbit dot passes behind CTAs; "1× real time" phrasing.

## Questions to consider
1. Why does the middle third teach the menu if the first export is already good?
2. Does the editor metaphor read as craft to a non-editor?
3. Would the page convert better ending at the price?
