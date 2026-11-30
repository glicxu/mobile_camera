import CoreGraphics
import Foundation

enum PreviewGeometry {
    static func fittedRect(in size: CGSize, aspectRatio: CGFloat) -> CGRect {
        guard size.width > 0, size.height > 0, aspectRatio > 0 else { return .zero }
        let width = min(size.width, size.height * aspectRatio)
        let height = width / aspectRatio
        return CGRect(x: (size.width - width) / 2, y: (size.height - height) / 2, width: width, height: height)
    }

    static func rollDegrees(gravityX: Double, gravityY: Double, rotation: Double, mirrored: Bool) -> Double {
        guard hypot(gravityX, gravityY) > 0.15 else { return 0 }
        var degrees = atan2(gravityX, -gravityY) * 180 / .pi - (rotation - 90)
        while degrees > 180 { degrees -= 360 }
        while degrees < -180 { degrees += 360 }
        return mirrored ? -degrees : degrees
    }
}

/// Keeps an unsaved original across app launches. Callers choose when it is safe to remove it.
struct PendingCaptureStore {
    let url: URL

    func load() throws -> Data? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try Data(contentsOf: url)
    }

    func retain(_ data: Data) throws {
        try data.write(to: url, options: .atomic)
    }

    func remove() throws {
        if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
    }
}

struct CapturedPhotoRecord: Identifiable, Equatable {
    let id: String
    let data: Data
    let capturedAt: Date
}

struct CaptureHistoryStore {
    let directoryURL: URL
    var maximumCount = 25

    @discardableResult
    func retain(
        _ data: Data,
        capturedAt: Date = Date(),
        id: UUID = UUID()
    ) throws -> CapturedPhotoRecord {
        try FileManager.default.createDirectory(
            at: directoryURL,
            withIntermediateDirectories: true
        )
        let milliseconds = Int64((capturedAt.timeIntervalSince1970 * 1_000).rounded())
        let recordID = String(format: "%020lld-%@", milliseconds, id.uuidString)
        try data.write(to: fileURL(for: recordID), options: .atomic)
        try pruneIfNeeded()
        return CapturedPhotoRecord(id: recordID, data: data, capturedAt: capturedAt)
    }

    private func recordFiles() throws -> [URL] {
        guard FileManager.default.fileExists(atPath: directoryURL.path) else { return [] }
        return try FileManager.default.contentsOfDirectory(
            at: directoryURL,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        )
        .filter { $0.pathExtension == "photo" && Int64($0.deletingPathExtension().lastPathComponent.prefix(20)) != nil }
        .sorted { $0.lastPathComponent > $1.lastPathComponent }
    }

    func loadAll() throws -> [CapturedPhotoRecord] {
        try recordFiles().compactMap { url in
            let recordID = url.deletingPathExtension().lastPathComponent
            guard let milliseconds = Int64(recordID.prefix(20)) else { return nil }
            return CapturedPhotoRecord(
                id: recordID,
                data: try Data(contentsOf: url),
                capturedAt: Date(timeIntervalSince1970: Double(milliseconds) / 1_000)
            )
        }
    }

    /// Count timestamps from filenames without reading any photo payloads.
    func recentCount(now: Date = Date(), interval: TimeInterval = 90) throws -> Int {
        try recordFiles().filter { url in
            guard let milliseconds = Int64(url.deletingPathExtension().lastPathComponent.prefix(20)) else { return false }
            return now.timeIntervalSince1970 - Double(milliseconds) / 1_000 <= interval
        }.count
    }

    func remove(id: String) throws {
        let url = fileURL(for: id)
        if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
    }

    private func fileURL(for id: String) -> URL {
        directoryURL.appendingPathComponent(id).appendingPathExtension("photo")
    }

    private func pruneIfNeeded() throws {
        for url in try recordFiles().dropFirst(max(0, maximumCount)) {
            try FileManager.default.removeItem(at: url)
        }
    }
}

enum AdviceTone {
    case waiting
    case ready
    case warning
    case danger

    var coachingStatusTitle: String {
        switch self {
        case .waiting: return "Checking"
        case .ready: return "Looks good"
        case .warning, .danger: return "Needs attention"
        }
    }

    var coachingStatusSymbol: String {
        switch self {
        case .waiting: return "ellipsis.circle.fill"
        case .ready: return "checkmark.circle.fill"
        case .warning, .danger: return "exclamationmark.triangle.fill"
        }
    }
}

enum GuidedAction: String {
    case subjectPose, cameraHeight, cameraPitch, photographerMove

    var symbol: String {
        switch self {
        case .subjectPose: return "figure.stand"
        case .cameraHeight: return "arrow.up.and.down"
        case .cameraPitch: return "camera.rotate"
        case .photographerMove: return "figure.walk"
        }
    }
}

enum GuidedCompletion {
    case userConfirmed
}

struct GuidedStep: Equatable {
    let instruction: String
    let action: GuidedAction
    var recipientOverride: String? = nil
    // Creative poses and relative camera heights are explicitly confirmed by the user.
    var recipient: String { recipientOverride ?? (action == .subjectPose ? "Subject" : "Photographer") }
    var completion: GuidedCompletion { .userConfirmed }
}

enum PoseCategory: String, CaseIterable, Identifiable {
    case standing, seated, kneeling, moving, turned, handsHair, lying

    var id: String { rawValue }
    var title: String {
        switch self {
        case .standing: return "Standing"
        case .seated: return "Seated"
        case .kneeling: return "Kneeling"
        case .moving: return "Moving"
        case .turned: return "Turned / Looking Away"
        case .handsHair: return "Hands & Details"
        case .lying: return "Lying Safely"
        }
    }
    var symbol: String {
        switch self {
        case .standing: return "figure.stand"
        case .seated: return "figure.seated.side"
        case .kneeling: return "figure.strengthtraining.traditional"
        case .moving: return "figure.walk"
        case .turned: return "arrow.uturn.right"
        case .handsHair: return "hand.raised"
        case .lying: return "bed.double"
        }
    }
}

enum PoseSetting: String, Identifiable {
    case indoor, outdoor, both

    var id: String { rawValue }
    var title: String {
        switch self {
        case .indoor: return "Indoor"
        case .outdoor: return "Outdoor"
        case .both: return "Indoor & Outdoor"
        }
    }
    var symbol: String {
        switch self {
        case .indoor: return "house"
        case .outdoor: return "sun.max"
        case .both: return "square.grid.2x2"
        }
    }
}

enum PoseLightingRecommendation: String, CaseIterable, Identifiable {
    case softEven, softSide, openShade, goldenHour, broadEven

    var id: String { rawValue }
    var title: String {
        switch self {
        case .softEven: return "Soft, even front light"
        case .softSide: return "Soft light from 45° to one side"
        case .openShade: return "Bright open shade"
        case .goldenHour: return "Soft golden-hour light"
        case .broadEven: return "Broad, even light across every face"
        }
    }
    var instruction: String {
        switch self {
        case .softEven: return "Face the subject toward a large window or another broad, diffused light source."
        case .softSide: return "Place a window or diffused light about 45 degrees to the side of the subject's face."
        case .openShade: return "Move into open shade while keeping the subjects facing the brighter open sky."
        case .goldenHour: return "Use low, soft sunlight from the side or behind, and keep every face evenly exposed."
        case .broadEven: return "Use a broad light source far enough back to illuminate every face evenly."
        }
    }
    var symbol: String { "sun.max.fill" }
}

enum GuidedPoseCollectionID: String, CaseIterable, Identifiable {
    case masculine, feminine, professional, couples, weddingEngagement, friendsGroups, family, graduation, maternity, kids, newborn

    var id: String { rawValue }
    var title: String {
        switch self {
        case .masculine: return "Male / Masculine"
        case .feminine: return "Female / Feminine"
        case .professional: return "Professional / Headshot"
        case .couples: return "Couples"
        case .weddingEngagement: return "Wedding / Engagement"
        case .friendsGroups: return "Friends / Groups"
        case .family: return "Family"
        case .graduation: return "Graduation"
        case .maternity: return "Maternity"
        case .kids: return "Kids"
        case .newborn: return "Newborn"
        }
    }
}

enum GuidedPose: String, CaseIterable, Identifiable {
    case relaxedStanding = "M1", threeQuarter = "M2", handInPocket = "M3"
    case seatedLean = "M4", walking = "M5"
    case armsCrossedMasculine = "M6", wallLeanMasculine = "M7"
    case seatedSidewaysMasculine = "M8", lookAwayMasculine = "M9"
    case weightShift = "F1", footForward = "F2", handAtWaist = "F3"
    case seatedAngle = "F4", overShoulder = "F5"
    case armsCrossedFeminine = "F6", wallLeanFeminine = "F7"
    case walkingTurnFeminine = "F8", seatedSidewaysFeminine = "F9"
    case hairSweepFeminine = "F10", handNearCheekFeminine = "F11"
    case armAcrossWaistFeminine = "F12", handsClaspedFeminine = "F13"
    case coupleCloseStanding = "CP1", coupleArmAroundWaist = "CP2"
    case coupleBackToBack = "CP3", coupleWalking = "CP4"
    case coupleSeated = "CP5", coupleForeheadTouch = "CP6"
    case groupShoulderRow = "G1", groupStaggered = "G2"
    case groupLinkedWalk = "G3", groupSeatedCluster = "G4"
    case groupCelebration = "G5", groupConversation = "G6"
    case familyStandingRow = "FA1", familySideHug = "FA2"
    case familySeatedCluster = "FA3", familyWalking = "FA4"
    case familyGenerations = "FA5", familySharedLaugh = "FA6"
    case graduationDiplomaCentered = "GR1", graduationAdjustCap = "GR2"
    case graduationSeated = "GR3", graduationWalk = "GR4"
    case graduationOverShoulder = "GR5", graduationCapToss = "GR6"
    case maternityBellyCradle = "MT1", maternitySideProfile = "MT2"
    case maternitySeatedSupport = "MT3", maternityHusbandEmbrace = "MT4"
    case maternityHusbandWalk = "MT5", maternityHusbandFaceToFace = "MT6"
    case kidsBigSmile = "K1", kidsComfortableSeated = "K2"
    case kidsSlowWalk = "K3", kidsPeekAround = "K4"
    case kidsSuperhero = "K5", kidsSiblingSideHug = "K6"
    case newbornSafeBack = "NB1", newbornCaregiverNearby = "NB2"
    case newbornSeatedCradle = "NB3", newbornShoulderSupport = "NB4"
    case newbornParentsSeated = "NB5", newbornHandsFeetDetail = "NB6"
    case professionalClassicHeadshot = "PR1", professionalThreeQuarter = "PR2"
    case professionalSeatedForward = "PR3", professionalArmsCrossed = "PR4"
    case professionalOpenStanding = "PR5", professionalEnvironmental = "PR6"
    case weddingFormalSideBySide = "WE1", weddingRingReveal = "WE2"
    case weddingProposalReaction = "WE3", weddingRingExchange = "WE4"
    case weddingFirstDance = "WE5", weddingCelebrationWalk = "WE6"

