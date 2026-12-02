import PhotosUI
import SwiftUI

/// The why, said the same way every time. The dashboard card and the morning check in both read it.
let theWhy = "I work for God and the people I love: my parents, my wife, and my future kids, so they can live "
    + "a good life. I'll sacrifice whatever it takes to get there. And last but most importantly, I do it for me."

/// First thing each morning: the agent talks you in. The why, one slow breath, who you are, where it goes,
/// the likeliest obstacle with a plan for it, the mantra, then ten minutes of stillness before deep work.
/// Shows once a day after the splash, and the sunrise button on the dashboard opens it again.
struct MorningCheckIn: View {
    @EnvironmentObject var state: AppState
    let done: () -> Void

    enum Step: Equatable { case hello, mood, why, breathe, identity, vision, obstacle, plan, mantra, wall }
    @State private var at = 0
    @State private var mood = 1
    @State private var obstacle = 0
    @State private var answered = false  // only save an obstacle you actually picked
    @State private var picks = 0  // bumps the haptic on every choice

    private var steps: [Step] {
        var s: [Step] = [.hello, .mood, .why, .breathe]
        if !(state.digest?.identity ?? []).isEmpty { s.append(.identity) }
        s.append(.vision)  // the dream life board: photos live on the phone, so it never waits on the digest
        s += [.obstacle, .plan]
        return s + [.wall]  // the mantra and the wall break share the last page
    }

    var body: some View {
        ZStack {
            Rectangle().fill(.ultraThinMaterial).overlay(Theme.bg.opacity(0.55)).ignoresSafeArea()
            VStack(alignment: .leading, spacing: 0) {
                topBar
                Spacer(minLength: 20)
                VStack(alignment: .leading, spacing: 16) {
                    HStack(spacing: 9) {
                        Image("Logo").resizable().scaledToFit().frame(width: 30)
                        Text("js ai").font(.geist(size: 13)).foregroundStyle(Theme.secondary)
                    }
                    page(steps[min(at, steps.count - 1)])
                }
                .id(at)
                .transition(.opacity.combined(with: .offset(y: 8)))
                Spacer(minLength: 20)
            }
            .padding(.horizontal, 28).padding(.vertical, 12)
        }
        .environment(\.colorScheme, .dark)
        .sensoryFeedback(.selection, trigger: at)
        .sensoryFeedback(.success, trigger: picks)
    }

    // MARK: chrome

    private var topBar: some View {
        HStack(spacing: 6) {
            navButton("chevron.left", "back", enabled: at > 0) { go(at - 1) }
            HStack(spacing: 5) {
                ForEach(steps.indices, id: \.self) { k in
                    Button { go(k) } label: {
                        Circle().fill(k <= at ? Theme.title : Theme.line).frame(width: 6, height: 6).frame(width: 14, height: 30)
                    }
                    .buttonStyle(.plain).accessibilityLabel("step \(k + 1) of \(steps.count)")
                }
            }
            navButton("chevron.right", "next", enabled: true) { go(at + 1) }
            Spacer()
            Button("skip for now", action: done).font(.geist(size: 13.5)).foregroundStyle(Theme.secondary)
                .frame(minHeight: 44).buttonStyle(PressStyle())
        }
    }

