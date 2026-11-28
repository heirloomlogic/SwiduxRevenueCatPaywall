//
//  PaywallViewModifier.swift
//  SwiduxRevenueCatPaywallUI
//

import OSLog
import RevenueCat
import RevenueCatUI
public import SwiduxPaywall
public import SwiftUI

#if !os(iOS) && !os(macOS)
#error("SwiduxRevenueCatPaywallUI supports iOS and macOS only.")
#endif

private let logger = Logger(
    subsystem: "com.heirloomlogic.SwiduxRevenueCatPaywall",
    category: "ui"
)

/// Renders `RevenueCatUI.PaywallView`, resolving an explicit offering or RevenueCat placement first.
struct ResolvedOfferingPaywallView: View {
    let offeringIdentifier: String?
    let placementIdentifier: String?
    let displayCloseButton: Bool
    let onEvent: RevenueCatPaywallEventHandler?
    let onRestoreCompleted: (() -> Void)?
    let onRequestDismiss: (() -> Void)?

    enum Resolution {
        case loading
        case resolved(Offering)
        case currentOffering
    }

    @State private var resolution: Resolution

    init(
        offeringIdentifier: String?,
        placementIdentifier: String? = nil,
        displayCloseButton: Bool,
        onEvent: RevenueCatPaywallEventHandler? = nil,
        onRestoreCompleted: (() -> Void)? = nil,
        onRequestDismiss: (() -> Void)? = nil
    ) {
        self.offeringIdentifier = offeringIdentifier
        self.placementIdentifier = placementIdentifier
        self.displayCloseButton = displayCloseButton
        self.onEvent = onEvent
        self.onRestoreCompleted = onRestoreCompleted
        self.onRequestDismiss = onRequestDismiss
        _resolution = State(
            initialValue: Self.initialResolution(
                offeringIdentifier: offeringIdentifier,
                placementIdentifier: placementIdentifier
            )
        )
    }

    var body: some View {
        resolvedContent
            .task(id: resolutionRequest) {
                guard offeringIdentifier != nil || placementIdentifier != nil else {
                    resolution = .currentOffering
                    return
                }
                if let cached = Self.cachedResolution(
                    offeringIdentifier: offeringIdentifier,
                    placementIdentifier: placementIdentifier
                ) {
                    resolution = cached
                    return
                }
                resolution = .loading
                let resolved = await Self.resolve(
                    offeringIdentifier: offeringIdentifier,
                    placementIdentifier: placementIdentifier
                )
                guard !Task.isCancelled else { return }
                resolution = resolved
            }
            .onPurchaseCompleted { transaction, _ in
                onEvent?(.purchaseCompleted(transaction: transaction))
            }
            .onPurchaseCancelled { onEvent?(.purchaseCancelled) }
            .onPurchaseFailure { onEvent?(.purchaseFailed($0)) }
            .onRestoreCompleted { customerInfo in
                onEvent?(.restoreCompleted(customerInfo: customerInfo))
                if Self.restoreReportedActiveEntitlement(customerInfo) {
                    onRestoreCompleted?()
                }
            }
            .onRestoreFailure { onEvent?(.restoreFailed($0)) }
            #if os(macOS)
        .background {
            if displayCloseButton {
                Button("") {
                    onRequestDismiss?()
                }
                .keyboardShortcut(.cancelAction)
                .labelsHidden()
                .frame(width: 0, height: 0)
                .opacity(0)
                .accessibilityHidden(true)
            }
        }
        .onExitCommand {
            Self.handleExitCommand(
                displayCloseButton: displayCloseButton,
                onRequestDismiss: onRequestDismiss
            )
        }
            #endif
    }