    var id: String { rawValue }
    var package: GuidedPoseCollectionID {
        if rawValue.hasPrefix("CP") { return .couples }
        if rawValue.hasPrefix("FA") { return .family }
        if rawValue.hasPrefix("GR") { return .graduation }
        if rawValue.hasPrefix("MT") { return .maternity }
        if rawValue.hasPrefix("NB") { return .newborn }
        if rawValue.hasPrefix("PR") { return .professional }
        if rawValue.hasPrefix("WE") { return .weddingEngagement }
        if rawValue.hasPrefix("G") { return .friendsGroups }
        if rawValue.hasPrefix("K") { return .kids }
        return rawValue.hasPrefix("M") ? .masculine : .feminine
    }
    var title: String {
        switch self {
        case .relaxedStanding: return "Relaxed standing"
        case .threeQuarter: return "Three-quarter stance"
        case .handInPocket: return "One hand in pocket"
        case .seatedLean: return "Seated forward lean"
        case .walking: return "Casual walking"
        case .armsCrossedMasculine, .armsCrossedFeminine: return "Relaxed arms crossed"
        case .wallLeanMasculine, .wallLeanFeminine: return "Casual wall lean"
        case .seatedSidewaysMasculine, .seatedSidewaysFeminine: return "Seated sideways"
        case .lookAwayMasculine: return "Natural look away"
        case .weightShift: return "Weight-shift stance"
        case .footForward: return "One foot forward"
        case .handAtWaist: return "Hand at waist"
        case .seatedAngle: return "Seated angled pose"
        case .overShoulder: return "Over-shoulder glance"
        case .walkingTurnFeminine: return "Walking turn"
        case .hairSweepFeminine: return "Gentle hair sweep"
        case .handNearCheekFeminine: return "Hand near cheek"
        case .armAcrossWaistFeminine: return "Arm across waist"
        case .handsClaspedFeminine: return "Hands loosely clasped"
        case .coupleCloseStanding: return "Close standing"
        case .coupleArmAroundWaist: return "Arm around waist"
        case .coupleBackToBack: return "Back to back"
        case .coupleWalking: return "Walking hand in hand"
        case .coupleSeated: return "Seated together"
        case .coupleForeheadTouch: return "Forehead to forehead"
        case .groupShoulderRow: return "Shoulder-to-shoulder row"
        case .groupStaggered: return "Staggered triangle"
        case .groupLinkedWalk: return "Linked-arm walk"
        case .groupSeatedCluster: return "Seated cluster"
        case .groupCelebration: return "Celebration"
        case .groupConversation: return "Casual conversation"
        case .familyStandingRow: return "Family standing row"
        case .familySideHug: return "Caregiver side hug"
        case .familySeatedCluster: return "Family seated cluster"
        case .familyWalking: return "Walking hand in hand"
        case .familyGenerations: return "Generations together"
        case .familySharedLaugh: return "Shared family laugh"
        case .graduationDiplomaCentered: return "Diploma centered"
        case .graduationAdjustCap: return "Adjust the cap"
        case .graduationSeated: return "Seated with diploma"
        case .graduationWalk: return "Graduation walk"
        case .graduationOverShoulder: return "Over-shoulder graduate"
        case .graduationCapToss: return "Cap toss"
        case .maternityBellyCradle: return "Belly cradle"
        case .maternitySideProfile: return "Side profile"
        case .maternitySeatedSupport: return "Comfortable seated"
        case .maternityHusbandEmbrace: return "Embrace with husband"
        case .maternityHusbandWalk: return "Walk with husband"
        case .maternityHusbandFaceToFace: return "Face-to-face with husband"
        case .kidsBigSmile: return "Big smile"
        case .kidsComfortableSeated: return "Comfortable seated"
        case .kidsSlowWalk: return "Slow walk"
        case .kidsPeekAround: return "Peek around"
        case .kidsSuperhero: return "Superhero stance"
        case .kidsSiblingSideHug: return "Sibling side hug"
        case .newbornSafeBack: return "Safe back pose"
        case .newbornCaregiverNearby: return "Caregiver nearby"
        case .newbornSeatedCradle: return "Seated cradle"
        case .newbornShoulderSupport: return "Shoulder support"
        case .newbornParentsSeated: return "Parents seated together"
        case .newbornHandsFeetDetail: return "Hands and feet detail"
        case .professionalClassicHeadshot: return "Classic headshot"
        case .professionalThreeQuarter: return "Three-quarter professional"
        case .professionalSeatedForward: return "Seated forward"
        case .professionalArmsCrossed: return "Relaxed arms crossed"
        case .professionalOpenStanding: return "Open standing"
        case .professionalEnvironmental: return "Workplace portrait"
        case .weddingFormalSideBySide: return "Formal side by side"
        case .weddingRingReveal: return "Ring reveal"
        case .weddingProposalReaction: return "One-knee proposal"
        case .weddingRingExchange: return "Exchange rings"
        case .weddingFirstDance: return "First dance"
        case .weddingCelebrationWalk: return "Celebration walk"
        }
    }

    var symbol: String {
        switch self {
        case .relaxedStanding: return "figure.stand"
        case .threeQuarter: return "person.crop.rectangle"
        case .handInPocket: return "hand.raised"
        case .seatedLean: return "figure.seated.side"
        case .walking: return "figure.walk"
        case .armsCrossedMasculine, .armsCrossedFeminine: return "figure.arms.open"
        case .wallLeanMasculine, .wallLeanFeminine: return "rectangle.portrait.and.arrow.right"
        case .seatedSidewaysMasculine, .seatedSidewaysFeminine: return "figure.seated.side"
        case .lookAwayMasculine: return "eyes"
        case .weightShift: return "figure.stand"
        case .footForward: return "shoeprints.fill"
        case .handAtWaist: return "figure.stand"
        case .seatedAngle: return "figure.seated.side"
        case .overShoulder: return "arrow.uturn.backward.circle"
        case .walkingTurnFeminine: return "figure.walk"
        case .hairSweepFeminine, .handNearCheekFeminine: return "hand.raised"
        case .armAcrossWaistFeminine: return "figure.stand"
        case .handsClaspedFeminine: return "hands.clap"
        case .coupleCloseStanding, .coupleArmAroundWaist, .coupleForeheadTouch: return "figure.2"
        case .coupleBackToBack: return "figure.2"
        case .coupleWalking: return "figure.walk"
        case .coupleSeated: return "figure.seated.side"
        case .groupShoulderRow, .groupStaggered, .groupCelebration, .groupConversation: return "person.3"
        case .groupLinkedWalk: return "figure.walk"
        case .groupSeatedCluster: return "figure.seated.side"
        case .familyStandingRow, .familySideHug, .familyGenerations, .familySharedLaugh: return "figure.and.child.holdinghands"
        case .familyWalking: return "figure.walk"
        case .familySeatedCluster: return "figure.seated.side"
        case .graduationDiplomaCentered, .graduationAdjustCap, .graduationOverShoulder: return "graduationcap.fill"
        case .graduationSeated: return "figure.seated.side"
        case .graduationWalk: return "figure.walk"
        case .graduationCapToss: return "graduationcap.fill"
        case .maternityBellyCradle, .maternitySideProfile: return "figure.stand"
        case .maternitySeatedSupport: return "figure.seated.side"
        case .maternityHusbandEmbrace, .maternityHusbandFaceToFace: return "figure.2"
        case .maternityHusbandWalk: return "figure.walk"
        case .kidsBigSmile, .kidsSuperhero: return "figure.stand"
        case .kidsComfortableSeated: return "figure.seated.side"
        case .kidsSlowWalk: return "figure.walk"
        case .kidsPeekAround: return "eyes"
        case .kidsSiblingSideHug: return "figure.2"
        case .newbornSafeBack, .newbornCaregiverNearby, .newbornHandsFeetDetail: return "bed.double"
        case .newbornSeatedCradle, .newbornShoulderSupport: return "figure.seated.side"
        case .newbornParentsSeated: return "figure.2"
        case .professionalClassicHeadshot: return "person.crop.square"
        case .professionalThreeQuarter, .professionalEnvironmental: return "person.crop.rectangle"
        case .professionalSeatedForward: return "figure.seated.side"
        case .professionalArmsCrossed: return "figure.arms.open"
        case .professionalOpenStanding: return "figure.stand"
        case .weddingFormalSideBySide, .weddingFirstDance: return "figure.2"
        case .weddingProposalReaction: return "figure.strengthtraining.traditional"
        case .weddingRingReveal, .weddingRingExchange: return "hands.clap"
        case .weddingCelebrationWalk: return "figure.walk"
        }
    }

