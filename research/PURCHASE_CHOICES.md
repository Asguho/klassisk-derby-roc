# Which purchase should I make against rational rivals?

## The decision before buying

**Buy the horse first when waiting would leave you or a threatening rival with a substantially different path to winning.** Name the horse you would get instead, identify the next stable that could legally buy your first choice, and name its best alternative too. Count cash after its fee, its next interest bracket, any earlier manager with a chance to buy, and whether your rival could instead take a unique company or a decisive syndicate share. A horse is unique by name. The opportunity it provides may have good substitutes.

A rational opponent chooses the action that most improves **their own** probability of finishing richest. Denying the leader a good horse can spend your buying action while a third stable takes a more valuable share. Count only purchases your rival can finance and would prefer. In the three-player game, moving money away from one opponent is helpful when that opponent is the one you need to catch. Your position relative to the other one still matters.

**Against independently optimal opponents, a general first purchase remains unknown.** The project solves some actual final-management positions by backward induction, can measure how replacing one horse changes the race, and can estimate management choices against specified future policies. A rule that performed well against the existing computer policies can still have a different value against optimal rivals. The three forms of evidence address different parts of the purchasing decision.

**An exact denial purchase.** Immediately before a cancelled final race, you have 100,000 kr., a rival has 42,000 and the 50,000-kr. horse agency, and a third stable has 1,000 and both bonds. Cassiopeja is in the bank with one victory, marked at 20,000. If you pass, the agency owner buys her for 10,000 and ends on 102,000. Buy her at 20,000 first and your own estate still ends on 100,000. The rival's best remaining purchase leaves it on 99,500. The third stable ends at 83,500. All remaining managers choose rationally. This is a constructed final position whose complete opening history has not been verified. You win by buying the horse even though she never runs and earns you zero. This result is conditional on the bank-trading, face-valuation and final-settlement rules. [Exact search and alternatives](PURCHASE_RIVALS.md)

## Which horses are worth securing?

This comparison asks what you lose if the rival gets your target and you get your fallback. Both horses enter the same three-runner field. Keep the same third horse, movement order of the stables, and starting fields, and swap ownership of the two named horses and the corresponding runner in each stable's movement slot. For each pair average equally across three possible same-age third horses and six starting orders. No star, handicap, forced sales, or change in lineup. These probabilities measure **winning the race**. The corresponding ten-race purchase also changes the cost, race entries, subsequent appreciation, chance-card exposure and public purchases.

| Target and fallback | If you get the target | If the rival gets it | Difference |
|---|---:|---:|---:|
| Figaro vs Caruso, both 2,000 kr. | 43.50% | 29.70% | +13.80 pp |
| Rusch vs Comet, both 4,000 kr. | 36.67% | 35.45% | +1.22 pp |
| Rose Room vs Solitude, both 5,000 kr. | 38.70% | 37.87% | +0.83 pp |
| Rose Room vs Avalon, both 5,000 kr. | 43.42% | 24.40% | +19.02 pp |
| Rose Room vs Whispering, both 5,000 kr. | 43.86% | 23.28% | +20.57 pp |
| Aldebaran vs Rigel, both 15,000 kr. | 37.55% | 37.89% | −0.34 pp |

The age-two comparison uses exact physical-deck outcome counts. Other ages use 16,384 Roc races per ordered field, 294,912 trials per comparison across 18 fields. The same trials contribute to both columns. Each race contributes −1, 0 or 1 to the aggregate contrast after reindexing opposite assignments. With independent pseudorandom trials and a union bound over the 30 older-horse comparisons, the simultaneous 95% sampling radius is 0.69 points. The range of individual **point estimates** for Rose Room versus Solitude was −0.27 to +1.98 points across positions. No universal strict ordering follows. Solitude's presence helps if she is still available when you next act. Two intervening buyers can take both horses. [Per-pair comparisons](../benchmarks/purchase-substitutes.csv) · [Independent aggregation](../benchmarks/purchase_substitutes.py) · [Roc race input and assumptions](HORSE_COMPARISON.md)

Apply this to the race-three picture. Caruso and Rusch already cover the next mixed-age race and the three-year-old Trial in race six. Race eight is restricted to four-year-olds and pays 40,000 kr. for first. If opponents are collecting four-year-olds and only one of Rose Room or Solitude will survive to your turn, compare buying now with acting later. Urgency rises when **neither** is likely to survive. An unproven maiden cannot enter the 100,000-kr. race ten. Check a horse's wins at the moment of purchase as well as its age.

## How to choose a company