    @ViewBuilder
    private var resolvedContent: some View {
        switch resolution {
        case .loading:
            ZStack(alignment: .topTrailing) {
                ProgressView()
                    .accessibilityLabel(Text("Loading subscription options"))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                if displayCloseButton, let onRequestDismiss {
                    Button {
                        onRequestDismiss()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.title2)
                            .symbolRenderingMode(.hierarchical)
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("Close"))
                    .padding()
                }
            }
        case .resolved(let offering):
            PaywallView(offering: offering, displayCloseButton: displayCloseButton)
                // PaywallView latches its initial `offering` in `@State`, so changing between
                // cached offerings requires a distinct structural identity.
                .id(offering.identifier)
        case .currentOffering:
            PaywallView(displayCloseButton: displayCloseButton)
                .id(resolutionRequest)
        }
    }

    static func restoreReportedActiveEntitlement(_ customerInfo: CustomerInfo) -> Bool {
        customerInfo.entitlements.verification != .failed && !customerInfo.entitlements.active.isEmpty
    }

    private struct ResolutionRequest: Equatable, Hashable {
        let offeringIdentifier: String?
        let placementIdentifier: String?
    }

    private var resolutionRequest: ResolutionRequest {
        ResolutionRequest(
            offeringIdentifier: offeringIdentifier,
            placementIdentifier: placementIdentifier
        )
    }

    private static func initialResolution(
        offeringIdentifier: String?,
        placementIdentifier: String?
    ) -> Resolution {
        guard offeringIdentifier != nil || placementIdentifier != nil else {
            return .currentOffering
        }
        return cachedResolution(
            offeringIdentifier: offeringIdentifier,
            placementIdentifier: placementIdentifier
        ) ?? .loading
    }

    private static func cachedResolution(
        offeringIdentifier: String?,
        placementIdentifier: String?
    ) -> Resolution? {
        guard Purchases.isConfigured, let offerings = Purchases.shared.cachedOfferings else {
            return nil
        }
        if let offeringIdentifier,
            let offering = offerings.offering(identifier: offeringIdentifier)
        {
            return .resolved(offering)
        }
        if offeringIdentifier == nil, let placementIdentifier,
            let offering = offerings.currentOffering(forPlacement: placementIdentifier)
                ?? offerings.current
        {
            return .resolved(offering)
        }
        return nil
    }

    private static func resolve(
        offeringIdentifier: String?,
        placementIdentifier: String?
    ) async -> Resolution {
        guard Purchases.isConfigured else { return .currentOffering }
        do {
            let offerings = try await Purchases.shared.offerings()
            if let offeringIdentifier {
                return resolution(
                    from: .success(offerings.offering(identifier: offeringIdentifier)),
                    identifier: offeringIdentifier
                )
            }
            if let placementIdentifier,
                let offering = offerings.currentOffering(forPlacement: placementIdentifier)
                    ?? offerings.current
            {
                return .resolved(offering)
            }
            return .currentOffering
        } catch {
            if let offeringIdentifier {
                return resolution(from: .failure(error), identifier: offeringIdentifier)
            }
            if let placementIdentifier {
                logFetchFailure(error, kind: "placement", identifier: placementIdentifier)
            }
            return .currentOffering
        }
    }

    static func resolution(
        from fetched: Result<Offering?, any Error>, identifier: String
    )
        -> Resolution
    {
        resolution(from: fetched, identifier: identifier) { missingIdentifier in
            assertionFailure("No RevenueCat offering named '\(missingIdentifier)' exists")
        }
    }

    static func resolution(
        from fetched: Result<Offering?, any Error>,
        identifier: String,
        assertMissing: (String) -> Void
    ) -> Resolution {
        guard !Task.isCancelled else { return .currentOffering }
        switch fetched {
        case .success(let offering?):
            return .resolved(offering)
        case .success(nil):
            assertMissing(identifier)
            logger.warning(
                """
                No RevenueCat offering named '\(identifier, privacy: .public)' exists; \
                presenting the current offering instead. Check the identifier against the \
                RevenueCat dashboard.
                """
            )
        case .failure(let error):
            logFetchFailure(error, kind: "offering", identifier: identifier)
        }
        return .currentOffering
    }

    private static func logFetchFailure(_ error: any Error, kind: String, identifier: String) {
        let nsError = error as NSError
        logger.warning(
            """
            Fetching RevenueCat \(kind, privacy: .public) '\(identifier, privacy: .public)' failed \
            (\(nsError.domain, privacy: .public) \(nsError.code, privacy: .public): \
            \(nsError.localizedDescription, privacy: .private)); presenting the current \
            offering instead.
            """
        )
    }

    #if os(macOS)
    static func handleExitCommand(
        displayCloseButton: Bool,
        onRequestDismiss: (() -> Void)?
    ) {
        guard displayCloseButton else { return }
        onRequestDismiss?()
    }
    #endif
}

/// Drives RevenueCat paywall and customer-center presentation from `PaywallState`.
struct RevenueCatPaywallModifier: ViewModifier {
    struct EntitlementPair: Equatable {
        let isPro: Bool
        let hasPermanentLicense: Bool