    var cues: [String] {
        switch self {
        case .relaxedStanding: return ["Stand with your feet comfortably apart.", "Relax your shoulders."]
        case .threeQuarter: return ["Turn your body slightly to your right.", "Bring your face back toward the camera."]
        case .handInPocket: return ["Rest one hand in your pocket.", "Let your other arm hang loosely."]
        case .seatedLean: return ["Sit and lean slightly forward.", "Rest your forearms on your thighs."]
        case .walking: return ["Walk slowly across the frame.", "Look toward the camera for the next shot."]
        case .armsCrossedMasculine, .armsCrossedFeminine: return ["Cross your arms loosely at mid-torso.", "Drop your shoulders and keep your hands relaxed."]
        case .wallLeanMasculine, .wallLeanFeminine: return ["Lean one shoulder lightly against the wall.", "Bend the outside knee and relax your hands."]
        case .seatedSidewaysMasculine, .seatedSidewaysFeminine: return ["Sit sideways with both feet visible.", "Turn your upper body comfortably toward the camera."]
        case .lookAwayMasculine: return ["Angle your body slightly away from the camera.", "Look naturally just past the camera."]
        case .weightShift: return ["Rest your weight on one leg.", "Soften the other knee."]
        case .footForward: return ["Place one foot slightly in front.", "Turn your shoulders a little toward the camera."]
        case .handAtWaist: return ["Rest one hand lightly at your waist.", "Relax your other arm."]
        case .seatedAngle: return ["Sit with your knees angled slightly to one side.", "Turn your face toward the camera."]
        case .overShoulder: return ["Turn your body partly away from the camera.", "Look back over your shoulder comfortably."]
        case .walkingTurnFeminine: return ["Take a slow step away from the camera.", "Turn your face and shoulders gently back toward it."]
        case .hairSweepFeminine: return ["Lift one hand lightly into your hair.", "Keep your fingers relaxed and your face visible."]
        case .handNearCheekFeminine: return ["Bring relaxed fingertips beside your cheek.", "Keep your eyes and jawline uncovered."]
        case .armAcrossWaistFeminine: return ["Rest one forearm softly across your waist.", "Let your other arm hang freely."]
        case .handsClaspedFeminine: return ["Clasp your hands loosely below your waist.", "Move them slightly to one side and relax your shoulders."]
        case .coupleCloseStanding: return ["Stand close with your shoulders lightly touching.", "Turn both faces toward the camera and relax your outside arms."]
        case .coupleArmAroundWaist: return ["Stand slightly staggered with one partner just behind the other.", "Place one arm gently around the front partner's waist."]
        case .coupleBackToBack: return ["Stand back to back with light contact at your shoulders.", "Angle outward slightly and turn both faces toward the camera."]
        case .coupleWalking: return ["Hold hands and take a slow step together.", "Look at each other while keeping your joined hands visible."]
        case .coupleSeated: return ["Sit close with your shoulders touching and bodies angled inward.", "Keep both sets of hands relaxed and visible."]
        case .coupleForeheadTouch: return ["Turn toward each other and step comfortably close.", "Touch foreheads lightly and rest your hands on each other's upper arms."]
        case .groupShoulderRow: return ["Stand shoulder to shoulder in one relaxed row.", "Close the gaps slightly and keep every face visible."]
        case .groupStaggered: return ["Place one person slightly forward and the others just behind on each side.", "Angle everyone gently inward and keep all faces visible."]
        case .groupLinkedWalk: return ["Link arms loosely and take a slow step together.", "Look toward one another while keeping every face visible."]
        case .groupSeatedCluster: return ["Sit close with the center person slightly forward.", "Angle the outside people inward and keep every set of hands visible."]
        case .groupCelebration: return ["Stand close and raise your hands at different heights.", "Keep every face visible and hold the pose for the next shot."]
        case .groupConversation: return ["Stand in a loose semicircle facing one another.", "Keep gestures small so every face stays visible."]
        case .familyStandingRow: return ["Stand in one relaxed row with shorter family members near the center.", "Close the gaps gently and keep every face visible."]
        case .familySideHug: return ["Stand side by side and bring your faces comfortably closer in height.", "Add a gentle side hug and turn both faces toward the camera."]
        case .familySeatedCluster: return ["Sit close with younger family members slightly forward.", "Angle everyone inward and keep hands and faces visible."]
        case .familyWalking: return ["Hold hands with the youngest family member in the center.", "Take one slow step together and look toward one another."]
        case .familyGenerations: return ["Seat one family member near the center and arrange the others close behind and beside them.", "Angle everyone inward and keep every face unobstructed."]
        case .familySharedLaugh: return ["Stand in a loose cluster and turn gently toward one another.", "Share a small laugh while keeping every face visible."]
        case .graduationDiplomaCentered: return ["Hold the diploma folder with both hands at mid-torso.", "Stand tall and relax your shoulders."]
        case .graduationAdjustCap: return ["Turn slightly and touch the edge of your cap with relaxed fingertips.", "Hold the diploma at your side and bring your face back toward the camera."]
        case .graduationSeated: return ["Sit upright with your body angled slightly.", "Rest the diploma across one thigh and keep both feet comfortably planted."]
        case .graduationWalk: return ["Hold the diploma at your side and take one slow step.", "Look toward the camera and let the gown move naturally."]
        case .graduationOverShoulder: return ["Turn partly away with the diploma held low at your side.", "Look back over your shoulder comfortably."]
        case .graduationCapToss: return ["Keep both feet grounded and gently toss the cap just above your hand.", "Follow the cap with your eyes while holding the diploma at your side."]
        case .maternityBellyCradle: return ["Stand with both feet comfortably apart and soften your shoulders.", "Rest one hand above and one hand below your belly."]
        case .maternitySideProfile: return ["Turn to the side with both feet flat and your posture comfortable.", "Cradle your belly lightly and turn your face a little toward the camera."]
        case .maternitySeatedSupport: return ["Sit near the front of a sturdy seat with both feet planted.", "Angle your body slightly and rest your hands comfortably around your belly."]
        case .maternityHusbandEmbrace: return ["Have your husband stand just behind and to one side with both of you balanced.", "Rest your hands gently around the belly and turn your faces toward each other."]
        case .maternityHusbandWalk: return ["Hold hands and take one small, slow step together on level ground.", "Look toward each other and keep the expecting parent's free hand comfortable."]
        case .maternityHusbandFaceToFace: return ["Stand face-to-face with both feet planted and shoulders relaxed.", "Let your husband rest his hands gently on your upper arms and bring your foreheads close if comfortable."]
        case .kidsBigSmile: return ["Stand with both feet comfortably apart and place your hands loosely behind your back.", "Look toward the camera and share a smile that feels natural."]
        case .kidsComfortableSeated: return ["Sit near the front of a sturdy seat with both feet flat.", "Rest your hands loosely together and turn your face toward the camera."]
        case .kidsSlowWalk: return ["Take one small, slow step toward the camera on clear, level ground.", "Let your arms swing naturally and look toward the camera."]
        case .kidsPeekAround: return ["Keep both feet on the ground and peek around the side without climbing.", "Touch the surface lightly and keep your whole face visible."]
        case .kidsSuperhero: return ["Plant both feet comfortably wide and place your hands on your hips.", "Keep both feet grounded, lift your chin slightly, and give a proud smile."]
        case .kidsSiblingSideHug: return ["Stand side by side with both sets of feet steady.", "Add a gentle side hug if comfortable and keep both faces visible."]
        case .newbornSafeBack: return ["Place the baby on their back in an empty safety-approved bassinet with a fitted sheet only.", "Keep the face uncovered and photograph from outside the bassinet."]
        case .newbornCaregiverNearby: return ["Keep the baby on their back on a firm, flat crib mattress with a caregiver within reach.", "Let the baby move naturally without repositioning the head or limbs."]
        case .newbornSeatedCradle: return ["Sit securely and cradle the baby with continuous head, neck, and body support.", "Keep the face and nose clear while you look gently toward the baby."]
        case .newbornShoulderSupport: return ["Sit securely and support the upright baby's head and neck with one hand and body with the other.", "Keep the baby's face turned outward enough that the nose and mouth stay clear."]
        case .newbornParentsSeated: return ["Sit together while one parent cradles the baby with full head and neck support.", "Have the other parent lean in gently while keeping every face visible."]
        case .newbornHandsFeetDetail: return ["Keep the baby on their back on a firm, flat crib mattress with a caregiver within reach.", "Frame the hands and covered feet without holding or bending the baby's limbs."]
        case .professionalClassicHeadshot: return ["Turn your shoulders slightly away from the camera.", "Bring your face back toward the lens and relax your jaw."]
        case .professionalThreeQuarter: return ["Turn your body about one-third away from the camera.", "Bring your face back toward the lens and keep both shoulders relaxed."]
        case .professionalSeatedForward: return ["Sit near the front of the chair and lean forward slightly.", "Rest your forearms lightly on your thighs and keep your hands relaxed."]
        case .professionalArmsCrossed: return ["Cross your arms loosely at mid-torso.", "Lower your shoulders and keep your fingers visible and relaxed."]
        case .professionalOpenStanding: return ["Stand tall with your feet comfortably apart.", "Let both arms rest naturally and keep your shoulders open."]
        case .professionalEnvironmental: return ["Turn your body slightly toward the workspace.", "Rest one hand lightly on a nearby surface and bring your face back toward the camera."]
        case .weddingFormalSideBySide: return ["Stand side by side with your shoulders lightly touching.", "Join your inside hands at waist height and turn both faces toward the camera."]
        case .weddingRingReveal: return ["Angle toward each other and bring the ring hand naturally to mid-torso.", "Keep the ring hand relaxed and both faces visible."]
        case .weddingProposalReaction: return ["On a flat, clear surface, lower onto one knee with your front foot planted.", "Hold the open ring box at mid-torso and turn both faces enough for the camera to see."]
        case .weddingRingExchange: return ["Face each other and center your hands comfortably between you.", "Slide the ring on gently while keeping both faces visible."]
        case .weddingFirstDance: return ["Stand in a comfortable dance hold with both feet grounded.", "Keep your joined hands visible and angle both faces slightly toward the camera."]
        case .weddingCelebrationWalk: return ["Hold hands and take one slow step together.", "Look toward each other and carry any bouquet low at the outside hip."]
        }
    }

    var category: PoseCategory {
        switch self {
        case .relaxedStanding, .handInPocket, .weightShift, .footForward, .handAtWaist,
             .armsCrossedMasculine, .wallLeanMasculine, .armsCrossedFeminine, .wallLeanFeminine,
             .coupleCloseStanding, .coupleArmAroundWaist, .coupleBackToBack, .coupleForeheadTouch,
             .groupShoulderRow, .groupStaggered, .groupCelebration,
             .familyStandingRow, .familySideHug, .graduationDiplomaCentered,
             .maternityBellyCradle, .maternityHusbandEmbrace, .maternityHusbandFaceToFace,
             .kidsBigSmile, .kidsSuperhero, .kidsSiblingSideHug,
             .professionalClassicHeadshot, .professionalArmsCrossed, .professionalOpenStanding,
             .weddingFormalSideBySide, .weddingFirstDance:
            return .standing
        case .weddingProposalReaction:
            return .kneeling
        case .seatedLean, .seatedAngle, .seatedSidewaysMasculine, .seatedSidewaysFeminine, .coupleSeated,
             .groupSeatedCluster, .familySeatedCluster, .familyGenerations, .graduationSeated,
             .maternitySeatedSupport, .kidsComfortableSeated, .newbornSeatedCradle,
             .newbornShoulderSupport, .newbornParentsSeated, .professionalSeatedForward:
            return .seated
        case .walking, .walkingTurnFeminine, .coupleWalking, .groupLinkedWalk, .familyWalking,
             .graduationWalk, .graduationCapToss, .maternityHusbandWalk, .kidsSlowWalk,
             .weddingCelebrationWalk:
            return .moving
        case .threeQuarter, .overShoulder, .lookAwayMasculine, .groupConversation, .familySharedLaugh,
             .graduationOverShoulder, .maternitySideProfile, .kidsPeekAround,
             .professionalThreeQuarter, .professionalEnvironmental:
            return .turned
        case .hairSweepFeminine, .handNearCheekFeminine, .armAcrossWaistFeminine, .handsClaspedFeminine,
             .graduationAdjustCap, .weddingRingReveal, .weddingRingExchange:
            return .handsHair
        case .newbornSafeBack, .newbornCaregiverNearby, .newbornHandsFeetDetail:
            return .lying
        }
    }

    var setting: PoseSetting {
        switch self {
        case .walking, .walkingTurnFeminine, .coupleWalking, .groupLinkedWalk, .familyWalking,
             .graduationWalk, .graduationCapToss, .maternityHusbandWalk, .kidsSlowWalk,
             .kidsPeekAround, .weddingProposalReaction, .weddingCelebrationWalk: return .outdoor
        case .newbornSafeBack, .newbornCaregiverNearby, .newbornSeatedCradle,
             .newbornShoulderSupport, .newbornParentsSeated, .newbornHandsFeetDetail,
             .professionalClassicHeadshot, .professionalThreeQuarter, .professionalSeatedForward,
             .professionalArmsCrossed, .professionalOpenStanding, .professionalEnvironmental,
             .weddingRingReveal, .weddingFirstDance: return .indoor
        default: return .both
        }
    }

    /// Every posture asset includes a useful starting viewpoint. The user can still override it.
    var recommendedCameraAngle: CameraAngleChoice {
        switch self {
        case .walking, .walkingTurnFeminine, .footForward, .coupleWalking, .groupLinkedWalk, .familyWalking,
             .graduationWalk, .graduationCapToss, .kidsSuperhero, .weddingCelebrationWalk: return .low
        case .seatedAngle, .coupleSeated, .groupStaggered, .groupSeatedCluster, .groupCelebration,
             .familySeatedCluster, .familyGenerations, .graduationSeated, .maternitySeatedSupport,
             .professionalSeatedForward: return .slightlyHigh
        case .overShoulder, .lookAwayMasculine, .graduationOverShoulder, .maternitySideProfile,
             .kidsPeekAround, .weddingProposalReaction: return .side
        case .newbornSafeBack, .newbornCaregiverNearby, .newbornHandsFeetDetail: return .overhead
        case .relaxedStanding, .threeQuarter, .handInPocket, .seatedLean,
             .seatedSidewaysMasculine, .weightShift, .handAtWaist,
             .armsCrossedMasculine, .wallLeanMasculine, .armsCrossedFeminine, .wallLeanFeminine,
             .hairSweepFeminine, .handNearCheekFeminine, .armAcrossWaistFeminine, .handsClaspedFeminine,
             .seatedSidewaysFeminine, .coupleCloseStanding, .coupleArmAroundWaist, .coupleBackToBack,
             .coupleForeheadTouch, .groupShoulderRow, .groupConversation,
             .familyStandingRow, .familySideHug, .familySharedLaugh,
             .graduationDiplomaCentered, .graduationAdjustCap, .maternityBellyCradle,
             .maternityHusbandEmbrace, .maternityHusbandWalk, .maternityHusbandFaceToFace,
             .kidsBigSmile, .kidsComfortableSeated, .kidsSlowWalk, .kidsSiblingSideHug,
             .newbornSeatedCradle, .newbornShoulderSupport, .newbornParentsSeated,
             .professionalClassicHeadshot, .professionalThreeQuarter, .professionalArmsCrossed,
             .professionalOpenStanding, .professionalEnvironmental, .weddingFormalSideBySide,
             .weddingRingReveal, .weddingRingExchange, .weddingFirstDance:
            return .eyeLevel
        }
    }

