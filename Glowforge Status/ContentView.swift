import SwiftUI

extension Color {
    static let brand = Color(red: 17.0/255, green: 161.0/255, blue: 186.0/255)
}

// MARK: - Root popover content

struct ContentView: View {
    @Environment(GlowforgeService.self) private var service

    var body: some View {
        VStack(spacing: 0) {
            HeaderBar()
            Divider().overlay(Color.white.opacity(0.08))
            if service.isAuthenticated {
                MachineList()
            } else {
                SignInPrompt()
            }
            Divider().overlay(Color.white.opacity(0.08))
            FooterBar()
        }
        .frame(width: 300)
        .background(Color(red: 0.11, green: 0.11, blue: 0.12))
    }
}

// MARK: - Header

struct HeaderBar: View {
    @Environment(GlowforgeService.self) private var service

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "rays")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(.brand)
            Text("Glowforge")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(.white)
            Spacer()
            if service.isLoading {
                ProgressView()
                    .scaleEffect(0.55)
                    .frame(width: 16, height: 16)
            } else {
                Button {
                    service.refresh()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(Color.white.opacity(0.45))
                }
                .buttonStyle(.plain)
                .help("Refresh")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }
}

// MARK: - Machine list

struct MachineList: View {
    @Environment(GlowforgeService.self) private var service

    var body: some View {
        if service.machines.isEmpty && !service.isLoading {
            Text("No machines found")
                .font(.system(size: 12))
                .foregroundColor(Color.white.opacity(0.35))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 22)
        } else {
            // Redraws every second so time remaining counts down live
            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                VStack(spacing: 0) {
                    ForEach(Array(service.machines.enumerated()), id: \.element.id) { index, machine in
                        MachineRow(machine: machine, now: ctx.date)
                        if index < service.machines.count - 1 {
                            Divider()
                                .overlay(Color.white.opacity(0.06))
                                .padding(.leading, 14)
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Single machine row

struct MachineRow: View {
    let machine: GlowforgeMachine
    var now: Date = Date()

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            // Machine name + status badge
            HStack(spacing: 7) {
                Circle()
                    .fill(machine.machineState.color)
                    .frame(width: 7, height: 7)
                    .shadow(color: machine.machineState.color.opacity(0.9), radius: 3, x: 0, y: 0)

                Text(machine.displayName)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(.white)
                    .lineLimit(1)

                Spacer()

                StatusBadge(state: machine.machineState)
            }

            // Print title
            if let title = machine.printTitle {
                HStack(spacing: 6) {
                    Image(systemName: "doc.text")
                        .font(.system(size: 10))
                        .foregroundColor(Color.white.opacity(0.35))
                    Text(title)
                        .font(.system(size: 11))
                        .foregroundColor(Color.white.opacity(0.55))
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                .padding(.leading, 14)
            }

            // Live countdown + progress bar
            if let seconds = machine.secondsRemaining(at: now), seconds > 0 {
                HStack(spacing: 6) {
                    Image(systemName: "timer")
                        .font(.system(size: 10))
                        .foregroundColor(Color.white.opacity(0.4))
                    Text(machine.timeRemainingText(at: now))
                        .font(.system(size: 11, weight: .regular, design: .monospaced))
                        .foregroundColor(.brand)
                }
                .padding(.leading, 14)

                if let progress = machine.printProgress(at: now) {
                    JobProgressBar(value: progress)
                        .padding(.leading, 14)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }
}

// MARK: - Status badge

struct StatusBadge: View {
    let state: MachineState

    var body: some View {
        Text(state.displayText.uppercased())
            .font(.system(size: 9, weight: .bold, design: .monospaced))
            .foregroundColor(state.color)
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background(state.color.opacity(0.14))
            .clipShape(RoundedRectangle(cornerRadius: 3))
    }
}

// MARK: - Progress bar

struct JobProgressBar: View {
    let value: Double   // 0.0 – 1.0

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(Color.white.opacity(0.08))
                RoundedRectangle(cornerRadius: 2)
                    .fill(LinearGradient(
                        colors: [.brand, Color(red: 0.04, green: 0.75, blue: 0.9)],
                        startPoint: .leading,
                        endPoint: .trailing
                    ))
                    .frame(width: geo.size.width * min(max(value, 0), 1))
            }
        }
        .frame(height: 3)
    }
}

// MARK: - Unauthenticated state

struct SignInPrompt: View {
    @Environment(GlowforgeService.self) private var service

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "person.crop.circle.badge.questionmark")
                .font(.system(size: 32))
                .foregroundColor(Color.white.opacity(0.25))

            VStack(spacing: 4) {
                Text("Not signed in")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.white)
                Text("Sign in to view your machine status")
                    .font(.system(size: 11))
                    .foregroundColor(Color.white.opacity(0.4))
                    .multilineTextAlignment(.center)
            }

            Button("Sign In with Glowforge") {
                service.login()
            }
            .buttonStyle(OrangeButtonStyle())
        }
        .padding(.vertical, 28)
        .padding(.horizontal, 20)
    }
}

// MARK: - Footer

struct FooterBar: View {
    @Environment(GlowforgeService.self) private var service

    var body: some View {
        HStack {
            if let ts = service.lastUpdated {
                Text("Updated \(ts, format: .relative(presentation: .named))")
                    .font(.system(size: 10))
                    .foregroundColor(Color.white.opacity(0.25))
            }
            Spacer()
            if service.isAuthenticated {
                Button("Sign Out") {
                    Task { await service.logout() }
                }
                .buttonStyle(.plain)
                .font(.system(size: 10))
                .foregroundColor(Color.white.opacity(0.3))
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
    }
}

// MARK: - Button style

struct OrangeButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .semibold))
            .foregroundColor(.white)
            .padding(.horizontal, 18)
            .padding(.vertical, 8)
            .background(Color.brand.opacity(configuration.isPressed ? 0.75 : 1))
            .clipShape(RoundedRectangle(cornerRadius: 7))
    }
}

#Preview {
    ContentView()
        .environment(GlowforgeService())
}
