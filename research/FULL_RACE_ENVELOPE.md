# Exact winning utility before a complete tenth race

**Seat 2 wins with probability one** from the three economic positions below, under the recorded rules profile, for every ordering of both freshly shuffled decks and every legal choice after registration. The race has two entrants, both start at field zero, neither outcome nor ending round is fixed, and all three players may bet and buy insurance. The primary terminal utility is exactly **(0,0,1)**. The certificate leaves expected final wealth, optimal secondary choices and opening-state reachability open.

| Unmarked gross | Initial cash in seats 0, 1, 2 | Initial Toto | Lower bound on seat 2 wealth | Upper bound on either rival | Guaranteed winning margin | Minimum racer cash less debt at any time |
|---|---|---:|---:|---:|---:|---:|
| 0–20 | 170,000 / 170,000 / 120,000 | 400,000 | 416,900 | 414,500 | 2,400 | −84,800 |
| 0–20 | 340,000 / 340,000 / 480,000 | 400,000 | 596,900 | 584,500 | 12,400 | 200 |
| 0–100 | 170,000 / 170,000 / 570,000 | 400,000 | 641,900 | 638,500 | 3,400 | −84,800 |

All monetary quantities are Danish kroner. The first row allows emergency borrowing and proves no player needs liquidation or can go bankrupt. In the second row, every mandatory obligation can be met using cash alone, even when a player chose to take a voluntary loan. The pot is the specified observed state of this conditional subgame. No average pot or universal target value is assumed.

## Starting grid and assumptions

Seat 0 registers Figaro (white), seat 1 Rigoletto (yellow), and seat 2 no horse. The two entrants have one previous win, an eligible age and a 4,000 valuation. The nine prior winners for purposes of valuation are Figaro, Tristan, Rigoletto, Vitesse, Caruso, Rapid, Orkan, Sweet Sue and Solitude. Each independently satisfies the corresponding programme's eligibility requirement and matches the photographed Toto color row for that race. That check certifies compatible win counts. The purchases, cash flows, prizes and surviving pot needed to reach this exact state from the opening remain unproved.

Seats 0 and 1 each own their entrant and one jockey. Seat 2 holds all six companies, both bonds and all ten shares. Every other horse and jockey belongs to the bank. All three players start debt-free with no insurance active. The point of evaluation follows registration and precedes entry fees, jockey assignment, betting, insurance, moves and draws. Ownership and starting turn are public. Both owners can use or withhold their jockey and later exercise any resulting star-jockey exception.

The legal market uses the historical bank-only profile, reinsured claims, interest after abandonment, current horse valuations, net debt, and the full terminal distribution to the largest shareholder. The final as-laid Toto row covers blue and black. Every possible winner here is white or yellow. The first two proofs cover gross multipliers in **[0,20]** on an unmarked or missing runner-up. The third covers **[0,100]**, the full numeric range supported by the CLI. The multiplier can depend on the finish. All six printed values are also covered. The ceilings are sensitivity assumptions for the unprinted case. The official action information structure would not affect this primary conclusion while every continuation is a win for the same seat. [Rule evidence](RULES.md) · [Game profile](GAMEPLAY.md)

## Finite play and red-card multiplicity

Every landing in this profile advances a strictly positive distance. On card 10 at a field, the repeat distance is the positive movement that landed the horse there. Card 16 advances only if the target is ahead; otherwise the turn ends without a landing. All programme entries are positive. A horse can therefore land on each of its six red spaces at most once. At most 12 red cards are drawn from 30 fresh physical cards, so used red cards never reach the front again. For example, there is at most one half-cash charge and one cash-match grant even if every card grants the worst possible effect for seat 2.

Blue card 17 always rejoins the bottom in the same resolution in which it is drawn. It is never held. At most 19 other physical blue cards can precede it. Each draw ahead removes one of them, and any returns or released held cards join behind it. Consequently every 20 consecutive blue draws include 17. In both field and finishing contexts its effect moves the current runner forward by at least one field or finishes the race. Total distance travelled by the two age-two runners cannot exceed 64, so 1,300 blue draws would require 65 such positive movements and are impossible.

An infinite sequence of turns after a last blue draw is also impossible. A trailing or last remaining active horse cannot wait for another horse strictly behind it. Fall and following waits release upon a landing or elimination which removes this strict inequality. Any pending one-turn skip clears at its next turn. With a live runner, continued play therefore either makes a positive landing, eliminates a horse, finishes or requires another blue draw. There can be only finitely many positive landings and at most two eliminations. Each card-dependent choice and payment resolves in finitely many steps. This proves eventual termination for both jockey assignments and all star decisions. No arbitrary round cutoff enters the certificate. [Race transitions](../engine/Race.roc) · [Galop effects](../engine/Galop.roc) · [Deck](../engine/Deck.roc)

## Available money on all paths

A given active seat owns at most seven horses at once. It starts with one and can buy at most three on cards 10–12, one each on 5 and 13, and one free on 14. Agency acquisition on 18 goes to seat 2. Neither active seat owns companies, shares or bonds, and these cannot be bought from their passive owner. The highest horse quote in the initial inventory is 15,000. The only valuation change occurs after the finish, after the last trade.

The following intentionally overcounts payments that may be mutually exclusive. Each active seat's ordinary cash costs over the entire race, excluding card 2 and loan principal, are bounded by **163,800**. Entry, insurance and betting cost at most 4,300. Purchases on 10–12, 5 and 13 cost at most 45,000, 7,500 and 15,000. Cards 1 and 8 cost at most 30,000 together. Cards 9, 19 and 28 cost at most seven times 7,000 or 49,000. Only two distinct tip colors can match participating horses, costing at most 2,000. The maximum loan interest is 11,000. An ordinary purchase could buy a jockey instead, at a price below the horse bound. Cards 3 and 4 collect nothing from these seats here.