    private func navButton(_ icon: String, _ label: String, enabled: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 15)).foregroundStyle(Theme.secondary).frame(width: 32, height: 44)
        }
        .buttonStyle(PressStyle()).disabled(!enabled).opacity(enabled ? 1 : 0.25).accessibilityLabel(label)
    }

    private func go(_ k: Int) {
        guard k >= 0 else { return }
        if k >= steps.count { finish(); return }
        withAnimation(Theme.ease) { at = k }
    }

    private func next() { go(at + 1) }

    private func finish() {
        if answered { let i = obstacle; Task { await state.saveCheckin(["obstacle": Self.obstacles[i].title, "if_then": Self.plans[i]]) } }
        done()
    }

    // MARK: pages

    @ViewBuilder
    private func page(_ s: Step) -> some View {
        switch s {
        case .hello:
            FadeWords(text: "good morning, John.", big: true, perWord: 0.14)
            FadeWords(text: "it's \(weekday()). ready to get the day started?", perWord: 0.06, delay: 0.6)
            primary("let's go")
        case .mood:
            FadeWords(text: "how are you walking in today?", big: true, perWord: 0.06)
            choices(Self.moods) { mood = $0 }
        case .why:
            FadeWords(text: Self.replies[mood] + " first, remember why. say it out loud with me.", perWord: 0.06)
            FadeWords(text: theWhy, big: true, perWord: 0.11, slow: true, delay: 0.6)
            primary("i said it")
        case .breathe:
            Breath { next() }
        case .identity:
            FadeWords(text: "good. that is who walks into today:", perWord: 0.06)
            FadeWords(text: (state.digest?.identity ?? []).joined(separator: " "), big: true, perWord: 0.11, slow: true, delay: 0.5)
            primary("i said it")
        case .vision:
            FadeWords(text: "this is where it's all going. visualize it, and truly feel it.", perWord: 0.06)
            VisionBoard(lines: (state.digest?.vision ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters)) })
            primary("i feel it")
        case .obstacle:
            FadeWords(text: "today's one thing is \(state.today?.ranked.first?.title ?? "your #1").", perWord: 0.06)
            FadeWords(text: "what's most likely to get in the way?", big: true, perWord: 0.06, delay: 0.5)
            choices(Self.obstacles) { obstacle = $0; answered = true }
        case .plan:
            if obstacle == 1 {
                FadeWords(text: "when the tired hits, pick one and do it right away:", perWord: 0.06)
                grid(Self.resets)
            } else {
                FadeWords(text: obstacle == 2 ? "remember this:" : "then here's the deal. say it once:", perWord: 0.06)
                FadeWords(text: Self.plans[obstacle], big: true, perWord: 0.11, slow: true, delay: 0.5)
                primary(obstacle == 2 ? "i got this" : "deal")
            }
        case .mantra, .wall:
            let slipped = state.checkin?.yesterday.didTop == false
            let mantra = state.digest?.mantra ?? ""
            FadeWords(text: (slipped ? "yesterday slipped, so today counts double. never miss twice. " : "") + "last thing:", perWord: 0.06)
            if !mantra.isEmpty { FadeWords(text: mantra, big: true, perWord: 0.11, slow: true, delay: 0.5) }
            // a line break, then the break that comes before deep work
            FadeWords(text: "before deep work, stare at a wall for 10 minutes. no phone, no music. let your mind get quiet, then go deep.",
                      big: true, perWord: 0.11, slow: true,
                      delay: mantra.isEmpty ? 0.5 : 0.9 + Double(mantra.split(separator: " ").count) * 0.11)
                .padding(.top, mantra.isEmpty ? 0 : 18)
            primary("start the day")
        }
    }

    private func primary(_ label: String) -> some View {
        PillButton(label: label, primary: true) { next() }.padding(.top, 6)
    }

    private func choices(_ items: [Option], _ pick: @escaping (Int) -> Void) -> some View {
        VStack(spacing: 10) {
            ForEach(items.indices, id: \.self) { i in
                OptionCard(option: items[i], delay: Double(i) * 0.09) { pick(i); picks += 1; next() }
            }
        }
        .padding(.top, 4)
    }

    private func grid(_ items: [Option]) -> some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
            ForEach(items.indices, id: \.self) { i in
                OptionCard(option: items[i], compact: true, delay: Double(i) * 0.07) { picks += 1; next() }
            }
        }
        .padding(.top, 4)
    }

    private func weekday() -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "EEEE"
        return f.string(from: Date()).lowercased()
    }

    // MARK: words

    struct Option { let title: String; var sub: String = ""; let icon: String; var hot = false }

    static let moods = [
        Option(title: "rested", sub: "full tank, let's use it", icon: "battery.100"),
        Option(title: "okay", sub: "enough to start", icon: "battery.50"),
        Option(title: "running on empty", sub: "keep today small", icon: "battery.25", hot: true),
    ]
    static let replies = ["good. let's put that to work.", "okay is enough to start.", "then we keep today small. one thing, done well."]
    static let obstacles = [
        Option(title: "my phone", sub: "the scroll pulls me in", icon: "iphone"),
        Option(title: "feeling tired", sub: "energy dips after lunch", icon: "moon.zzz"),
        Option(title: "overthinking it", sub: "planning instead of doing", icon: "arrow.triangle.2.circlepath"),
    ]
    static let plans = [
        "if I reach for my phone, it goes in the other room.",
        "if I feel tired, I reset first, then start with just the first problem.",
        "fear isn't real. it's either discomfort or danger, and 99% of the time it's just discomfort. "
            + "I can get through discomfort, and I want to, because that's where growth happens.",
    ]
    // from the lock in doc's "if tired" list
    static let resets = [("shower", "shower"), ("push ups", "dumbbell"), ("jump", "figure.jumprope"), ("cold water", "drop"),
                         ("protein bar", "fork.knife"), ("caffeine", "cup.and.saucer"), ("short nap", "bed.double")]
        .map { Option(title: $0.0, icon: $0.1) }
}