In the bank-trading model a company retains its face value at settlement. The price ties up cash and the purchase uses your buying action. Compare the income, interest on any financing, and opportunities foregone. For a mid-game buyer the return need not repay the entire face price in fees before a company can be a good investment.

| Purchase | Condition that makes it worth considering |
|---|---|
| **Jockey-tjenesten · 2,000 kr.** | Look for actual star assignments on horses likely to earn large prizes. The 20% commission follows the awarded prize. A rival star winning the 40,000-kr. Grand Prix sends 8,000 kr. to the service in the selected prize-deduction profile. Owning the service assigns no rider. |
| **Galopstald · 6,000 kr.** | A large population of owned horses, several races left, and rival buyers who can afford it. Chance 19 charges 2,000 per owned horse. The owner's own bill cancels, while all solvent rival stables pay it. |
| **Galopforsikringen · 10,000 kr.** | Chance 9 charges 2,000 per owned horse regardless of who bought race cover. Add 500 premiums from other insured stables, then deduct the insurer's claim costs. Under the historical reinsurance profile these are 2,000 per insured lameness and 400 per insured sick horse. |
| **Trænertjenesten · 10,000 kr.** | Chance 28 charges 3,000 per owned horse. Look for horse-heavy rivals and enough cash after purchase. Against an otherwise bank-owned company, that single card improves the owner's cash by 3,000 times the total horse count across solvent stables, including the fee the owner avoids. |
| **Den private bank · 25,000 kr.** | Total the interest due on **rival** debts each race. Debts of 12,000 and 8,000 currently produce 1,500 + 1,000 kr. per charge. Rivals can repay. You must be debt-free and retaining the bank restricts emergency borrowing in this model. |
| **Hesteagenturet · 50,000 kr.** | Look for valuable bank horses you can buy later at half their current marked value. A 20,000-kr. horse acquired for 10,000 adds 10,000 in marked net wealth immediately if the money is available. The agency and the horse require separate purchase opportunities. Card 18 also has its own forced acquisition terms. |

**When the private bank and the small bond are both available**, they each cost 25,000 kr. The bond pays 2,500 per scheduled coupon. Compare that with the interest the other two stables would actually pay you on that date. With rival debts of 12,000 and 8,000, the bank ties the coupon at current balances. In the photographed position the two rivals appear to owe 0 and 8,000, giving only 1,000 on the same comparison, and your own debt bars a bank purchase. Repeated charges, company cards and opponents who repay change the result.

For the pictured reconstruction the three stables own seven horses, two of them yours. One stable-fee draw from solvent stables would pay you 10,000 from rivals and save your own 4,000 if you owned Galopstald. For the trainer the figures are 15,000 and 6,000. These are per draw. A race can end before either card is seen. Cards 3 and 6 can respectively charge or credit the drawing player 10,000 per company. Liquidity, the number of future draws, and which stable draws them affect the choice. [Settlement mechanics and edition confidence](ECONOMY.md) · [Management comparison](SIMPLE_MANAGEMENT.md)

## What is the star worth?

A classic star jockey is a separate 5,000-kr. purchase. The model supplies five markers and permits one per stable. With three players, buying one **cannot exhaust the supply for a rival**. Buy to improve a horse you will actually enter. Assign the star to one horse per race. It offers a choice on Galop 15 and prevents the stretch disqualification from card 18. Its mounted horse can still go lame. The model excludes a held jockey from final wealth. A horse or company purchased at its bank mark normally remains an asset at settlement.

**What the star actually bought on the track.** With no other star in the field, moving Tristan, Rigoletto and Caruso in that order, assigning Caruso the rider took his race-winning chance from 29.26% to 33.05% under the policy of always using the fall exception. Both values are exact for that lineup and deck model. In the race-six field Rusch / Comet / Vitesse, giving first-moving Rusch the star raised his sampled chance from 40.23% to 47.82% and expected gross prize by 1,607 kr. In race eight with Rose Room / Sweet Sue / Whispering, first-moving Rose Room rose from 50.19% to 58.52%, adding 2,807 kr. to expected gross prize. Reversing the fields reduced the respective probability improvements to 4.75 and 4.91 points. These measured contributions are conditional on entering these fields. If the commission leaves your stable as 20% of all starred prizes, its expected personal prize income actually falls by 1,498 kr. in the first Rusch example and 2,685 kr. in the Rose Room example. A victory can still change a horse's marked value and qualify it for race ten. [Paired assignments and exact Caruso calculation](PURCHASE_STAR.md)

