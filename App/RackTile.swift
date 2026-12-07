import FuzhouCore
import SwiftUI

struct RackTile: View {
    static let standardRackCellWidth: CGFloat = 46
    static let rackSidePadding: CGFloat = 6

    let tile: Tile
    let isGold: Bool
    let isSelected: Bool
    var wildcardName: String? = nil
    var representedFace: TileKind? = nil
    var isRedFive = false
    var isDrawn = false
    var drawLabel = localizedString("刚摸到")
    let canSelect: Bool
    let canDiscard: Bool
    var rackCellWidth: CGFloat? = nil
    var rackEdge: HorizontalEdge? = nil
    let select: () -> Void
    let discard: () -> Void
    var throwDiscard: ((CGRect, CGRect) -> Void)? = nil
    var meldAction: (label: String, preview: [RackDragPreview.Face]?, perform: () -> Void)? = nil
    var onMeldDragCanceled: (() -> Void)? = nil
    var onMeldAccessibilityAction: (() -> Void)? = nil
    var meldAccessibilityHint: String? = nil
    var isRobGoldCandidate = false
    var swipeReady: (() -> Void)? = nil
    var reposition: ((CGPoint) -> Void)? = nil
    var moveEarlier: (() -> Void)? = nil
    var moveLater: (() -> Void)? = nil

    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.layoutDirection) private var layoutDirection
    @GestureState private var isDragging = false
    // Keep discard intent available to the release handler when gesture state resets.
    @State private var drag = TileDrag()
    @State private var faceFrame: CGRect?

    private var reduceMotion: Bool {
        #if DEBUG
        if let simulated = Self.uiTestReduceMotion { return simulated }
        #endif
        return systemReduceMotion
    }

    #if DEBUG
    private static let uiTestReduceMotion = UserDefaults.standard.string(forKey: "ui-test-rack-reduce-motion").flatMap(Bool.init)
    #endif

    private struct TileDrag {
        var offset: CGSize = .zero
        var swipe = DiscardSwipe()
        var reachedRelease = false
        var previewedMeld = false
    }

    struct DiscardSwipe {
        static let minimumDistance: CGFloat = 12
        private(set) var isTracking = false

        static func rackEdge(at index: Int, tileCount: Int, columns: Int, slotCount: Int) -> HorizontalEdge? {
            let column = index % columns
            guard column == 0 || column == columns - 1 || index == tileCount - 1 else { return nil }

            // The fixed grid and any adjacent draw slot are centered together in the pane.
            let tileCenter = CGFloat(column) + 0.5
            let paneCenter = CGFloat(slotCount) / 2
            if tileCenter < paneCenter { return .leading }
            if tileCenter > paneCenter { return .trailing }
            return nil
        }

        mutating func track(_ translation: CGSize, edge: HorizontalEdge?, direction: LayoutDirection) {
            guard !isTracking else { return }
            let horizontal = direction == .leftToRight ? translation.width : -translation.width
            let inward = (edge == .leading && horizontal > 0) || (edge == .trailing && horizontal < 0)
            let minimumRise: CGFloat = inward ? 0.55 : 1.2
            let rise = -translation.height
            isTracking = rise > abs(horizontal) * minimumRise
        }

        func canReleaseDiscard(_ translation: CGSize) -> Bool {
            isTracking && -translation.height >= 48
        }
    }

    struct MeldSwipe {
        let isDrawn: Bool
        let direction: LayoutDirection

        func isUpward(_ translation: CGSize) -> Bool {
            let inward = direction == .leftToRight ? translation.width < 0 : translation.width > 0
            // The draw slot sits beside the rack and allows a more diagonal inward swipe.
            let minimumRise: CGFloat = isDrawn && inward ? 0.55 : 1.2
            return -translation.height > abs(translation.width) * minimumRise
        }

        func canRelease(_ translation: CGSize, predictedEnd: CGSize) -> Bool {
            let rise = -translation.height
            return rise >= 22 && isUpward(translation) && (rise >= 48 || -predictedEnd.height >= 77)
        }
    }

    static func singleRowFits(in rackWidth: CGFloat) -> Bool {
        rackWidth >= CGFloat(FuzhouMatch.rackSize + 1) * standardRackCellWidth + 2 * rackSidePadding
    }

    static func faceSize(for rackCellWidth: CGFloat?) -> CGSize {
        let faceWidth = max(0, (rackCellWidth ?? TeaTheme.hitTarget) - (rackCellWidth == nil ? 4 : 1.5))
        let faceHeight = rackCellWidth == nil ? 52 : faceWidth / TileFace.artworkAspectRatio
        return CGSize(width: faceWidth, height: faceHeight)
    }

    var body: some View {
        let cellWidth = rackCellWidth ?? TeaTheme.hitTarget
        let face = Self.faceSize(for: rackCellWidth)
        let faceName = tile.kind.accessibilityName(isGold: isGold)
        let name = isRedFive ? "\(faceName), \(variantText("variant.sanma.redFive"))" : faceName
        let tileLabel = if let representedFace {
            localizedString("\(name)，当作\(representedFace.spokenName)")
        } else {
            wildcardName.map { "\(name), \($0)" } ?? name
        }
        let isMeldCandidate = meldAction != nil
        let isCandidate = isMeldCandidate || isRobGoldCandidate
        let offset = isDragging ? drag.offset : .zero
        let meldFaces = meldAction?.preview
        let showsPreview = offset != .zero
            && (meldFaces != nil || (!reduceMotion && (isMeldCandidate || (throwDiscard != nil && canDiscard))))

        return Button(action: select) {
            TileFace(kind: tile.kind, gold: isGold, selected: isSelected || offset != .zero,
                     isRedFive: isRedFive, representedFace: representedFace)
                .frame(width: face.width, height: face.height)
                .overlay {
                    if isCandidate {
                        let shape = RoundedRectangle(cornerRadius: face.width * 0.13)
                        shape.fill(TeaTheme.gain.opacity(isSelected ? 0 : 0.18)).blendMode(.multiply)
                            .overlay { shape.strokeBorder(isSelected ? TeaTheme.brass : TeaTheme.gain, lineWidth: 2) }
                            .allowsHitTesting(false)
                    } else if wildcardName != nil {
                        RoundedRectangle(cornerRadius: face.width * 0.13)
                            .strokeBorder(TeaTheme.brass, lineWidth: 2)
                            .allowsHitTesting(false)
                    }
                }
                .anchorPreference(key: RackDragPreview.Key.self, value: .bounds) { anchor in
                    RackDragPreview.Preferences(rackFaces: isMeldCandidate ? [tile.id: anchor] : [:])
                }
                .offset(x: reduceMotion || showsPreview ? 0 : offset.width,
                        y: reduceMotion ? 0 : (showsPreview ? 0 : offset.height) - (isSelected || isCandidate ? 3 : 0))
                .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .global) }) { frame in
                    if throwDiscard != nil { faceFrame = frame }
                }
                .transformAnchorPreference(key: RackDragPreview.Key.self, value: .bounds) { preferences, anchor in
                    preferences.preview = showsPreview ? RackDragPreview(
                        faces: meldFaces ?? [.init(tile: tile, isGold: isGold)],
                        grabbedID: tile.id,
                        source: anchor,
                        translation: offset,
                        stationary: reduceMotion
                    ) : nil
                }
                .opacity(showsPreview && !reduceMotion && meldFaces == nil ? 0 : 1)
                .frame(width: cellWidth, height: max(TeaTheme.hitTarget, face.height))
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .disabled(!canSelect)
        .highPriorityGesture(placement, including: canDiscard || meldAction != nil || reposition != nil ? .all : .none)
        .onChange(of: isDragging) { _, active in
            if !active { drag = TileDrag() }
        }
        .zIndex(offset != .zero ? 1 : 0)
        .accessibilityLabel(isDrawn ? "\(drawLabel)，\(tileLabel)" : tileLabel)
        .accessibilityValue(isRobGoldCandidate ? localizedString("可用于抢金")
                            : isMeldCandidate ? localizedString("牌组候选") : "")
        .accessibilityHint(isRobGoldCandidate ? localizedString("轻点选择要换出的牌")
                           : isMeldCandidate ? (meldAccessibilityHint ?? localizedString("轻点查看牌组")) : "")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("tile-\(tile.id)")
        .accessibilityActions {
            if canDiscard { Button("出牌", action: discard) }
            if let meldAction { Button(meldAction.label, action: onMeldAccessibilityAction ?? meldAction.perform) }
            if let moveEarlier { Button("前移", action: moveEarlier) }
            if let moveLater { Button("后移", action: moveLater) }
        }
    }

    private var placement: some Gesture {
        DragGesture(minimumDistance: DiscardSwipe.minimumDistance, coordinateSpace: .global)
            .updating($isDragging) { _, active, _ in active = true }
            .onChanged { gesture in
                if reposition != nil {
                    drag.offset = gesture.translation
                    return
                }
                var updated = drag
                if let meldAction {
                    updated.offset = meldSwipe.isUpward(gesture.translation) ? gesture.translation : .zero
                    if meldAction.preview != nil && updated.offset != .zero { updated.previewedMeld = true }
                } else {
                    updated.swipe.track(gesture.translation, edge: rackEdge, direction: layoutDirection)
                    guard updated.swipe.isTracking else { return }
                    updated.offset = gesture.translation
                }
                if let swipeReady, !updated.reachedRelease, canRelease(gesture, swipe: updated.swipe) {
                    updated.reachedRelease = true
                    swipeReady()
                }
                drag = updated
            }
            .onEnded { gesture in
                var swipe = drag.swipe
                let previewedMeld = drag.previewedMeld
                drag = TileDrag()
                if let reposition {
                    reposition(gesture.location)
                    return
                }
                if meldAction == nil {
                    swipe.track(gesture.translation, edge: rackEdge, direction: layoutDirection)
                }
                guard canRelease(gesture, swipe: swipe) else {
                    if previewedMeld { onMeldDragCanceled?() }
                    return
                }
                if let meldAction {
                    meldAction.perform()
                } else if !reduceMotion, let frame = faceFrame, let throwDiscard {
                    throwDiscard(frame, frame.offsetBy(dx: gesture.translation.width, dy: gesture.translation.height))
                } else {
                    discard()
                }
            }
    }

    private func canRelease(_ gesture: DragGesture.Value, swipe: DiscardSwipe) -> Bool {
        if meldAction != nil {
            return meldSwipe.canRelease(gesture.translation, predictedEnd: gesture.predictedEndTranslation)
        }
        return canDiscard && swipe.canReleaseDiscard(gesture.translation)
    }

    private var meldSwipe: MeldSwipe {
        MeldSwipe(isDrawn: isDrawn, direction: layoutDirection)
    }

    private struct PressStyle: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View {
            configuration.label.opacity(configuration.isPressed ? 0.90 : 1)
        }
    }
}