Let initial active cash be C and let B = 163,800. Cash minus debt changes by zero on a loan or a repayment. Before a possible card 2 the lower bound is C−B, which is positive for the two tabulated positions. Thus no emergency borrowing can precede the half-cash charge. At that time at most four optional one-step loans could have been taken on cards 10–12 and 25, so debt is at most 12,000.

Just before the charge write cash as C plus receipts less expenses plus debt. The charge is at most half that amount. After paying it, at least half the earlier receipts remain, half the initial cash remains, and at worst half the pre-charge loan has been lost to tax. Charging all expenses before or after this event at their full amount gives the prefix bound **C/2 − B − 6,000** on cash minus debt. Future loans and repayments still preserve this quantity. Because the active seats do not own the private bank, any mandatory payment leaving cash minus debt at least −100,000 can be funded on the credit ladder, whose last rung is 100,000. This also justifies the bound before any purported first funding failure.

Seat 2 cannot draw. Its worst cash outflows, apart from card 2, total **28,600**. They comprise the global 10,000 charge on card 1, a personal stake up to 1,800, one 10,000 agency purchase, up to two lameness surcharges of 2,000 each, and a sickness surcharge at most 2,800 on seven insured horses. An insurance premium to its own company and any fee from a horse it acquires to its own companies have zero net effect. Its cash balance stays at least half of starting cash less 28,600 without using any Toto or prize proceeds. In particular it never needs to sell a certificate or borrow while owning the private bank.

## Terminal wealth for every player choice

At gross ceiling 20 the two contestants' terminal upper bound is initial cash plus **244,500**. This can be checked by summing the following allowances.

| Source | Upper change in a contestant's wealth |
|---|---:|
| Existing horse and value realizable on selling the jockey | 9,000 |
| Winner’s horse-value increase | 2,000 |
| Half-price discount on 5 | 7,500 |
| Free three-year-old or 3,000 fallback on 14 | 6,000 |
| Agency purchase on 18, allowing the full receipt as profit | 10,000 |
| Cash matching on 15 and grant on 16 | 30,000 |
| Single sickness claim and one possible lame owned runner | 24,000 |
| First prize, ordinary wager and one winning tip | 156,000 |

Full-price trades, subsequent sales, loans and repayments cannot increase marked net wealth by themselves. Existing and newly purchased jockeys can be carried at resale value throughout this upper bound, even when the final score excludes them. Returns from abandoned bets and tips only restore stakes. Multiple held colors cannot both win. The assumed stake and odds limits give 36,000 in gross personal winnings and 20,000 on the one matching tip. The remaining Chance cards either incur costs, rearrange existing wealth or pay dividends to seat 2. The scoring upper bound counts all grants and winnings together even if they cannot coincide. [All thirty red cards](CHANCE.md) · [Payout ledger](../engine/Ledger.roc)

Seat 2 retains company face values totalling 103,000, bonds of 75,000, and coupons of 7,500. Its ten shares capture the entire pre-existing pot by or at final liquidation. A whole-pot dividend before card 2 may itself be taxed at one half, so the lower bound protects only half of **starting cash plus starting pot**. A later dividend leaves at least as much. Rounding cannot divert money to anyone else as the residual goes to the same sole holder. Ignoring the value of its possible newly acquired horse, entry proceeds to its companies, and all optional winnings only lowers its bound. Hence seat 2 finishes with at least (initial cash + initial pot)/2 − 28,600 + 185,500. The margins in the opening table are strictly positive, including after an abandoned race. Tied-winning utility never applies.

## Full CLI multiplier range

The upper bound for either contestant increases by at most 2,800 kr. per additional unit of gross odds. Even a player holding every permitted ordinary marker and the single winning tip has at most 1,800 + 1,000 staked on the winner. For an unprinted ceiling M, use max(20,M) to preserve the six authoritative printed multipliers. Raising M from 20 to 100 adds 224,000 to the upper bound. Entry affordability, pre-payout credit requirements, dividends and the passive lower bound remain valid because the prescribed Toto colors cannot win.

With 170,000 in each racing seat and a 400,000 pot, the certificate needs seat 2's initial cash C₂ to satisfy floor((C₂+400,000)/2) + 156,900 > 638,500. The first whole-krone value certified is **563,202**. The first multiple of 100 certified is **563,300**. These are thresholds for this conservative proof. A lower cash balance could still be sufficient in the game. The third witness chooses 570,000 and certifies a 3,400 margin. No ruling on an arbitrarily large unprinted multiplier or opening-state reachability is implied.

## Reproduction

Run `scripts/roc test src/ModuleTests.roc` and `scripts/roc run src/EnvelopeStudy.roc 512`. The first checks the inventory, scheduling, exact integer inequalities, all 101 CLI ceilings and refusal when the lower bound only ties. The second sends 512 seeded races per position through the normal integrated entry, betting, race and settlement code, varying the two gross-odds endpoints and whether stables opt into wagers, insurance and jockey assignments. These paths check the certificate against the engine. The analytical bounds, rather than their success rate, establish primary utility for every continuation. [Certificate](../src/FullRaceEnvelope.roc) · [Regression driver](../src/EnvelopeStudy.roc) · [Recorded results](../benchmarks/full-race-envelope.csv)
