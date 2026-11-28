import Combine
import SwiftUI

/// Local view state that works without the SwiftUI macro plugin.
///
/// In recent SDKs `@State` is implemented as a macro whose plugin ships only with Xcode, so it can't
/// be compiled with the Command Line Tools alone. `@ViewState` keeps the same semantics (storage
/// owned by the view's identity, updates trigger re-render) using `@StateObject`.
@MainActor @propertyWrapper
struct ViewState<Value>: DynamicProperty {
    @MainActor final class Box: ObservableObject {
        @Published var value: Value
        init(_ value: Value) { self.value = value }
    }

    @StateObject private var box: Box

    init(wrappedValue: Value) {
        _box = StateObject(wrappedValue: Box(wrappedValue))
    }

    var wrappedValue: Value {
        get { box.value }
        nonmutating set { box.value = newValue }
    }

    var projectedValue: Binding<Value> {
        let box = box
        return Binding(get: { box.value }, set: { box.value = $0 })
    }
}
