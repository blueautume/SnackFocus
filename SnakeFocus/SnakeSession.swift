import Combine
import Foundation
import UIKit

enum SnakeSpeed: String, CaseIterable, Identifiable, Sendable {
    case zen
    case calm
    case steady

    var id: String { rawValue }

    var label: String {
        switch self {
        case .zen: return "禅意"
        case .calm: return "舒缓"
        case .steady: return "适中"
        }
    }

    var movesPerSecond: Double {
        switch self {
        case .zen: return 4
        case .calm: return 6
        case .steady: return 10
        }
    }

    var interval: TimeInterval { 1 / movesPerSecond }
}

enum SnakeSessionStage: Equatable, Sendable {
    case setup
    case playing
    case finished
}

/// The game clock counts foreground play only. Rendering can interpolate each
/// completed logical move independently of this fixed-step scheduler.
@MainActor
final class SnakeSession: ObservableObject {
    private static let immersionDelay: TimeInterval = 5

    @Published private(set) var stage: SnakeSessionStage = .setup
    @Published private(set) var selectedMap: SnakeMap = .fullScreen
    @Published private(set) var selectedSpeed: SnakeSpeed = .calm
    @Published private(set) var showsRestartConfirmation = false
    @Published private(set) var engine: SnakeEngine
    @Published private(set) var previousSnake: [GridCell]
    @Published private(set) var elapsedSeconds: TimeInterval = 0
    @Published private(set) var isPaused = false
    @Published private(set) var isInBackground = false
    @Published private(set) var movementBeganAtElapsed: TimeInterval = 0
    @Published private(set) var moveDuration: Double = SnakeSpeed.calm.interval
    @Published private var lastInteractionAtElapsed: TimeInterval = 0
    var speed: SnakeSpeed { selectedSpeed }
    private var isPlaying: Bool { stage == .playing && !isPaused && !showsRestartConfirmation }
    var isRunning: Bool { isPlaying && !isInBackground }
    var isImmersed: Bool {
        hasEnded ? filledWhileImmersed : isPlaying && elapsedSeconds - lastInteractionAtElapsed >= Self.immersionDelay
    }
    var hasEnded: Bool { stage == .finished }
    var occupancy: Double { Double(engine.snake.count) / Double(engine.configuration.cellCount) }

    private let clock = ContinuousClock()
    private var activeStartedAt: ContinuousClock.Instant?
    private var elapsedBeforeActiveSegment: TimeInterval = 0
    private var entryDuration: TimeInterval?
    private var loop: Task<Void, Never>?
    private var loopGeneration: UInt64 = 0
    private var restartWasRunning = false
    private var filledWhileImmersed = false
    private let screenAwakeToken = UUID()
    private var holdsScreenAwake = false

    init() {
        var initialMap = SnakeMap.fullScreen
        var initialSpeed = SnakeSpeed.calm
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        if let argument = arguments.first(where: { $0.hasPrefix("--snake-map=") }),
           let map = SnakeMap(rawValue: String(argument.dropFirst("--snake-map=".count))) {
            initialMap = map
        }
        if let argument = arguments.first(where: { $0.hasPrefix("--snake-speed=") }),
           let speed = SnakeSpeed(rawValue: String(argument.dropFirst("--snake-speed=".count))) {
            initialSpeed = speed
        }
        #endif
        selectedMap = initialMap
        selectedSpeed = initialSpeed
        var initialConfiguration = initialMap.configuration
        if initialMap == .fullScreen && UIDevice.current.userInterfaceIdiom == .pad {
            initialConfiguration = SnakeFullScreenLayout(viewport: .zero, isTablet: true).configuration
            #if DEBUG
            // Match explicit screenshot previews to their measured window.
            // Normal games always measure the live window at Begin.
            if let argument = arguments.first(where: { $0.hasPrefix("--snake-preview-columns=") }),
               let columns = Int(argument.dropFirst("--snake-preview-columns=".count)),
               (8...32).contains(columns), columns.isMultiple(of: 2) {
                initialConfiguration = SnakeConfiguration(columns: columns, rows: 32,
                                                         wrapsHorizontally: false, wrapsVertically: false)
            }
            #endif
        }
        var initial = SnakeEngine(configuration: initialConfiguration)
        #if DEBUG
        // Only explicit Debug previews bypass setup. Release builds ignore all
        // launch arguments and always wait for the user's Begin action.
        let stopsBeforeLastBite = arguments.contains("--snake-preview-last-bite")
        let nearFull = arguments.contains("--snake-preview-near-full")
        let midpoint = arguments.contains("--snake-preview-midpoint")
        let shape = arguments.contains("--snake-preview-shape")
        let preview = !arguments.contains("--snake-preview-setup")
            && (arguments.contains("--snake-preview-filled") || nearFull || stopsBeforeLastBite || midpoint || shape)
        if preview {
            initial = SnakeEngine(configuration: initialConfiguration, seed: 42)
            let fillCompletely = arguments.contains("--snake-preview-filled")
            let target = fillCompletely ? initial.configuration.cellCount
                : (stopsBeforeLastBite ? initial.configuration.cellCount - 1
                   : (shape ? min(64, initial.configuration.cellCount - 1)
                      : Int(ceil(Double(initial.configuration.cellCount) * (nearFull ? 0.95 : 0.5)))))
            let limit = initial.configuration.cellCount * initial.configuration.cellCount
                + initial.configuration.cellCount
            while initial.phase == .playing && initial.steps < limit
                    && (initial.snake.count < target || (stopsBeforeLastBite && initial.nextCell != initial.food)) {
                initial.step()
            }
        }
        #endif
        engine = initial
        previousSnake = initial.snake
        moveDuration = initialSpeed.interval
        #if DEBUG
        if preview {
            stage = initial.phase == .playing ? .playing : .finished
            isPaused = stage == .playing && arguments.contains("--snake-preview-static")
            if arguments.contains("--snake-preview-immersive") {
                elapsedSeconds = Self.immersionDelay
                elapsedBeforeActiveSegment = elapsedSeconds
                movementBeganAtElapsed = elapsedSeconds
                filledWhileImmersed = initial.phase == .filled
            }
            startRunning()
        }
        #endif
    }

