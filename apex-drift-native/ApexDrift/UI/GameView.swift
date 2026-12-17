import SwiftUI
import RealityKit

struct GameRootView: View {
    @State private var model = GameModel()
    @State private var updateSub: EventSubscription?
    @FocusState private var focused: Bool
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            RealityView { content in
                content.camera = .virtual
                content.add(model.scene.root)
                updateSub = content.subscribe(to: SceneEvents.Update.self) { event in
                    MainActor.assumeIsolated { model.tick(Float(event.deltaTime)) }
                }
            }
            .ignoresSafeArea()
            .task { await model.showTitle() }

            switch model.screen {
            case .race:
                HUDView(model: model)
                #if os(iOS)
                TouchControls(input: model.input)
                #endif
            case .paused:
                PauseView(model: model)
            case .title:
                TitleView(model: model)
            case .loading:
                LoadingView(error: model.loadError)
            case .result:
                if let r = model.result { ResultView(model: model, info: r) }
            }
            if model.screen == .race || model.screen == .title {
                TopButtons(model: model)
            }
        }
        .background(Color.black)
        .focusable()
        .focused($focused)
        .focusEffectDisabled()
        .onAppear { focused = true }
        .onKeyPress(phases: .down) { press in
            switch press.key {
            case .escape: model.togglePause()
            case .return:
                if model.screen == .title { Task { await model.startRace(model.selectedStage) } }
                else if model.screen == .result, let r = model.result {
                    Task { await model.startRace(r.cleared && !r.allClear ? r.stage + 1 : r.stage) }
                }
            default:
                if press.characters == "p" { model.togglePause() }
                if press.characters == "m" { model.muted.toggle() }
            }
            return .handled
        }
        .onKeyPress(phases: [.up, .repeat]) { _ in .handled }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active && model.screen == .race { model.togglePause() }
        }
        #if os(iOS)
        .persistentSystemOverlays(.hidden)
        .statusBarHidden()
        #endif
    }
}

// MARK: - HUD

private let hudFont = Font.system(size: 22, weight: .heavy, design: .rounded).italic()
private let accent = Color(red: 1, green: 0.23, blue: 0.42)
private let cyan = Color(red: 0.22, green: 0.91, blue: 1)
private let gold = Color(red: 1, green: 0.82, blue: 0.12)

struct Outlined: ViewModifier {
    func body(content: Content) -> some View {
        content.shadow(color: .black.opacity(0.8), radius: 0, x: 2, y: 2).shadow(color: .black.opacity(0.5), radius: 6)
    }
}

struct HUDView: View {
    let model: GameModel

