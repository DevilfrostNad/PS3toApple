import AppKit
import SwiftUI

enum Page: Int, CaseIterable { case games, build, pads, settings }

struct Console: View {
    @AppStorage(InterfaceLanguage.preference) private var language: InterfaceLanguage = .russian
    @StateObject private var library = Library()
    @StateObject private var build = BuildModel()
    @StateObject private var pads = Pads()
    @State private var page: Page = .games
    @State private var row = 0
    @State private var col = 0
    @State private var navigating = false
    @State private var personal = false
    @State private var revision = 0
    @State private var monitor: Any?
    @State private var report: GameReport?
    @State private var preview: String?
    @State private var previewIndex = 0
    @State private var confirmed = false
    @State private var actionsOpen = false
    @State private var actionIndex = 0
    @State private var showKeys = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var game: Game { library.selected }
    private var scope: String? { personal ? game.bundleID : nil }
    private var resetSettingsRow: Int { Option.allCases.count + 2 }
    private let optionIcons = ["arrow.up.left.and.arrow.down.right","macwindow","circle.lefthalf.filled","speedometer","speaker.wave.2","keyboard","globe","tv"]

    var body: some View {
        ZStack {
            GameBackdrop(image: game.artwork(background: true), home: page == .games)
            VStack(alignment: .leading, spacing: 0) {
                if let preview {
                    previewPage(preview)
                } else if let report {
                    reportPage(report)
                } else if pads.testing {
                    inputTest
                } else {
                    header.padding(.bottom, 20)
                    switch page {
                    case .games: home
                    case .build: buildPage
                    case .pads: padPage
                    case .settings: settingsPage
                    }
                    footer.padding(.top, 14)
                }
            }.padding(.horizontal, 38).padding(.top, 28).padding(.bottom, 15)
        }
        .environment(\.locale, language.locale)
        .foregroundStyle(.white).preferredColorScheme(.dark).buttonStyle(ConsolePress())
        .frame(minWidth: 800, minHeight: 610)
        .dropDestination(for: URL.self) { urls, _ in
            guard !pads.testing, preview == nil, report == nil, !build.busy, urls.count == 1, let url = urls.first, url.isFileURL else { return false }
            actionsOpen = false
            if url.pathExtension.lowercased() == "app" { open(.games); library.add(url) }
            else { open(.build); build.select(url) }
            return true
        }
        .onAppear {
            build.built = { library.add($0) }
            pads.send = { navigate($0) }
            if monitor == nil {
                monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
                    guard NSApp.isActive, NSApp.modalWindow == nil, NSApp.keyWindow?.attachedSheet == nil,
                          NSApp.mainWindow?.isKeyWindow == true,
                          event.modifierFlags.intersection([.command, .option, .control]).isEmpty else { return event }
                    if pads.testing {
                        if event.keyCode == 53 && !event.isARepeat { pads.endTest() }
                        return nil
                    }
                    let map: [UInt16: Command] = [123:.left,124:.right,125:.down,126:.up,36:.accept,76:.accept,53:.back]
                    guard let command = map[event.keyCode] else { return event }
                    if !event.isARepeat || (command != .accept && command != .back) { navigate(command) }
                    return nil
                }
            }
        }
        .onDisappear {
            if let monitor { NSEvent.removeMonitor(monitor); self.monitor = nil }
            pads.send = nil
            pads.endTest()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in build.cancel() }
        .alert("PS3toApple", isPresented: Binding(get: { library.error != nil }, set: { if !$0 { library.error = nil } })) {
            Button(language.text("Закрыть")) { library.error = nil }
        } message: { Text(language.message(library.error ?? "")) }
        .overlay {
            if actionsOpen {
                ZStack {
                    Color.black.opacity(0.55).onTapGesture { actionsOpen = false }
                    VStack(alignment: .leading, spacing: 8) {
                        Text(game.title).font(.title2.weight(.medium)).padding(.bottom, 8)
                        ForEach(Array(gameActions.enumerated()), id: \.offset) { n, name in
                            ActionRow(symbol: gameActions[n].symbol,
                                      title: language.text(name.rawValue), active: actionIndex == n) { performGameAction(n) }
                        }
                    }.frame(width: 310).padding(20).background(consoleBase, in: RoundedRectangle(cornerRadius: 18)).focusEdge(false, radius: 18)
                }.transition(.opacity)
            }
        }
    }

    private var header: some View {
        HStack(spacing: 17) {
            HStack(spacing: 8) {
                Image(systemName: "square.3.layers.3d.down.right").font(.system(size: 20, weight: .medium)).foregroundStyle(frost)
                Text("PS3toApple").font(.system(size: 15, weight: .semibold)).tracking(-0.3)
            }
            Capsule().fill(.white.opacity(0.25)).frame(width: 1,height: 19)
            navText(language.text("Игры"), .games); navText(language.text("Сборка"), .build)
            Spacer()
            IconAction(symbol: "gamecontroller", name: language.text("Контроллеры"), active: page == .pads) { open(.pads) }
            IconAction(symbol: "gearshape", name: language.text("Настройки"), active: page == .settings) { open(.settings) }
            TimelineView(.periodic(from: .now, by: 30)) { tick in
                Text(tick.date, format: .dateTime.hour().minute()).font(.system(size: 17, weight: .light)).monospacedDigit()
            }
        }.frame(height: 44)
    }
    private func navText(_ title: String, _ target: Page) -> some View {
        Button { open(target) } label: {
            Text(title).font(.system(size: 18, weight: page == target ? .semibold : .regular))
                .foregroundStyle(page == target ? .white : secondaryInk)
                .padding(.horizontal, 3).frame(height: 42)
                .overlay(alignment: .bottomLeading) {
                    if page == target { Capsule().fill(frost).frame(width: 22,height: 2).padding(.leading, 3) }
                }
        }
    }

    private var home: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollViewReader { reader in
                ScrollView(.horizontal) {
                    HStack(alignment: .top, spacing: 9) {
                        ForEach(Array(library.items.enumerated()), id: \.element.id) { n, entry in
                            Button { library.index = n; row = 0; col = n; navigating = false } label: {
                                CoverTile(game: entry, selected: n == library.index, active: row == 0 && col == n)
                            }.accessibilityLabel(entry.title).help(entry.title).id(n)
                        }
                        Button { library.importGame() } label: {
                            Image(systemName: "plus").font(.system(size: 24, weight: .light)).frame(width: 60, height: 60)
                                .background(.black.opacity(0.22), in: RoundedRectangle(cornerRadius: 10))
                                .focusEdge(focused(0, library.items.count), radius: 10)
                        }.padding(.top, 4).accessibilityLabel(language.text("Добавить готовую игру")).help(language.text("Добавить готовую игру")).id(library.items.count)
                    }.padding(2)
                }.scrollIndicators(.hidden)
                    .onChange(of: col) { _, value in if row == 0 { reader.scrollTo(value) } }
                    .onChange(of: library.index) { _, n in reader.scrollTo(n) }
            }
            Spacer(minLength: 18)
            HStack(spacing: 10) {
                Text("PS3").font(.system(size: 10, weight: .bold)).tracking(0.8)
                    .padding(.horizontal, 6).padding(.vertical, 3).overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(.white.opacity(0.65)))
                Text(game.isDemo ? language.text("АВИАСИМУЛЯТОР") : language.text("ИГРА PLAYSTATION 3")).font(.system(size: 10, weight: .bold)).tracking(2.2)
            }.foregroundStyle(.white.opacity(0.85))
            Text(game.title).font(.system(size: 68, weight: .light)).tracking(-2.8)
                .lineLimit(2).minimumScaleFactor(0.58).padding(.top, 3)
            Text(game.isDemo ? language.text("Пилотируйте пассажирский лайнер над морем\nи заходите на посадку у побережья.") : (game.installed ? language.text("Приложение для Mac с Apple Silicon") : language.text("Выберите приложение в его новой папке.")))
                .font(.system(size: 15)).foregroundStyle(secondaryInk).lineSpacing(3).padding(.top, 3)
            HStack(spacing: 10) {
                Button { primary() } label: {
                    HStack(spacing: 9) {
                        Image(systemName: game.installed ? "play.fill" : "shippingbox")
                        Text(game.installed ? language.text("Играть") : (game.path.isEmpty ? language.text("Собрать игру") : language.text("Найти игру")))
                    }.font(.system(size: 15, weight: .semibold)).foregroundStyle(consoleBase)
                        .padding(.horizontal, 30).frame(height: 44).background(.white, in: Capsule())
                        .padding(3).overlay(Capsule().strokeBorder(focused(1,0) ? frost : .clear, lineWidth: 2))
                }
                IconAction(symbol: "ellipsis", name: language.text("Действия с игрой"), active: focused(1,1)) { actionIndex = 0; actionsOpen = true }
            }.padding(.top, 16)
            Spacer(minLength: 20)
            Text(language.text("Центр управления")).font(.system(size: 18, weight: .medium)).padding(.bottom, 11)
            HStack(spacing: 12) {
                ControlCard(icon: "gamecontroller", title: language.text("Контроллеры"), subtitle: pads.devices.isEmpty ? language.text("Клавиатура и геймпады") : pads.name(in: language), active: focused(2,0)) { open(.pads) }
                ControlCard(icon: "slider.horizontal.3", title: language.text("Параметры игры"), subtitle: language.text("Экран, звук и язык"), active: focused(2,1)) { open(.settings, titleScope: true) }
                ControlCard(icon: "square.stack.3d.up", title: language.text("Добавить игру"), subtitle: language.text("Сборка из файлов PS3"), active: focused(2,2)) { open(.build) }
            }
        }
    }

    private func heading(_ title: String, _ description: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 39, weight: .light)).tracking(-1.3)
            Text(description).font(.system(size: 14)).foregroundStyle(secondaryInk)
        }.padding(.top, 8).padding(.bottom, 22)
    }

    private var buildPage: some View {
        VStack(alignment: .leading, spacing: 0) {
            heading(language.text("Сборка игры"), language.text("Перетащите папку игры или ELF в окно либо нажмите «Файлы игры»."))
            HStack(alignment: .top, spacing: 20) {
                ScrollViewReader { reader in
                    ScrollView {
                        VStack(spacing: 8) {
                            ActionRow(symbol: "folder", title: language.text("Файлы игры"), detail: language.text("Выбрать…"), active: focused(0)) { build.choose() }.disabled(build.busy).id(0)
                            ActionRow(symbol: "airplane", title: "Basic Water", detail: language.text("Демоигра"), active: focused(1)) { build.select(build.demo) }.disabled(build.busy).id(1)
                            ActionRow(symbol: "cpu", title: language.text("Тестовый ELF"), detail: language.text("Без сети"), active: focused(2)) { build.select(build.sample) }.disabled(build.busy).id(2)
                            ActionRow(symbol: "antenna.radiowaves.left.and.right", title: language.text("Сигнал"), detail: language.text("Игра с сохранениями"), active: focused(3)) { build.select(build.signal) }.disabled(build.busy).id(3)
                            ActionRow(symbol: build.busy ? "stop" : "hammer", title: build.busy ? language.text("Отменить сборку") : language.text("Собрать приложение…"), active: focused(4)) { buildAction(4) }
                                .disabled(!build.ready && !build.busy).id(4)
                            if build.output != nil {
                                ActionRow(symbol: "folder", title: language.text("Показать результат"), active: focused(5)) { buildAction(5) }.id(5)
                            }
                            if build.logURL != nil {
                                ActionRow(symbol: "text.alignleft", title: language.text("Журнал сборки"), active: focused(buildLogRow)) { if let url = build.logURL { NSWorkspace.shared.open(url) } }.id(buildLogRow)
                            }
                            if build.lastReport != nil {
                                ActionRow(symbol: "square.and.arrow.down", title: language.text("Сохранить отчёт о тесте…"), active: focused(buildReportRow)) { previewBuildReport() }.id(buildReportRow)
                            }
                        }
                    }.onChange(of: row) { _, value in reader.scrollTo(value) }
                }.frame(maxWidth: .infinity)
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        Image(systemName: build.busy ? "gearshape.2" : "opticaldisc").font(.system(size: 31, weight: .light)).foregroundStyle(frost)
                        Text(build.isDemo ? "Basic Water" : build.isSample ? language.text("Тестовая программа") : build.info?.title ?? build.source?.lastPathComponent ?? language.text("Исходная игра"))
                            .font(.title3.weight(.medium))
                        Text(build.isDemo ? language.text("При сборке загрузится PS3-версия из релиза автора (6,5 МБ).") : build.info?.description(in: language) ?? build.source?.path ?? language.text("Выберите папку дисковой игры PS3 или исполняемый файл."))
                            .font(.callout).foregroundStyle(secondaryInk).fixedSize(horizontal: false, vertical: true)
                        if build.checking { ProgressView().controlSize(.small) }
                        if build.busy, let start = build.startedAt {
                            if let count = build.counter {
                                ProgressView(value: Double(count.done), total: Double(count.total))
                                Text(count.label(in: language)).monospacedDigit()
                            } else { ProgressView().controlSize(.small) }
                            TimelineView(.periodic(from: start, by: 1)) { tick in
                                let seconds = max(0, Int(tick.date.timeIntervalSince(start)))
                                Text(language.text("Время сборки · ") + Duration.seconds(seconds).formatted(.time(pattern: .hourMinuteSecond)))
                                    .monospacedDigit().foregroundStyle(secondaryInk)
                            }
                        }
                        if !build.status.isEmpty { Text(language.message(build.status)).foregroundStyle(build.failed ? .orange : frost).font(.callout).textSelection(.enabled) }
                        if let modules = build.info?.modules {
                            Divider()
                            Text(language.text("Состав игры")).font(.headline)
                            Text(language.format("Модули PRX: %lld · Программы SPU: %lld", modules.prx.count, modules.spu.count))
                            if !modules.prx.isEmpty || !modules.spu.isEmpty {
                                Text(language.text("Сборщик переводит основной EBOOT и встроенные программы SPU. Перечисленные файлы копируются как ресурсы и могут потребовать отдельного порта."))
                                    .foregroundStyle(secondaryInk)
                                moduleList("PRX", modules.prx)
                                moduleList("SPU", modules.spu)
                            }
                        }
                    }.font(.callout).padding(18).frame(maxWidth: .infinity, alignment: .leading)
                        .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 16)).focusEdge(false, radius: 16)
                }.frame(width: 295)
            }
        }
    }

    private func moduleList(_ label: String, _ paths: [String]) -> some View {
        LazyVStack(alignment: .leading, spacing: 4) {
            ForEach(paths, id: \.self) { path in
                Text(label + " · " + path).font(.caption.monospaced()).textSelection(.enabled)
            }
        }
    }

    private var buildLogRow: Int { build.output == nil ? 5 : 6 }
    private var buildReportRow: Int { buildLogRow + (build.logURL == nil ? 0 : 1) }

    private func previewBuildReport() {
        guard let attempt = build.lastReport else { return }
        if let app = build.output, let built = Game.read(app) {
            let value = GameReport(built)
            showPreview(value.testReport(attempt: attempt, gameplayConfirmed: UserDefaults.standard.bool(forKey: "verified." + value.signature)))
        } else { showPreview(attempt) }
    }

    private func showPreview(_ value: TestReport) {
        previewIndex = 0
        preview = value.text(in: language)
    }

    private func previewPage(_ text: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            heading(language.text("Отчёт о тесте"), language.text("Проверьте содержимое перед сохранением в текстовый файл."))
            ScrollView {
                Text(verbatim: text).font(.system(.body, design: .monospaced)).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(14)
            }.background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
            ActionRow(symbol: "square.and.arrow.down", title: language.text("Сохранить как…"), active: navigating && previewIndex == 0) { savePreview(text) }
            ActionRow(symbol: "chevron.left", title: language.text("Назад"), active: navigating && previewIndex == 1) { preview = nil }
        }
    }

    private func savePreview(_ text: String) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.plainText]
        panel.prompt = language.text("Сохранить")
        panel.nameFieldStringValue = "PS3toApple-report.txt"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try text.write(to: url, atomically: true, encoding: .utf8); preview = nil }
        catch { library.error = error.localizedDescription }
    }

    private var settingsPage: some View {
        VStack(alignment: .leading, spacing: 0) {
            heading(language.text("Настройки"), language.text("Параметры игр применяются при следующем запуске игры."))
            ScrollViewReader { reader in
                ScrollView {
                    VStack(alignment: .leading, spacing: 7) {
                        ActionRow(symbol: "globe", title: language.text("Язык интерфейса"), detail: language.name, active: focused(0)) {
                            language = language.other
                        }.id(0)
                        ActionRow(symbol: "square.stack", title: language.text("Профиль"), detail: personal ? game.title : language.text("Для всех игр"), active: focused(1)) { personal.toggle() }.id(1)
                        ForEach(Option.allCases, id: \.rawValue) { option in
                            let i = option.rawValue + 2
                            ActionRow(symbol: optionIcons[option.rawValue], title: language.text(option.title), detail: language.text(option.choices[optionValue(option)]), active: focused(i)) { adjust(option, by: 1) }.id(i)
                        }
                        ActionRow(symbol: "arrow.counterclockwise", title: personal ? language.text("Вернуть общие настройки") : language.text("Вернуть исходные настройки"), active: focused(resetSettingsRow)) { reset() }.id(resetSettingsRow)
                    }.padding(.vertical, 2)
                }.onChange(of: row) { _, n in reader.scrollTo(n) }
            }
        }
    }
    private var padPage: some View {
        VStack(alignment: .leading, spacing: 0) {
            heading(language.text("Контроллеры"), language.text("Подключите геймпад через USB или Bluetooth. Он появится здесь автоматически."))
            HStack(alignment: .top, spacing: 17) {
                VStack(spacing: 8) {
                    ActionRow(symbol: "gamecontroller", title: language.text("Устройство"), detail: pads.name(in: language), active: focused(0)) { pads.cycle() }.disabled(pads.devices.isEmpty)
                    ActionRow(symbol: "antenna.radiowaves.left.and.right", title: language.text("Настройки Bluetooth"), active: focused(1)) { pads.bluetooth() }
                    ActionRow(symbol: "waveform.path", title: language.text("Проверка ввода"), active: focused(2)) { pads.beginTest() }.disabled(pads.devices.isEmpty)
                    ActionRow(symbol: "keyboard", title: language.text("Раскладка клавиатуры"), active: focused(3)) { showKeys.toggle() }
                    if showKeys {
                        Text(language.text("Стрелки — крестовина   ·   Z / X — × / ○\nA / S — □ / △   ·   Q / W — L1 / R1   ·   1 / 2 — L2 / R2\nReturn — Start   ·   Tab — Select"))
                            .font(.callout).foregroundStyle(secondaryInk).frame(maxWidth: .infinity, alignment: .leading).padding(10)
                    }
                }.frame(maxWidth: .infinity)
            }
            Spacer()
        }
    }
    private var inputTest: some View {
        VStack(alignment: .leading, spacing: 0) {
            heading(language.text("Проверка ввода"), language.text("Нажимайте кнопки и двигайте стики. Для выхода нажмите Esc на клавиатуре."))
            Spacer()
            PadPanel(pads: pads, language: language).frame(maxWidth: 430).frame(maxWidth: .infinity)
            Spacer()
            ActionRow(symbol: "checkmark", title: language.text("Завершить проверку"), detail: "Esc") { pads.endTest() }
                .focusable(false)
        }
    }
    private var footer: some View {
        HStack(spacing: 10) {
            Circle().fill(pads.devices.isEmpty ? frost.opacity(0.7) : .green).frame(width: 5, height: 5)
            Text(pads.devices.isEmpty ? language.text("Клавиатура") : pads.name(in: language))
            Spacer()
            Image(systemName: "arrow.left.and.right"); Text(language.text("Выбор"))
            Text(pads.devices.isEmpty ? "↵" : "×").bold().padding(.leading, 8); Text(language.text("Открыть"))
            if page != .games { Text(pads.devices.isEmpty ? "esc" : "○").bold().padding(.leading, 8); Text(language.text("Назад")) }
        }.font(.system(size: 11)).foregroundStyle(secondaryInk)
    }

    private enum GameAction: String {
        case settings = "Параметры игры", report = "Отчёт запуска", finder = "Показать в Finder", remove = "Убрать из библиотеки", close = "Закрыть"
        var symbol: String {
            switch self {
            case .settings: return "slider.horizontal.3"
            case .report: return "doc.text.magnifyingglass"
            case .finder: return "folder"
            case .remove: return "minus.circle"
            case .close: return "xmark"
            }
        }
    }
    private var gameActions: [GameAction] {
        [.settings] + (game.installed ? [.report,.finder] : []) + (game.path.isEmpty ? [] : [.remove]) + [.close]
    }
    private func performGameAction(_ n: Int) {
        actionsOpen = false
        switch gameActions[n] {
        case .settings: open(.settings, titleScope: true)
        case .report:
            let value = GameReport(game)
            report = value
            confirmed = UserDefaults.standard.bool(forKey: "verified." + value.signature)
            row = 0
        case .finder: NSWorkspace.shared.activateFileViewerSelecting([game.url])
        case .remove: library.remove(); row = 0; col = library.index
        case .close: break
        }
    }
    private func reportPage(_ value: GameReport) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            heading(language.text("Отчёт запуска"), game.title)
            ForEach(value.details, id: \.self) { Text(language.message($0)).font(.body) }
            Text(confirmed ? language.text("Игровой процесс проверен пользователем") : language.text("Игровой процесс пока не подтверждён"))
                .foregroundStyle(confirmed ? frost : secondaryInk)
            Spacer()
            ActionRow(symbol: "doc.text", title: language.text("Открыть журнал"), active: focused(0)) { reportAction(0) }.disabled(value.log == nil)
            ActionRow(symbol: "checkmark.circle", title: confirmed ? language.text("Снять отметку") : language.text("Подтвердить, что я поиграл"), active: focused(1)) { reportAction(1) }.disabled(!value.canConfirm && !confirmed)
            ActionRow(symbol: "square.and.arrow.down", title: language.text("Сохранить отчёт о тесте…"), active: focused(2)) { reportAction(2) }
            ActionRow(symbol: "chevron.left", title: language.text("Вернуться к игре"), active: focused(3)) { reportAction(3) }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            report = GameReport(game)
        }
        .onReceive(Timer.publish(every: 2, on: .main, in: .common).autoconnect()) { _ in
            report = GameReport(game)
        }
    }
    private func reportAction(_ index: Int) {
        guard let value = report else { return }
        switch index {
        case 0: if let log = value.log { NSWorkspace.shared.open(log) }
        case 1:
            guard value.canConfirm || confirmed else { return }
            confirmed.toggle()
            UserDefaults.standard.set(confirmed, forKey: "verified." + value.signature)
        case 2: showPreview(value.testReport(gameplayConfirmed: confirmed))
        default: report = nil; open(.games)
        }
    }

    private func open(_ target: Page, titleScope: Bool = false) {
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) {
            page = target; personal = titleScope; row = 0; col = target == .games ? library.index : 0
        }
    }
    private func focused(_ r: Int, _ c: Int = 0) -> Bool { navigating && row == r && col == c }
    private func primary() {
        if game.installed { library.play() }
        else if !game.path.isEmpty { library.importGame() }
        else { open(.build); if !build.busy { build.select(build.demo); row = 4 } }
    }
    private func optionValue(_ o: Option) -> Int { _ = revision; return LaunchOptions.value(o, game: scope) }
    private func adjust(_ o: Option, by step: Int) {
        let n = o.choices.count
        do { try LaunchOptions.set(o, (optionValue(o)+step+n)%n, game: scope); revision += 1 }
        catch { library.error = error.localizedDescription }
    }
    private func reset() {
        do { try LaunchOptions.reset(game: scope); revision += 1 }
        catch { library.error = error.localizedDescription }
    }
    private func buildAction(_ i: Int) {
        if build.busy && i < 4 { return }
        switch i {
        case 0: build.choose()
        case 1: build.select(build.demo)
        case 2: build.select(build.sample)
        case 3: build.select(build.signal)
        case 4: if build.busy { build.cancel() } else { build.save() }
        case 5 where build.output != nil: if let url = build.output { NSWorkspace.shared.activateFileViewerSelecting([url]) }
        case buildReportRow where build.lastReport != nil: previewBuildReport()
        case buildLogRow: if let url = build.logURL { NSWorkspace.shared.open(url) }
        default: break
        }
    }
    private func navigate(_ cmd: Command) {
        guard !pads.testing else { return }
        navigating = true
        if let preview {
            switch cmd {
            case .back: self.preview = nil
            case .up: previewIndex = 0
            case .down: previewIndex = 1
            case .accept: if previewIndex == 0 { savePreview(preview) } else { self.preview = nil }
            default: break
            }
            return
        }
        if report != nil {
            switch cmd {
            case .back: reportAction(3)
            case .down: row = min(3, row + 1)
            case .up: row = max(0, row - 1)
            case .accept: reportAction(row)
            default: break
            }
            return
        }
        if actionsOpen {
            if cmd == .up { actionIndex = max(0, actionIndex-1) }
            else if cmd == .down { actionIndex = min(gameActions.count-1, actionIndex+1) }
            else if cmd == .back { actionsOpen = false }
            else if cmd == .accept { performGameAction(actionIndex) }
            return
        }
        if cmd == .previous || cmd == .next {
            open(Page(rawValue: (page.rawValue + (cmd == .next ? 1 : 3)) % 4)!); return
        }
        if cmd == .back { open(.games); return }
        if page == .games {
            let limits = [library.items.count, 1, 2]
            switch cmd {
            case .up, .down:
                row = max(0, min(2, row + (cmd == .down ? 1 : -1)))
                col = row == 0 ? library.index : 0
            case .left, .right:
                if row == 0 && !library.items.indices.contains(col) && col != library.items.count { col = library.index }
                col = max(0, min(limits[row], col + (cmd == .right ? 1 : -1)))
                if row == 0 && library.items.indices.contains(col) { library.index = col }
            case .accept:
                if row == 0 && col == library.items.count { library.importGame(); col = library.index }
                else if row == 0 || (row == 1 && col == 0) { primary() }
                else if row == 1 { actionIndex = 0; actionsOpen = true }
                else if col == 0 { open(.pads) } else if col == 1 { open(.settings, titleScope: true) } else { open(.build) }
            default: break
            }
            return
        }
        let maxRow = page == .settings ? resetSettingsRow : page == .pads ? 3 : buildReportRow - (build.lastReport == nil ? 1 : 0)
        if cmd == .up || cmd == .down { row = max(0, min(maxRow, row + (cmd == .up ? -1 : 1))); return }
        if page == .settings && [.left,.right,.accept].contains(cmd) {
            if row == 0 { language = language.other }
            else if row == 1 { personal.toggle() }
            else if let o = Option(rawValue: row - 2) { adjust(o, by: cmd == .left ? -1 : 1) }
            else if cmd == .accept { reset() }
        } else if cmd == .accept {
            if page == .build { buildAction(row) }
            else if row == 0 { pads.cycle() } else if row == 1 { pads.bluetooth() }
            else if row == 2 { pads.beginTest() } else { showKeys.toggle() }
        }
    }
}

@main
struct PS3toApple: App {
    var body: some Scene {
        Window("PS3toApple", id: "builder") { Console() }
            .windowStyle(.hiddenTitleBar).defaultSize(width: 1060, height: 705)
    }
}