    var recommendedLighting: PoseLightingRecommendation {
        switch self {
        case .walking, .walkingTurnFeminine, .coupleWalking, .groupLinkedWalk, .familyWalking,
             .kidsSlowWalk, .kidsPeekAround:
            return .openShade
        case .graduationWalk, .graduationCapToss:
            return .goldenHour
        case .maternityHusbandWalk, .weddingProposalReaction, .weddingCelebrationWalk:
            return .goldenHour
        case .overShoulder, .lookAwayMasculine, .hairSweepFeminine, .handNearCheekFeminine,
             .graduationOverShoulder, .maternityHusbandFaceToFace, .newbornHandsFeetDetail,
             .professionalThreeQuarter, .professionalEnvironmental, .weddingFirstDance:
            return .softSide
        case .coupleCloseStanding, .coupleArmAroundWaist, .coupleBackToBack, .coupleSeated, .coupleForeheadTouch:
            return .softEven
        case .groupShoulderRow, .groupStaggered, .groupSeatedCluster, .groupCelebration, .groupConversation,
             .familyStandingRow, .familySeatedCluster, .familyGenerations, .familySharedLaugh,
             .kidsSiblingSideHug, .newbornParentsSeated:
            return .broadEven
        case .relaxedStanding, .threeQuarter, .handInPocket, .weightShift, .handAtWaist,
             .seatedLean, .footForward, .seatedAngle, .armsCrossedMasculine, .wallLeanMasculine,
             .seatedSidewaysMasculine, .armsCrossedFeminine, .wallLeanFeminine, .seatedSidewaysFeminine,
             .armAcrossWaistFeminine, .handsClaspedFeminine, .familySideHug,
             .graduationDiplomaCentered, .graduationAdjustCap, .graduationSeated,
             .maternityBellyCradle, .maternitySeatedSupport, .maternityHusbandEmbrace,
             .kidsBigSmile, .kidsComfortableSeated, .kidsSuperhero,
             .newbornSafeBack, .newbornCaregiverNearby, .newbornSeatedCradle, .newbornShoulderSupport,
             .professionalClassicHeadshot, .professionalSeatedForward, .professionalArmsCrossed,
             .professionalOpenStanding, .weddingRingReveal, .weddingRingExchange:
            return .softEven
        case .maternitySideProfile, .weddingFormalSideBySide:
            return .openShade
        }
    }

    var instruction: String { cues.joined(separator: " ") }

    var exampleAssetName: String {
        switch self {
        case .relaxedStanding: return "PoseRelaxedStanding"
        case .threeQuarter: return "PoseThreeQuarter"
        case .handInPocket: return "PoseHandInPocket"
        case .seatedLean: return "PoseSeatedLean"
        case .walking: return "PoseWalking"
        case .armsCrossedMasculine: return "PoseArmsCrossedMasculine"
        case .wallLeanMasculine: return "PoseWallLeanMasculine"
        case .seatedSidewaysMasculine: return "PoseSeatedSidewaysMasculine"
        case .lookAwayMasculine: return "PoseLookAwayMasculine"
        case .weightShift: return "PoseWeightShift"
        case .footForward: return "PoseFootForward"
        case .handAtWaist: return "PoseHandAtWaist"
        case .seatedAngle: return "PoseSeatedAngle"
        case .overShoulder: return "PoseOverShoulder"
        case .armsCrossedFeminine: return "PoseArmsCrossedFeminine"
        case .wallLeanFeminine: return "PoseWallLeanFeminine"
        case .walkingTurnFeminine: return "PoseWalkingTurnFeminine"
        case .seatedSidewaysFeminine: return "PoseSeatedSidewaysFeminine"
        case .hairSweepFeminine: return "PoseHairSweepFeminine"
        case .handNearCheekFeminine: return "PoseHandNearCheekFeminine"
        case .armAcrossWaistFeminine: return "PoseArmAcrossWaistFeminine"
        case .handsClaspedFeminine: return "PoseHandsClaspedFeminine"
        case .coupleCloseStanding: return "PoseCoupleCloseStanding"
        case .coupleArmAroundWaist: return "PoseCoupleArmAroundWaist"
        case .coupleBackToBack: return "PoseCoupleBackToBack"
        case .coupleWalking: return "PoseCoupleWalking"
        case .coupleSeated: return "PoseCoupleSeated"
        case .coupleForeheadTouch: return "PoseCoupleForeheadTouch"
        case .groupShoulderRow: return "PoseGroupShoulderRow"
        case .groupStaggered: return "PoseGroupStaggered"
        case .groupLinkedWalk: return "PoseGroupLinkedWalk"
        case .groupSeatedCluster: return "PoseGroupSeatedCluster"
        case .groupCelebration: return "PoseGroupCelebration"
        case .groupConversation: return "PoseGroupConversation"
        case .familyStandingRow: return "PoseFamilyStandingRow"
        case .familySideHug: return "PoseFamilySideHug"
        case .familySeatedCluster: return "PoseFamilySeatedCluster"
        case .familyWalking: return "PoseFamilyWalking"
        case .familyGenerations: return "PoseFamilyGenerations"
        case .familySharedLaugh: return "PoseFamilySharedLaugh"
        case .graduationDiplomaCentered: return "PoseGraduationDiplomaCentered"
        case .graduationAdjustCap: return "PoseGraduationAdjustCap"
        case .graduationSeated: return "PoseGraduationSeated"
        case .graduationWalk: return "PoseGraduationWalk"
        case .graduationOverShoulder: return "PoseGraduationOverShoulder"
        case .graduationCapToss: return "PoseGraduationCapToss"
        case .maternityBellyCradle: return "PoseMaternityBellyCradle"
        case .maternitySideProfile: return "PoseMaternitySideProfile"
        case .maternitySeatedSupport: return "PoseMaternitySeatedSupport"
        case .maternityHusbandEmbrace: return "PoseMaternityHusbandEmbrace"
        case .maternityHusbandWalk: return "PoseMaternityHusbandWalk"
        case .maternityHusbandFaceToFace: return "PoseMaternityHusbandFaceToFace"
        case .kidsBigSmile: return "PoseKidsBigSmile"
        case .kidsComfortableSeated: return "PoseKidsComfortableSeated"
        case .kidsSlowWalk: return "PoseKidsSlowWalk"
        case .kidsPeekAround: return "PoseKidsPeekAround"
        case .kidsSuperhero: return "PoseKidsSuperhero"
        case .kidsSiblingSideHug: return "PoseKidsSiblingSideHug"
        case .newbornSafeBack: return "PoseNewbornSafeBack"
        case .newbornCaregiverNearby: return "PoseNewbornCaregiverNearby"
        case .newbornSeatedCradle: return "PoseNewbornSeatedCradle"
        case .newbornShoulderSupport: return "PoseNewbornShoulderSupport"
        case .newbornParentsSeated: return "PoseNewbornParentsSeated"
        case .newbornHandsFeetDetail: return "PoseNewbornHandsFeetDetail"
        case .professionalClassicHeadshot: return "PoseProfessionalClassicHeadshot"
        case .professionalThreeQuarter: return "PoseProfessionalThreeQuarter"
        case .professionalSeatedForward: return "PoseProfessionalSeatedForward"
        case .professionalArmsCrossed: return "PoseProfessionalArmsCrossed"
        case .professionalOpenStanding: return "PoseProfessionalOpenStanding"
        case .professionalEnvironmental: return "PoseProfessionalEnvironmental"
        case .weddingFormalSideBySide: return "PoseWeddingFormalSideBySide"
        case .weddingRingReveal: return "PoseWeddingRingReveal"
        case .weddingProposalReaction: return "PoseWeddingProposalReaction"
        case .weddingRingExchange: return "PoseWeddingRingExchange"
        case .weddingFirstDance: return "PoseWeddingFirstDance"
        case .weddingCelebrationWalk: return "PoseWeddingCelebrationWalk"
        }
    }

    var steps: [GuidedStep] {
        let maternityCouplePoses: Set<GuidedPose> = [
            .maternityHusbandEmbrace, .maternityHusbandWalk, .maternityHusbandFaceToFace
        ]
        let newbornPoses = Set(GuidedPose.allCases.filter { $0.package == .newborn })
        return cues.map {
            let recipient: String? = if package == .couples || package == .weddingEngagement || maternityCouplePoses.contains(self) {
                "Couple"
            } else if package == .friendsGroups {
                "Group"
            } else if package == .family {
                "Family"
            } else if newbornPoses.contains(self) {
                "Caregiver"
            } else if self == .kidsSiblingSideHug {
                "Children"
            } else if package == .kids {
                "Child"
            } else {
                nil
            }
            return GuidedStep(
                instruction: $0,
                action: .subjectPose,
                recipientOverride: recipient
            )
        }
    }

    var conflicts: Set<String> {
        var result: Set<String> = ["body_too_square", "body_too_profile", "arms_flat_against_body", "arm_hidden"]
        if self == .overShoulder || self == .lookAwayMasculine || self == .graduationOverShoulder || self == .maternitySideProfile || self == .kidsPeekAround || self == .weddingProposalReaction {
            result.formUnion(["face_missing", "face_too_profile", "face_turned_away"])
        }
        if category == .moving { result.insert("camera_unstable") }
        if category == .seated { result.insert("feet_cropped") }
        return result
    }
}

enum GuidedCameraPosition: String, CaseIterable, Identifiable {
    case eyeLevel = "C1", chestLevel = "C2", waistLevel = "C3", elevated = "C4", side = "C5"
    var id: String { rawValue }
    var title: String {
        switch self {
        case .eyeLevel: return "Eye level"
        case .chestLevel: return "Chest level"
        case .waistLevel: return "Waist level, farther back"
        case .elevated: return "Slightly above eye level"
        case .side: return "To the side, at eye level"
        }
    }
    func steps(moveRight: Bool) -> [GuidedStep] {
        switch self {
        case .eyeLevel:
            return [GuidedStep(instruction: "Hold the camera at their eye level.", action: .cameraHeight)]
        case .chestLevel:
            return [GuidedStep(instruction: "Lower the camera to their chest level.", action: .cameraHeight)]
        case .waistLevel:
            return [GuidedStep(instruction: "Lower the camera to their waist level.", action: .cameraHeight),
                    GuidedStep(instruction: "Step back until their feet fit.", action: .photographerMove)]
        case .elevated:
            return [GuidedStep(instruction: "Raise the camera just above their eye level.", action: .cameraHeight),
                    GuidedStep(instruction: "Angle the camera down slightly.", action: .cameraPitch)]
        case .side:
            return [GuidedStep(instruction: "Hold the camera at their eye level.", action: .cameraHeight),
                    GuidedStep(instruction: moveRight ? "Move a little to your right around the subject." : "Move a little to your left around the subject.", action: .photographerMove)]
        }
    }
}

struct Advice: Equatable {
    let type: String
    let recipient: String
    let instruction: String
    let tone: AdviceTone

    var visualGuidanceDirection: VisualGuidanceDirection? {
        let instruction = instruction.lowercased()

        if instruction.contains("move") && instruction.contains("left") { return .left }
        if instruction.contains("move") && instruction.contains("right") { return .right }
        if instruction.contains("raise") || instruction.contains("move up") { return .up }
        if instruction.contains("lower") || instruction.contains("move down") { return .down }
        if instruction.contains("step closer") || instruction.contains("move closer") { return .closer }
        if instruction.contains("step back") || instruction.contains("farther back") || instruction.contains("move back") {
            return .farther
        }
        if instruction.contains("tilt left") { return .rotateLeft }
        if instruction.contains("tilt right") { return .rotateRight }
        if type == "feet_cropped" { return .farther }
        return nil
    }

    var directionSymbol: String? {
        if let visualGuidanceDirection { return visualGuidanceDirection.symbol }
        switch type {
        case "camera_tilted", "horizon_tilted": return "arrow.triangle.2.circlepath.camera"
        case "headroom_too_large", "headroom_too_small": return "arrow.up.and.down"
        case "limb_cropped": return "figure.walk"
        case "subject_too_close", "subject_too_far", "scene_excluded", "feet_cropped": return "arrow.up.left.and.arrow.down.right"
        default: return recipient == "Subject" ? "figure.stand" : nil
        }
    }
}

