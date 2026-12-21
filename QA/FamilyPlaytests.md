# Choosing the next game (#70)

Try [Tide Pools · 潮汐湾](TidePools.html) first. It lets two or three people
play without filling four seats, and everyone works together. This is a
playtest choice. No new title, audience or price has been approved.

## Offline prototype

Open the HTML file locally on one screen. Choose a group size and start
a deal. All hands are open to discussion. Help the active player match
one of two pools by color or illustrated creature. A Drift card changes
pools, an Anchor keeps the pool active and a Spring reveals a fresh match
in the other pool. A forced mismatch spends one shared pearl.

With three pearls, a simple player choosing the first available card
cleared 928 of 1,000 two-player deals, 668 three-player deals and 423
four-player deals. These are simulated outcomes. For reproducibility use
seed 7068 separately per group size, update the unsigned 32-bit state with
`Math.imul(state,1664525)+1013904223` and divide by 2³² for each shuffle draw.
Test whether a fourth pearl helps a group of four without taking away the
choice between guiding the next player and clearing your own hand.

## Shortlist for a group session

These are proposed table sizes and relative teaching estimates for one
trial ruleset each. Time the first unaided turn to check the estimates.
All sessions should work without internet access.

| Trial | Seats | Teaching effort | Rule to settle and offline test |
| --- | --- | --- | --- |
| Tide Pools | 2–4 | Low | Compare pearl counts and discuss the next pool on one screen. |
| Crazy Eights | 2–4 | Low | Set a draw limit and check suit selection on rejoin. |
| 斗地主 | 3 | Medium | Agree on bidding and bombs. Resume before the last bid. |
| 掼蛋 | 4 | High | Agree on tribute and level cards. Preserve partners across hands. |
| 跑得快 | 3 | Medium | Pick a short deck and clarify forced responses. Check reconnect after a pass. |
| 升级 | 4 | High | Pick a deck count and trump rules. Keep the buried cards private. |
| Hearts | 4 | Medium | Choose passing direction and moon scoring. Rejoin during a simultaneous pass. |
| Spades | 4 | Medium | Decide on nil bids and bags. Preserve team bids and tricks. |

Keep Crazy Eights as a familiar comparison and try 斗地主 if groups regularly
have three players. Defer the partnership games until people ask for longer
sessions. For Board Games, test 黑白棋 first for short two-player rematches.
Compare 西洋跳棋 for forced captures, 斗兽棋 for learning ranks, 飞行棋 for family
groups and 围棋 for board size, scoring and teaching time.

## Poker decision

Keep Texas Hold’em out of the family collection. Consider a separate
adult product only if a regular group asks for it. Assume no sales,
redemption, transfer of chips outside the table, prizes or real money.
Apple treats wagering with nonredeemable chips as simulated gambling.
Frequency and region can affect the rating. Review the actual
[age rating definitions](https://developer.apple.com/help/app-store-connect/reference/app-information/age-ratings-values-and-definitions/)
and [questionnaire](https://developer.apple.com/help/app-store-connect/manage-app-information/set-an-app-age-rating/)
for the finished experience before proceeding. No rating has been assigned.
Defer Omaha until the team has evidence for Hold’em.

## Feedback still needed

After the [offline sessions](PhysicalAcceptance.md), ask which game
people would choose for a second round and why. Ask separately who would
pay to host, whether a free guest could join easily and what price or
practice limit would feel fair. Record requested features only when raised.
No playgroup feedback has been collected yet.

| Group size and languages | Game and minutes to first unaided turn | Rematch choice | Rule confusion | Guest experience and price | Spectators, separate tables or tournaments |
| --- | --- | --- | --- | --- | --- |
| Pending | — | — | — | — | — |