/// Words fade in one after another. The agent talking is quick; a line you say out loud is slow and soft.
/// Reduce Motion shows the whole line at once.
struct FadeWords: View {
    let text: String
    var big = false
    var perWord = 0.06
    var slow = false
    var delay = 0.0
    @State private var shown = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var words: [Substring] { text.split(separator: " ") }

    var body: some View {
        words.indices.reduce(Text("")) { t, i in
            t + Text(words[i] + " ").foregroundStyle(i < shown ? (big ? Theme.title : Theme.secondary) : Color.clear)
        }
        .font(.geist(size: big ? 25 : 17, weight: big ? .light : .regular))
        .tracking(big ? -0.4 : 0).lineSpacing(big ? 5 : 3)
        .fixedSize(horizontal: false, vertical: true)
        .animation(.easeOut(duration: slow ? 0.9 : 0.4), value: shown)
        .accessibilityLabel(text)
        .task(id: text) {
            if reduceMotion { shown = words.count; return }
            try? await Task.sleep(for: .seconds(delay))
            for i in words.indices {
                if Task.isCancelled { return }
                shown = i + 1
                try? await Task.sleep(for: .seconds(perWord))
            }
        }
    }
}

/// A big tappable choice: icon tile, title, a short line. Slides in, turns white when picked.
struct OptionCard: View {
    let option: MorningCheckIn.Option
    var compact = false
    var delay = 0.0
    let action: () -> Void
    @State private var picked = false
    @State private var shown = false