        var isGateSatisfied: Bool { isPro || hasPermanentLicense }

        init(from state: PaywallState) {
            self.isPro = state.isPro
            self.hasPermanentLicense = state.hasPermanentLicense
        }
    }

    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var presentedKind: RevenueCatPaywallPresentationKind?
    @State private var customerCenterSheetMounted = false
    #endif

    let state: PaywallState
    let offeringIdentifier: String?
    let displayCloseButton: Bool
    let presentationStyle: RevenueCatPaywallPresentationStyle
    let onEvent: RevenueCatPaywallEventHandler?
    let onAction: (PaywallAction) -> Void

    @State private var completedRestores = 0
    @State private var entitlementsAtPresentation: EntitlementPair?
    @State private var latchedPlacementIdentifier: String?

    init(
        state: PaywallState,
        offeringIdentifier: String? = nil,
        displayCloseButton: Bool = true,
        presentationStyle: RevenueCatPaywallPresentationStyle = .automatic,
        onEvent: RevenueCatPaywallEventHandler? = nil,
        onAction: @escaping (PaywallAction) -> Void
    ) {
        self.state = state
        self.offeringIdentifier = offeringIdentifier
        self.displayCloseButton = displayCloseButton
        self.presentationStyle = presentationStyle
        self.onEvent = onEvent
        self.onAction = onAction
    }

    func body(content: Content) -> some View {
        let base = content.onAppear(perform: handleAppear)
        #if os(iOS)
        // Keeping `.sheet` on a background anchor separates it from the customer-center `.sheet`
        // while keeping `content` in one structural branch across `horizontalSizeClass` changes.
        base
            .background {
                Color.clear
                    .sheet(isPresented: paywallSheetBinding, onDismiss: handlePaywallDismiss) {
                        paywallView
                    }
            }
            .fullScreenCover(
                isPresented: paywallFullScreenBinding,
                onDismiss: handlePaywallDismiss
            ) {
                paywallView
            }
            .sheet(
                isPresented: customerCenterBinding,
                onDismiss: { customerCenterSheetMounted = false }
            ) {
                CustomerCenterView()
            }
            .onChange(of: completedRestores, handleCompletedRestoresChange)
            .onChange(of: state, handleStateChange)
        #else
        base
            .sheet(isPresented: paywallBinding, onDismiss: { latchedPlacementIdentifier = nil }) {
                paywallView
            }
            .task(id: state.isCustomerCenterPresented) {
                guard state.isCustomerCenterPresented else { return }
                onAction(.openManageSubscriptions)
                guard !Task.isCancelled else { return }
                onAction(.dismissCustomerCenter)
            }
            .onChange(of: completedRestores, handleCompletedRestoresChange)
            .onChange(of: state, handleStateChange)
        #endif
    }

    private var paywallView: some View {
        ResolvedOfferingPaywallView(
            offeringIdentifier: offeringIdentifier,
            placementIdentifier: state.isPresented ? placementIdentifier : latchedPlacementIdentifier,
            displayCloseButton: displayCloseButton,
            onEvent: onEvent,
            onRestoreCompleted: { completedRestores += 1 },
            onRequestDismiss: { onAction(.dismiss) }
        )
        #if os(iOS)
        .interactiveDismissDisabled(!displayCloseButton)
        #endif
        #if os(macOS) || targetEnvironment(macCatalyst)
        .frame(minWidth: 400, minHeight: 600)
        #endif
    }

    private func handleAppear() {
        if state.isPresented {
            entitlementsAtPresentation = EntitlementPair(from: state)
            latchedPlacementIdentifier = placementIdentifier
            #if os(iOS)
            if presentedKind == nil {
                presentedKind = presentationStyle.resolved(
                    horizontalSizeClass: horizontalSizeClass
                )
            }
            #endif
        }
        #if os(iOS)
        if state.isCustomerCenterPresented && !state.isPresented {
            customerCenterSheetMounted = true
        }
        #endif
        for action in Self.reconcilingActions(
            from: PaywallState(),
            to: state,
            restoreCompleted: completedRestores > 0
        ) {
            onAction(action)
        }
    }

    private func handleCompletedRestoresChange(_: Int, _ count: Int) {
        if count > 0, Self.closesAfterRestore(state, presentedWith: entitlementsAtPresentation) {
            onAction(.dismiss)
        }
    }

