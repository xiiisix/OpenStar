import XCTest
@testable import OpenStarCore

final class MegaEffectLibraryTests: XCTestCase {
    func testLibraryContainsOver2500UniqueEffectsAcrossAllCategories() {
        let all = MegaEffectLibrary.allEffects
        XCTAssertGreaterThanOrEqual(all.count, 2500)
        XCTAssertEqual(MegaEffectLibrary.totalCount, all.count)

        let uniqueIDs = Set(all.map(\.id))
        XCTAssertEqual(uniqueIDs.count, all.count, "Every MegaEffectLibrary entry ID must be unique.")

        let uniqueNames = Set(all.map(\.displayName))
        XCTAssertEqual(uniqueNames.count, all.count, "Every MegaEffectLibrary displayName must be unique.")

        for category in MegaEffectCategory.allCases {
            let entries = MegaEffectLibrary.effects(in: category)
            XCTAssertFalse(entries.isEmpty, "Category \(category.rawValue) should contain effects.")
        }
    }

    func testAll2500PlusEffectsInstantiateValidAgainstCatalogDescriptors() throws {
        let descriptorMap = Dictionary(
            uniqueKeysWithValues: EffectCatalog.allDescriptors.map { ($0.identifier, $0) }
        )

        for entry in MegaEffectLibrary.allEffects {
            XCTAssertFalse(entry.displayName.isEmpty)
            XCTAssertFalse(entry.tags.isEmpty)
            XCTAssertFalse(entry.stages.isEmpty)

            let instances = entry.instantiate(duration: MediaTime(seconds: 2.0))
            XCTAssertEqual(instances.count, entry.stages.count)

            for instance in instances {
                guard let descriptor = descriptorMap[instance.effectID] else {
                    return XCTFail("Missing catalog descriptor for \(instance.effectID)")
                }
                try instance.validate(against: descriptor)
            }
        }
    }

    func testSearchLookupAndDirectIDAccess() {
        let neonGlowMatches = MegaEffectLibrary.search("Neon Glow", limit: 20)
        XCTAssertFalse(neonGlowMatches.isEmpty)

        let vhsMatches = MegaEffectLibrary.search("VHS", category: .vhsCamcorder, limit: 20)
        XCTAssertFalse(vhsMatches.isEmpty)
        XCTAssertTrue(vhsMatches.allSatisfy { $0.category == .vhsCamcorder })

        let oilPaintMatches = MegaEffectLibrary.search("Oil", category: .artPainterly, limit: 20)
        XCTAssertFalse(oilPaintMatches.isEmpty)

        if let first = MegaEffectLibrary.allEffects.first {
            XCTAssertEqual(MegaEffectLibrary.entry(id: first.id), first)
        }
    }
}
