import SwiftUI

struct IncomingCallView: View {
    let call: CallActivity
    @ObservedObject var communication: CommunicationManager
    let accent: Color
    let onOpenApp: () -> Void
    private var _pulse = State(initialValue: false)

    private var pulse: Bool {
        get { _pulse.wrappedValue }
        nonmutating set { _pulse.wrappedValue = newValue }
    }

    private var providerColor: Color {
        Color(hex: call.provider.accentHex)
    }

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 14) {
                // Pulsing caller avatar + app icon badge
                ZStack {
                    Circle()
                        .stroke(providerColor.opacity(pulse ? 0.0 : 0.45), lineWidth: 2)
                        .frame(width: pulse ? 70 : 54, height: pulse ? 70 : 54)
                        .animation(.easeOut(duration: 1.4).repeatForever(autoreverses: false), value: pulse)

                    Circle()
                        .fill(
                            LinearGradient(
                                colors: [providerColor.opacity(0.32), IslandPalette.cardFill],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 54, height: 54)
                        .overlay(
                            Circle()
                                .strokeBorder(providerColor.opacity(0.55), lineWidth: 1.2)
                        )

                    Text(call.callerInitials)
                        .font(.system(size: 19, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)

                    Image(systemName: call.provider.symbol)
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 20, height: 20)
                        .background(providerColor, in: Circle())
                        .overlay(Circle().stroke(Color.black, lineWidth: 1.5))
                        .offset(x: 19, y: 19)
                }
                .frame(width: 64, height: 64)

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        IslandTag(text: call.appName, tint: providerColor)
                        HStack(spacing: 3) {
                            Image(systemName: call.mediaKind.symbol)
                                .font(.system(size: 8.5, weight: .bold))
                            Text(call.mediaKind.label)
                                .font(.system(size: 8.5, weight: .semibold, design: .rounded))
                        }
                        .foregroundStyle(.white.opacity(0.78))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2.5)
                        .background(Capsule().fill(.white.opacity(0.10)))
                    }

                    Text(call.callerName)
                        .font(.system(size: 17, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .lineLimit(1)

                    if let status = call.statusMessage ?? call.callerDetail {
                        Text(status)
                            .font(.system(size: 10.5, weight: .medium, design: .rounded))
                            .foregroundStyle(call.requiresAccessibilityForControls ? Color.orange.opacity(0.92) : .white.opacity(0.65))
                            .lineLimit(2)
                    }
                }

                Spacer(minLength: 4)

                // Decline & Answer buttons
                HStack(spacing: 12) {
                    Button(action: { communication.declineCurrentCall() }) {
                        VStack(spacing: 3) {
                            Image(systemName: "phone.down.fill")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(width: 42, height: 42)
                                .background(Color.red, in: Circle())
                                .shadow(color: Color.red.opacity(0.38), radius: 8, y: 3)
                            Text("Decline")
                                .font(.system(size: 9, weight: .semibold, design: .rounded))
                                .foregroundStyle(.white.opacity(0.72))
                        }
                    }
                    .buttonStyle(.plain)
                    .help(call.canDirectDecline ? "Decline call" : "Open \(call.appName) to decline")

                    Button(action: { communication.answerCurrentCall() }) {
                        VStack(spacing: 3) {
                            Image(systemName: call.mediaKind == .video ? "video.fill" : "phone.fill")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(width: 42, height: 42)
                                .background(Color.green, in: Circle())
                                .shadow(color: Color.green.opacity(0.42), radius: 8, y: 3)
                            Text("Answer")
                                .font(.system(size: 9, weight: .semibold, design: .rounded))
                                .foregroundStyle(.white.opacity(0.88))
                        }
                    }
                    .buttonStyle(.plain)
                    .help(call.canDirectAnswer ? "Answer call" : "Open \(call.appName) to answer")
                }
            }

            HStack(spacing: 8) {
                Button(action: onOpenApp) {
                    Label("Open \(call.appName)", systemImage: "arrow.up.forward.app")
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.85))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(.white.opacity(0.09)))
                }
                .buttonStyle(.plain)

                if call.requiresAccessibilityForControls {
                    Button(action: { communication.requestAccessibilityPermission() }) {
                        Label("Enable Direct Controls", systemImage: "lock.open.fill")
                            .font(.system(size: 10, weight: .semibold, design: .rounded))
                            .foregroundStyle(.orange)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Capsule().fill(Color.orange.opacity(0.16)))
                    }
                    .buttonStyle(.plain)
                    .help("Grant Accessibility permission so MacPilot can press Answer/Decline directly inside \(call.appName)")
                }

                Spacer()

                if communication.hadMediaPlayingBeforeCall {
                    Text("Media session preserved")
                        .font(.system(size: 9.5, weight: .medium, design: .rounded))
                        .foregroundStyle(IslandPalette.cyan.opacity(0.82))
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .onAppear { pulse = true }
    }
}