    var body: some View {
        let h = model.hud
        GeometryReader { geo in
            let u = min(geo.size.width, geo.size.height * 1.7) / 100
            ZStack {
                // rank + standings (left)
                VStack(alignment: .leading, spacing: u * 0.4) {
                    HStack(alignment: .lastTextBaseline, spacing: 2) {
                        Text("\(h.rank)").font(.system(size: u * 11, weight: .black, design: .rounded).italic())
                        Text(ordinal(h.rank) + " / 8").font(.system(size: u * 3.2, weight: .heavy, design: .rounded).italic())
                    }
                    .foregroundStyle(h.rank <= 3 ? Color(red: 0.49, green: 1, blue: 0.69) : .white)
                    .modifier(Outlined())
                    ForEach(Array(h.standings.enumerated()), id: \.offset) { i, n in
                        HStack(spacing: 6) {
                            Text("\(i + 1)").frame(width: u * 2.2, alignment: .trailing)
                            Text(n)
                        }
                        .font(.system(size: u * 1.7, weight: .bold, design: .rounded))
                        .padding(.horizontal, 6).padding(.vertical, 1)
                        .frame(width: u * 13, alignment: .leading)
                        .background(n == "YOU" ? accent.opacity(0.85) : Color.black.opacity(0.35))
                        .foregroundStyle(.white)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(.top, u * 7).padding(.leading, u * 1.5)

                // lap + time (center)
                HStack(alignment: .top, spacing: u * 3) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("LAP").font(.system(size: u * 1.9, weight: .heavy, design: .rounded)).foregroundStyle(.white.opacity(0.8))
                        Text("\(h.lap)/\(RaceSim.laps)").font(.system(size: u * 4.6, weight: .black, design: .rounded).italic())
                    }
                    VStack(alignment: .leading, spacing: 0) {
                        Text("TIME").font(.system(size: u * 1.9, weight: .heavy, design: .rounded)).foregroundStyle(.white.opacity(0.8))
                        Text(fmtTime(h.time)).font(.system(size: u * 4, weight: .black, design: .rounded).italic().monospacedDigit())
                        if let b = h.best {
                            Text("BEST " + fmtTime(b)).font(.system(size: u * 1.8, weight: .heavy, design: .rounded).monospacedDigit()).foregroundStyle(gold)
                        }
                    }
                }
                .foregroundStyle(.white).modifier(Outlined())
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .padding(.top, u * 1.5)

                // speed + gauges (right)
                VStack(alignment: .trailing, spacing: u * 0.6) {
                    HStack(alignment: .lastTextBaseline, spacing: 4) {
                        Text("\(h.kmh)").font(.system(size: u * 7, weight: .black, design: .rounded).italic().monospacedDigit())
                            .foregroundStyle(h.boost > 0 ? cyan : .white)
                        Text("km/h").font(.system(size: u * 2, weight: .heavy, design: .rounded)).foregroundStyle(.white.opacity(0.8))
                    }
                    .modifier(Outlined())
                    BarGauge(value: min(Double(h.speedRatio) / 1.2, 1), color: h.speedRatio > 1 ? cyan : accent)
                        .frame(width: u * 22, height: u * 1.2)
                    BarGauge(value: Double(h.drifting ? h.charge : h.boost), color: h.drifting ? (h.charge > 0.17 ? cyan : gold) : cyan)
                        .frame(width: u * 22, height: u * 0.9)
                    Text(h.drifting ? "DRIFT" : (h.boost > 0 ? "BOOST" : " "))
                        .font(.system(size: u * 2.4, weight: .black, design: .rounded).italic())
                        .foregroundStyle(h.drifting ? gold : cyan).modifier(Outlined())
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                .padding(.top, u * 1.5).padding(.trailing, u * 1.8)

                // center messages
                VStack(spacing: u) {
                    ForEach(model.messages) { m in
                        let age = (m.total - m.life) * 6
                        Text(m.text)
                            .font(.system(size: u * 6 * m.size * (1 + CGFloat(max(0, 1 - age)) * 0.4), weight: .black, design: .rounded).italic())
                            .foregroundStyle(m.color)
                            .opacity(Double(min(1, m.life / m.total * 3)))
                            .modifier(Outlined())
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.bottom, geo.size.height * 0.2)
            }
            .padding(.horizontal, geo.safeAreaInsets.leading > 0 ? 8 : 0)
        }
        .allowsHitTesting(false)
    }

    private func ordinal(_ n: Int) -> String { n == 1 ? "st" : (n == 2 ? "nd" : (n == 3 ? "rd" : "th")) }
}

struct BarGauge: View {
    let value: Double
    let color: Color
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Rectangle().fill(Color.black.opacity(0.45))
                Rectangle().fill(color).frame(width: g.size.width * max(0, min(1, value)))
            }
        }
        .skewed()
    }
}

extension View {
    func skewed() -> some View { transformEffect(CGAffineTransform(a: 1, b: 0, c: -0.3, d: 1, tx: 0, ty: 0)) }
}

struct TopButtons: View {
    let model: GameModel
    var body: some View {
        HStack(spacing: 8) {
            if model.screen == .race {
                Button { model.togglePause() } label: { Image(systemName: "pause.fill") }
                    .accessibilityLabel("ポーズ")
            }
            Button { model.muted.toggle() } label: { Image(systemName: model.muted ? "speaker.slash.fill" : "speaker.wave.2.fill") }
                .accessibilityLabel("サウンド")
        }
        .buttonStyle(IconButton())
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(10)
    }
}

struct IconButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 17, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: 44, height: 44)
            .background(Color.black.opacity(configuration.isPressed ? 0.7 : 0.45), in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(.white.opacity(0.25)))
    }
}

// MARK: - Touch controls (iPhone / iPad)

#if os(iOS)
struct TouchControls: View {
    let input: InputState
    @State private var left = false
    @State private var right = false
    @State private var brake = false
    @State private var drift = false

