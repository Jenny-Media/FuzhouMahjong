# 军棋 · Junqi

These untimed family rules use one battle table for five variants. Choose
the variant before anyone joins. The following describes the rules engine.
Physical device acceptance and distribution are tracked in the
[milestone log](../../../QA/PlayTogetherMilestone.md).

## Seating and visibility

Seat 0 starts the first round. On a fresh rematch, the next seat starts.
Turns follow seat order, wrapping to 0. In duels, seats 0 and 1 sit at
the bottom and top. In 四国军棋, seats 0, 1, 2 and 3 sit at the bottom,
left, top and right. Opposite seats are partners.

| Variant | Seats | Opening | Ranks visible during play |
| --- | ---: | --- | --- |
| 翻棋 | 2 | The host shuffles both armies together, face down on the 50 stations outside the camps. Each player has a fixed color. | Everyone sees the owner and rank of each piece as it is turned over. |
| 暗棋 | 2 | Each player privately deploys an army. | Each player sees their own ranks. |
| 明棋 | 2 | Each player privately deploys an army. | Once both players confirm, all ranks are public. |
| 四暗 | 4 | All four players privately deploy. | Each player sees their own ranks. Partners' ranks stay hidden. |
| 双明 | 4 | All four players privately deploy. | Once all four confirm, partners see each other's ranks. |

In 翻棋 spend a turn either revealing any face-down piece or moving an
already revealed piece of your own color. A covered piece blocks movement
and cannot be attacked. The hidden owner and rank become public together.
For example, the first player can reveal their commander, the second
player can reveal their own flag next to it, and the commander can capture
the flag on the third turn.

In the other variants, the starting seat deploys first. Each player can
shuffle their own layout or swap two pieces and confirm the full army.
All drafts and swaps stay on the player's device. Until every deployment
is confirmed, each player sees only their own ranks. Other players can
see which armies have been submitted. Deployment never consumes a play
turn. The first player to deploy also makes the first move.

## Deployment

Each army occupies 25 stations on its own six rows. Leave the five camps
empty. Put the flag in one of the two rear headquarters, the mines in
the back two rows, and the bombs behind the front row.

| Piece | Count | Combat strength |
| --- | ---: | --- |
| 司令 · Commander | 1 | 9 |
| 军长 · Army | 1 | 8 |
| 师长 · Division | 2 | 7 |
| 旅长 · Brigade | 2 | 6 |
| 团长 · Regiment | 2 | 5 |
| 营长 · Battalion | 2 | 4 |
| 连长 · Company | 3 | 3 |
| 排长 · Platoon | 3 | 2 |
| 工兵 · Engineer | 3 | 1 |
| 炸弹 · Bomb | 2 | Special attack |
| 地雷 · Mine | 3 | Immobile |
| 军旗 · Flag | 1 | Immobile |

## Roads, railways and combat

- Move one connection along a road, including a diagonal road to or from
  a camp. An occupied camp is safe. A piece inside headquarters stays
  there for the rest of the game, including in 翻棋.
- A mobile piece can travel any clear distance along one straight rail.
  Engineers may turn at rail junctions. On an empty duel board, using
  zero-based row-major indices, a platoon can travel from 50 to 5 on
  the left rail. An engineer can also turn at 5 and continue to 9.
- Stop upon reaching a piece. You can attack an exposed enemy on the
  last station of a legal route. You cannot cross a blocker, attack a
  partner, or pass through an occupied camp. Duels have three crossings.
  Four-player games have three rail entrances per arm into a central
  three-by-three rail grid.
- The stronger rank survives on the contested square. Equal ranks remove
  both pieces. For example, a company defeats a platoon and loses to a
  battalion. The attacker always leaves the starting square.
- An engineer disarms a mine and takes its square. A bomb and a mine
  remove one another. Any other attacker loses against a mine. In combat
  with a mobile rank a bomb removes both pieces.
- Capture of a flag takes precedence over the bomb rule. Any moving
  attacker, including a bomb, can capture it and occupy the flag's square.
  Mines elsewhere do not have to be cleared. Losing a commander publicly
  reveals that army's flag in every variant with private deployment.
  In 翻棋 a covered flag stays covered until flipped.

## End of a game

The first flag capture ends the game for everyone. A player can resign
on their own turn, including during deployment. If the next player has
no legal action their side loses. In a four-person game a win belongs
to both partners. There is no individual elimination phase. Draw after
120 play turns per seat, counting flips, with a win taking priority on
the last turn.

## Host, replay and tests

Only the host stores `JunqiGame`, including its shuffled deck, confirmed
deployments and moves. Send a `JunqiView` for the recipient's actual game
seat. A spectator view uses `nil` and contains only public information.
A waiting room can withhold the entire position. The host resolves
battles and announces the result without sending private casualty ranks.
Computer decisions use the acting seat's projection. Reconnecting players
get the same projection as a continuously connected player.

Move zero is the opening after deployment. The replay contains the
viewer's permitted opening and public events. A flag revealed on turn 8
is still hidden from opponents on turn 7, even after the game ends.
Finished games keep the same visibility rules. Hidden ranks have no
persistent identifier in guest data.

Run `swift test` in this directory. Fixtures cover legal full games in
all five variants, a three-turn 翻棋 win, a 13-turn 暗棋 and 明棋 win,
movement and combat, team visibility, hidden alternatives with identical
guest data, save validation, public replay and the turn limit. These
package tests use in-memory game states without network discovery.
