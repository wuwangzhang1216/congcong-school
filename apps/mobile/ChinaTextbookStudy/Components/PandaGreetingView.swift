import SwiftUI

extension ProgressStore {
    var pandaGreeting: PandaGreeting {
        progress.studyActivity.greeting(streak: progress.streak)
    }
}

extension PandaMood {
    // Preserve the animated, equipped outfit on the trail and result screen.
    var pose: MascotMood {
        switch self {
        case .happy: .wave
        case .excited: .cheer
        case .proud: .proud
        case .longing, .sad: .sad
        case .pout: .embarrassed
        case .tired, .sleeping: .think
        }
    }
}

struct PandaGreetingView: View {
    let greeting: PandaGreeting

    var body: some View {
        HStack(spacing: 10) {
            PandaPortrait(mood: greeting.mood, size: 44)
            Text(greeting.message)
                .duoFont(.body, weight: .bold)
                .foregroundStyle(DuoColors.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("panda-greeting")
    }
}