    var body: some View {
        Button {
            withAnimation(Theme.snap) { picked = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45, execute: action)
        } label: {
            HStack(spacing: compact ? 10 : 14) {
                Image(systemName: option.icon).font(.system(size: compact ? 17 : 21))
                    .foregroundStyle(option.hot && !picked ? Theme.accent : (picked ? Color.black : Theme.title))
                    .symbolEffect(.pulse, options: .repeating, isActive: !compact && !picked)
                    .frame(width: compact ? 38 : 48, height: compact ? 38 : 48)
                    .background(RoundedRectangle(cornerRadius: compact ? 12 : 15, style: .continuous)
                        .fill(picked ? Color.black.opacity(0.08) : Theme.raised))
                VStack(alignment: .leading, spacing: 2) {
                    Text(option.title).font(.geist(size: compact ? 15 : 17, weight: .medium))
                    if !option.sub.isEmpty {
                        Text(option.sub).font(.geist(size: 13)).foregroundStyle(picked ? Color.black.opacity(0.6) : Theme.tertiary)
                    }
                }
                .foregroundStyle(picked ? Color.black : Theme.title)
                Spacer(minLength: 0)
                if !compact { Image(systemName: "chevron.right").font(.system(size: 13)).foregroundStyle(picked ? Color.black.opacity(0.5) : Theme.tertiary) }
            }
            .padding(compact ? 9 : 12).padding(.trailing, compact ? 0 : 4)
            .background(RoundedRectangle(cornerRadius: compact ? 18 : 22, style: .continuous).fill(picked ? Color.white : Theme.surface.opacity(0.85)))
            .overlay(RoundedRectangle(cornerRadius: compact ? 18 : 22, style: .continuous).strokeBorder(Theme.line, lineWidth: 0.5))
            .scaleEffect(picked ? 1.03 : 1)
        }
        .buttonStyle(PressStyle()).disabled(picked)
        .opacity(shown ? 1 : 0).offset(y: shown ? 0 : 16)
        .onAppear { withAnimation(Theme.spring.delay(delay)) { shown = true } }
        .accessibilityLabel(option.sub.isEmpty ? option.title : "\(option.title), \(option.sub)")
    }
}

/// One breath: in through the nose for 4, hold for 4, out through the mouth for 6. The capsule fills and drains.
struct Breath: View {
    let done: () -> Void
    @State private var phase = 0
    @State private var fill = 0.0
    @State private var left = 4
    private let phases: [(String, Int, Double, String)] = [
        ("breathe in through your nose", 4, 1, "wind"), ("hold", 4, 1, "pause"), ("breathe out through your mouth", 6, 0, "wind"),
    ]

    var body: some View {
        VStack(spacing: 14) {
            ZStack(alignment: .bottom) {
                Capsule().fill(Theme.title.opacity(0.04)).overlay(Capsule().strokeBorder(Theme.line, lineWidth: 1))
                Rectangle().fill(LinearGradient(colors: [Theme.title, Theme.title.opacity(0.75)], startPoint: .bottom, endPoint: .top))
                    .frame(height: 290 * fill).shadow(color: Theme.title.opacity(0.4), radius: 22)
                Image(systemName: phases[phase].3).font(.system(size: 34, weight: .light)).foregroundStyle(.white)
                    .blendMode(.difference).symbolEffect(.variableColor.iterative, options: .repeating, isActive: phase != 1)
                    .frame(maxHeight: .infinity)
            }
            .frame(width: 116, height: 290).clipShape(Capsule())
            .scaleEffect(fill > 0.5 ? 1.04 : 1)
            Text(phases[phase].0).font(.geist(size: 23, weight: .light)).foregroundStyle(Theme.title).contentTransition(.opacity)
            Text("\(left)").font(.geist(size: 14).monospacedDigit()).foregroundStyle(Theme.tertiary).contentTransition(.numericText(countsDown: true))
        }
        .frame(maxWidth: .infinity).padding(.top, 10)
        .sensoryFeedback(.impact(weight: .light), trigger: phase)
        .accessibilityElement(children: .combine)
        .task {
            for (i, p) in phases.enumerated() {
                phase = i
                withAnimation(.easeInOut(duration: Double(p.1))) { fill = p.2 }
                for k in stride(from: p.1, to: 0, by: -1) {
                    left = k
                    try? await Task.sleep(for: .seconds(1))
                    if Task.isCancelled { return }
                }
            }
            done()
        }
    }
}