enum VisualGuidanceDirection: String, Equatable {
    case left
    case right
    case up
    case down
    case closer
    case farther
    case rotateLeft
    case rotateRight

    var symbol: String {
        switch self {
        case .left: return "arrow.left"
        case .right: return "arrow.right"
        case .up: return "arrow.up"
        case .down: return "arrow.down"
        case .closer: return "arrow.down.right.and.arrow.up.left"
        case .farther: return "arrow.up.left.and.arrow.down.right"
        case .rotateLeft: return "rotate.left"
        case .rotateRight: return "rotate.right"
        }
    }

    var movementOffset: CGSize {
        switch self {
        case .left: return CGSize(width: -14, height: 0)
        case .right: return CGSize(width: 14, height: 0)
        case .up: return CGSize(width: 0, height: -14)
        case .down: return CGSize(width: 0, height: 14)
        case .closer: return CGSize(width: 0, height: -8)
        case .farther: return CGSize(width: 0, height: 8)
        case .rotateLeft, .rotateRight: return .zero
        }
    }
}

struct DetectionBox: Equatable {
    var rect: CGRect
    var confidence: CGFloat
    var label: String
}

struct Measurements {
    var personBox: DetectionBox?
    var faceBox: DetectionBox?
    var groupAnalysis: GroupAnalysis?
    var faceAnalysis: FaceAnalysis?
    var poseKeypoints: [String: DetectionPoint]
    var poseAnalysis: PoseAnalysis?
    var faceLuminance: Double?
    var backgroundLuminance: Double?
    var horizonAngleDegrees: Double?
    var horizonY: CGFloat?
    var horizonConfidence: Double
    var cameraRollDegrees: Double
    var cameraMotion: Double
    var cameraStable: Bool
    var skyOrOpenAreaRatio: Double
    var timestamp: Date
    var salientObjectBox: DetectionBox? = nil
    var subjectMotion: Double = 0
    var faceLandmarks: FaceLandmarkGeometry? = nil
}

enum PhotographicSituation: String, CaseIterable, Identifiable {
    case auto
    case portrait
    case group
    case personScene
    case landscape
    case action
    case closeUp
    case food

    var id: String { rawValue }

    var title: String {
        switch self {
        case .auto: return "Auto"
        case .portrait: return "Portrait"
        case .group: return "Group"
        case .personScene: return "Person + Scene"
        case .landscape: return "Landscape"
        case .action: return "Action"
        case .closeUp: return "Close-up"
        case .food: return "Food"
        }
    }

    var symbol: String {
        switch self {
        case .auto: return "wand.and.stars"
        case .portrait: return "person.crop.rectangle"
        case .group: return "person.3"
        case .personScene: return "person.and.background.dotted"
        case .landscape: return "mountain.2"
        case .action: return "figure.run"
        case .closeUp: return "viewfinder"
        case .food: return "fork.knife"
        }
    }

    var showsPersonOverlay: Bool {
        switch self {
        case .portrait, .group, .personScene, .action: return true
        case .auto, .landscape, .closeUp, .food: return false
        }
    }

    var supportsPoseGuidance: Bool {
        self == .portrait || self == .personScene
    }

    var angleChoices: [CameraAngleChoice] {
        switch self {
        case .auto: return []
        case .portrait: return [.eyeLevel, .slightlyHigh, .side]
        case .group: return [.eyeLevel, .slightlyHigh, .low]
        case .personScene: return [.eyeLevel, .low, .side]
        case .landscape: return [.low, .eyeLevel, .slightlyHigh]
        case .action: return [.low, .eyeLevel, .side]
        case .closeUp: return [.overhead, .fortyFive, .side]
        case .food: return [.fortyFive, .overhead, .side]
        }
    }
}

enum CameraAngleChoice: String, CaseIterable, Identifiable {
    case eyeLevel
    case slightlyHigh
    case low
    case overhead
    case fortyFive
    case side

    var id: String { rawValue }

    var title: String {
        switch self {
        case .eyeLevel: return "Eye level"
        case .slightlyHigh: return "Slightly high"
        case .low: return "Low angle"
        case .overhead: return "Overhead"
        case .fortyFive: return "45-degree angle"
        case .side: return "From the side"
        }
    }

    var instruction: String {
        switch self {
        case .eyeLevel: return "Hold the camera level with the main subject."
        case .slightlyHigh: return "Raise the camera slightly and angle it down gently."
        case .low: return "Lower the camera and angle it upward gently."
        case .overhead: return "Hold the camera directly above and parallel to the subject."
        case .fortyFive: return "Photograph from slightly above and off to one side."
        case .side: return "Move to one side while keeping the subject clearly framed."
        }
    }

    var symbol: String {
        switch self {
        case .eyeLevel: return "camera"
        case .slightlyHigh: return "arrow.up.right"
        case .low: return "arrow.down.left"
        case .overhead: return "arrow.down"
        case .fortyFive: return "arrow.down.right"
        case .side: return "arrow.left.and.right"
        }
    }

    var guidedPosition: GuidedCameraPosition? {
        switch self {
        case .eyeLevel: return .eyeLevel
        case .slightlyHigh: return .elevated
        case .low: return .waistLevel
        case .side, .fortyFive: return .side
        case .overhead: return nil
        }
    }
}

enum ProExposureProgram: String, CaseIterable, Identifiable {
    case manual
    case shutterPriority
    case aperturePriority

    var id: String { rawValue }

    var title: String {
        switch self {
        case .manual: return "Manual"
        case .shutterPriority: return "Tv"
        case .aperturePriority: return "Av"
        }
    }
}

enum FocusExposureMode: String, CaseIterable, Identifiable {
    case auto
    case manual

    var id: String { rawValue }

    var title: String {
        switch self {
        case .auto: return "Auto"
        case .manual: return "Manual"
        }
    }
}

enum TapMeteringTarget: String, CaseIterable, Identifiable {
    case focusAndExposure
    case focus
    case exposure

    var id: String { rawValue }

    var title: String {
        switch self {
        case .focusAndExposure: return "AF + AE"
        case .focus: return "Focus"
        case .exposure: return "Exposure"
        }
    }

    var includesFocus: Bool { self != .exposure }
    var includesExposure: Bool { self != .focus }
}

struct CameraControlCapabilities: Equatable, Sendable {
    var isAvailable: Bool
    var cameraName: String
    var lensName: String
    var supportsExposureBias: Bool
    var minimumExposureBias: Double
    var maximumExposureBias: Double
    var currentExposureBias: Double
    var supportsFocusLock: Bool
    var supportsExposureLock: Bool
    var isFocusExposureLocked: Bool
    var currentISO: Double?
    var currentExposureDurationSeconds: Double?
    var currentLensAperture: Double? = nil
    var supportsCustomExposure: Bool = false
    var minimumISO: Double = 0
    var maximumISO: Double = 0
    var minimumExposureDurationSeconds: Double = 0
    var maximumExposureDurationSeconds: Double = 0
    var supportsShutterPriority: Bool = false
    var supportsAperturePriority: Bool = false
    var minimumLensAperture: Double? = nil
    var maximumLensAperture: Double? = nil
    var currentExposureTargetOffset: Double = 0
    var supportsFocusPoint: Bool = false
    var supportsExposurePoint: Bool = false
    var isFocusLocked: Bool = false
    var isExposureLocked: Bool = false

    static let unavailable = CameraControlCapabilities(
        isAvailable: false,
        cameraName: "Camera unavailable",
        lensName: "Unknown lens",
        supportsExposureBias: false,
        minimumExposureBias: 0,
        maximumExposureBias: 0,
        currentExposureBias: 0,
        supportsFocusLock: false,
        supportsExposureLock: false,
        isFocusExposureLocked: false,
        currentISO: nil,
        currentExposureDurationSeconds: nil
    )

    func clampedExposureBias(_ value: Double) -> Double {
        min(maximumExposureBias, max(minimumExposureBias, value))
    }

    func clampedISO(_ value: Double) -> Double {
        min(maximumISO, max(minimumISO, value))
    }

    func clampedExposureDuration(_ value: Double) -> Double {
        min(maximumExposureDurationSeconds, max(minimumExposureDurationSeconds, value))
    }

    func clampedLensAperture(_ value: Double) -> Double {
        guard let minimumLensAperture, let maximumLensAperture else { return value }
        return min(maximumLensAperture, max(minimumLensAperture, value))
    }

    func linkedISO(baseExposureProduct: Double, shutterSeconds: Double, adjustmentEV: Double) -> Double {
        guard shutterSeconds > 0 else { return clampedISO(maximumISO) }
        return clampedISO(baseExposureProduct * pow(2, adjustmentEV) / shutterSeconds)
    }
}

enum AssistedRecommendationKind: String, Equatable, Sendable {
    case motion
    case lowLight
    case brightSky
    case portrait
    case consistentSeries
}

enum AssistedRecommendationAction: Equatable, Sendable {
    case setExposureBias(Double)
    case setShutterTimer(Int)
    case lockFocusAndExposure
}

struct AssistedRecommendation: Equatable, Identifiable, Sendable {
    let kind: AssistedRecommendationKind
    let goal: String
    let setting: String
    let reason: String
    let tradeoff: String
    let action: AssistedRecommendationAction

    var id: AssistedRecommendationKind { kind }
}

struct AssistedRecommendationEngine {
    func recommendation(
        measurements: Measurements,
        capabilities: CameraControlCapabilities,
        shutterTimerSeconds: Int,
        recentCaptureCount: Int
    ) -> AssistedRecommendation? {
        guard capabilities.isAvailable else { return nil }

        // A delayed shutter makes it harder to catch a moving subject at the intended instant.
        if measurements.subjectMotion >= 0.2, shutterTimerSeconds > 0 {
            return AssistedRecommendation(
                kind: .motion,
                goal: "Catch the movement",
                setting: "Shutter timer Off",
                reason: "The subject is moving, so the countdown may miss the moment.",
                tradeoff: "Pressing the shutter directly can add a little camera shake.",
                action: .setShutterTimer(0)
            )
        }

        let dimScene = measurements.backgroundLuminance.map { $0 <= 55 } ?? false
        if (dimScene || measurements.cameraMotion >= 0.3), shutterTimerSeconds != 3 {
            return AssistedRecommendation(
                kind: .lowLight,
                goal: "Reduce camera shake",
                setting: "3-second timer",
                reason: dimScene
                    ? "The camera is using a low-light exposure that benefits from a steady phone."
                    : "The phone is moving enough to soften the photo.",
                tradeoff: "Brace or set down the phone; the photo will be taken three seconds later.",
                action: .setShutterTimer(3)
            )
        }

        if capabilities.supportsExposureBias,
           measurements.skyOrOpenAreaRatio >= 0.25,
           let backgroundLuminance = measurements.backgroundLuminance,
           backgroundLuminance >= 175 {
            let target = capabilities.clampedExposureBias(-0.7)
            if abs(capabilities.currentExposureBias - target) >= 0.15 {
                return AssistedRecommendation(
                    kind: .brightSky,
                    goal: "Protect the bright sky",
                    setting: String(format: "%+.1f EV", target),
                    reason: "A large bright area may lose cloud or sunset detail.",
                    tradeoff: "Foreground shadows will become darker.",
                    action: .setExposureBias(target)
                )
            }
        }

        if capabilities.supportsExposureBias,
           measurements.faceBox != nil,
           let faceLuminance = measurements.faceLuminance,
           let backgroundLuminance = measurements.backgroundLuminance {
            let difference = backgroundLuminance - faceLuminance
            if abs(difference) >= 35 {
                let target = capabilities.clampedExposureBias(difference > 0 ? 0.3 : -0.3)
                if abs(capabilities.currentExposureBias - target) >= 0.15 {
                    return AssistedRecommendation(
                        kind: .portrait,
                        goal: difference > 0 ? "Brighten the face" : "Protect face highlights",
                        setting: String(format: "%+.1f EV", target),
                        reason: difference > 0
                            ? "The face is noticeably darker than the background."
                            : "The face is noticeably brighter than the background.",
                        tradeoff: difference > 0
                            ? "Bright areas in the background may lose some detail."
                            : "The background and shadows will become darker.",
                        action: .setExposureBias(target)
                    )
                }
            }
        }

        if recentCaptureCount >= 2,
           measurements.cameraStable,
           capabilities.supportsFocusLock,
           capabilities.supportsExposureLock,
           !capabilities.isFocusExposureLocked {
            return AssistedRecommendation(
                kind: .consistentSeries,
                goal: "Keep this series consistent",
                setting: "Lock focus and exposure",
                reason: "You have taken several recent photos with a stable composition.",
                tradeoff: "Unlock the controls before the subject distance or lighting changes.",
                action: .lockFocusAndExposure
            )
        }

        return nil
    }
}

