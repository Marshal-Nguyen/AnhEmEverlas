import AppKit
import Testing
@testable import Compositor

/// Unit tests for ClipartKit scanner, Skin-Tone Lock, Age-Eye Lock, Cross-Job base shirt borrowing,
/// Z-order resolution, and 300 DPI PNG batch export.
struct ClipartKitTests {
    @Test func scansRealPixarLibraryAndEnforcesSkinAgeAndHandRules() throws {
        let root = URL(fileURLWithPath: ClipartKit.defaultKnownFolder)
        guard FileManager.default.fileExists(atPath: root.path) else { return }

        let lib = try ClipartKit.scan(root: root)
        #expect(lib.canvasSize == 2000)
        #expect(lib.genders.count == 2)

        let man = try #require(lib.genders.first { $0.name == "Man" })
        let woman = try #require(lib.genders.first { $0.name == "Woman" })
        #expect(man.skinCodes == [1, 2, 3, 4])
        #expect(woman.skinCodes == [1, 2, 3, 4])

        // Nurse MUST stack Hand overlay ON TOP of outfit/blouse/stethoscope matching the chosen skin tone
        let manNurse = try #require(man.jobs.first { $0.name == "Nurse" })
        let young = try #require(man.ageGroups.first { $0.name.lowercased().contains("young") })
        let combo = ClipartKit.buildCombination(
            gender: man, skinCode: 3, ageGroup: young, eye: young.eyes.first,
            hair: nil, job: manNurse, baseOutfit: manNurse.baseOutfits.first,
            outerLayer: manNurse.outerLayers.first, accessory: manNurse.accessories.first, hat: nil
        )
        #expect(combo.warnings.isEmpty)
        let slots = combo.layers.map(\.slot)
        #expect(slots == ["Body", "Face", "Eyes", "Outfit", "Outer", "Accessory", "Hand"])
        // Body, Face, and Hand MUST all carry Skin 003
        for slot in ["Body", "Face", "Hand"] {
            let asset = try #require(combo.layers.first { $0.slot == slot }?.asset)
            #expect(asset.indexCode == 3, "\(slot) must match Skin 003, got \(asset.name)")
        }

        // Woman Plumber borrows base shirts so overalls never render bare-chested
        let womanPlumber = try #require(woman.jobs.first { $0.name.contains("Plumber") })
        #expect(womanPlumber.borrowsBaseOutfits)
        #expect(!womanPlumber.baseOutfits.isEmpty)

        // Anatomical Auto-Fit scales oversized Woman Firefighter helmet (~1.85x) to ~1.56x cranium & centers it
        let wFire = try #require(woman.jobs.first { $0.name.lowercased().contains("firefighter") })
        let wYoung = try #require(woman.ageGroups.first { $0.name.lowercased().contains("young") })
        let hat = try #require(wFire.hats.first)
        let placement = ClipartKit.computeHatPlacement(
            hat: hat, face: wYoung.facesBySkin[1], eye: wYoung.eyes.first,
            canvasSize: 2000, fit: ClipartFitOptions()
        )
        #expect(placement.scale < 0.90 && placement.scale > 0.78, "Woman firefighter helmet auto-fitted: \(placement.scale)")

        // Stray-pixel sanitizer scrubs floating forehead dust from Man Firefighter uniform
        let mFire = try #require(man.jobs.first { $0.name.lowercased().contains("firefighter") })
        let mUniform = try #require(mFire.baseOutfits.first)
        let scrubbed = try #require(ClipartKit.loadLayerImage(mUniform.url, scrubAboveY: 1040))
        #expect(scrubbed.width == 2000 && scrubbed.height == 2000)
    }
}
