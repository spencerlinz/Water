import Foundation

/// Why someone was paid, for the line that pops up over their money.
enum MoneyReason: UInt8, CaseIterable {
    case kill, plant, detonation, defuse, roundWon, roundLost, knock, squadWipe, areaTaken
    /// Banknotes picked up in a battle royale.
    case cash
    /// One of the map's own people brought down.
    case local
    /// Mech Royale: out of one hex and into the next (`HexGame.swift`).
    case hexSurvived
    /// Zombie mode (`Zombies.swift`): one of the dead put down, and a wave lived through.
    case zombie, waveSurvived
    /// Mech Killstreak (`MechKillstreak.swift`): an enemy mech wrecked by the squad, and the wrecker's own on top, more
    /// for each since they last died.
    case squadKill, streakKill
    /// Downpour (`Downpour.swift`): their own pay for going down, toward what got them (a launcher for a mech, say).
    case fallen

    var text: String {
        switch self {
        case .kill: return "KILL"
        case .plant: return "CHARGE PLANTED"
        case .detonation: return "CHARGE WENT OFF"
        case .defuse: return "CHARGE DEFUSED"
        case .roundWon: return "ROUND WON"
        case .roundLost: return "ROUND LOST"
        case .knock: return "KNOCKED DOWN"
        case .squadWipe: return "SQUAD WIPED"
        case .areaTaken: return "AREA TAKEN"
        case .cash: return "CASH"
        case .local: return "LOCAL DOWN"
        case .hexSurvived: return "HEX SURVIVED"
        case .zombie: return "ZOMBIE DOWN"
        case .waveSurvived: return "WAVE SURVIVED"
        case .squadKill: return "SQUAD KILL"
        case .streakKill: return "KILL STREAK"
        case .fallen: return "FOR THE NEXT ONE"
        }
    }
}

struct MoneyToast: Equatable {
    var amount: Int
    var reason: MoneyReason
    var age: Float = 0
}

extension Game {
    static let startingMoney = 800
    static let maxMoney = 30000
    /// The most anyone can hold in this match: more in Mech Royale, where a hex survived pays $20,000.
    var moneyCap: Int { mechRoyale || downpourMode ? HexRules.maxMoney : Game.maxMoney }
    /// Whether this is Mech Royale (and not zombies, killstreak or the battle royale).
    var mechRoyale: Bool { royale?.hexes != nil }
    /// What a kill, a knock or a wiped squad pays in the mode being played.
    func royalePay(_ base: Int) -> Int { mechRoyale ? base * HexRules.killScale : base }
    /// Rounds a team must lose in a row for the underdog bonus, where the host has it on.
    static let underdogStreak = 3

    /// Planting pays when it happens, and pays the planter again if the charge goes off, even if they died meanwhile.
    static let plantReward = 500
    static let detonationReward = 500
    static let detonationTeamReward = 250
    static let defuseReward = 1000
    static let defuseTeamReward = 250
    static let roundWinReward = 3250

    /// Losing pays more each round in a row, so a team that's behind can still buy.
    static func roundLossReward(streak: Int) -> Int {
        Swift.min(1400 + 500 * (Swift.max(streak, 1) - 1), 3400)
    }

    static let moneyToastTime: Float = 2.4
    private static let maxMoneyToasts = 5

    /// All money earned goes through here. Spending doesn't.
    func pay(_ s: Soldier, _ amount: Int, _ reason: MoneyReason) {
        // With the underdog bonus their own money is put by, and what they earn joins it there.
        let have = s.bank ?? s.money
        let earned = Swift.min(amount, moneyCap - have)
        guard earned > 0 else { return }
        if s.bank != nil { s.bank = have + earned } else { s.money += earned }
        if s === player { addMoneyToast(earned, reason) }
        // Only a person on another Mac needs telling. A bot's pay would just crowd the host's events in a big game.
        if s.remoteControlled {
            onNetEvent?(.money(soldier: UInt8(s.id), amount: UInt16(clamping: earned), reason: reason.rawValue))
        }
    }

    func addMoneyToast(_ amount: Int, _ reason: MoneyReason) {
        moneyToasts.append(MoneyToast(amount: amount, reason: reason))
        if moneyToasts.count > Game.maxMoneyToasts { moneyToasts.removeFirst() }
    }

    func ageMoneyToasts(dt: Float) {
        for i in moneyToasts.indices { moneyToasts[i].age += dt }
        moneyToasts.removeAll { $0.age >= Game.moneyToastTime }
    }

    /// Everyone on a team but one gets the smaller share, and that one the larger.
    func payObjective(_ team: Team, hero: Soldier?, heroAmount: Int, teamAmount: Int, _ reason: MoneyReason) {
        for s in soldiers where s.team == team {
            pay(s, s === hero ? heroAmount : teamAmount, reason)
        }
    }
}
