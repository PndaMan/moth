import MothCore
import SwiftUI

/// The recording, filling the screen. Send it as it is, or trim, draw and hide first.
struct EditorView: View {
    let recording: Recording
    let video: URL
    var time: TimeInterval?
    var tool = EditorTool.trim
    @State private var editor: EditorModel?

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let editor { EditorScreen(editor: editor, video: video) }
        }
        // Made here and not in init, or every redraw above would open another player.
        .onAppear {
            guard editor == nil else { return }
            let fresh = EditorModel(recording: recording, video: video)
            fresh.tool = tool
            // Opens on the moment the bug shows, not on a first second where nothing happens.
            fresh.playback.seek(to: time ?? recording.moment)
            editor = fresh
        }
    }
}

private struct EditorScreen: View {
    @Environment(MothModel.self) private var model
    let editor: EditorModel
    let video: URL
    @State private var asking = false
    @State private var naming = false
    @State private var name = ""
    @State private var titling = false
    @State private var title = ""
    @State private var sends = 0

    var body: some View {
        ZStack {
            stage
            controls
                .opacity(editor.marking ? 0 : 1)
                .animation(.easeOut(duration: 0.16), value: editor.marking)
                .allowsHitTesting(!editor.marking)
        }
        .foregroundStyle(.white)
        .background(.black)
        // The recording has a clock of its own up there.
        .statusBarHidden()
        .defersSystemGestures(on: editor.tool == .trim ? [] : .bottom)
        .persistentSystemOverlays(editor.marking ? .hidden : .automatic)
        .task { await editor.playback.load() }
        .onDisappear { editor.playback.close() }
        .sensoryFeedback(.success, trigger: sends)
        .sensoryFeedback(.impact(weight: .light), trigger: editor.edit.strokes.count + editor.edit.hides.count)
        .titleLimit($title)
        .alert("Title", isPresented: $titling) {
            TextField("Title", text: $title)
            Button("Cancel", role: .cancel) {}
            Button("OK") { editor.title = title }
        }
        .alert("App", isPresented: $naming) {
            TextField("Name", text: $name)
            Button("Cancel", role: .cancel) {}
            Button("OK") {
                let typed = name.trimmingCharacters(in: .whitespacesAndNewlines)
                if !typed.isEmpty { editor.app = typed }
            }
        }
    }

    // MARK: Video

    private var stage: some View {
        GeometryReader { space in
            let fit = VideoFit(video: editor.playback.size, box: space.size)
            ZStack(alignment: .topLeading) {
                MarkedVideo(playback: editor.playback, edit: editor.edit)
                MarkLayer(editor: editor, rect: fit.rect)
            }
            .contentShape(.rect)
            .gesture(mark(in: fit.rect), isEnabled: editor.tool != .trim)
            .onTapGesture { if editor.tool == .trim { editor.playback.toggle() } }
        }
        .ignoresSafeArea()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Video")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { editor.playback.toggle() }
    }