struct ActiveCallView: View {
    let call: CallActivity
    @ObservedObject var communication: CommunicationManager
    let accent: Color
    let onOpenApp: () -> Void

    private var providerColor: Color {
        Color(hex: call.provider.accentHex)
    }

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 14) {
                ZStack {
                    Circle()
                        .fill(providerColor.opacity(0.24))
                        .frame(width: 50, height: 50)
                        .overlay(Circle().strokeBorder(providerColor.opacity(0.5), lineWidth: 1))
                    Text(call.callerInitials)
                        .font(.system(size: 17, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                    Image(systemName: call.provider.symbol)
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 18, height: 18)
                        .background(providerColor, in: Circle())
                        .overlay(Circle().stroke(Color.black, lineWidth: 1.5))
                        .offset(x: 18, y: 18)
                }

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        IslandTag(text: call.appName, tint: providerColor)
                        if call.phase == .active {
                            TimelineView(.periodic(from: .now, by: 1.0)) { context in
                                Text(call.formattedDuration(at: context.date))
                                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                                    .foregroundStyle(.green)
                            }
                        } else {
                            Text(call.phase.label)
                                .font(.system(size: 10, weight: .semibold, design: .rounded))
                                .foregroundStyle(.orange)
                        }
                    }

                    Text(call.callerName)
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .lineLimit(1)

                    HStack(spacing: 6) {
                        Circle()
                            .fill(call.isMuted ? Color.orange : Color.green)
                            .frame(width: 6, height: 6)
                        Text(call.isMuted ? "Microphone Muted" : (call.mediaKind == .video ? "Video Call Active" : "Voice Call Active"))
                            .font(.system(size: 10, weight: .medium, design: .rounded))
                            .foregroundStyle(.white.opacity(0.66))
                    }
                }

                Spacer(minLength: 4)

                ReactiveAudioSpectrum(active: !call.isMuted && call.phase == .active, tint: call.isMuted ? .orange : .green, barCount: 5, maxHeight: 22)
            }

            HStack(spacing: 10) {
                Button(action: { communication.toggleMuteCurrentCall() }) {
                    Label(call.isMuted ? "Unmute" : "Mute", systemImage: call.isMuted ? "mic.slash.fill" : "mic.fill")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(call.isMuted ? .black : .white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(Capsule().fill(call.isMuted ? Color.orange : Color.white.opacity(0.14)))
                }
                .buttonStyle(.plain)
                .help(call.canDirectMute ? "Toggle microphone mute" : "Open \(call.appName) to mute")

                Button(action: onOpenApp) {
                    Label("Open \(call.appName)", systemImage: "arrow.up.forward.app")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.88))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(Capsule().fill(.white.opacity(0.10)))
                }
                .buttonStyle(.plain)

                Spacer()

                Button(action: { communication.endCurrentCall() }) {
                    Label("End", systemImage: "phone.down.fill")
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(Capsule().fill(Color.red))
                }
                .buttonStyle(.plain)
                .help(call.canDirectEnd ? "End call" : "Open \(call.appName) to end")
            }

            if let msg = call.statusMessage ?? (communication.hadMediaPlayingBeforeCall ? "Previous media preserved — press Play when ready after call." : nil) {
                Text(msg)
                    .font(.system(size: 9.5, weight: .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(0.55))
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
    }
}