    var body: some View {
        GeometryReader { geo in
            let s = min(geo.size.height, geo.size.width)
            HStack(alignment: .bottom) {
                // steering pad: one finger, left half = left, right half = right
                HStack(spacing: 10) {
                    pad("chevron.left", on: left)
                    pad("chevron.right", on: right)
                }
                .frame(width: min(geo.size.width * 0.42, 380), height: s * 0.36)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .local)
                    .onChanged { v in
                        let w = min(geo.size.width * 0.42, 380)
                        left = v.location.x < w / 2; right = !left
                        input.touchLeft = left; input.touchRight = right
                    }
                    .onEnded { _ in left = false; right = false; input.touchLeft = false; input.touchRight = false })
                Spacer()
                HStack(alignment: .bottom, spacing: 14) {
                    hold("BRAKE", size: s * 0.2, on: $brake, color: .white.opacity(0.18)) { input.touchBrake = $0 }
                        .padding(.bottom, s * 0.14)
                    hold("DRIFT", size: s * 0.3, on: $drift, color: accent.opacity(0.6)) { input.touchDrift = $0 }
                }
            }
            .padding(.horizontal, 14).padding(.bottom, 12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        }
    }

    private func pad(_ icon: String, on: Bool) -> some View {
        RoundedRectangle(cornerRadius: 22)
            .fill(on ? cyan.opacity(0.4) : Color.white.opacity(0.12))
            .overlay(RoundedRectangle(cornerRadius: 22).stroke(on ? cyan : .white.opacity(0.4), lineWidth: 2))
            .overlay(Image(systemName: icon).font(.system(size: 34, weight: .bold)).foregroundStyle(.white.opacity(0.9)))
    }

    private func hold(_ label: String, size: CGFloat, on: Binding<Bool>, color: Color, _ set: @escaping (Bool) -> Void) -> some View {
        Circle()
            .fill(color)
            .overlay(Circle().stroke(.white.opacity(0.6), lineWidth: 2))
            .overlay(Text(label).font(.system(size: 15, weight: .black, design: .rounded).italic()).foregroundStyle(.white))
            .frame(width: size, height: size)
            .scaleEffect(on.wrappedValue ? 0.94 : 1)
            .brightness(on.wrappedValue ? 0.25 : 0)
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { _ in if !on.wrappedValue { on.wrappedValue = true; set(true) } }
                .onEnded { _ in on.wrappedValue = false; set(false) })
    }
}
#endif

// MARK: - Menus

struct Panel<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        ScrollView {
            content
                .frame(maxWidth: 760, alignment: .leading)
                .padding(24)
                .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
    }
}

struct MenuButton: ButtonStyle {
    var primary = true
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 18, weight: .black, design: .rounded).italic())
            .foregroundStyle(.white)
            .padding(.horizontal, 22)
            .frame(minHeight: 48)
            .background(primary ? accent : Color.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(.white.opacity(primary ? 0 : 0.4)))
            .opacity(configuration.isPressed ? 0.75 : 1)
    }
}

struct TitleView: View {
    let model: GameModel
    private let stageColors: [Color] = [Color(red: 0.12, green: 0.5, blue: 0.85), Color(red: 0.88, green: 0.44, blue: 0.23), Color(red: 0.6, green: 0.23, blue: 1)]

