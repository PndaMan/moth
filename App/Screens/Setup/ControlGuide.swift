import SwiftUI

/// An app can't put a button in Control Center itself, so this shows the four moves, one after the other.
struct ControlGuide: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var step = 0
    private let steps: [LocalizedStringKey] = ["Swipe down from the corner", "Tap +", "Tap Add a Control", "Pick Moth"]

    var body: some View {
        VStack(spacing: 26) {
            GuidePhone(step: step)
                .frame(width: 190, height: 300)
                .padding(.top, 34)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                ForEach(steps.indices, id: \.self) { index in
                    Button {
                        withAnimation(.smooth) { step = index }
                    } label: {
                        HStack(spacing: 14) {
                            Text(verbatim: "\(index + 1)")
                                .font(.subheadline.weight(.bold).monospacedDigit())
                                .foregroundStyle(step == index ? Color.limeInk : .white)
                                .frame(width: 28, height: 28)
                                .background(step == index ? Color.lime : .white.opacity(0.16), in: .circle)
                            Text(steps[index])
                                .font(.body.weight(.semibold))
                                .foregroundStyle(step == index ? .white : Color.quiet)
                            Spacer(minLength: 0)
                        }
                        .frame(minHeight: 44)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 32)
            Spacer(minLength: 0)
            Button("Got it") { dismiss() }
                .buttonStyle(.main)
                .padding(.horizontal, 24)
                .padding(.bottom, 10)
        }
        .foregroundStyle(.white)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .preferredColorScheme(.dark)
        .task(id: step) {
            guard !still else { return }
            try? await Task.sleep(for: .seconds(2.2))
            guard !Task.isCancelled else { return }
            withAnimation(.smooth(duration: 0.5)) { step = (step + 1) % steps.count }
        }
    }
}

/// A small phone acting out each move.
private struct GuidePhone: View {
    var step: Int

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 34, style: .continuous)
                .fill(LinearGradient(colors: [Color(hex: 0x35506B), Color(hex: 0x1A2230)], startPoint: .top, endPoint: .bottom))
            Group {
                switch step {
                case 0: home
                case 1: center
                case 2: editing
                default: gallery
                }
            }
            .padding(16)
            .transition(.opacity)
            Capsule().fill(.black).frame(width: 56, height: 16).frame(maxHeight: .infinity, alignment: .top).padding(.top, 9)
        }
        .clipShape(.rect(cornerRadius: 34, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 34, style: .continuous).strokeBorder(.white.opacity(0.35), lineWidth: 3))
    }

    private var home: some View {
        ZStack(alignment: .topTrailing) {
            LazyVGrid(columns: Array(repeating: GridItem(spacing: 12), count: 4), spacing: 12) {
                ForEach(0..<12, id: \.self) { _ in tile(.white.opacity(0.16)).aspectRatio(1, contentMode: .fit) }
            }
            .padding(.top, 34)
            Swipe()
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private var center: some View {
        VStack {
            HStack {
                Image(systemName: "plus").font(.system(size: 13, weight: .bold)).frame(width: 30, height: 30)
                    .background(.white.opacity(0.24), in: .circle)
                    .overlay(Halo(shape: Circle()))
                Spacer()
            }
            controls(moth: false).padding(.top, 8)
        }
        .padding(.top, 14)
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private var editing: some View {
        VStack {
            controls(moth: false).padding(.top, 30).opacity(0.5)
            Spacer()
            Label("Add a Control", systemImage: "plus")
                .font(.system(size: 11, weight: .semibold))
                .padding(.horizontal, 14)
                .frame(height: 32)
                .background(.white.opacity(0.24), in: .capsule)
                .overlay(Halo(shape: Capsule()))
        }
    }

    private var gallery: some View {
        VStack(alignment: .leading, spacing: 12) {
            Capsule().fill(.white.opacity(0.16)).frame(height: 24)
            HStack(spacing: 12) {
                PixelMoth().padding(8).frame(width: 46, height: 46)
                    .background(Color.night, in: .circle)
                    .overlay(Halo(shape: Circle()))
                Circle().fill(.white.opacity(0.14)).frame(width: 46)
                Circle().fill(.white.opacity(0.14)).frame(width: 46)
            }
            .frame(height: 46)
            ForEach(0..<2, id: \.self) { _ in
                HStack(spacing: 12) { ForEach(0..<3, id: \.self) { _ in Circle().fill(.white.opacity(0.1)).frame(width: 46, height: 46) } }
            }
        }
        .padding(.top, 26)
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private func controls(moth: Bool) -> some View {
        Grid(horizontalSpacing: 10, verticalSpacing: 10) {
            GridRow { tile(.white.opacity(0.2)); tile(.white.opacity(0.2)) }.frame(height: 68)
            GridRow {
                HStack(spacing: 10) { tile(.white.opacity(0.2)); tile(.white.opacity(0.2)) }
                HStack(spacing: 10) { tile(.white.opacity(0.2)); tile(.white.opacity(0.2)) }
            }
            .frame(height: 68)
        }
    }

    private func tile(_ color: Color) -> some View { RoundedRectangle(cornerRadius: 12, style: .continuous).fill(color) }
}

/// The finger's path down from the top right corner.
private struct Swipe: View {
    @State private var down = false
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        Circle().fill(.white.opacity(0.85))
            .frame(width: 26, height: 26)
            .background(alignment: .bottom) {
                Capsule().fill(LinearGradient(colors: [.clear, Color.lime], startPoint: .top, endPoint: .bottom))
                    .frame(width: 26, height: down ? 128 : 26)
            }
            .offset(x: 4, y: down ? 104 : 0)
            .onAppear {
                guard !still else { down = true; return }
                withAnimation(.easeInOut(duration: 0.9).delay(0.25)) { down = true }
            }
    }
}

/// A slow green pulse: tap here.
private struct Halo<S: InsettableShape>: View {
    var shape: S
    @State private var big = false
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        shape.stroke(Color.lime, lineWidth: big ? 5 : 2.5)
            .onAppear {
                guard !still else { return }
                withAnimation(.easeInOut(duration: 0.7).repeatForever()) { big = true }
            }
    }
}
