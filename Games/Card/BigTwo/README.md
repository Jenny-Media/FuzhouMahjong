# 大老二 · Big Two

Four players use one standard 52-card deck. These untimed family rules
apply to practice and nearby tables. The host deals 13 cards to each
player, one at a time in seat order. The player with 3♦ opens every hand.
Their first play must contain 3♦. Turns advance from seat 0 to 1, 2 and 3,
then back to 0. There is no draw pile.

## Card order and combinations

Ranks ascend from 3 through 10, J, Q, K, A and 2. Suits ascend in the
order ♦, ♣, ♥, ♠. For example, 2♦ beats A♠ and 2♠ is the highest single.
The order in which a player taps cards has no effect.

| Play | Requirements | Tie breaker, strongest first |
| --- | --- | --- |
| Single | One card | Rank, then suit |
| Pair | Two cards of equal rank | Rank, then highest suit |
| Triple | Three cards of equal rank | Rank |
| Straight | Five consecutive ranks, 3–7 through 10–A | Highest card, including suit |
| Flush | Five cards of one suit | Ranks in descending order, then suit |
| Full house | A triple plus a pair | Triple rank |
| Four of a kind | Four cards of one rank plus one other card | Rank of the four |
| Straight flush | A straight all in one suit | Highest card, including suit |

Play the same number of cards as the current lead and beat it. The five-card
combinations increase in strength from straight to straight flush in the
order above. A flush beats any straight. Twos never form part of a straight.
An ace only counts high. A full house with three 9s beats one with three 8s
even if the latter includes two 2s. A four-card play is never legal.

## Passing and scoring

A player following a lead can pass even with a legal play available. If
another player beats that lead, the passing player can return on their next
turn. After three consecutive passes, the last player to put down cards
starts a fresh trick with any legal combination. A fresh leader must play.

The first player to empty their hand wins immediately. Everyone else loses
points based on how many cards they have left. The winner gains the sum of
those losses.

| Remaining | Points lost |
| --- | --- |
| 1–7 | The number of cards |
| 8–12 | Twice the number of cards |
| 13 | 39 |

With 7, 8 and 13 cards left, the losers score −7, −16 and −39. The winner
scores +62. Points carry over when the same group plays another hand.
Reconnecting retains the totals. Releasing a seat or replacing a player
resets the series for everyone, preserving any hand in progress. A completed
hand's results remain on screen until the new group starts.
Each rematch shuffles a fresh deck, clears the trick and uses the same
rules. Scores have no cash value.

## Private hands and recovery

Keep `BigTwoGame` on the host. A save contains all remaining hands, public
plays, passes, the opening seat and the scores at the start of this hand.
Restoration replays public actions, checks the deal and derives turn,
trick and scoring from that record.

Send only `game.view(for: seat)` to each player. A `BigTwoView` contains
that player's remaining cards, public moves and counts, and score data.
Spectators and unrecognized seats get an empty hand. No view contains
the original deal or the shuffle seed. The host determines the acting
seat from the room reservation. Local sorting and selection stay on
the player's device. Rejoining with the same seat returns the same cards,
even if other players have since moved.

Computer players use only the active seat's view. They lead with the
longest legal combination, breaking ties in favor of weaker plays. They
answer with the weakest legal play or pass if unable to beat the lead.

Run `swift test` in this package. Use seeded deals only in tests. The
fixtures cover full hands, private wire views, invalid actions, hand
recovery, scoring and rematches. Device discovery, QR and code invitations,
lock and unlock, and offline group acceptance need separate app checks.