    var body: some View {
        ZStack {
            LinearGradient(colors: [.black.opacity(0.65), .black.opacity(0.15), .black.opacity(0.75)], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
            Panel {
                VStack(alignment: .leading, spacing: 14) {
                    (Text("APEX ").foregroundColor(.white) + Text("DRIFT").foregroundColor(accent))
                        .font(.system(size: 64, weight: .black, design: .rounded).italic())
                        .modifier(Outlined())
                    Text("3周して3位以内でゴールすると次のステージへ。コーナーはドリフトで抜けろ。")
                        .foregroundStyle(.white.opacity(0.9))
                    HStack(spacing: 10) {
                        ForEach(STAGES.indices, id: \.self) { i in
                            let open = i < model.unlocked
                            Button {
                                Task { await model.selectStage(i) }
                            } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    Text("\(i + 1). \(STAGES[i].name)").font(.system(size: 17, weight: .black, design: .rounded))
                                    Text(open ? STAGES[i].jp + (model.best[i].map { " ・ BEST " + fmtTime($0) } ?? "") : "LOCKED・前のステージで3位以内")
                                        .font(.system(size: 12))
                                        .opacity(0.85)
                                }
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity, minHeight: 72, alignment: .topLeading)
                                .padding(12)
                                .background(LinearGradient(colors: [stageColors[i].opacity(0.85), .black.opacity(0.6)], startPoint: .topLeading, endPoint: .bottomTrailing),
                                            in: RoundedRectangle(cornerRadius: 14))
                                .overlay(RoundedRectangle(cornerRadius: 14).stroke(i == model.selectedStage ? .white : .white.opacity(0.25), lineWidth: i == model.selectedStage ? 3 : 1))
                                .opacity(open ? 1 : 0.45)
                            }
                            .buttonStyle(.plain)
                            .disabled(!open)
                        }
                    }
                    HStack(spacing: 10) {
                        Button("START") { Task { await model.startRace(model.selectedStage) } }
                            .buttonStyle(MenuButton())
                            .keyboardShortcut(.defaultAction)
                        Button("オートアクセル: \(model.autoAccel ? "ON" : "OFF")") { model.autoAccel.toggle() }
                            .buttonStyle(MenuButton(primary: false))
                    }
                    Grid(alignment: .topLeading, horizontalSpacing: 18, verticalSpacing: 6) {
                        GridRow {
                            help("iPhone", "左下◀▶でハンドル、右下 DRIFT を押しながら曲がるとドリフト。BRAKE で減速。アクセルは自動。")
                            help("Mac", "←→ / A D ハンドル、Space ドリフト、↓ ブレーキ、↑ アクセル(オート OFF 時)。Esc ポーズ、M 音。ゲームパッド対応。")
                        }
                        GridRow {
                            help("ドリフト", "オーバースピードでもラインを保てる。滑るほどゲージが溜まり、離すとブースト。ブレーキを一瞬当ててハンドルでも入る。")
                            help("壁", "コースアウトはなし。壁に擦ると大きく減速。")
                        }
                    }
                    .font(.system(size: 13))
                    .foregroundStyle(.white.opacity(0.9))
                }
            }
        }
    }

    private func help(_ title: String, _ body: String) -> some View {
        (Text(title + "  ").foregroundColor(cyan).bold() + Text(body)).frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct LoadingView: View {
    let error: String?
    var body: some View {
        ZStack {
            Color.black.opacity(0.6).ignoresSafeArea()
            VStack(spacing: 12) {
                ProgressView().controlSize(.large).tint(.white)
                Text("LOADING").font(.system(size: 20, weight: .black, design: .rounded).italic()).foregroundStyle(.white)
                if let error { Text(error).font(.footnote).foregroundStyle(.orange).padding() }
            }
        }
    }
}

struct PauseView: View {
    let model: GameModel
    var body: some View {
        ZStack {
            Color.black.opacity(0.8).ignoresSafeArea()
            VStack(spacing: 18) {
                Text("PAUSE").font(.system(size: 56, weight: .black, design: .rounded).italic()).foregroundStyle(.white)
                HStack(spacing: 10) {
                    Button("RESUME") { model.togglePause() }.buttonStyle(MenuButton())
                    Button("RETRY") { Task { await model.startRace(model.selectedStage) } }.buttonStyle(MenuButton(primary: false))
                    Button("TITLE") { model.quitToTitle() }.buttonStyle(MenuButton(primary: false))
                }
            }
        }
    }
}

struct ResultView: View {
    let model: GameModel
    let info: ResultInfo

    var body: some View {
        ZStack {
            Color.black.opacity(0.85).ignoresSafeArea()
            Panel {
                VStack(alignment: .leading, spacing: 10) {
                    Text("\(info.rank)\(info.rank == 1 ? "st" : info.rank == 2 ? "nd" : info.rank == 3 ? "rd" : "th") " + (info.cleared ? (info.allClear ? "ALL CLEAR!" : "CLEAR!") : "RETRY"))
                        .font(.system(size: 56, weight: .black, design: .rounded).italic())
                        .foregroundStyle(info.cleared ? Color(red: 0.49, green: 1, blue: 0.69) : Color(red: 1, green: 0.7, blue: 0.42))
                    Text(STAGES[info.stage].name + " ・ " + (info.cleared
                        ? (info.allClear ? "全ステージ制覇。おめでとう！" : "3位以内でゴール。次のステージが開放されました。")
                        : "3位以内に入れませんでした。コーナーでドリフトを使ってみよう。"))
                        .foregroundStyle(.white.opacity(0.9))
                    VStack(spacing: 0) {
                        ForEach(info.rows) { r in
                            HStack {
                                Text("\(r.pos)").font(.system(size: 16, weight: .black, design: .rounded)).frame(width: 36, alignment: .leading)
                                Text(r.name)
                                Spacer()
                                Text(fmtTime(r.time)).monospacedDigit()
                            }
                            .foregroundStyle(.white)
                            .padding(.vertical, 6).padding(.horizontal, 8)
                            .background(r.isPlayer ? accent.opacity(0.35) : Color.clear)
                            Divider().background(.white.opacity(0.2))
                        }
                    }
                    Text("LAP " + info.laps.enumerated().map { "\($0.offset + 1): \(fmtTime($0.element))" }.joined(separator: " ／ "))
                        .font(.footnote).foregroundStyle(.white.opacity(0.85))
                    HStack(spacing: 10) {
                        if info.cleared && !info.allClear {
                            Button("NEXT STAGE") { Task { await model.startRace(info.stage + 1) } }.buttonStyle(MenuButton())
                        }
                        Button("RETRY") { Task { await model.startRace(info.stage) } }.buttonStyle(MenuButton(primary: !(info.cleared && !info.allClear)))
                        Button("TITLE") {
                            model.selectedStage = min(model.unlocked - 1, info.stage + (info.cleared && !info.allClear ? 1 : 0))
                            model.quitToTitle()
                        }.buttonStyle(MenuButton(primary: false))
                    }
                }
            }
        }
    }
}