    deinit {
        loop?.cancel()
        if holdsScreenAwake {
            let token = screenAwakeToken
            Task { @MainActor in SnakeScreenAwake.release(token) }
        }
    }

    func selectMap(_ map: SnakeMap) {
        guard stage == .setup, map != selectedMap else { return }
        selectedMap = map
        prepareGame()
    }

    func selectSpeed(_ speed: SnakeSpeed) {
        guard stage == .setup else { return }
        selectedSpeed = speed
        moveDuration = speed.interval
    }

    func begin(fullScreenConfiguration: SnakeConfiguration? = nil, entryEdge: SnakeEntryEdge = .left) {
        guard stage == .setup, !showsRestartConfirmation else { return }
        prepareGame(fullScreenConfiguration: fullScreenConfiguration, entryEdge: entryEdge)
        entryDuration = Double(engine.snake.count) * speed.interval
        stage = .playing
        startRunning()
    }

    private func startRunning() {
        guard isRunning else {
            synchronizeScreenAwake()
            return
        }
        guard loop == nil else { return }
        activeStartedAt = clock.now
        synchronizeScreenAwake()
        scheduleLoop()
    }

    func recordInteraction() {
        guard isRunning else { return }
        lastInteractionAtElapsed = currentElapsedTime()
    }

    func togglePause() {
        guard stage == .playing, !showsRestartConfirmation else { return }
        if isPaused {
            isPaused = false
            recordInteraction()
            startRunning()
        } else {
            isPaused = true
            freezeElapsedTime()
            cancelLoop()
            synchronizeScreenAwake()
        }
    }

    func requestRestart() {
        guard stage != .setup, !showsRestartConfirmation else { return }
        if stage == .finished {
            returnToSetup()
            return
        }
        restartWasRunning = isRunning
        freezeElapsedTime()
        cancelLoop()
        if stage == .playing { isPaused = true }
        showsRestartConfirmation = true
        synchronizeScreenAwake()
    }

    func cancelRestart() {
        guard showsRestartConfirmation else { return }
        showsRestartConfirmation = false
        let shouldResume = restartWasRunning
        restartWasRunning = false
        if stage == .playing, shouldResume {
            isPaused = false
            recordInteraction()
            startRunning()
        } else {
            synchronizeScreenAwake()
        }
    }

    func confirmRestart() {
        guard showsRestartConfirmation else { return }
        returnToSetup()
    }

    private func returnToSetup() {
        freezeElapsedTime()
        cancelLoop()
        showsRestartConfirmation = false
        restartWasRunning = false
        stage = .setup
        prepareGame()
        synchronizeScreenAwake()
    }

    private func prepareGame(fullScreenConfiguration: SnakeConfiguration? = nil, entryEdge: SnakeEntryEdge = .left) {
        cancelLoop()
        activeStartedAt = nil
        elapsedBeforeActiveSegment = 0
        entryDuration = nil
        elapsedSeconds = 0
        lastInteractionAtElapsed = 0
        filledWhileImmersed = false
        let configuration = selectedMap == .fullScreen
            ? (fullScreenConfiguration ?? SnakeFullScreenLayout(viewport: .zero,
                isTablet: UIDevice.current.userInterfaceIdiom == .pad, cutout: .island).configuration)
            : selectedMap.configuration
        engine = SnakeEngine(configuration: configuration, entryEdge: selectedMap == .fullScreen ? entryEdge : .left)
        previousSnake = engine.snake
        movementBeganAtElapsed = 0
        moveDuration = speed.interval
        isPaused = false
    }