If you own Jockey-tjenesten, commission on your own star-ridden horse returns to your stable in the prize-deduction model. Before spending another 5,000, compare the star's extra chance of a better placing with the benefit of obtaining a four-year-old you can field in the Grand Prix. Buying the rider shortly before a rich race can be attractive, especially if other useful horses are already secured. Retaining the star through final scoring costs the opportunity to sell it earlier. The Swedish publisher explicitly permits retaining and selling the rider. Its 5,000-kr. price and exclusion at final scoring have historical support, while the precise 2023 Danish funding of the commission and qualifying placings still need primary confirmation. [Source notes](PURCHASE_SOURCE_NOTES.md)

## Your race-three stable

**For the pictured stable**, you own Caruso, Rusch and Jockey-tjenesten, have zero shares and owe 12,000. The displayed 3,800 kr. is the balance during insurance; purchases come at the next management phase, after race three settles. Check the actual balances then. If still at 3,800/12,000, borrowing the next 6,000 gives you 9,800 and raises interest from 1,500 to 2,000 per charge. A 5,000-kr. horse or rider leaves 4,800. A 6,000-kr. share or Galopstald leaves 3,800. A 10,000-kr. trainer or insurer still requires another source of funds. Selling an asset and buying can be a different legal plan. Selling Rusch for 4,000 at his pictured mark is one way to afford a 6,000-kr. share without increasing debt, but it gives up your race-six entrant. In a turn used to borrow and buy, there is no remaining sale.

At the displayed 40,000 pot and share counts 0/1/0, a share purchase ties the current leader. If the game settled immediately with those holdings, the purchase would yield 20,000 gross versus zero before buying, or 14,000 net. That demonstrates why a rival might contest ownership. Seven races of pot changes, ordinary payouts and later purchases prevent using the 14,000 as a forecast. My initial shortlist is the share, a four-year-old if the good substitutes are about to disappear, and a fee company if horse ownership stays high. Cash and credit can move any of those below waiting or reducing debt. [Precise conditional share calculation](SIMPLE_TOTO.md)

**A second horse can buy control of whether a race runs.** With just one eligible runner in your stable, a rival who prefers cancellation can withhold theirs. With two eligible healthy horses and enough cash for both entries, you can supply the two required runners yourself. In race eight that means 3,000 kr. of entry fees. If nobody else registers you field the whole race, but card eliminations and race settlement still matter. In the pictured position no stable appears to own a four-year-old yet. A lone Rose Room purchase by itself cannot guarantee that the 40,000-kr. race goes ahead. In race six your Rusch and the rival's Orkan present a similar entry decision.

## When both rivals get to buy

In a reached race-two position, the first manager owned Tristan, had 10,000 kr. cash, owed 2,000, and faced a 20,000-kr. syndicate with no shares issued. The next rival owned Isolde and Caruso, and the third stable owned Figaro and Orkan. All three had different chances of winning if they bought the same asset. Eight possible opening purchases or passes were examined; each rival then chose for their own winning probability within their legal subset. Fresh simulations valued these replies through the entire tournament. Later decisions followed fixed policies. This estimates a restricted market response rather than the complete three-player equilibrium.

| Your first choice | Seat 0 win utility with responding buyers | If both rivals pass this market |
|---|---:|---:|
| Galopstald | 58.20% | 75.78% |
| Trænertjenesten | 58.07% | 77.47% |
| Rusch | 56.84% | 74.22–74.35% |
| Toto share | 55.99% | 71.74% |
| Rapid | 54.30% | 74.22% |
| Vitesse | 50.91% | 68.10% |
| Pass | 46.09% | 68.23% |
| Star jockey | 30.73% | 53.97% |

Each row used the same 768 fresh evaluation seeds. Galopstald was selected before this evaluation. Their estimated winning probabilities differ by only 0.13 percentage points. The evidence supports shortlisting both alongside Rusch. The expensive rider attached to a small stable produced the lowest win frequency here. In the model, the other stables could use their own transactions to build income and contest the syndicate. When the focal stable took Galopstald, both rivals bought shares in the fitted reply. When it took Rusch, the next rival bought Galopstald and the last rival took a share. Passing on a scarce company while denying a horse has its own cost.

The public decisions were estimated in separate sample blocks; every complete set of opponent policies admits other potential deviations. The eight candidate types omit transactions such as sales and alternative purchases. One all-stables-eliminated continuation during fitting and one in Rusch’s passive-rival holdout had unresolved settlement. The displayed range retains the latter. The 95% simultaneous interval for buying Galopstald versus passing was +2.29 to +21.76 percentage points, while trainer versus Galopstald ranged from −11.7 to +11.3 points. [Decision model, holdout and deviation audit](PURCHASE_REPLY_MARKET.md)