#if os(iOS)
/// The dream life board: photos you pick from your library, kept only on this phone. Swipe through them.
struct VisionBoard: View {
    let lines: [String]
    @State private var photos: [VisionStore.Photo] = VisionStore.load()
    @State private var picks: [PhotosPickerItem] = []
    @State private var captioning: VisionStore.Photo?
    @State private var caption = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ScrollView(.horizontal, showsIndicators: false) {
                // like the preview: a tall photo, then two stacked, repeating. Same order every day.
                HStack(alignment: .top, spacing: 10) {
                    ForEach(Array(columns.enumerated()), id: \.offset) { _, col in
                        VStack(spacing: 10) { ForEach(col) { tile($0, tall: col.count == 1 && photos.count >= 4) } }
                    }
                    PhotosPicker(selection: $picks, maxSelectionCount: 40, selectionBehavior: .ordered, matching: .images) {
                        VStack(spacing: 6) {
                            Image(systemName: "plus").font(.system(size: 20, weight: .light))
                            Text(photos.isEmpty ? "add your board" : "add").font(.geist(size: 12.5))
                        }
                        .foregroundStyle(Theme.secondary).frame(width: 112, height: 150)
                        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.line, style: StrokeStyle(lineWidth: 1, dash: [4, 4])))
                    }
                    .accessibilityLabel("add photos to your vision board")
                }
                .padding(.horizontal, 28).padding(.vertical, 10)
            }
            .padding(.horizontal, -28)
            .onChange(of: picks) { _, items in
                Task {
                    for item in items {  // in the order you tapped them
                        if let d = try? await item.loadTransferable(type: Data.self), let img = UIImage(data: d) { VisionStore.add(img) }
                    }
                    picks = []
                    photos = VisionStore.load()
                }
            }
            if photos.isEmpty {
                ForEach(lines, id: \.self) { l in
                    Text(l).font(.geist(size: 26, weight: .light)).tracking(-0.4).foregroundStyle(Theme.title)
                        .fixedSize(horizontal: false, vertical: true)  // wrap, never cut off
                }
            } else {
                Text("swipe through it · \(photos.count) pictures · hold one to caption or remove it")
                    .font(.geist(size: 12.5)).foregroundStyle(Theme.tertiary)
            }
        }
        .alert("caption", isPresented: Binding(get: { captioning != nil }, set: { if !$0 { captioning = nil } })) {
            TextField("japan summer 2027", text: $caption)
            Button("save") { if let p = captioning { VisionStore.setCaption(caption, for: p); photos = VisionStore.load() } }
            Button("cancel", role: .cancel) {}
        }
    }

    /// Photos 0, 3, 6... stand tall on their own, the two after each sit stacked.
    private var columns: [[VisionStore.Photo]] {
        guard photos.count >= 4 else { return photos.map { [$0] } }
        var out: [[VisionStore.Photo]] = [], i = 0
        while i < photos.count {
            out.append([photos[i]]); i += 1
            if i < photos.count { out.append(Array(photos[i..<min(i + 2, photos.count)])); i += 2 }
        }
        return out
    }

    private func tile(_ p: VisionStore.Photo, tall: Bool) -> some View {
        let k = photos.firstIndex(of: p) ?? 0
        return Image(uiImage: p.image).resizable().scaledToFill()
            .frame(width: tall ? 150 : 112, height: tall ? 310 : 150)
            .overlay(alignment: .bottomLeading) {
                if !p.caption.isEmpty {
                    Text(p.caption).font(.geist(size: 17)).foregroundStyle(.white).padding(10)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                        .background(LinearGradient(colors: [.black.opacity(0.55), .clear], startPoint: .bottom, endPoint: .center))
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.hair, lineWidth: 0.5))
            .rotationEffect(.degrees([-2, 1.5, -1, 2][k % 4]))
            .shadow(color: .black.opacity(0.35), radius: 12, y: 8)
            .contextMenu {
                Button("caption") { caption = p.caption; captioning = p }
                Button("remove", role: .destructive) { VisionStore.remove(p); photos = VisionStore.load() }
            }
            .accessibilityLabel(p.caption.isEmpty ? "vision board photo \(k + 1)" : p.caption)
    }
}

