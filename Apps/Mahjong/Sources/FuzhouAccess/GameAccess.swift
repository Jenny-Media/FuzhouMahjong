import Foundation
#if DEBUG
@_spi(Testing) import PlayTogetherAccess
import StoreKit
#else
import PlayTogetherAccess
#endif

public typealias GameAccess = PlayAccess<MahjongPolicy>

public extension GameAccess {
    var remainingSoloHands: Int { remainingPractice }
    var canBeginSoloHand: Bool { canBeginPractice }
    func soloSave(key: String) -> SoloSave? { archive.saves[key] }

    func beginSoloHand(key: String, match: Data) -> Bool {
        beginPractice(key: key, save: SoloSave(match: match))
    }

    func saveSolo(key: String, match: Data, rackOrder: [Int]?) {
        guard var save = archive.saves[key] else { return }
        save.match = match
        save.rackOrder = rackOrder
        savePractice(key: key, save: save)
    }

    func removeSoloSave(key: String) {
        var saves = archive.saves
        saves.removeValue(forKey: key)
        replaceSaves(saves, removingLegacyKeys: [key, key + ".rack-order"])
    }

    func retainSoloSave(_ slot: SoloSaveSlot, replacingWith replacement: (match: Data, rackOrder: [Int]?)? = nil) -> Bool {
        guard var saved = archive.saves[slot.rawValue] else { return false }
        if let replacement {
            saved.match = replacement.match
            saved.rackOrder = replacement.rackOrder
        }
        var saves = archive.saves
        saves[SoloSaveSlot.first.rawValue] = saved
        saves.removeValue(forKey: SoloSaveSlot.second.rawValue)
        let oldKeys = SoloSaveSlot.allCases.flatMap { [$0.rawValue, $0.rawValue + ".rack-order"] }
        return replaceSaves(saves, removingLegacyKeys: oldKeys)
    }
}

#if DEBUG
extension GameAccess {
    func applyEntitlements(_ current: LicenseState, trialHistory: VerificationResult<Transaction>?) {
        simulateEntitlements(current, trialHistory: trialHistory)
    }
}
#endif