    private func mark(in rect: CGRect) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .local)
            .onChanged { touch in
                editor.drag(from: touch.startLocation.part(of: rect), to: touch.location.part(of: rect))
            }
            .onEnded { _ in editor.lift() }
    }

    // MARK: Controls

    private var controls: some View {
        VStack(spacing: 0) {
            topBar.padding(.horizontal, 16)
            Spacer(minLength: 0)
            VStack(spacing: 14) {
                CaptionView(phrases: editor.phrases, playback: editor.playback)
                    .padding(.horizontal, 24)
                TimelineBar(editor: editor)
                tools
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 4)
            .background(alignment: .bottom) {
                LinearGradient(colors: [.clear, .black.opacity(0.78), .black.opacity(0.92)], startPoint: .top, endPoint: .bottom)
                    .padding(.top, -70)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
            }
        }
        .padding(.top, 4)
    }

    private var topBar: some View {
        GlassEffectContainer(spacing: 8) {
            HStack(spacing: 10) {
                RoundButton(symbol: "xmark", label: "Delete") {
                    editor.playback.pause()
                    asking = true
                }
                .confirmationDialog("Delete recording?", isPresented: $asking) {
                    Button("Delete", role: .destructive) { model.delete(editor.recording) }
                }
                Spacer(minLength: 0)
                appMenu
                Spacer(minLength: 0)
                Button("Send", action: send)
                    .buttonStyle(.mainSmall)
                    .disabled(model.handingOver)
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    private var appMenu: some View {
        Menu {
            Button {
                title = editor.title
                titling = true
            } label: {
                Label("Title", systemImage: "pencil")
                Text(verbatim: editor.title)
            }
            Divider()
            Picker("App", selection: Binding(get: { editor.app }, set: { editor.app = $0 })) {
                ForEach(choices, id: \.self) { Text(verbatim: $0).tag($0) }
            }
            Button("Another app", systemImage: "plus") {
                name = ""
                naming = true
            }
        } label: {
            HStack(spacing: 8) {
                Text(verbatim: editor.app).lineLimit(1)
                Image(systemName: "chevron.down").font(.caption.weight(.bold))
            }
            .font(.headline)
            .foregroundStyle(.white)
            .padding(.horizontal, 20)
            .frame(minHeight: 48)
            .contentShape(.capsule)
            .glassEffect(.regular.interactive(), in: .capsule)
        }
        .accessibilityLabel("App")
        .accessibilityValue(Text(verbatim: editor.app))
        .sensoryFeedback(.selection, trigger: editor.app)
    }

    private var choices: [String] {
        model.apps.contains(editor.app) ? model.apps : [editor.app] + model.apps
    }

    private var tools: some View {
        HStack(spacing: 6) {
            ForEach(EditorTool.allCases) { tool in
                Button {
                    withAnimation(.snappy(duration: 0.26)) { editor.tool = tool }
                } label: {
                    ToolLabel(symbol: tool.symbol, title: tool.title, on: editor.tool == tool)
                }
                .accessibilityAddTraits(editor.tool == tool ? .isSelected : [])
            }
            if editor.canUndo {
                Button {
                    withAnimation(.snappy(duration: 0.26)) { editor.undo() }
                } label: {
                    ToolLabel(symbol: "arrow.uturn.backward", title: "Undo", on: false)
                }
                .transition(.scale(scale: 0.6).combined(with: .opacity))
            }
        }
        .buttonStyle(.plain)
        .animation(.snappy(duration: 0.26), value: editor.canUndo)
        .sensoryFeedback(.selection, trigger: editor.tool)
    }

    private func send() {
        sends += 1
        editor.playback.pause()
        model.send(editor.recording, video: video)
    }
}

private struct ToolLabel: View {
    var symbol: String
    var title: LocalizedStringKey
    var on: Bool

    var body: some View {
        VStack(spacing: 4) {
            Image(systemName: symbol).font(.system(size: 21, weight: .medium)).frame(height: 26)
            Text(title).font(.footnote.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
        }
        .foregroundStyle(on ? Color.limeInk : .white)
        .frame(width: 84, height: 62)
        .background { if on { RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Color.lime) } }
        .contentShape(.rect)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }
}

/// The line or box while the finger is still down.
private struct MarkLayer: View {
    var editor: EditorModel
    var rect: CGRect

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            if !editor.line.isEmpty {
                StrokeLayer(strokes: [Stroke(line: editor.line, from: 0)], time: 0, rect: rect)
            }
            if let box = editor.box {
                HiddenBox()
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(.white, lineWidth: 2))
                    .frame(width: box.width * rect.width, height: box.height * rect.height)
                    .offset(x: rect.minX + box.minX * rect.width, y: rect.minY + box.minY * rect.height)
            }
        }
        .allowsHitTesting(false)
    }
}

/// What he said at this moment. Words light up as they are spoken.
struct CaptionView: View {
    var phrases: [Phrase]
    var playback: Playback
    private var time: TimeInterval { playback.time }

    var body: some View {
        ZStack {
            // Holds the height, so the timeline doesn't jump between sentences.
            Text(verbatim: " ")
            if let phrase = phrases.at(time) {
                lit(phrase)
                    .id(phrase.id)
                    .transition(.opacity)
            }
        }
        .font(.title2.weight(.bold))
        .multilineTextAlignment(.center)
        .lineLimit(3)
        .minimumScaleFactor(0.6)
        .onVideo()
        .frame(maxWidth: .infinity)
        .animation(.easeOut(duration: 0.18), value: phrases.at(time)?.id)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func lit(_ phrase: Phrase) -> Text {
        var line = AttributedString()
        for (index, word) in phrase.words.enumerated() {
            var part = AttributedString((index == 0 ? "" : " ") + word.text)
            part.foregroundColor = .white.opacity(word.start <= time + 0.08 ? 1 : 0.5)
            line += part
        }
        return Text(line)
    }
}

private extension CGPoint {
    func part(of rect: CGRect) -> CGPoint {
        guard rect.width > 0, rect.height > 0 else { return .zero }
        return CGPoint(x: (x - rect.minX) / rect.width, y: (y - rect.minY) / rect.height)
    }
}