/// Vision board photos, shrunk and saved in the app's own folder. Never uploaded anywhere.
enum VisionStore {
    struct Photo: Identifiable, Equatable {
        let id: String  // the file name, which also keeps the order
        let image: UIImage
        let caption: String
    }

    private static var dir: URL {
        let u = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("vision", isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }
    private static var captions: [String: String] { UserDefaults.standard.dictionary(forKey: "vision.captions") as? [String: String] ?? [:] }

    /// First run only: the build's VisionSeed folder (never in git) fills the board in file order,
    /// and "04 japan summer 2027.jpg" becomes that photo's caption. Removing photos later never brings them back.
    private static func seedOnce() {
        let key = "vision.seeded"
        guard !UserDefaults.standard.bool(forKey: key),
              let seed = Bundle.main.url(forResource: "VisionSeed", withExtension: nil),
              let files = try? FileManager.default.contentsOfDirectory(at: seed, includingPropertiesForKeys: nil) else { return }
        UserDefaults.standard.set(true, forKey: key)  // only once a build actually had the photos
        var c = captions
        for (i, f) in files.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }).enumerated() {
            guard let img = UIImage(contentsOfFile: f.path) else { continue }
            let name = String(format: "0000seed%03d.jpg", i)
            try? img.jpegData(compressionQuality: 0.8)?.write(to: dir.appendingPathComponent(name), options: .completeFileProtection)
            let cap = f.deletingPathExtension().lastPathComponent.drop { $0.isNumber }.trimmingCharacters(in: .whitespaces)
            if !cap.isEmpty { c[name] = cap }
        }
        UserDefaults.standard.set(c, forKey: "vision.captions")
    }

    static func load() -> [Photo] {
        seedOnce()
        let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        let caps = captions
        return files.sorted { $0.lastPathComponent < $1.lastPathComponent }.compactMap { f in
            UIImage(contentsOfFile: f.path).map { Photo(id: f.lastPathComponent, image: $0, caption: caps[f.lastPathComponent] ?? "") }
        }
    }

    static func add(_ img: UIImage) {
        let scale = min(1, 720 / max(img.size.width, img.size.height))
        let size = CGSize(width: img.size.width * scale, height: img.size.height * scale)
        let small = UIGraphicsImageRenderer(size: size).image { _ in img.draw(in: CGRect(origin: .zero, size: size)) }
        // nanoseconds: several photos added in one go still sort in the order picked
        let name = String(format: "%019.0f.jpg", Date().timeIntervalSince1970 * 1_000_000_000)
        try? small.jpegData(compressionQuality: 0.75)?.write(to: dir.appendingPathComponent(name), options: .completeFileProtection)
    }

    static func setCaption(_ text: String, for p: Photo) {
        var c = captions
        c[p.id] = text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : text
        UserDefaults.standard.set(c, forKey: "vision.captions")
    }

    static func remove(_ p: Photo) {
        try? FileManager.default.removeItem(at: dir.appendingPathComponent(p.id))
        setCaption("", for: p)
    }
}

#else
struct VisionBoard: View {
    let lines: [String]
    var body: some View { ForEach(lines, id: \.self) { Text($0) } }
}
#endif

/// Whether today's check in already happened, kept on the phone.
enum CheckinGate {
    private static let key = "checkin.day", countKey = "checkin.streak"
    private static func day(_ offset: Int) -> String {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"
        return f.string(from: Calendar.current.date(byAdding: .day, value: offset, to: Date()) ?? Date())
    }
    private static var d: UserDefaults { .standard }
    static var due: Bool { d.string(forKey: key) != day(0) }
    static var streak: Int { liveStreak(last: d.string(forKey: key), today: day(0), yesterday: day(-1), count: d.integer(forKey: countKey)) }
    static func markDone() {
        d.set(nextStreak(last: d.string(forKey: key), today: day(0), yesterday: day(-1), count: d.integer(forKey: countKey)), forKey: countKey)
        d.set(day(0), forKey: key)
    }
}
