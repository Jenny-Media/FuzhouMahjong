# CardKit

CardKit deals cards, keeps private hands separate from public piles and draws
playing cards in SwiftUI. The game module defines combinations, whose turn it
is, comparison order and scores. The raw values of ranks and suits are stable
identifiers.

## Deal on the host

```swift
import CardKit

let deck = CardDeck<PlayingCard>.standard.shuffled()
var deal = try deck.deal(players: 4, cardsEach: 13)
let viewer = deal.view(for: 1)
```

The deck deals one card per seat, starting at zero, and leaves unused cards
in the stock. For fixed test data use `shuffled(seed: 2026)` or supply an
ordered array to `CardDeck(...)`. Production uses the system shuffle.

A single deck has 52 distinct cards. To combine decks or repeat other faces,
use `CardDeck(faces: PlayingCard.standardDeck + PlayingCard.standardDeck)`.
Each physical copy receives a distinct ID before shuffling. A custom card
type can also supply its own stable identity. Deals reject duplicate cards.

## Keep hands private

Only the host saves the full `CardDeal`. Resolve each connection to its
reserved seat and send only `deal.view(for: seat)`, including after a
reconnect. A player receives their own cards, every seat's remaining count,
the stock count and the public piles. A nil or out-of-range seat receives
no private cards. For a waiting member the room may withhold the entire
table view.

After the game validates a move, `deal.play(cards, from: seat)` checks
ownership before publishing a pile in the requested order. A draw takes
cards from the front of the stock and adds them to one private hand. A
failed play or draw leaves the deal intact.

## Arrange a hand on one device

Create `CardHand(viewer.hand)` for a new deal. Within the same deal, pass
each fresh snapshot's hand to `update(_:)`. Cards still held retain their
local order and selection. New draws appear at the end. Use `toggle(_:)`,
`move(from:to:)` and `sort(by:)` on that device. The move destination is
the desired final index. Send `selected` only when the player confirms
their move. Replace the local hand when the deal or viewer changes.

`CardFace` takes a playing card, a localized spoken name and a selection flag.
It uses the suit shape and a checkmark in addition to color. `CardBack` takes
only a localized label for a hidden card. Both fit a 5 by 7 rectangle.

## Verification

Run `swift test` in this directory. The tests cover fixed deals, repeated
faces, invalid requests, restored ownership, serialized hand visibility
and local sorting across a reconnect. Check card layout and VoiceOver
in the consuming app.
