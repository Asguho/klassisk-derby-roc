app [main!] { pf: platform "https://github.com/roc-lang/basic-cli/releases/download/0.28.1/7brgwR8YUqfeGrkdfF1V4GPPN7DnP7ftqub9KcrTEZtr.tar.zst", engine: "../engine/main.roc", bi: "../bi/main.roc" }
import pf.OsStr
import pf.Stdout
import engine.FinanceSearch
import InvestmentStudy

# Test the ownership-only rule on an independent grid with the same two
# possible race outcomes as InvestmentStudy. Every action value comes from
# its complete Roc one-transaction search through terminal settlement.
row : InvestmentStudy.Scenario -> Try(Str, Str)
row = |q| {
    result = InvestmentStudy.study(q, True)?
    control = if q.own <= q.rival and q.own + 1 >= q.rival {
        "buy Toto"
    } else if q.own >= q.rival + 2 {
        "sell Toto"
    } else {
        "buy bond 50000"
    }
    picked = result.alternatives.find_first(|r| r.action == control).map_err(|_| "illegal choice")?
    # Current pot is a lower bound in this terminal suffix with no more red draws.
    # A persistent minority's next share then pays at least 11,000 in every
    # finish, covering price plus the foregone bond coupon.
    guarded = if q.own + 1 < q.rival and q.pot >= 110000 {
        result.share
    } else {
        picked
    }
    # Every other asset/loan is weakly inferior to the large bond in both
    # finishes; inspect ties in a fixed order independent of win utilities.
    var $wealth = result.pass
    for label in ["buy bond 50000", "buy Toto", "sell Toto"] {
        match result.alternatives.find_first(|a| a.action == label) {
            Ok(a) if a.answer.v.wlo.p0 > $wealth.answer.v.wlo.p0 => {
                $wealth = a
            }
            _ => {}
        }
    }
    values = |r| "${r.action},${InvestmentStudy.fraction(r.answer.v.lo.p0, FinanceSearch.grid)},${InvestmentStudy.fraction(r.answer.v.wlo.p0, FinanceSearch.grid)}"
    Ok("${q.own.to_str()},${q.rival.to_str()},${q.pot.to_str()},${q.cash.to_str()},${q.other_cash.to_str()},${values(result.pass)},${values(result.best)},${values(picked)},${values(guarded)},${values($wealth)}")
}

main! : List(OsStr) => Try({}, _)
main! = |args| {
    match args.map(OsStr.display) {
        [design] => {
            (profiles, pots) = match design {
                "grid" => ([(50000.I64, 0.I64), (68000, 35000), (86000, 75000), (125000, 100000), (180000, 45000)], [0.I64, 9800, 40000, 105500, 250000])
                "challenge" => ([(51200.I64, 12100.I64), (74500, 29300), (98100, 64200), (160300, 88300), (130100, 198700)], [8700.I64, 23700, 84100, 116200, 310800])
                _ => return Err(ExpectedDesign)
            }
            Stdout.line!("own,rival,pot,cash,rival_cash,pass_action,pass_win,pass_mean,best_action,best_win,best_mean,rule_action,rule_win,rule_mean,guard_action,guard_win,guard_mean,wealth_action,wealth_win,wealth_mean")?
            for (cash, other_cash) in profiles {
                for pot in pots {
                    for own in 0.I64.to(9) {
                        for rival in 0.I64.to(9 - own) {
                            line = row({cash, other_cash, pot, own, rival}) ?? return Err(StudyFailed)
                            Stdout.line!(line)?
                        }
                    }
                }
            }
            Ok({})
        }
        _ => Err(ExpectedDesign)
    }
}