enum LandscapeCompositionPackageID: String, CaseIterable, Identifiable {
    case mountains
    case lakes
    case plains
    case plants

    var id: String { rawValue }

    var title: String {
        switch self {
        case .mountains: return "Mountains"
        case .lakes: return "Lakes & Water"
        case .plains: return "Plains & Fields"
        case .plants: return "Plants & Gardens"
        }
    }

    var description: String {
        switch self {
        case .mountains: return "Peaks, ridges, valleys, and foreground depth"
        case .lakes: return "Reflections, shorelines, rocks, reeds, and water texture"
        case .plains: return "Open sky, paths, repeating rows, and layered fields"
        case .plants: return "Garden paths, foliage layers, patterns, and details"
        }
    }

    var symbol: String {
        switch self {
        case .mountains: return "mountain.2.fill"
        case .lakes: return "water.waves"
        case .plains: return "sun.horizon.fill"
        case .plants: return "leaf.fill"
        }
    }
}

enum LandscapeLightRecommendation: String, CaseIterable, Identifiable {
    case sunriseSunset
    case mistySideLight
    case blueHour
    case sunset
    case goldenHour
    case softOvercast

    var id: String { rawValue }

    var title: String {
        switch self {
        case .sunriseSunset: return "Sunrise or sunset"
        case .mistySideLight: return "Sunrise, sunset, or mist"
        case .blueHour: return "Sunrise or blue hour"
        case .sunset: return "Sunset"
        case .goldenHour: return "Golden hour"
        case .softOvercast: return "Soft overcast"
        }
    }

    var instruction: String {
        switch self {
        case .sunriseSunset: return "Use low side light to reveal shape, depth, and natural texture."
        case .mistySideLight: return "Look for side light or mist that separates each ridge."
        case .blueHour: return "Stabilize the phone and preserve the cool color in sky and water."
        case .sunset: return "Expose for the bright sky while retaining visible foreground detail."
        case .goldenHour: return "Use warm side light to add depth without losing highlight detail."
        case .softOvercast: return "Use even cloud light to preserve natural color and fine detail."
        }
    }

    var symbol: String {
        switch self {
        case .sunriseSunset, .mistySideLight, .sunset, .goldenHour: return "sun.horizon.fill"
        case .blueHour: return "moon.haze.fill"
        case .softOvercast: return "cloud.fill"
        }
    }
}

enum LandscapeCompositionRecipe: String, CaseIterable, Identifiable {
    case mountainTrail = "MT1"
    case layeredRidges = "MT2"
    case peakOpenSky = "MT3"
    case valleyAbove = "MT4"
    case personScale = "MT5"
    case mountainDetail = "MT6"
    case lakeReflection = "LK1"
    case lakeForegroundRocks = "LK2"
    case lakeCurvingShoreline = "LK3"
    case lakeMinimal = "LK4"
    case lakeReeds = "LK5"
    case lakeWaterTexture = "LK6"
    case plainPath = "PL1"
    case plainOpenSky = "PL2"
    case plainRepeatingRows = "PL3"
    case plainSingleTree = "PL4"
    case plainForegroundTexture = "PL5"
    case plainLayeredColors = "PL6"
    case plantGardenPath = "PG1"
    case plantPortrait = "PG2"
    case plantBacklitLeaves = "PG3"
    case plantPattern = "PG4"
    case plantLayeredFoliage = "PG5"
    case plantDetail = "PG6"

    var id: String { rawValue }

    var package: LandscapeCompositionPackageID {
        switch self {
        case .mountainTrail, .layeredRidges, .peakOpenSky, .valleyAbove, .personScale, .mountainDetail:
            return .mountains
        case .lakeReflection, .lakeForegroundRocks, .lakeCurvingShoreline, .lakeMinimal, .lakeReeds, .lakeWaterTexture:
            return .lakes
        case .plainPath, .plainOpenSky, .plainRepeatingRows, .plainSingleTree, .plainForegroundTexture, .plainLayeredColors:
            return .plains
        case .plantGardenPath, .plantPortrait, .plantBacklitLeaves, .plantPattern, .plantLayeredFoliage, .plantDetail:
            return .plants
        }
    }

    var title: String {
        switch self {
        case .mountainTrail: return "Foreground trail to peak"
        case .layeredRidges: return "Layered ridgelines"
        case .peakOpenSky: return "Peak with open sky"
        case .valleyAbove: return "Valley from above"
        case .personScale: return "Person for scale"
        case .mountainDetail: return "Mountain detail"
        case .lakeReflection: return "Centered reflection"
        case .lakeForegroundRocks: return "Foreground rocks"
        case .lakeCurvingShoreline: return "Curving shoreline"
        case .lakeMinimal: return "Minimal water and sky"
        case .lakeReeds: return "Reeds at the water's edge"
        case .lakeWaterTexture: return "Moving water texture"
        case .plainPath: return "Path through the field"
        case .plainOpenSky: return "Large open sky"
        case .plainRepeatingRows: return "Repeating rows"
        case .plainSingleTree: return "Single tree"
        case .plainForegroundTexture: return "Grass or flowers in front"
        case .plainLayeredColors: return "Layered field colors"
        case .plantGardenPath: return "Garden path"
        case .plantPortrait: return "Single plant portrait"
        case .plantBacklitLeaves: return "Backlit leaves"
        case .plantPattern: return "Repeating pattern"
        case .plantLayeredFoliage: return "Layered foliage"
        case .plantDetail: return "Flower or leaf detail"
        }
    }

    var cues: [String] {
        switch self {
        case .mountainTrail:
            return ["Lower the camera near the trail.", "Use the trail to lead toward the peak."]
        case .layeredRidges:
            return ["Frame several overlapping ridges.", "Keep the brightest ridge away from the center."]
        case .peakOpenSky:
            return ["Place the peak below the center.", "Leave clean sky around its outline."]
        case .valleyAbove:
            return ["Include the valley foreground.", "Keep the horizon level and away from the center."]
        case .personScale:
            return ["Place the person away from the peak.", "Step back until the landscape remains dominant."]
        case .mountainDetail:
            return ["Isolate one ridge, texture, or patch of light.", "Remove distracting edges."]
        case .lakeReflection:
            return ["Center the shoreline horizontally.", "Keep the reflected peak or trees fully visible."]
        case .lakeForegroundRocks:
            return ["Lower the camera near stable dry rocks.", "Use them to lead into the water."]
        case .lakeCurvingShoreline:
            return ["Follow the shoreline through the frame.", "Keep its far end visible."]
        case .lakeMinimal:
            return ["Simplify the frame to water, horizon, and sky.", "Remove shoreline clutter."]
        case .lakeReeds:
            return ["Place the reeds along one edge.", "Keep open water visible beyond them."]
        case .lakeWaterTexture:
            return ["Fill the frame with ripples or flow.", "Avoid bright reflections at the edges."]
        case .plainPath:
            return ["Place the path near a lower corner.", "Let it lead toward the distance."]
        case .plainOpenSky:
            return ["Place the horizon low.", "Keep the strongest cloud or color away from dead center."]
        case .plainRepeatingRows:
            return ["Align the rows into the distance.", "Keep their convergence point visible."]
        case .plainSingleTree:
            return ["Isolate the tree against open space.", "Leave breathing room around its canopy."]
        case .plainForegroundTexture:
            return ["Focus on the nearest grass or flowers.", "Keep enough distant field to show depth."]
        case .plainLayeredColors:
            return ["Stack color bands across the frame.", "Keep their boundaries clean and level."]
        case .plantGardenPath:
            return ["Use the path as a leading line.", "Keep its destination visible."]
        case .plantPortrait:
            return ["Move to the plant's height.", "Choose a clean background behind it."]
        case .plantBacklitLeaves:
            return ["Place the light behind the leaves.", "Shift sideways until the edges glow without losing detail."]
        case .plantPattern:
            return ["Fill the frame with the pattern.", "Keep rows and edges aligned."]
        case .plantLayeredFoliage:
            return ["Separate foreground, middle, and background plants.", "Avoid merging the main leaf shapes."]
        case .plantDetail:
            return ["Move close enough to simplify the frame.", "Keep the key petal or leaf edge sharp."]
        }
    }

    var instruction: String { cues.joined(separator: " ") }

    var recommendedCameraAngle: CameraAngleChoice {
        switch self {
        case .mountainTrail, .lakeForegroundRocks, .lakeReeds, .plainPath,
             .plainForegroundTexture, .plantGardenPath, .plantBacklitLeaves:
            return .low
        case .layeredRidges, .peakOpenSky, .personScale, .lakeReflection,
             .lakeMinimal, .plainOpenSky, .plainSingleTree, .plantPortrait,
             .plantLayeredFoliage:
            return .eyeLevel
        case .valleyAbove, .lakeCurvingShoreline, .lakeWaterTexture,
             .plainRepeatingRows, .plainLayeredColors:
            return .slightlyHigh
        case .mountainDetail: return .side
        case .plantPattern: return .overhead
        case .plantDetail: return .fortyFive
        }
    }

    var recommendedLight: LandscapeLightRecommendation {
        switch self {
        case .mountainTrail: return .sunriseSunset
        case .layeredRidges: return .mistySideLight
        case .peakOpenSky: return .blueHour
        case .valleyAbove: return .sunset
        case .personScale: return .goldenHour
        case .mountainDetail: return .softOvercast
        case .lakeReflection, .lakeForegroundRocks, .lakeReeds,
             .plainPath, .plainSingleTree, .plantBacklitLeaves:
            return .sunriseSunset
        case .lakeCurvingShoreline, .plainRepeatingRows, .plainForegroundTexture:
            return .goldenHour
        case .lakeMinimal: return .blueHour
        case .plainOpenSky: return .sunset
        case .lakeWaterTexture, .plainLayeredColors, .plantGardenPath,
             .plantPortrait, .plantPattern, .plantLayeredFoliage, .plantDetail:
            return .softOvercast
        }
    }

    var safetyNote: String {
        switch self {
        case .mountainTrail:
            return "Stay on a stable marked trail; do not step into vegetation for a lower angle."
        case .layeredRidges:
            return "Use an established overlook and remain behind every barrier."
        case .peakOpenSky:
            return "Change the framing from a safe position instead of climbing for a clearer outline."
        case .valleyAbove:
            return "Never approach a cliff edge; use a protected overlook for the elevated view."
        case .personScale:
            return "Keep the person on a broad safe trail and away from drop-offs."
        case .mountainDetail:
            return "Zoom or reframe from stable ground rather than approaching loose rock."
        case .lakeReflection:
            return "Stay on a stable dry shoreline and never enter the water for symmetry."
        case .lakeForegroundRocks:
            return "Use dry stable rocks from shore; do not climb wet rocks or enter the water."
        case .lakeCurvingShoreline:
            return "Use an established path or overlook and avoid unstable banks."
        case .lakeMinimal:
            return "Compose from a safe public shoreline and remain back from soft or eroded edges."
        case .lakeReeds:
            return "Stay on the boardwalk or dry bank; do not enter reeds or wetlands."
        case .lakeWaterTexture:
            return "Angle downward from stable ground without leaning over a bank or railing."
        case .plainPath:
            return "Remain on the established path and respect field boundaries."
        case .plainOpenSky:
            return "Use a designated pullout or public path, never an active roadway."
        case .plainRepeatingRows:
            return "Photograph from an authorized edge and do not enter or damage crops."
        case .plainSingleTree:
            return "Stay on public ground and do not cross fences to improve the angle."
        case .plainForegroundTexture:
            return "Keep to the path so grass, flowers, and habitat remain undisturbed."
        case .plainLayeredColors:
            return "Use a protected overlook and remain behind barriers and fences."
        case .plantGardenPath:
            return "Stay on the maintained garden path and keep access clear for others."
        case .plantPortrait:
            return "Do not touch, bend, or move the plant to clean the background."
        case .plantBacklitLeaves:
            return "Shift only along the maintained path; do not step into planting beds."
        case .plantPattern:
            return "Use the path edge for the overhead view and never step into the bed."
        case .plantLayeredFoliage:
            return "Compose from the path without pushing through or rearranging foliage."
        case .plantDetail:
            return "Move the phone, not the plant; avoid touching petals, stems, or leaves."
        }
    }