    func sceneDidBecomeActive() {
        guard isInBackground else { return }
        isInBackground = false
        // Never interpolate across an interruption or replay background ticks.
        previousSnake = engine.snake
        movementBeganAtElapsed = elapsedSeconds
        startRunning()
    }

    func sceneDidEnterBackground() {
        guard !isInBackground else { return }
        isInBackground = true
        freezeElapsedTime()
        cancelLoop()
        synchronizeScreenAwake()
    }

    /// A presentation-only clock: sampling at display refresh rate does not
    /// publish HUD updates. Ignore wall-clock dates so phase remains monotonic
    /// through system time adjustments, pauses and background interruptions.
    func animationTime(at _: Date) -> TimeInterval {
        isRunning ? currentElapsedTime() : elapsedSeconds
    }

    /// The opening stroke uses the same foreground clock as regular movement.
    /// Only Begin sets a duration, so previews and setup never replay the entry.
    func entryProgress(at time: TimeInterval) -> Double? {
        guard let entryDuration else { return nil }
        return min(1, max(0, time / entryDuration))
    }

    /// Publish a tick per incoming cell for Reduce Motion. Anchor each deadline
    /// to game time so resuming partway through a cell keeps its remaining time.
    private func nextEntryTick() -> ContinuousClock.Instant? {
        guard let entryDuration, let activeStartedAt else { return nil }
        let next = min(entryDuration, (floor(elapsedSeconds / speed.interval) + 1) * speed.interval)
        return activeStartedAt.advanced(by: .seconds(max(0, next - elapsedBeforeActiveSegment)))
    }

    private func scheduleLoop() {
        cancelLoop()
        guard isRunning else { return }
        let generation = loopGeneration
        let interval = Duration.seconds(speed.interval)
        let clock = clock
        let firstTick = nextEntryTick() ?? clock.now.advanced(by: interval)
        loop = Task { [weak self] in
            var nextMove = firstTick
            while !Task.isCancelled {
                do { try await clock.sleep(until: nextMove) } catch { return }
                guard !Task.isCancelled, let self,
                      self.loopGeneration == generation, self.isRunning else { return }
                self.advanceOneMove()
                guard self.isRunning else { return }
                if let entryTick = self.nextEntryTick() {
                    nextMove = entryTick
                    continue
                }
                nextMove = nextMove.advanced(by: interval)
                // Drop missed simulation ticks rather than bursting through
                // moves after a slow frame, foregrounding, or a debugger stop.
                if nextMove <= clock.now { nextMove = clock.now.advanced(by: interval) }
            }
        }
    }

    private func advanceOneMove() {
        updateElapsedTime()
        if let duration = entryDuration {
            guard elapsedSeconds >= duration else { return }
            entryDuration = nil
        }
        previousSnake = engine.snake
        movementBeganAtElapsed = elapsedSeconds
        moveDuration = speed.interval
        engine.step()
        guard engine.phase != .playing else { return }
        filledWhileImmersed = engine.phase == .filled && isImmersed
        stage = .finished
        freezeElapsedTime()
        cancelLoop()
        synchronizeScreenAwake()
        if !isInBackground {
            UINotificationFeedbackGenerator().notificationOccurred(engine.phase == .filled ? .success : .warning)
        }
    }

    private func cancelLoop() {
        loopGeneration &+= 1
        loop?.cancel()
        loop = nil
    }

    private func currentElapsedTime() -> TimeInterval {
        guard let activeStartedAt else { return elapsedSeconds }
        let duration = activeStartedAt.duration(to: clock.now).components
        return elapsedBeforeActiveSegment + Double(duration.seconds)
            + Double(duration.attoseconds) / 1_000_000_000_000_000_000
    }

    private func updateElapsedTime() {
        elapsedSeconds = currentElapsedTime()
    }

    private func freezeElapsedTime() {
        updateElapsedTime()
        elapsedBeforeActiveSegment = elapsedSeconds
        activeStartedAt = nil
    }

    private func synchronizeScreenAwake() {
        if isRunning && !holdsScreenAwake {
            SnakeScreenAwake.acquire(screenAwakeToken)
            holdsScreenAwake = true
        } else if !isRunning && holdsScreenAwake {
            SnakeScreenAwake.release(screenAwakeToken)
            holdsScreenAwake = false
        }
    }
}

/// A short-lived lease also handles multiple SwiftUI previews safely, restoring
/// the pre-existing idle-timer setting after the last active session releases it.
@MainActor
private enum SnakeScreenAwake {
    private static var owners: Set<UUID> = []
    private static var previousSetting = false

    static func acquire(_ token: UUID) {
        if owners.isEmpty { previousSetting = UIApplication.shared.isIdleTimerDisabled }
        owners.insert(token)
        UIApplication.shared.isIdleTimerDisabled = true
    }

    static func release(_ token: UUID) {
        guard owners.remove(token) != nil, owners.isEmpty else { return }
        UIApplication.shared.isIdleTimerDisabled = previousSetting
    }
}