    private func handleStateChange(_ old: PaywallState, _ new: PaywallState) {
        if !new.isPresented {
            completedRestores = 0
            entitlementsAtPresentation = nil
        } else if !old.isPresented {
            completedRestores = 0
            entitlementsAtPresentation = EntitlementPair(from: new)
            latchedPlacementIdentifier = placementIdentifier
            #if os(iOS)
            presentedKind = presentationStyle.resolved(horizontalSizeClass: horizontalSizeClass)
            #endif
        } else {
            latchedPlacementIdentifier = placementIdentifier
        }
        #if os(iOS)
        if new.isCustomerCenterPresented && !new.isPresented {
            customerCenterSheetMounted = true
        }
        #endif
        let restoreCompleted = completedRestores > 0
        for action in Self.reconcilingActions(
            from: old,
            to: new,
            restoreCompleted: restoreCompleted
        ) {
            onAction(action)
        }
    }

    #if os(iOS)
    private var activeKind: RevenueCatPaywallPresentationKind {
        presentedKind ?? presentationStyle.resolved(horizontalSizeClass: horizontalSizeClass)
    }

    private var paywallSheetBinding: Binding<Bool> {
        Binding(
            get: { paywallBinding.wrappedValue && activeKind == .sheet },
            set: { if !$0 { onAction(.dismiss) } }
        )
    }

    private var paywallFullScreenBinding: Binding<Bool> {
        Binding(
            get: { paywallBinding.wrappedValue && activeKind == .fullScreen },
            set: { if !$0 { onAction(.dismiss) } }
        )
    }

    private func handlePaywallDismiss() {
        presentedKind = nil
        latchedPlacementIdentifier = nil
    }
    #endif

    var placementIdentifier: String? {
        guard offeringIdentifier == nil,
            let reason = state.requestedReason?.trimmingCharacters(in: .whitespacesAndNewlines),
            !reason.isEmpty
        else {
            return nil
        }
        return reason
    }

    static func closesAfterRestore(
        _ state: PaywallState,
        presentedWith initial: EntitlementPair? = nil
    ) -> Bool {
        guard state.isPresented, state.isGateSatisfied else { return false }
        guard let initial, initial.isGateSatisfied else { return true }
        return (state.isPro && !initial.isPro)
            || (state.hasPermanentLicense && !initial.hasPermanentLicense)
    }

    static func reconcilingActions(
        from old: PaywallState,
        to new: PaywallState,
        restoreCompleted: Bool
    ) -> [PaywallAction] {
        var actions: [PaywallAction] = []
        let gainedNewEntitlement =
            (new.isPro && !old.isPro) || (new.hasPermanentLicense && !old.hasPermanentLicense)
        if restoreCompleted, new.isPresented, new.isGateSatisfied, gainedNewEntitlement {
            actions.append(.dismiss)
        }
        #if os(iOS)
        if new.isPresented, new.isCustomerCenterPresented,
            !(old.isPresented && old.isCustomerCenterPresented)
        {
            actions.append(.dismissCustomerCenter)
        }
        #endif
        return actions
    }

    var paywallBinding: Binding<Bool> {
        Binding(
            get: {
                #if os(iOS)
                state.isPresented && !customerCenterSheetMounted
                #else
                state.isPresented
                #endif
            },
            set: { if !$0 { onAction(.dismiss) } }
        )
    }

    var customerCenterBinding: Binding<Bool> {
        Binding(
            get: {
                #if os(iOS)
                state.isCustomerCenterPresented && !state.isPresented
                #else
                state.isCustomerCenterPresented
                #endif
            },
            set: { if !$0 { onAction(.dismissCustomerCenter) } }
        )
    }
}

private struct ObservedRevenueCatPaywallModifier: ViewModifier {
    let observer: PaywallStateObserver
    let offeringIdentifier: String?
    let displayCloseButton: Bool
    let presentationStyle: RevenueCatPaywallPresentationStyle
    let onEvent: RevenueCatPaywallEventHandler?
    let onAction: (PaywallAction) -> Void