    var exampleAssetName: String {
        switch self {
        case .mountainTrail: return "LandscapeMountainTrail"
        case .layeredRidges: return "LandscapeMountainRidges"
        case .peakOpenSky: return "LandscapeMountainPeakSky"
        case .valleyAbove: return "LandscapeMountainValley"
        case .personScale: return "LandscapeMountainScale"
        case .mountainDetail: return "LandscapeMountainDetail"
        case .lakeReflection: return "LandscapeLakeReflection"
        case .lakeForegroundRocks: return "LandscapeLakeRocks"
        case .lakeCurvingShoreline: return "LandscapeLakeShoreline"
        case .lakeMinimal: return "LandscapeLakeMinimal"
        case .lakeReeds: return "LandscapeLakeReeds"
        case .lakeWaterTexture: return "LandscapeLakeRipples"
        case .plainPath: return "LandscapePlainPath"
        case .plainOpenSky: return "LandscapePlainSky"
        case .plainRepeatingRows: return "LandscapePlainRows"
        case .plainSingleTree: return "LandscapePlainTree"
        case .plainForegroundTexture: return "LandscapePlainForeground"
        case .plainLayeredColors: return "LandscapePlainLayers"
        case .plantGardenPath: return "LandscapePlantGardenPath"
        case .plantPortrait: return "LandscapePlantPortrait"
        case .plantBacklitLeaves: return "LandscapePlantBacklit"
        case .plantPattern: return "LandscapePlantPattern"
        case .plantLayeredFoliage: return "LandscapePlantFoliage"
        case .plantDetail: return "LandscapePlantDetail"
        }
    }
}

enum FoodLightRecommendation: String, CaseIterable, Identifiable {
    case softWindow
    case broadOverhead
    case rakingSide
    case diffusedBacklight

    var id: String { rawValue }

    var title: String {
        switch self {
        case .softWindow: return "Soft window side light"
        case .broadOverhead: return "Broad diffused light"
        case .rakingSide: return "Low side light"
        case .diffusedBacklight: return "Diffused back-side light"
        }
    }

    var instruction: String {
        switch self {
        case .softWindow: return "Place the food beside a large window and turn off mixed-color room lights."
        case .broadOverhead: return "Use a large diffused source so every dish stays evenly lit with controlled glare."
        case .rakingSide: return "Let soft light skim across the food to reveal layers, crumbs, and surface texture."
        case .diffusedBacklight: return "Place a diffused light behind and to one side so steam, pours, and glossy edges separate from the background."
        }
    }

    var symbol: String { "sun.max.fill" }
}

enum FoodCompositionRecipe: String, CaseIterable, Identifiable {
    case heroPlate = "FD1"
    case overheadFlatLay = "FD2"
    case textureDetail = "FD3"
    case tableStory = "FD4"
    case ingredientFrame = "FD5"
    case pourAction = "FD6"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .heroPlate: return "Hero plate"
        case .overheadFlatLay: return "Overhead flat lay"
        case .textureDetail: return "Texture detail"
        case .tableStory: return "Table story"
        case .ingredientFrame: return "Ingredient frame"
        case .pourAction: return "Pour or action detail"
        }
    }

    var cues: [String] {
        switch self {
        case .heroPlate:
            return ["Turn the plate until its best edge faces the camera.", "Frame the entire plate at a 45-degree angle and leave a little breathing room."]
        case .overheadFlatLay:
            return ["Hold the phone parallel to the table.", "Balance the main dish with smaller items and keep the frame edges clean."]
        case .textureDetail:
            return ["Move close to one cut edge, layer, or crisp surface.", "Focus on that texture and simplify everything behind it."]
        case .tableStory:
            return ["Keep one dish as the clear hero.", "Use a glass, napkin, or side plate to create foreground and background depth."]
        case .ingredientFrame:
            return ["Place the finished dish near the center.", "Arrange only a few relevant ingredients around it as a loose frame."]
        case .pourAction:
            return ["Set the phone before the pour begins.", "Keep the landing point sharp and leave room for the stream above it."]
        }
    }

    var instruction: String { cues.joined(separator: " ") }

    var recommendedCameraAngle: CameraAngleChoice {
        switch self {
        case .heroPlate, .tableStory, .pourAction: return .fortyFive
        case .overheadFlatLay, .ingredientFrame: return .overhead
        case .textureDetail: return .side
        }
    }

    var recommendedLight: FoodLightRecommendation {
        switch self {
        case .heroPlate, .tableStory: return .softWindow
        case .overheadFlatLay, .ingredientFrame: return .broadOverhead
        case .textureDetail: return .rakingSide
        case .pourAction: return .diffusedBacklight
        }
    }

    var safetyNote: String {
        switch self {
        case .heroPlate, .tableStory:
            return "Set hot plates on a stable surface and keep the phone clear of steam and serving traffic."
        case .overheadFlatLay, .ingredientFrame:
            return "Use a secure overhead position; never stand on a chair or hold the phone above an active flame."
        case .textureDetail:
            return "Move the phone toward the food only after knives and hot cookware are set safely aside."
        case .pourAction:
            return "Keep the phone supported and away from hot liquid, splashes, and the pourer's working space."
        }
    }

    var exampleAssetName: String {
        switch self {
        case .heroPlate: return "FoodHeroPlate"
        case .overheadFlatLay: return "FoodOverheadFlatLay"
        case .textureDetail: return "FoodTextureDetail"
        case .tableStory: return "FoodTableStory"
        case .ingredientFrame: return "FoodIngredientFrame"
        case .pourAction: return "FoodPourAction"
        }
    }
}

struct SituationClassifier {
    private(set) var recommendation: PhotographicSituation = .personScene
    private var candidate: PhotographicSituation?
    private var candidateFrameCount = 0
    private let requiredStableFrames: Int

    init(requiredStableFrames: Int = 3) {
        self.requiredStableFrames = max(1, requiredStableFrames)
    }

    mutating func update(with measurements: Measurements) -> PhotographicSituation {
        guard let next = Self.candidate(for: measurements) else {
            candidate = nil
            candidateFrameCount = 0
            return recommendation
        }

        guard next != recommendation else {
            candidate = nil
            candidateFrameCount = 0
            return recommendation
        }

        if candidate == next {
            candidateFrameCount += 1
        } else {
            candidate = next
            candidateFrameCount = 1
        }

        if candidateFrameCount >= requiredStableFrames {
            recommendation = next
            candidate = nil
            candidateFrameCount = 0
        }
        return recommendation
    }

    static func candidate(for measurements: Measurements) -> PhotographicSituation? {
        if let group = measurements.groupAnalysis,
           max(group.peopleCount, group.faceCount) >= 2 {
            return .group
        }

        if let person = measurements.personBox {
            if measurements.subjectMotion >= 0.16 {
                return .action
            }
            let personArea = person.rect.width * person.rect.height
            let faceArea = measurements.faceBox.map { $0.rect.width * $0.rect.height } ?? 0
            if personArea >= 0.2 || faceArea >= 0.035 {
                return .portrait
            }
            return .personScene
        }

        if measurements.horizonConfidence >= 0.45 {
            return .landscape
        }

        if let object = measurements.salientObjectBox {
            let area = object.rect.width * object.rect.height
            if object.confidence >= 0.35, area >= 0.18 {
                return .closeUp
            }
        }

        if measurements.skyOrOpenAreaRatio >= 0.5 {
            return .landscape
        }

        // Keep the last stable recommendation when the current frame is ambiguous.
        return nil
    }
}

struct GroupAnalysis: Equatable {
    var peopleCount: Int
    var faceCount: Int
    var groupBounds: CGRect?
    var faceVisibilityRatio: Double
    var edgeCrowdingScore: Double
    var spacingScore: Double?
}

struct DetectionPoint: Equatable {
    var point: CGPoint
    var confidence: CGFloat
}

struct FaceAnalysis: Equatable {
    var confidence: Double
    var landmarkPointCount: Int
    var eyeVisibilityScore: Double
    var yawEstimate: Double?
    var pitchEstimate: Double?
    var occlusionScore: Double
}

struct FaceLandmarkGeometry: Equatable {
    var leftEye: [CGPoint]
    var rightEye: [CGPoint]
    var leftEyebrow: [CGPoint]
    var rightEyebrow: [CGPoint]
    var nose: [CGPoint]
    var outerLips: [CGPoint]
    var faceContour: [CGPoint]

    var hasEyes: Bool {
        leftEye.count >= 3 && rightEye.count >= 3
    }

    var hasLips: Bool {
        outerLips.count >= 4
    }
}

struct PoseAnalysis: Equatable {
    var confidence: Double
    var visibleKeypointCount: Int
    var shoulderLineAngleDegrees: Double?
    var shoulderHeightAsymmetry: Double?
    var torsoAngleDegrees: Double?
    var wristToFaceDistance: Double?
    var armVisibilityScore: Double
    var stanceWidth: Double?
    var headToTorsoRatio: Double?
    var shouldersHighScore: Double?
    var bodySquarenessScore: Double?
    var bodyProfileScore: Double?
    var armsFlatAgainstBodyScore: Double?
    var minWristEdgeDistance: Double?
}

enum PosePackageID: String, CaseIterable, Identifiable {
    case neutral
    case feminine
    case masculine
    case professional
    case groupPortrait

    var id: String {
        rawValue
    }

    var title: String {
        switch self {
        case .neutral:
            return "Natural"
        case .feminine:
            return "Feminine"
        case .masculine:
            return "Masculine"
        case .professional:
            return "Professional"
        case .groupPortrait:
            return "Group"
        }
    }
}

struct PosePackage: Equatable {
    let id: PosePackageID
    let title: String
    let tipOverrides: [String: PoseTip]
}

struct PoseTip: Equatable {
    let issueType: String
    let recipient: String
    let instruction: String
    let successCondition: String
    let priorityAdjustment: Double
}

struct ReframeSuggestion: Equatable {
    var cropRect: CGRect
    var targetAspectRatio: CGFloat
    var instruction: String
    var confidence: Double
    var reason: String
}

enum ReviewTreatment: String, CaseIterable, Identifiable {
    case portraitPolish
    case landscapePolish
    case generalEnhance

    var id: String { rawValue }

    var title: String {
        switch self {
        case .portraitPolish: return "Portrait Polish"
        case .landscapePolish: return "Landscape Polish"
        case .generalEnhance: return "General Enhance"
        }
    }

    var shortTitle: String {
        switch self {
        case .portraitPolish: return "Portrait"
        case .landscapePolish: return "Landscape"
        case .generalEnhance: return "Enhance"
        }
    }
}

enum CapturePolishChoice: String, CaseIterable, Identifiable {
    case off
    case generalEnhance
    case portraitPolish
    case landscapePolish

    var id: String { rawValue }