    func body(content: Content) -> some View {
        let snapshot = PaywallState(
            isPro: observer.isPro,
            hasPermanentLicense: observer.hasPermanentLicense,
            isPresented: observer.isPresented,
            requestedReason: observer.requestedReason,
            isCustomerCenterPresented: observer.isCustomerCenterPresented
        )
        content.modifier(
            RevenueCatPaywallModifier(
                state: snapshot,
                offeringIdentifier: offeringIdentifier,
                displayCloseButton: displayCloseButton,
                presentationStyle: presentationStyle,
                onEvent: onEvent,
                onAction: onAction
            )
        )
    }
}

extension View {
    /// Attaches RevenueCat paywall and customer-center presentation driven by `PaywallState`.
    ///
    /// On iOS the paywall uses a full-screen cover at compact width and a sheet at regular width
    /// (customizable via `presentationStyle`), and the customer center presents in a sheet; the two
    /// are mutually exclusive with the paywall taking precedence. On macOS the paywall presents in
    /// a 400×600-minimum sheet and customer-center requests dispatch `.openManageSubscriptions`
    /// followed by `.dismissCustomerCenter`.
    ///
    /// Attach this modifier once to one app-wide presentation host. After a restore inside the
    /// paywall, it dispatches `.dismiss` once a restored entitlement updates `PaywallState`.
    ///
    /// - Parameters:
    ///   - state: The current `PaywallState` snapshot.
    ///   - offeringIdentifier: Explicit RevenueCat offering identifier. When omitted,
    ///     `state.requestedReason` is used as a RevenueCat placement.
    ///   - displayCloseButton: Whether `PaywallView` shows a close button. Defaults to `true`.
    ///   - presentationStyle: Automatic or explicit iOS presentation style. macOS always uses a
    ///     sheet.
    ///   - onEvent: Optional callback for package-owned purchase, restore, cancellation, and
    ///     failure events.
    ///   - onAction: Dispatches a `PaywallAction` back into your store.
    /// - Returns: A view with paywall and customer-center presentation attached.
    public func revenueCatPaywall(
        state: PaywallState,
        offeringIdentifier: String? = nil,
        displayCloseButton: Bool = true,
        presentationStyle: RevenueCatPaywallPresentationStyle = .automatic,
        onEvent: RevenueCatPaywallEventHandler? = nil,
        onAction: @escaping (PaywallAction) -> Void
    ) -> some View {
        modifier(
            RevenueCatPaywallModifier(
                state: state,
                offeringIdentifier: offeringIdentifier,
                displayCloseButton: displayCloseButton,
                presentationStyle: presentationStyle,
                onEvent: onEvent,
                onAction: onAction
            )
        )
    }

    /// Attaches RevenueCat paywall and customer-center presentation driven by an observed
    /// `PaywallStateObserver` slice (`store.paywall`).
    ///
    /// Pass `store.paywall` directly when `PaywallState` is mounted via `@Slice` in Swidux 2.0.
    ///
    /// ```swift
    /// ContentView()
    ///     .revenueCatPaywall(
    ///         state: store.paywall,
    ///         onAction: { store.send(.paywall($0)) }
    ///     )
    /// ```
    ///
    /// - Parameters:
    ///   - state: The observed `PaywallStateObserver` slice from your store (`store.paywall`).
    ///   - offeringIdentifier: Explicit RevenueCat offering identifier. When omitted,
    ///     `state.requestedReason` is used as a RevenueCat placement.
    ///   - displayCloseButton: Whether `PaywallView` shows a close button. Defaults to `true`.
    ///   - presentationStyle: Automatic or explicit iOS presentation style. macOS always uses a
    ///     sheet.
    ///   - onEvent: Optional callback for package-owned purchase, restore, cancellation, and
    ///     failure events.
    ///   - onAction: Dispatches a `PaywallAction` back into your store.
    /// - Returns: A view with paywall and customer-center presentation attached.
    public func revenueCatPaywall(
        state: PaywallStateObserver,
        offeringIdentifier: String? = nil,
        displayCloseButton: Bool = true,
        presentationStyle: RevenueCatPaywallPresentationStyle = .automatic,
        onEvent: RevenueCatPaywallEventHandler? = nil,
        onAction: @escaping (PaywallAction) -> Void
    ) -> some View {
        modifier(
            ObservedRevenueCatPaywallModifier(
                observer: state,
                offeringIdentifier: offeringIdentifier,
                displayCloseButton: displayCloseButton,
                presentationStyle: presentationStyle,
                onEvent: onEvent,
                onAction: onAction
            )
        )
    }
}