    var title: String {
        switch self {
        case .off: return "Off"
        case .generalEnhance: return "General Enhance"
        case .portraitPolish: return "Portrait Polish"
        case .landscapePolish: return "Landscape Polish"
        }
    }

    var symbol: String {
        switch self {
        case .off: return "circle.slash"
        case .generalEnhance: return "wand.and.stars"
        case .portraitPolish: return "person.crop.circle"
        case .landscapePolish: return "mountain.2"
        }
    }

    static func levelName(_ level: Int) -> String {
        switch max(1, min(5, level)) {
        case 1: return "Light"
        case 2: return "Natural"
        case 3: return "Polished"
        case 4: return "Strong"
        default: return "Max"
        }
    }
}

enum EffectApplicationMode: String, CaseIterable, Identifiable {
    case auto
    case custom
    case off

    var id: String { rawValue }

    var title: String {
        switch self {
        case .auto: return "Auto"
        case .custom: return "Custom"
        case .off: return "Off"
        }
    }
}

enum PhotoFilterChoice: String, CaseIterable, Identifiable {
    case auto
    case none
    case custom
    case natural
    case soft
    case bright
    case vivid
    case blueSky
    case golden
    case fresh
    case nightClear

    var id: String { rawValue }

    static let namedPresets: [PhotoFilterChoice] = [
        .natural, .soft, .bright, .vivid, .blueSky, .golden, .fresh, .nightClear
    ]

    var title: String {
        switch self {
        case .auto: return "Auto"
        case .none: return "None"
        case .custom: return "Custom"
        case .natural: return "Natural"
        case .soft: return "Soft"
        case .bright: return "Bright"
        case .vivid: return "Vivid"
        case .blueSky: return "Blue Sky"
        case .golden: return "Golden"
        case .fresh: return "Fresh"
        case .nightClear: return "Night Clear"
        }
    }

    var symbol: String {
        switch self {
        case .auto: return "wand.and.stars"
        case .none: return "circle.slash"
        case .custom: return "slider.horizontal.3"
        case .natural: return "leaf"
        case .soft: return "cloud"
        case .bright: return "sun.max"
        case .vivid: return "paintpalette"
        case .blueSky: return "cloud.sun"
        case .golden: return "sun.horizon"
        case .fresh: return "camera.macro"
        case .nightClear: return "moon.stars"
        }
    }

    func resolved(for situation: PhotographicSituation) -> PhotoFilterChoice {
        guard self == .auto else { return self }
        switch situation {
        case .auto, .portrait, .group, .personScene:
            return .natural
        case .landscape:
            return .blueSky
        case .action:
            return .vivid
        case .closeUp:
            return .bright
        case .food:
            return .fresh
        }
    }

    var isConcreteFilter: Bool {
        self != .auto && self != .none
    }

    var defaultSettings: PhotoFilterSettings {
        switch self {
        case .auto, .none:
            return .zero
        case .custom:
            return .zero
        case .natural:
            return PhotoFilterSettings(exposure: 0, warmth: 0, color: 1, contrast: 1, softness: 0, detail: 1, blueSky: 0)
        case .soft:
            return PhotoFilterSettings(exposure: 1, warmth: 1, color: 1, contrast: -1, softness: 3, detail: 0, blueSky: 0)
        case .bright:
            return PhotoFilterSettings(exposure: 3, warmth: 0, color: 1, contrast: 1, softness: 0, detail: 1, blueSky: 0)
        case .vivid:
            return PhotoFilterSettings(exposure: 0, warmth: 0, color: 4, contrast: 3, softness: 0, detail: 2, blueSky: 0)
        case .blueSky:
            return PhotoFilterSettings(exposure: 0, warmth: -1, color: 3, contrast: 2, softness: 0, detail: 2, blueSky: 5)
        case .golden:
            return PhotoFilterSettings(exposure: 0, warmth: 4, color: 2, contrast: 1, softness: 1, detail: 1, blueSky: 0)
        case .fresh:
            return PhotoFilterSettings(exposure: 1, warmth: 1, color: 3, contrast: 2, softness: 0, detail: 2, blueSky: 0)
        case .nightClear:
            return PhotoFilterSettings(exposure: 2, warmth: -1, color: 1, contrast: 2, softness: 2, detail: 2, blueSky: 0)
        }
    }
}

struct PhotoFilterSettings: Equatable {
    var exposure: Int
    var warmth: Int
    var color: Int
    var contrast: Int
    var softness: Int
    var detail: Int
    var blueSky: Int

    static let zero = PhotoFilterSettings(
        exposure: 0,
        warmth: 0,
        color: 0,
        contrast: 0,
        softness: 0,
        detail: 0,
        blueSky: 0
    )

    var isActive: Bool { self != .zero }

    func scaled(by strength: Int) -> PhotoFilterSettings {
        let scale = Double(max(0, min(5, strength))) / 3
        return PhotoFilterSettings(
            exposure: scaled(exposure, by: scale, range: -5...5),
            warmth: scaled(warmth, by: scale, range: -5...5),
            color: scaled(color, by: scale, range: 0...5),
            contrast: scaled(contrast, by: scale, range: -5...5),
            softness: scaled(softness, by: scale, range: 0...5),
            detail: scaled(detail, by: scale, range: 0...5),
            blueSky: scaled(blueSky, by: scale, range: 0...5)
        )
    }

    private func scaled(_ value: Int, by scale: Double, range: ClosedRange<Int>) -> Int {
        max(range.lowerBound, min(range.upperBound, Int((Double(value) * scale).rounded())))
    }
}

enum ShutterLongPressAction: String, CaseIterable, Identifiable {
    case burst
    case timer
    case disabled

    var id: String { rawValue }

    var title: String {
        switch self {
        case .burst: return "Burst"
        case .timer: return "Timer"
        case .disabled: return "Disabled"
        }
    }

    var description: String {
        switch self {
        case .burst:
            return "Hold to take a series; release to stop. The timer is skipped."
        case .timer:
            return "Hold to start the selected shutter countdown."
        case .disabled:
            return "Holding the shutter does nothing; a short tap still takes one photo."
        }
    }
}

struct BeautifySettings: Equatable {
    var strength: Int = 0
    var landscapeSkyEnabled: Bool = true
    var landscapeColorEnabled: Bool = true
    var faceBrightnessEnabled: Bool = true
    var skinSmoothingEnabled: Bool = true
    var blemishReductionEnabled: Bool = true
    var eyeEnlargementEnabled: Bool = true
    var lipPlumpingEnabled: Bool = true

    var normalizedStrength: Double {
        Double(max(0, min(5, strength))) / 5
    }

    var levelName: String {
        switch max(0, min(5, strength)) {
        case 0: return "Original"
        case 1: return "Subtle"
        case 2: return "Natural"
        case 3: return "Polished"
        case 4: return "Max"
        default: return "Glam"
        }
    }
}

enum PortraitBeautifierPreset: String, CaseIterable, Identifiable {
    case natural
    case polished
    case glam
    case maximum
    case custom

    var id: String { rawValue }

    var title: String {
        switch self {
        case .natural: return "Natural"
        case .polished: return "Polished"
        case .glam: return "Glam"
        case .maximum: return "Max"
        case .custom: return "Custom"
        }
    }

    var defaultSettings: BeautifySettings {
        var settings = BeautifySettings()
        settings.landscapeSkyEnabled = false
        settings.landscapeColorEnabled = false
        switch self {
        case .natural:
            settings.strength = 2
            settings.eyeEnlargementEnabled = false
            settings.lipPlumpingEnabled = false
        case .polished:
            settings.strength = 3
            settings.lipPlumpingEnabled = false
        case .glam:
            settings.strength = 5
            settings.eyeEnlargementEnabled = false
            settings.lipPlumpingEnabled = false
        case .maximum:
            settings.strength = 4
        case .custom:
            break
        }
        return settings
    }
}

enum LandscapeBeautifierPreset: String, CaseIterable, Identifiable {
    case natural
    case vivid
    case dramatic
    case custom

    var id: String { rawValue }

    var title: String {
        switch self {
        case .natural: return "Natural"
        case .vivid: return "Vivid"
        case .dramatic: return "Dramatic"
        case .custom: return "Custom"
        }
    }

    var defaultSettings: BeautifySettings {
        var settings = BeautifySettings()
        settings.faceBrightnessEnabled = false
        settings.skinSmoothingEnabled = false
        settings.blemishReductionEnabled = false
        settings.eyeEnlargementEnabled = false
        settings.lipPlumpingEnabled = false
        switch self {
        case .natural:
            settings.strength = 2
            settings.landscapeSkyEnabled = false
        case .vivid:
            settings.strength = 3
        case .dramatic:
            settings.strength = 4
        case .custom:
            break
        }
        return settings
    }
}

struct EnhanceSettings: Equatable {
    var strength: Int = 0
    var autoToneEnabled: Bool = true
    var warmthEnabled: Bool = true
    var vibranceEnabled: Bool = true
    var clarityEnabled: Bool = true
    var noiseReductionEnabled: Bool = true
    var subjectEmphasisEnabled: Bool = true

    var normalizedStrength: Double {
        Double(max(0, min(5, strength))) / 5
    }

    var levelName: String {
        switch max(0, min(5, strength)) {
        case 0: return "Original"
        case 1: return "Natural"
        case 2: return "Balanced"
        case 3: return "Vivid"
        case 4: return "Dramatic"
        default: return "Max"
        }
    }
}

struct EnhanceResult: Equatable {
    var settings: EnhanceSettings
    var debugValues: [String: Double]
}

struct BeautifyResult: Equatable {
    var settings: BeautifySettings
    var faceDetected: Bool
    var personDetected: Bool
    var landscapeApplied: Bool
    var landscapeColorApplied: Bool
    var skyApplied: Bool
    var debugValues: [String: Double]
}

enum VoiceShutterCommand {
    static let spokenExamples = ["Cheese", "Take photo", "Take a picture", "Capture photo", "Snap a photo"]

    static func matches(_ transcript: String, customPhrase: String? = nil) -> Bool {
        let words = normalizedWords(in: transcript)

        if let customPhrase {
            let customWords = normalizedWords(in: customPhrase)
            if !customWords.isEmpty, contains(customWords, in: words) { return true }
        }

        if words.contains("cheese") { return true }

        let phrases = [
            ["take", "photo"],
            ["take", "a", "photo"],
            ["take", "picture"],
            ["take", "a", "picture"],
            ["capture", "photo"],
            ["capture", "a", "photo"],
            ["capture", "picture"],
            ["capture", "a", "picture"],
            ["snap", "photo"],
            ["snap", "a", "photo"],
            ["snap", "picture"],
            ["snap", "a", "picture"]
        ]
        return phrases.contains { contains($0, in: words) }
    }

    private static func normalizedWords(in phrase: String) -> [String] {
        phrase
            .lowercased()
            .components(separatedBy: CharacterSet.letters.inverted)
            .filter { !$0.isEmpty }
    }

    private static func contains(_ phrase: [String], in words: [String]) -> Bool {
        guard !phrase.isEmpty, phrase.count <= words.count else { return false }
        return words.indices.contains { index in
            let endIndex = index + phrase.count
            guard endIndex <= words.count else { return false }
            return Array(words[index..<endIndex]) == phrase
        }
    }
}

enum ShutterTimerDelay: Int, CaseIterable, Identifiable {
    case off = 0
    case threeSeconds = 3
    case fiveSeconds = 5
    case tenSeconds = 10

    var id: Int { rawValue }

    var title: String {
        rawValue == 0 ? "Off" : "\(rawValue)s"
    }
}

struct PhotoIssue: Identifiable, Equatable {
    let type: String
    let severity: Double
    let confidence: Double
    let priority: Double
    let recipient: String
    let instruction: String
    let successCondition: String
    let cooldownMilliseconds: Int
    let reasonData: [String: Double]
    let tone: AdviceTone

    var id: String {
        type
    }
}
